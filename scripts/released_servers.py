#!/usr/bin/env python3
# Copyright (c) 2026, MariaDB plc.
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; version 2 of the License.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software
# Foundation, Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1335 USA

"""Keeps a directory of released MariaDB servers for the shell's tests to
run against: MariaDB's own Linux binary tarballs, from its release API, one
directory per version (DEST/11.4.14/bin/mariadbd).

  released_servers.py sync DEST
      The newest release of every supported series, the ones a release ships
      sandbox servers for (release.select_series()); any other version in DEST is
      removed. Weekly-Server-Update-CI runs this on the self-hosted runner.

  released_servers.py fetch DEST VERSION...
      These versions, unless DEST has them already. MariaDB-Shell-CI runs this
      for the versions it tests against, in case the weekly run has not cached
      one yet (a release since then).

Each tarball is checked against the SHA-256 the API gives, unpacked beside its
destination and moved into place only once complete, so a cancelled run never
leaves a half-written server under a version's name. The parts no test uses
(the server's own test suite, sql-bench, the big optional storage engines) are
removed, as the slim server build in server-build.yml leaves them out.
"""

import argparse
import glob
import hashlib
import os
import platform
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import urllib.request

import release  # this directory: the supported series and the release API

VERSION_PATTERN = re.compile(r"^\d+\.\d+\.\d+$")
# Removed after unpacking, relative to the server's root: globs.
PRUNED = (
    "mariadb-test", "mysql-test", "sql-bench", "man",
    "lib/plugin/ha_rocksdb.so", "lib/plugin/ha_duckdb.so", "lib/plugin/ha_columnstore.so",
    "lib/plugin/ha_mroonga.so", "lib/plugin/ha_spider.so", "lib/plugin/ha_connect.so",
    "lib/plugin/ha_oqgraph.so", "lib/plugin/ha_s3.so",
)


def tarball(version):
    """The release API's entry for version's Linux binary tarball for this
    machine's CPU."""
    cpu = platform.machine()
    name = f"mariadb-{version}-linux-systemd-{cpu}.tar.gz"
    data = release.fetch_json(f"{release.MARIADB_RELEASES_API}{version}/")["release_data"]
    for entry in data.get(version, {}).get("files", []):
        if entry.get("file_name") == name:
            return entry
    raise SystemExit(f"MariaDB's release API lists no {name}.")


def download(entry, path):
    url = entry["file_download_url"].replace("http://", "https://", 1)
    expected = entry.get("checksum", {}).get("sha256sum")
    if not expected:
        raise SystemExit(f"MariaDB's release API gives no SHA-256 for {entry['file_name']}.")
    digest = hashlib.sha256()
    with urllib.request.urlopen(url, timeout=120) as response, open(path, "wb") as out:
        while chunk := response.read(1 << 20):
            digest.update(chunk)
            out.write(chunk)
    if digest.hexdigest() != expected:
        raise SystemExit(f"{entry['file_name']}: SHA-256 {digest.hexdigest()}, the release API says {expected}.")


def unpack(archive, into):
    """Unpacks archive's single top-level directory as into."""
    with tarfile.open(archive) as tar:
        tops = {member.name.split("/", 1)[0] for member in tar.getmembers()}
        if len(tops) != 1:
            raise SystemExit(f"{archive}: expected one top-level directory, found {sorted(tops)}.")
        parent = os.path.dirname(into)
        if hasattr(tarfile, "data_filter"):
            tar.extractall(parent, filter="data")
        else:
            tar.extractall(parent)
    os.rename(os.path.join(parent, tops.pop()), into)


def prune(root):
    for pattern in PRUNED:
        for path in glob.glob(os.path.join(root, pattern)):
            if os.path.isdir(path) and not os.path.islink(path):
                shutil.rmtree(path)
            else:
                os.remove(path)


def fetch(dest, version):
    target = os.path.join(dest, version)
    mariadbd = os.path.join(target, "bin", "mariadbd")
    if os.access(mariadbd, os.X_OK):
        print(f"MariaDB {version} is already in {target}.")
        return
    entry = tarball(version)
    print(f"Downloading {entry['file_name']} into {target}.")
    os.makedirs(dest, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=f".{version}.", dir=dest) as work:
        archive = os.path.join(work, entry["file_name"])
        download(entry, archive)
        root = os.path.join(work, "server")
        unpack(archive, root)
        os.remove(archive)
        prune(root)
        # Proves the binary runs on this machine before anything trusts it.
        out = subprocess.run([os.path.join(root, "bin", "mariadbd"), "--version"],
                             check=True, capture_output=True, text=True).stdout.strip()
        print(out)
        if os.path.exists(target):
            shutil.rmtree(target)
        os.rename(root, target)


def cmd_sync(args):
    selected = release.select_series(release.now_utc().date())
    if not selected:
        raise SystemExit("MariaDB's release API gave no supported series.")
    versions = [entry["tag"].removeprefix("mariadb-") for entry in selected]
    for version in versions:
        fetch(args.dest, version)
    # Versions no longer supported, or past their series' newest release, and
    # the leftovers of cancelled runs (hidden work directories).
    for name in sorted(os.listdir(args.dest)):
        path = os.path.join(args.dest, name)
        if name not in versions and (VERSION_PATTERN.match(name) or name.startswith(".")) and os.path.isdir(path):
            print(f"Removing {path}.")
            shutil.rmtree(path)
    print("Cached: " + ", ".join(versions))
    return 0


def cmd_fetch(args):
    for version in args.versions:
        if not VERSION_PATTERN.match(version):
            raise SystemExit(f"{version}: not a MariaDB server version (X.Y.Z).")
        fetch(args.dest, version)
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("sync", help="Cache the newest release of every supported series, and nothing else.")
    p.add_argument("dest")
    p.set_defaults(func=cmd_sync)
    p = sub.add_parser("fetch", help="Cache these versions, unless they already are.")
    p.add_argument("dest")
    p.add_argument("versions", nargs="+", metavar="version")
    p.set_defaults(func=cmd_fetch)
    args = parser.parse_args()
    args.dest = os.path.abspath(os.path.expanduser(args.dest))
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
