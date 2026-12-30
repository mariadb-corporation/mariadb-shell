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

"""Checks the spelling of the documentation: typos, and American English.

The documentation's style guide asks for American English. This runs
codespell, with its typo dictionary and its British-to-American one, on every
tracked Markdown file: the reference docs in docs-ref/content/, the README
files, the engineering notes and the Claude skills in .claude/skills/, which
ai-plugins ships to users. The API Reference pages there are generated
from the shell's help and from plugin docstrings, and CI fails a pull request
whose pages are not regenerated, so checking the pages checks that help text
too: fix a flagged word there in the help, in the C++ or Python source, and
regenerate (docs-ref/scripts/api_reference.py).

Text in a code span (`...`) is not checked: it names something, such as a
dictionary key or a status value, that is spelled as the code spells it.

Usage: scripts/check_spelling.py [--codespell PATH] [FILE ...]
With no FILE, every tracked Markdown file is checked, but for vendored code,
.claude/ outside its skills and the API Reference pages of the bundled
plugins. Exits 1 when a word is flagged.
"""

import argparse
import os
import shutil
import subprocess
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Real terms that codespell takes for typos.
IGNORE_WORDS = [
    "ans",         # a variable in an SDK example
    "guiness",     # a name in the Sakila sample data
    "inout",       # the SQL parameter mode
    "stauts",      # the mistyped command in an example
    "thirdparty",  # the THIRDPARTY notices file
]

# Code spans, which name things spelled as the code spells them.
IGNORE_REGEX = r"``[^`\n]*``|`[^`\n]*`"

SKIP = ("ext/", ".claude/", "graphify-out/", "node_modules/")

# Checked although under .claude/: mariadb-corporation/ai-plugins ships these
# skills in its contributor plugins.
SHIPPED = (".claude/skills/",)

# API Reference pages generated from the plugins MariaDB Shell bundles
# (plugins/external-plugins.txt). They are documented from the plugins'
# release/candidate branch, which moves only at a release, so a fix in the
# plugins reaches them late; mariadb-shell-plugins checks those docstrings
# itself (its scripts/check_spelling.py).
API_REFERENCE = "docs-ref/content/community/mariadb-shell/api-reference/"
PLUGIN_PAGES = tuple(API_REFERENCE + p for p in (
    "dba.md", "dba/", "mcp.md", "msm.md", "msm/", "msm-core-ext.md",
    "rest.md", "rest/"))


def tracked_markdown():
    out = subprocess.run(["git", "ls-files", "*.md"], cwd=REPO, check=True,
                         capture_output=True, text=True).stdout
    return [f for f in out.splitlines()
            if (f.startswith(SHIPPED)
                or not any(f.startswith(s) or "/" + s in f for s in SKIP))
            and not f.startswith(PLUGIN_PAGES)]


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--codespell", default=shutil.which("codespell"),
                        help="the codespell executable")
    parser.add_argument("files", nargs="*")
    args = parser.parse_args()
    if not args.codespell:
        sys.exit("codespell not found: pip install codespell")

    files = args.files or tracked_markdown()
    result = subprocess.run(
        [args.codespell, "--builtin", "clear,rare,en-GB_to_en-US",
         "--ignore-regex", IGNORE_REGEX,
         "--ignore-words-list", ",".join(IGNORE_WORDS)] + files,
        cwd=REPO, capture_output=True, text=True)
    report = (result.stdout + result.stderr).strip()
    if report:
        print(report)
        print("\nUse American English and fix the typos above; see "
              "scripts/check_spelling.py.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
