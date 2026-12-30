#!/usr/bin/env bash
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

# Copies the external plugins listed in plugins/external-plugins.txt from a
# checkout of mariadb-shell-plugins into plugins/external/, where the configure
# step picks them up for packaging (install_bundled_plugins() in
# cmake/exeutils.cmake). Run it BEFORE configuring: CPack stages from
# configure-time install() rules, so plugins copied later are not packaged.
#
# usage: stage_external_plugins.sh <mariadb-shell-plugins checkout>
#
# Plugins in plugins/external/ that are not listed are removed, so dropping a
# line from the list is enough to stop bundling a plugin. Each copied plugin
# loses what must not ship: 'internal' folders, dot folders (.git, .vscode),
# __pycache__, and the development files at its root (or at the root of each
# sub-plugin of a plugin group such as dba_plugin).

set -euo pipefail

if [ $# -ne 1 ] || [ ! -d "$1" ]; then
  echo "usage: $0 <mariadb-shell-plugins checkout>" >&2
  exit 2
fi

SRC="$1"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LIST="$ROOT/plugins/external-plugins.txt"
DEST="$ROOT/plugins/external"

# The list without comments and blank lines.
plugins=()
while IFS= read -r line; do
  line="${line%%#*}"
  line="$(echo "$line" | tr -d '[:space:]')"
  [ -n "$line" ] && plugins+=("$line")
done < "$LIST"

if [ ${#plugins[@]} -eq 0 ]; then
  echo "No plugins listed in $LIST" >&2
fi

# Start from a clean slate: anything staged earlier that is no longer listed
# must not be packaged. CMakeLists.txt is the only tracked file there.
find "$DEST" -mindepth 1 -maxdepth 1 -type d -exec rm -rf {} +

for plugin in "${plugins[@]}"; do
  if [ ! -d "$SRC/$plugin" ]; then
    echo "Listed plugin $plugin is not in $SRC" >&2
    exit 1
  fi

  echo "Bundling $plugin -> $DEST/"
  cp -R "$SRC/$plugin" "$DEST/$plugin"

  # -depth removes nested matches before their parents, so rm never trips
  # over an already-deleted path.
  find "$DEST/$plugin" -depth -type d \
    \( -name internal -o -name '.*' -o -name '__pycache__' \) \
    -exec rm -rf {} +

  # The development files at the root of the plugin, or at the root of each
  # sub-plugin of a plugin group: the tests, what runs them (pytest and
  # coverage configuration, and a requirements.txt that lists pytest), and
  # editor and npm metadata. Only at a plugin's root: deeper folders keep
  # theirs, because rest_plugin reads sdk/typescript/package.json at runtime.
  target="$DEST/$plugin"
  roots="$target"
  if [ ! -f "$target/init.py" ] && [ ! -f "$target/init.js" ]; then
    roots="$(find "$target" -mindepth 2 -maxdepth 2 \
      \( -name init.py -o -name init.js \) -exec dirname {} \;)"
  fi
  for root in $roots; do
    rm -rf "$root/tests"
    for f in run_tests.py pytest.ini pytest-coverage.ini .coveragerc \
             python.env cspell.json package.json requirements.txt \
             .gitignore .markdownlint.json; do
      rm -f "$root/$f"
    done
  done
done

# The plugins' version, for the package's SBOM (scripts/sbom.py). Only
# folders are installed as plugins, so the file stays out of the package.
rm -f "$DEST/VERSION"
if [ -f "$SRC/VERSION" ]; then
  cp "$SRC/VERSION" "$DEST/VERSION"
fi

echo "External plugins staged for packaging:"
ls -la "$DEST"
