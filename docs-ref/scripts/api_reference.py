#!/usr/bin/env python3
# Copyright (c) 2026, MariaDB plc.
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License, version 2.0,
# as published by the Free Software Foundation.
#
# This program is distributed in the hope that it will be useful, but
# WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See
# the GNU General Public License, version 2.0, for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software Foundation, Inc.,
# 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA

"""Generates the API Reference pages of docs-ref/ from the shell's own help.

Runs `mariadb-shell --export-help`, which writes the help of the Python API
as JSON, and turns it into GitBook pages under
content/community/mariadb-shell/api-reference/. The subtree of that folder in
content/SUMMARY.md is regenerated too. Everything in the folder is generated:
edit the help text in the sources, never the pages. Help topics that a guide
page places between <!-- help: ... --> markers are written there instead.

The shell runs with a temporary user configuration folder that holds only the
plugins to document, so the pages do not depend on what is installed on the
machine that runs this. Those plugins are the ones listed in
plugins/external-plugins.txt, taken from the release/candidate branch of
mariadb-shell-plugins, as in the release packages; CI checks the pages against
the same branch (--check).
"""

import argparse
import io
import json
import os
import posixpath
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile

DOCS_REF = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(DOCS_REF)
CONTENT = os.path.join(DOCS_REF, "content")
OUT_REL = "community/mariadb-shell/api-reference"
OUT = os.path.join(CONTENT, OUT_REL)
TOPICS_DIR = "help-topics"

# The plugins of mariadb-shell-plugins that the release packages bundle, and so
# the ones to document. The release workflows read the same list.
PLUGIN_LIST = os.path.join(REPO, "plugins", "external-plugins.txt")

# Order of the top-level objects, as on the Global Objects page; anything else
# follows in alphabetical order.
TOP_ORDER = ["shell", "mysql", "util", "sandbox", "plugins", "msm", "mcp"]

API_TYPES = {"module", "class", "object", "global_object", "constants"}

# The replacements done by mysqlshdk::textui::preprocess_markup(), in order.
REPLACEMENTS = [
    ("@<", "<"), ("@>", ">"), ("&nbsp;", " "), ("@li", "-"), ("@%", "%"),
    ("@@", "@"), ("\\\\", "\\"), ("@::", "::"), ("&quot;", '"'),
    ("%http", "http"), ("%file", "file"), ("%Path", "Path"),
    ("%Shell", "Shell"), ("%Options", "Options"),
]

CODE_LANGUAGES = {"py": "python", "js": "javascript", "sql": "sql"}


class Error(Exception):
    pass


def replace_markup(text):
    for old, new in REPLACEMENTS:
        text = text.replace(old, new)
    return text


def escape(text):
    """Escapes the characters Markdown or GitBook would interpret."""
    out = []
    for i, ch in enumerate(text):
        if ch == "<":
            out.append("&lt;")
        elif ch == ">":
            out.append("&gt;")
        elif ch in "\\`*_[]|#":
            out.append("\\" + ch)
        elif ch == "{" and text[i + 1:i + 2] == "%":
            out.append("\\{")
        else:
            out.append(ch)
    return "".join(out)


def code_span(text, in_table):
    if in_table:
        text = text.replace("|", "\\|")
    if "`" in text:
        return "`` " + text + " ``"
    return "`" + text + "`"


def is_code(text):
    """Whether bold text names something (code) or stresses words (bold).

    The help marks both with <b>: option and parameter names, values, paths
    and SQL keywords, but also labels like "Example" and multi-word phrases.
    """
    if not re.search(r"\s", text):
        # Labels like "Example" or "Returns:"
        return not re.fullmatch(r"[A-Z][a-z]+:?", text)
    return bool(re.fullmatch(r"[A-Z0-9_ ]+", text) or
                re.search(r"[()*=\[\]\\]| OP ", text))


def plain(paragraphs):
    """Text without markup, for the page description."""
    text = " ".join(paragraphs)
    text = re.sub(r"</?b>", "", text).replace("<br>", " ")
    return re.sub(r"\s+", " ", replace_markup(text)).strip()


class Page:
    def __init__(self, path, title, topic=None):
        self.path = path  # relative to OUT, i.e. "shell-options.md"
        self.title = title
        self.topic = topic
        self.children = []


class Generator:
    def __init__(self, roots):
        # The command line objects are an entry of their own
        self.cli = next((r for r in roots if r.get("type") == "cli"), None)
        self.roots = [r for r in roots if r.get("type") != "cli"]
        self.pages = []  # top-level pages, in navigation order
        self.topic_pages = []
        self.links = {}  # lower-cased \? argument -> (target, label)
        self.unknown_markup = []

    # --- model -------------------------------------------------------------

    @staticmethod
    def slug(path):
        parts = [re.sub(r"(?<=[a-z0-9])(?=[A-Z])", "-", p) for p in
                 path.split(".")]
        return re.sub(r"[^a-z0-9-]+", "-", "-".join(parts).lower()).strip("-")

    def build(self):
        contents, *unparented = self.roots
        api, topics = [], []

        for topic in contents["children"]:
            if topic["type"] == "topic":
                topics.append(topic)
            elif topic["type"] == "category":
                api += [c for c in topic["children"] if c["type"] in API_TYPES]
        api += [t for t in unparented if t["type"] in API_TYPES]

        def order(t):
            name = t["path"]
            rank = TOP_ORDER.index(name) if name in TOP_ORDER else len(TOP_ORDER)
            return (t["type"] == "class", rank, name.lower())

        self.pages = [self.object_page(t) for t in sorted(api, key=order)]

        self.topics = {t["name"].lower(): t for t in topics}
        self.regions, self.skipped, self.homes = find_regions()
        for topic in topics:
            home = self.homes.get(topic["name"].lower())
            if home and not any(r.topic.lower() == topic["name"].lower()
                                for r in self.regions):
                # Skipped whole: the guide page that covers it stands in
                self.links[topic["name"].lower()] = (home, topic["name"])
                continue
            region = self.link_region(topic)
            if region:
                # Placed in the guides: \? <topic> links there instead of to
                # a page of its own; to the top of the page when all of the
                # topic is on that page
                files = {r.file for r in self.regions
                         if r.topic.lower() == topic["name"].lower()}
                home = self.homes.get(topic["name"].lower())
                if home:
                    target = home
                elif len(files) == 1 and region.section:
                    target = region.page_path
                else:
                    target = region.page_path + "#" + region.anchor
                self.links[topic["name"].lower()] = (target, topic["name"])
                continue
            page = Page(posixpath.join(TOPICS_DIR, self.slug(topic["name"]) +
                                       ".md"), topic["name"], topic)
            self.topic_pages.append(page)
            self.links[topic["name"].lower()] = (page.path, topic["name"])

        self.links["shellapi"] = ("README.md", "API Reference")

    def link_region(self, topic):
        """Where \\? <topic> links to when the topic is placed in the guides:
        its whole-topic region, or else the region of its first section."""
        name = topic["name"].lower()
        regions = [r for r in self.regions if r.topic.lower() == name]
        if not regions:
            return None
        whole = [r for r in regions if not r.section]
        if whole:
            return whole[0]
        order = [INTRODUCTION] + [h.lower() for _, h in
                                  self.sections(topic)]
        return min(regions, key=lambda r: order.index(r.section.lower())
                   if r.section.lower() in order else len(order))

    def topic_blocks(self, topic, page, level):
        return self.blocks(topic.get("detail", topic.get("brief", [])) +
                           topic.get("closing", []), page, level)

    def sections(self, topic):
        """The (level, heading) of the sections of a topic."""
        out = []
        for block in self.topic_blocks(topic, Page("", ""), 2):
            m = re.match(r"(#+) (.*)", block)
            if m:
                out.append((len(m.group(1)), m.group(2)))
        return out

    def check_coverage(self):
        """Fails when a topic placed in the guides has a section that no
        guide places or marks as skipped: it would be lost with the page."""
        placed = set()
        for region in self.regions:
            if region.section and region.last:
                topic = self.topics.get(region.topic.lower())
                names = [h.lower() for _, h in self.sections(topic)] \
                    if topic else []
                if region.section.lower() in names:
                    first = names.index(region.section.lower())
                    rest = names[first:]
                    if region.last.lower() in rest:
                        placed.update(rest[:rest.index(region.last.lower()) + 1])
            elif region.section:
                placed.add(region.section.lower())
            else:
                topic = self.topics.get(region.topic.lower())
                placed.add(region.topic.lower())
                if topic:
                    placed.update(h.lower() for _, h in self.sections(topic))
        placed.update(s.lower() for s in self.skipped)
        missing = []
        for name, topic in self.topics.items():
            if not any(r.topic.lower() == name for r in self.regions):
                continue
            for _, heading in self.sections(topic):
                if heading.lower() not in placed and \
                        heading.lower() != name:
                    missing.append(f"{topic['name']} > {heading}")
        if missing:
            raise Error("help topics placed in the guides have sections that "
                        "no guide places or marks <!-- help-skipped: ... -->: "
                        + ", ".join(missing))

    def object_page(self, topic, folder=""):
        # GitBook builds a page's URL from its nesting in SUMMARY.md, so a
        # child page goes in a folder named after its parent: the file path
        # then matches the URL, which the docs repo's urlcheck gate requires.
        page = Page(posixpath.join(folder, self.slug(topic["path"]) + ".md"),
                    topic["path"], topic)
        self.links[topic["path"].lower()] = (page.path, topic["path"])

        for child in topic["children"]:
            if child["type"] == "function" and child["name"] != "help":
                target = (page.path + "#" + child["name"],
                          child["path"])
                self.links[child["path"].lower()] = target
                # Unqualified names, as in "\? create_extension_object"
                self.links.setdefault(child["name"].lower(), target)
            elif child["type"] in API_TYPES:
                page.children.append(
                    self.object_page(child, page.path[:-len(".md")]))

        return page

    # --- text --------------------------------------------------------------

    def link_help_references(self, text, page):
        """Links "\\? <topic>" to the page that documents the topic."""
        out, pos = [], 0
        for m in re.finditer(r"\\\?\s+", text):
            rest = text[m.end():]
            for key in sorted(self.links, key=len, reverse=True):
                if (rest.lower().startswith(key) and
                        not re.match(r"\w|\.\w", rest[len(key):len(key) + 2])):
                    target, _ = self.links[key]
                    href = relative(target.split("#")[0], page.path)
                    if "#" in target:
                        href += "#" + target.split("#")[1]
                    out.append(escape(text[pos:m.start()]))
                    out.append("[" + code_span("\\? " + rest[:len(key)], False) +
                               "](" + href + ")")
                    pos = m.end() + len(key)
                    break
        out.append(escape(text[pos:]))
        return "".join(out)

    def inline(self, text, page, in_table=False):
        out = []
        for i, part in enumerate(re.split(r"<b>(.*?)</b>", text)):
            if i % 2:
                part = replace_markup(part)
                if is_code(part):
                    out.append(code_span(part, in_table))
                else:
                    out.append("**" + escape(part) + "**")
            else:
                part = replace_markup(part)
                # Help tokens are upper case (${TOPIC}): a lower-case ${name}
                # is text, such as a string.Template placeholder, and so is a
                # decorator such as @plugin_function.
                markup = r"@[a-z]{2,}(?![\w(])|[$!]\{[A-Z0-9_]+\}|<<<"
                if re.search(markup + r"|</?[a-z]+>", part):
                    # Allow placeholders like <pattern>, which are text
                    for tag in re.findall(markup, part):
                        if tag not in ("@localhost", "@host"):
                            self.unknown_markup.append((page.path, part))
                out.append(self.link_help_references(part, page))
        return "".join(out)

    def blocks(self, paragraphs, page, level):
        """Converts help paragraphs to Markdown blocks.

        Mirrors mysqlshdk::textui::format_markup_text(): one paragraph per
        element, @li/-# list items, @entry items, @code blocks, and
        @note/@warning/@attention notes.
        """
        queue = []
        for p in paragraphs:
            if p.startswith("@code"):
                queue.append(p)
            else:
                # Indentation (as in the docstrings of plugins) would make a
                # Markdown code block
                queue += [x.strip() for x in p.split("<br>") if x.strip()]

        out, items = [], []

        def flush():
            if items:
                out.append("\n".join(items))
                items.clear()

        number = 1
        for p in queue:
            if p.startswith("@code") and p.endswith("@endcode"):
                flush()
                body, lang = p[5:-8], ""
                m = re.match(r"\{\.(\w+)\}", body)
                if m:
                    lang = CODE_LANGUAGES.get(m.group(1), m.group(1))
                    body = body[m.end():]
                body = replace_markup(body.strip("\n"))
                out.append("```" + (lang or "text") + "\n" + body + "\n```")
            elif p.startswith("@li "):
                items.append("* " + self.inline(p[4:], page))
            elif p.startswith("-# "):
                items.append(f"{number}. " + self.inline(p[3:], page))
                number += 1
            elif p.startswith("@entry"):
                m = re.match(r"@entry(?:nl)?\{([^}]*)\}\s*(.*)", p, re.S)
                if not m:
                    raise Error(f"{page.path}: malformed @entry: {p!r}")
                items.append("* " + code_span(replace_markup(m.group(1)), False) +
                             ": " + self.inline(m.group(2), page))
            else:
                flush()
                if p.startswith(". "):
                    number = 1
                    p = p[2:]
                note = re.match(r"@(note|warning|attention) (.*)", p, re.S)
                heading = re.fullmatch(r"\s*<b>([^<]+)</b>:?\s*", p)
                if note:
                    style = "info" if note.group(1) == "note" else "warning"
                    out.append(f'{{% hint style="{style}" %}}\n' +
                               self.inline(note.group(2), page) +
                               "\n{% endhint %}")
                elif heading and not is_code(re.sub(
                        r" \([A-Za-z][\w -]*\)", "",
                        replace_markup(heading.group(1)))):
                    out.append("#" * level + " " + escape(
                        replace_markup(heading.group(1)).rstrip(": ")))
                else:
                    out.append(re.sub(r"  +", " ", self.inline(p, page)))
        flush()
        return out

    def cell(self, paragraphs, page):
        return " ".join(self.inline(p, page, in_table=True)
                        for p in paragraphs).replace("\n", " ")

    # --- pages -------------------------------------------------------------

    @staticmethod
    def frontmatter(description):
        return "---\ndescription: >-\n  " + description + "\n---"

    def deprecated(self, topic, page):
        if "deprecated" not in topic:
            return []
        return ['{% hint style="warning" %}\n' +
                " ".join(self.inline(p, page) for p in topic["deprecated"]) +
                "\n{% endhint %}"]

    def link(self, page, target):
        return relative(target.path, page.path)

    def render_object(self, page):
        topic = page.topic
        brief = topic.get("brief", [])
        parts = [self.frontmatter(plain(brief) or topic["path"]),
                 "# " + topic["path"]]
        parts += self.deprecated(topic, page)
        # Without details, the description under the title says it all
        parts += self.blocks(topic.get("detail", []), page, 3)
        parts += self.blocks(topic.get("closing", []), page, 3)

        props = [c for c in topic["children"] if c["type"] == "property"]
        funcs = [c for c in topic["children"]
                 if c["type"] == "function" and c["name"] != "help"]

        if page.children:
            parts.append("## Objects and Classes")
            rows = ["| Name | Description |", "| --- | --- |"]
            for child in page.children:
                rows.append(f"| [{code_span(child.title, True)}]"
                            f"({self.link(page, child)}) | "
                            f"{self.cell(child.topic.get('brief', []), page)} |")
            parts.append("\n".join(rows))

        if props:
            parts.append("## Properties")
            rows = ["| Property | Description |", "| --- | --- |"]
            for prop in props:
                rows.append(f"| {code_span(prop['name'], True)} | "
                            f"{self.cell(prop.get('brief', []), page)} |")
            parts.append("\n".join(rows))

        if funcs:
            parts.append("## Functions")
            rows = ["| Function | Description |", "| --- | --- |"]
            for func in funcs:
                rows.append(f"| [{code_span(func['name'] + '()', True)}]"
                            f"(#{func['name']}) | "
                            f"{self.cell(func.get('brief', []), page)} |")
            parts.append("\n".join(rows))
            for func in funcs:
                parts += self.render_function(func, page)

        if "examples" in topic:
            parts += self.render_examples(topic, page)

        return "\n\n".join(parts) + "\n"

    def render_function(self, func, page):
        if "chained" in func:
            raise Error(f"{func['path']}: chained functions are not supported")

        parts = ["## " + func["name"] + "()"]
        parts += [self.inline(p, page) for p in func.get("brief", [])]
        parts += self.deprecated(func, page)
        parts.append("```python\n" + "\n".join(func["signatures"]) + "\n```")

        if func["params"]:
            rows = ["| Parameter | Description |", "| --- | --- |"]
            for param in func["params"]:
                rows.append(f"| {code_span(param['name'], True)} | "
                            f"{self.cell(param.get('description', []), page)} |")
            parts.append("\n".join(rows))

        if "returns" in func:
            parts.append("**Returns:** " + " ".join(
                self.inline(p, page) for p in func["returns"]))

        parts += self.blocks(func.get("detail", []), page, 3)

        if "throws" in func:
            parts.append("**Errors:**")
            parts.append("\n".join("* " + self.inline(p, page)
                                   for p in func["throws"]))

        if "examples" in func:
            parts += self.render_examples(func, page)

        return parts

    def render_examples(self, topic, page):
        parts = ["**Examples:**" if len(topic["examples"]) > 1 else
                 "**Example:**"]
        for example in topic["examples"]:
            code = "\n".join(replace_markup(c) for c in example["code"])
            parts.append("```python\n" + code + "\n```")
            parts += self.blocks(example.get("description", []), page, 3)
        return parts

    def render_topic(self, page):
        topic = page.topic
        brief = topic.get("brief", [])
        parts = [self.frontmatter(plain(brief) or topic["name"]),
                 "# " + topic["name"]]
        parts += self.blocks(topic.get("detail", brief), page, 2)
        parts += self.blocks(topic.get("closing", []), page, 2)
        if "examples" in topic:
            parts += self.render_examples(topic, page)
        return "\n\n".join(parts) + "\n"

    def render_index(self):
        page = Page("README.md", "API Reference")
        parts = [self.frontmatter(
            "The global objects, modules and classes that MariaDB Shell "
            "provides in Python mode, with every function and property."),
            "# API Reference",
            "These pages describe the objects that MariaDB Shell makes "
            "available in Python mode, and the objects of the plugins included "
            "in the release packages. They are generated from the help built "
            "into the shell, which you can also read in the shell itself: run "
            "`\\? <name>`, for example `\\? util.dump_instance`, or call the "
            "`help()` method of an object, for example "
            "`util.help(\"dump_instance\")`. For an introduction to these "
            "objects, with examples and links to the guides that use them, "
            "see [Global Objects](../getting-started/global-objects.md).",
            "Names follow the Python convention: functions and properties use "
            "snake\\_case. Keys of option dictionaries keep their camelCase "
            "names, for example `{\"threads\": 8}`."]

        # Only top-level entries: a class nested in a module or object, such
        # as mysql.ClassicSession, is listed on that module's page.
        groups = [("Global Objects", ("global_object", "object")),
                  ("Modules", ("module",)), ("Classes", ("class",))]
        session = self.session_row()
        for title, types in groups:
            members = [p for p in self.pages if p.topic["type"] in types]
            if members:
                parts.append("## " + title)
                rows = ["| Name | Description |", "| --- | --- |"]
                for member in members:
                    rows.append(
                        f"| [{code_span(member.title, True)}]({member.path}) | "
                        f"{self.cell(member.topic.get('brief', []), page)} |")
                    if session and title == "Global Objects" and \
                            member.title == "shell":
                        rows.append(session)
                parts.append("\n".join(rows))

        if self.topic_pages:
            parts.append("## Help Topics")
            parts.append("General topics that the reference refers to, such "
                         "as the connection data accepted by the functions "
                         "that open sessions. See [Help Topics](" +
                         TOPICS_DIR + "/README.md).")
        return "\n\n".join(parts) + "\n"

    def session_row(self):
        """The global session variable, which has no help topic of its own:
        its value is a mysql.ClassicSession."""
        target = self.links.get("mysql.classicsession")
        if not target:
            return None
        return (f"| [`session`]({target[0]}) | The global session, a "
                f"`mysql.ClassicSession`, or `None` when the shell is not "
                f"connected. |")

    def render_topic_index(self):
        page = Page(posixpath.join(TOPICS_DIR, "README.md"), "Help Topics")
        parts = [self.frontmatter(
            "General topics of the MariaDB Shell help that the API Reference "
            "refers to."),
            "# Help Topics",
            "These topics are part of the help built into MariaDB Shell. Run "
            "`\\? <topic>` to read one in the shell, for example "
            "`\\? connection`."]
        rows = ["| Topic | Description |", "| --- | --- |"]
        for topic in self.topic_pages:
            rows.append(f"| [{escape(topic.title)}]({self.link(page, topic)}) | "
                        f"{self.cell(topic.topic.get('brief', []), page)} |")
        parts.append("\n".join(rows))
        return "\n\n".join(parts) + "\n"

    def summary(self):
        def entry(page, depth):
            label = page.title.replace("_", "\\_")
            lines = ["  " * depth + f"* [{label}]({OUT_REL}/{page.path})"]
            for child in page.children:
                lines += entry(child, depth + 1)
            return lines

        lines = []
        for page in self.pages:
            lines += entry(page, 3)
        # Topics not placed in a guide page yet
        if self.topic_pages:
            lines.append(
                f"      * [Help Topics]({OUT_REL}/{TOPICS_DIR}/README.md)")
        for page in self.topic_pages:
            lines += entry(page, 4)
        return lines

    def render_region(self, region):
        """The Markdown of a help topic, or of one of its sections, placed in
        a guide page."""
        topic = self.topics.get(region.topic.lower())
        if not topic:
            raise Error(f"{region.name}: no help topic {region.topic!r}")
        page = Page(region.page_path, region.topic)
        blocks = self.topic_blocks(topic, page, region.level)

        def heading(block):
            m = re.match(r"(#+) (.*)", block)
            return (len(m.group(1)), m.group(2)) if m else None

        if region.section and region.section.lower() == INTRODUCTION:
            end = next((i for i, b in enumerate(blocks) if heading(b)),
                       len(blocks))
            blocks = blocks[:end]
        elif region.section:
            def find(name, after):
                i = next((i for i in range(after, len(blocks))
                          if heading(blocks[i]) and
                          heading(blocks[i])[1].lower() == name.lower()), None)
                if i is None:
                    raise Error(f"{region.name}: help topic {region.topic!r} "
                                f"has no section {name!r}" +
                                (" after the first one" if after else ""))
                return i

            start = find(region.section, 0)
            last = find(region.last, start) if region.last else start
            level = heading(blocks[start])[0]
            end = next((i for i in range(last + 1, len(blocks))
                        if heading(blocks[i]) and
                        heading(blocks[i])[0] <= level), len(blocks))
            # The first heading is the guide's own; the others are nested,
            # except a bare "Description", which under the guide's heading
            # only labels the text that follows a list of options
            blocks = [b for b in blocks[start + 1:end]
                      if not (heading(b) and heading(b)[1] == "Description")]
        elif blocks and heading(blocks[0]) and \
                heading(blocks[0])[1].lower() == region.topic.lower():
            # A topic that starts with its own name as a heading
            blocks = blocks[1:]
        if "examples" in topic and not region.section:
            blocks += self.render_examples(topic, page)
        return "\n\n".join(blocks)

    def render_guides(self):
        """{guide file: its text with every help region regenerated}."""
        guides = {}
        for region in self.regions:
            text = guides.get(region.file) or read(region.file)
            guides[region.file] = text.replace(
                region.block, region.opening + "\n\n" +
                self.render_region(region) + "\n\n" + REGION_END, 1)
        return guides

    def render(self):
        """Returns {path relative to OUT: content} and the new SUMMARY.md."""
        files = {"README.md": self.render_index()}
        if self.topic_pages:
            files[posixpath.join(TOPICS_DIR, "README.md")] = \
                self.render_topic_index()

        def collect(page):
            files[page.path] = self.render_object(page)
            for child in page.children:
                collect(child)

        for page in self.pages:
            collect(page)
        for page in self.topic_pages:
            files[page.path] = self.render_topic(page)
        guides = self.render_guides()
        self.check_coverage()

        if self.unknown_markup:
            raise Error("help text with markup this script does not convert:\n" +
                        "\n".join(f"  {p}: {t[:120]!r}"
                                  for p, t in self.unknown_markup))

        return files, summary_text(self.summary()), guides


SUMMARY = os.path.join(CONTENT, "SUMMARY.md")

# The MariaDB Shell docs, the root of the guide pages that help topics are
# placed in
SHELL_DOCS = os.path.dirname(OUT)
API_FOLDER = os.path.basename(OUT)

# A guide places a help topic, or one section of it, between these markers:
#   <!-- help: Connection Compression -->
#   <!-- help: Connection > SSL Mode -->
#   ...
#   <!-- /help -->
# Everything between them is generated; the rest of the page is not.
REGION = re.compile(r"(<!-- help: (.+?) -->)\n.*?<!-- /help -->", re.S)
REGION_END = "<!-- /help -->"
# A section a guide deliberately leaves out, such as one about X Protocol:
#   <!-- help-skipped: Connection > Authentication method -->
SKIPPED = re.compile(r"<!-- help-skipped: .+? > (.+?) -->")
# A whole topic that a guide page covers on its own; that page is then the
# topic's home:
#   <!-- help-skipped: Command Line -->
SKIPPED_TOPIC = re.compile(r"<!-- help-skipped: ([^>]+?) -->")
# The page that a topic spread over several guide pages links to:
#   <!-- help-home: Remote Storage -->
HOME = re.compile(r"<!-- help-home: (.+?) -->")
# The section name for the text of a topic before its first heading
INTRODUCTION = "(introduction)"


def relative(target, source):
    """The link from source to target, both relative to the API Reference
    folder, as page paths are: guide pages are outside it ("../x/y.md")."""
    target = posixpath.normpath(posixpath.join(API_FOLDER, target))
    source = posixpath.normpath(posixpath.join(API_FOLDER, source))
    return posixpath.relpath(target, posixpath.dirname(source))


def anchor(heading):
    """The anchor GitBook gives a heading."""
    return re.sub(r"[^a-z0-9 -]", "", heading.lower()).strip().replace(" ", "-")


class Region:
    def __init__(self, file, match, text):
        self.file = file
        self.name = os.path.relpath(file, REPO).replace(os.sep, "/")
        self.block = match.group(0)
        self.opening = match.group(1)
        spec = [p.strip() for p in match.group(2).split(">", 1)]
        self.topic = spec[0]
        self.section = spec[1] if len(spec) > 1 else None
        self.last = None
        if self.section and " .. " in self.section:
            self.section, self.last = [
                p.strip() for p in self.section.split(" .. ", 1)]
        rel = os.path.relpath(file, SHELL_DOCS).replace(os.sep, "/")
        self.page_path = posixpath.join("..", rel)
        # Nested under the guide heading it sits in
        headings = re.findall(r"^(#+) (.+)$", text[:match.start()], re.M)
        if not headings:
            raise Error(f"{self.name}: a help region needs a heading above it")
        self.level = len(headings[-1][0]) + 1
        self.anchor = anchor(headings[-1][1])


def find_regions():
    regions, skipped, homes = [], [], {}
    for folder, dirs, names in os.walk(SHELL_DOCS):
        dirs[:] = sorted(d for d in dirs
                         if os.path.join(folder, d) != OUT)
        for name in sorted(names):
            if not name.endswith(".md"):
                continue
            file = os.path.join(folder, name)
            text = read(file)
            for match in REGION.finditer(text):
                regions.append(Region(file, match, text))
            skipped += SKIPPED.findall(text)
            for name in HOME.findall(text) + SKIPPED_TOPIC.findall(text):
                rel = os.path.relpath(file, SHELL_DOCS).replace(os.sep, "/")
                homes[name.lower()] = posixpath.join("..", rel)
    return regions, skipped, homes


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def summary_text(subtree):
    """SUMMARY.md with the API Reference subtree replaced.

    The entry is added after the CLI Reference the first time.
    """
    lines = read(SUMMARY).split("\n")

    entry = f"    * [API Reference]({OUT_REL}/README.md)"
    if entry in lines:
        start = lines.index(entry)
        end = start + 1
        while end < len(lines) and lines[end].startswith("      "):
            end += 1
        lines[start + 1:end] = subtree
    else:
        anchor = next((i for i, line in enumerate(lines)
                       if "(community/mariadb-shell/cli-reference.md)" in line), None)
        if anchor is None:
            raise Error("SUMMARY.md has no CLI Reference entry to add the "
                        "API Reference after")
        lines[anchor + 1:anchor + 1] = [entry] + subtree

    return "\n".join(lines)


def write(files, summary, guides):
    for file, text in guides.items():
        with open(file, "w", encoding="utf-8") as f:
            f.write(text)

    shutil.rmtree(OUT, ignore_errors=True)
    for path, text in files.items():
        full = os.path.join(OUT, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w", encoding="utf-8") as f:
            f.write(text)

    with open(SUMMARY, "w", encoding="utf-8") as f:
        f.write(summary)


def check(files, summary, guides):
    """Lists what differs from the committed pages, without writing."""
    existing = set()
    for folder, _, names in os.walk(OUT):
        for name in names:
            existing.add(os.path.relpath(os.path.join(folder, name), OUT)
                         .replace(os.sep, "/"))

    stale = sorted(path for path in existing | set(files)
                   if path not in files or path not in existing or
                   read(os.path.join(OUT, path)) != files[path])
    stale = [posixpath.join(OUT_REL, p) for p in stale]
    if read(SUMMARY) != summary:
        stale.append("SUMMARY.md")
    stale += sorted(os.path.relpath(file, CONTENT).replace(os.sep, "/")
                    for file, text in guides.items() if read(file) != text)
    return stale


GUIDE = os.path.join(CONTENT, "community", "mariadb-shell", "getting-started",
                     "global-objects.md")


def missing_from_guide(generator):
    """The global objects and modules of the reference that the table of the
    Global Objects guide page does not list: a new plugin global has to be
    introduced there too."""
    table = read(GUIDE).split("\n## ", 1)[0]
    listed = set(re.findall(r"^\| \[?`([\w.]+)`", table, re.M))
    names = [p.title for p in generator.pages
             if p.topic["type"] in ("global_object", "object", "module")]
    return [name for name in names if name not in listed]


CLI_GUIDE = os.path.join(CONTENT, "community", "mariadb-shell",
                         "using-mariadb-shell", "command-line-integration.md")


def cli_differences(generator):
    """How the table of objects and operations of the Command Line
    Integration guide differs from what command line integration exposes."""
    if not generator.cli:
        raise Error("the help export has no command line objects; rebuild "
                    "the shell")
    text = read(CLI_GUIDE)
    section = text.split("## Available Objects and Operations", 1)[-1]
    section = section.split("\n## ", 1)[0]
    listed = {}
    for row in re.findall(r"^\| `([\w ]+)` \| (.+) \|$", section, re.M):
        listed[row[0]] = set(re.findall(r"`([\w-]+)`", row[1]))
    exposed = {o["name"]: set(o["operations"])
               for o in generator.cli["objects"]}

    problems = []
    for name in sorted(exposed.keys() - listed.keys()):
        problems.append(f"`{name}` is missing")
    for name in sorted(listed.keys() - exposed.keys()):
        problems.append(f"`{name}` is not available on the command line")
    for name in sorted(exposed.keys() & listed.keys()):
        for op in sorted(exposed[name] - listed[name]):
            problems.append(f"`{name}` lacks `{op}`")
        for op in sorted(listed[name] - exposed[name]):
            problems.append(f"`{name}` lists `{op}`, which it does not have")
    return problems


# Folders the release leaves out of the plugins it bundles (shell-release.yml)
IGNORED = shutil.ignore_patterns("internal", ".*", "__pycache__")


def stage_plugins(target, plugins, plugins_dir, plugins_repo, plugins_ref):
    """Copies the plugins to document into target.

    From plugins_dir when given, otherwise from plugins_ref of the
    mariadb-shell-plugins clone at plugins_repo, whatever its checked-out
    branch, so every run documents the same plugin code as CI.
    """
    if not plugins:
        return

    with tempfile.TemporaryDirectory() as extracted:
        if not plugins_dir:
            if not os.path.isdir(plugins_repo):
                raise Error(f"no mariadb-shell-plugins clone at {plugins_repo}; "
                            "pass --plugins-repo or --plugins-dir")
            archive = subprocess.run(
                ["git", "-C", plugins_repo, "archive", "--format=tar",
                 plugins_ref, "--"] + plugins, capture_output=True)
            if archive.returncode != 0:
                raise Error(f"cannot read {', '.join(plugins)} at {plugins_ref} "
                            f"in {plugins_repo}:\n"
                            f"{archive.stderr.decode(errors='replace')}")
            with tarfile.open(fileobj=io.BytesIO(archive.stdout)) as tar:
                tar.extractall(extracted, filter="data")
            plugins_dir = extracted

        for plugin in plugins:
            source = os.path.join(plugins_dir, plugin)
            if not os.path.isdir(source):
                raise Error(f"plugin not found: {source}")
            shutil.copytree(source, os.path.join(target, plugin),
                            ignore=IGNORED)


def bundled_plugins():
    """The plugin folders listed in plugins/external-plugins.txt."""
    plugins = []
    for line in read(PLUGIN_LIST).splitlines():
        line = line.split("#", 1)[0].strip()
        if line:
            plugins.append(line)
    return plugins


def export_help(shell, stage):
    with tempfile.TemporaryDirectory() as home:
        os.mkdir(os.path.join(home, "plugins"))
        stage(os.path.join(home, "plugins"))

        output = os.path.join(home, "help.json")
        # Only the staged plugins and the build's own: a plugin path or a
        # disabled built-in set by the developer would change the pages.
        env = {k: v for k, v in os.environ.items()
               if k not in ("MARIADB_SHELL_PLUGINS_PATH",
                            "MARIADB_SHELL_DISABLE_BUILTIN_PLUGINS")}
        env["MARIADB_SHELL_USER_CONFIG_HOME"] = home
        result = subprocess.run([shell, "--export-help=" + output], env=env,
                                capture_output=True, text=True)
        if result.returncode != 0 or result.stderr.strip():
            raise Error(f"{shell} --export-help failed:\n{result.stdout}"
                        f"{result.stderr}")
        return json.loads(read(output))


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument(
        "--shell", default=os.path.join(REPO, "bld", "bin", "mariadb-shell"),
        help="the mariadb-shell binary (default: %(default)s)")
    parser.add_argument(
        "--plugins", default=None,
        help="comma-separated plugin folders to document, empty for none "
             "(default: those listed in plugins/external-plugins.txt)")
    parser.add_argument(
        "--plugins-repo",
        default=os.path.join(os.path.dirname(REPO), "mariadb-shell-plugins"),
        help="the mariadb-shell-plugins clone to take the plugins from "
             "(default: %(default)s)")
    parser.add_argument(
        "--plugins-ref", default="origin/release/candidate",
        help="the ref of that clone to take them from, as the release does; "
             "fetch it first (default: %(default)s)")
    parser.add_argument(
        "--plugins-dir", metavar="DIR",
        help="take the plugins from this folder instead, as it is")
    parser.add_argument(
        "--from-json", metavar="FILE",
        help="use a file written by --export-help instead of running the shell")
    parser.add_argument(
        "--check", action="store_true",
        help="write nothing; fail if the committed pages differ from the "
             "generated ones")
    args = parser.parse_args()

    try:
        if args.from_json:
            roots = json.loads(read(args.from_json))
        else:
            if args.plugins is None:
                plugins = bundled_plugins()
            else:
                plugins = [p for p in args.plugins.split(",") if p]
            roots = export_help(args.shell, lambda target: stage_plugins(
                target, plugins, args.plugins_dir, args.plugins_repo,
                args.plugins_ref))

        generator = Generator(roots)
        generator.build()
        files, summary, guides = generator.render()

        cli_problems = cli_differences(generator)
        cli_error = (
            "the table of objects and operations in docs-ref/content/" +
            os.path.relpath(CLI_GUIDE, CONTENT).replace(os.sep, "/") +
            " differs from what command line integration exposes: " +
            "; ".join(cli_problems)) if cli_problems else ""

        missing = missing_from_guide(generator)
        guide_error = (
            "the Global Objects table of docs-ref/content/" +
            os.path.relpath(GUIDE, CONTENT).replace(os.sep, "/") +
            " does not list: " + ", ".join(missing) +
            ". Add a row for each, saying what it is for.") if missing else ""

        if args.check:
            stale = check(files, summary, guides)
            if stale:
                sys.exit("api_reference.py: the API Reference is out of date "
                         "with the help in the sources. Differences in:\n" +
                         "".join(f"  docs-ref/content/{p}\n" for p in stale) +
                         "Run `npm run api` in docs-ref/ and commit the result.")
            if guide_error or cli_error:
                raise Error("\n".join(e for e in (guide_error, cli_error) if e))
            print("The API Reference is up to date.")
        else:
            write(files, summary, guides)
            print(f"Wrote {len(files)} pages to {os.path.relpath(OUT, REPO)}")
            if guide_error or cli_error:
                raise Error("\n".join(e for e in (guide_error, cli_error) if e))
    except Error as e:
        sys.exit(f"api_reference.py: {e}")


if __name__ == "__main__":
    main()
