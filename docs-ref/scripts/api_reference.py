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
edit the help text in the sources, never the pages.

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
        self.roots = roots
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

        for topic in topics:
            page = Page(posixpath.join(TOPICS_DIR, self.slug(topic["name"]) +
                                       ".md"), topic["name"], topic)
            self.topic_pages.append(page)
            self.links[topic["name"].lower()] = (page.path, topic["name"])

        self.links["shellapi"] = ("README.md", "API Reference")

    def object_page(self, topic):
        page = Page(self.slug(topic["path"]) + ".md", topic["path"], topic)
        self.links[topic["path"].lower()] = (page.path, topic["path"])

        for child in topic["children"]:
            if child["type"] == "function" and child["name"] != "help":
                target = (page.path + "#" + child["name"],
                          child["path"])
                self.links[child["path"].lower()] = target
                # Unqualified names, as in "\? create_extension_object"
                self.links.setdefault(child["name"].lower(), target)
            elif child["type"] in API_TYPES:
                page.children.append(self.object_page(child))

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
                    href = posixpath.relpath(
                        target.split("#")[0], posixpath.dirname(page.path))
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
                elif heading and not is_code(replace_markup(heading.group(1))):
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
        return posixpath.relpath(target.path, posixpath.dirname(page.path))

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
            "`util.help(\"dump_instance\")`.",
            "Names follow the Python convention: functions and properties use "
            "snake\\_case. Keys of option dictionaries keep their camelCase "
            "names, for example `{\"threads\": 8}`."]

        def walk(pages):
            for p in pages:
                yield p
                yield from walk(p.children)

        # Classes are listed wherever the help nests them, such as
        # mysql.ClassicSession, under their full names.
        groups = [("Global Objects", ("global_object", "object"), self.pages),
                  ("Modules", ("module",), self.pages),
                  ("Classes", ("class",), list(walk(self.pages)))]
        session = self.session_row()
        for title, types, pages in groups:
            members = [p for p in pages if p.topic["type"] in types]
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

        parts.append("## Help Topics")
        parts.append("General topics that the reference refers to, such as "
                     "the connection data accepted by the functions that open "
                     "sessions. See [Help Topics](" + TOPICS_DIR +
                     "/README.md).")
        return "\n\n".join(parts) + "\n"

    def session_row(self):
        """The global session variable, which has no help topic of its own:
        its value is a mysql.ClassicSession."""
        target = self.links.get("mysql.classicsession")
        if not target:
            return None
        return (f"| `session` | The global session, a "
                f"[`mysql.ClassicSession`]({target[0]}), or `None` when the "
                f"shell is not connected. |")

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
        lines.append(f"      * [Help Topics]({OUT_REL}/{TOPICS_DIR}/README.md)")
        for page in self.topic_pages:
            lines += entry(page, 4)
        return lines

    def render(self):
        """Returns {path relative to OUT: content} and the new SUMMARY.md."""
        files = {"README.md": self.render_index(),
                 posixpath.join(TOPICS_DIR, "README.md"):
                     self.render_topic_index()}

        def collect(page):
            files[page.path] = self.render_object(page)
            for child in page.children:
                collect(child)

        for page in self.pages:
            collect(page)
        for page in self.topic_pages:
            files[page.path] = self.render_topic(page)

        if self.unknown_markup:
            raise Error("help text with markup this script does not convert:\n" +
                        "\n".join(f"  {p}: {t[:120]!r}"
                                  for p, t in self.unknown_markup))

        return files, summary_text(self.summary())


SUMMARY = os.path.join(CONTENT, "SUMMARY.md")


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


def write(files, summary):
    shutil.rmtree(OUT, ignore_errors=True)
    for path, text in files.items():
        full = os.path.join(OUT, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w", encoding="utf-8") as f:
            f.write(text)

    with open(SUMMARY, "w", encoding="utf-8") as f:
        f.write(summary)


def check(files, summary):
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
    return stale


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
        env = dict(os.environ, MARIADB_SHELL_USER_CONFIG_HOME=home)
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
        files, summary = generator.render()

        if args.check:
            stale = check(files, summary)
            if stale:
                sys.exit("api_reference.py: the API Reference is out of date "
                         "with the help in the sources. Differences in:\n" +
                         "".join(f"  docs-ref/content/{p}\n" for p in stale) +
                         "Run `npm run api` in docs-ref/ and commit the result.")
            print("The API Reference is up to date.")
        else:
            write(files, summary)
            print(f"Wrote {len(files)} pages to {os.path.relpath(OUT, REPO)}")
    except Error as e:
        sys.exit(f"api_reference.py: {e}")


if __name__ == "__main__":
    main()
