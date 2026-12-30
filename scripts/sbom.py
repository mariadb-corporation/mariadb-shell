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

"""CycloneDX SBOM of a MariaDB Shell package.

Subcommands:

  generate   Writes the SBOM into an install tree. cmake/sbom.cmake runs it
             as the last install rule when WITH_SBOM is ON, so CPack packs it
             (share/mariadb-shell/Docs/sbom.cdx.json) and the release
             publishes the same file next to the package.
  check      Checks the SBOM of an unpacked package against the package
             itself (scripts/verify_package.sh runs it).

The SBOM is made from what the build used, not from what a scanner can
recognize in the binaries afterwards; statically linked code leaves nothing a
scanner can find. Its sources:

  vcpkg ports     the vcpkg.spdx.json vcpkg writes for every port of the
                  target triplet: the version it resolved, license, purl,
                  source archive and hash. The port's file list
                  (vcpkg_installed/vcpkg/info) says which package files are
                  its own.
  CPython         its version, and the code CPython itself vendors, from
                  CPython's Misc/sbom.spdx.json (expat, HACL*, ...).
  Python packages the dist-info of every installed distribution: version and
                  license from METADATA, files from RECORD, and the SBOMs
                  wheels carry in dist-info/sboms (PEP 770), nested under
                  their package: the Rust crates and the OpenSSL built into
                  cryptography.
  MariaDB server  the server checkout the build links: Connector/C (and its
                  client plugins), and mysys, strings and dbug.
  mariadb-lsp     src/lsp-server: VERSION and commit.
  plugins         the bundled mariadb-shell-plugins: VERSION and commit.
  vendored code   the libraries copied into ext/.

Every component lists the package files that are its own
(evidence.occurrences), so check can tell when the package ships a native
file no component accounts for: a dependency added without the SBOM
knowing.
"""

import argparse
import datetime
import email.parser
import json
import os
import re
import subprocess
import sys
import urllib.request
import uuid

SPEC_VERSION = "1.6"
SBOM_PATH = "share/mariadb-shell/Docs/sbom.cdx.json"
SUPPLIER = {"name": "MariaDB plc", "url": ["https://mariadb.com"]}
PROP = "mariadb-shell:"  # prefix of the properties this script adds

# vcpkg port -> (NVD vendor, NVD product), so scanners can match the port's
# CVEs: vcpkg's purl type is one no vulnerability database indexes. A port
# missing here fails generate, until it is added here or to PORT_NO_CPE.
PORT_CPES = {
    "antlr4": ("antlr", "antlr"),
    "bzip2": ("bzip", "bzip2"),
    "curl": ("haxx", "curl"),
    "gtest": ("google", "googletest"),
    "libffi": ("libffi_project", "libffi"),
    "liblzma": ("tukaani", "xz"),
    "libssh": ("libssh", "libssh"),
    "openssl": ("openssl", "openssl"),
    "rapidjson": ("tencent", "rapidjson"),
    "sqlite3": ("sqlite", "sqlite"),
    "zlib": ("zlib", "zlib"),
    "zstd": ("facebook", "zstandard"),
}
PORT_NO_CPE = {
    "libuuid": "the standalone libuuid 1.0.3 from SourceForge (Linux only); "
               "NVD has no CPE for it, and util-linux's libuuid advisories "
               "use util-linux versions",
    "mpdecimal": "NVD has no CPE for it",
}

# Ports that never reach a package: test-only libraries. vcpkg's own build
# helpers (vcpkg-cmake, vcpkg-make, ...) are skipped by their vcpkg- prefix:
# they are host ports, and where the host triplet is the target one
# (Windows) they sit among the target's ports.
SKIP_PORTS = {"gtest"}

# Libraries copied into ext/: directory name -> what the SBOM says about them.
# A directory missing here fails generate.
VENDORED = {
    "tinyxml2": {"license": "Zlib", "cpe": ("tinyxml2_project", "tinyxml2"),
                 "purl": "pkg:github/leethomason/tinyxml2@{version}"},
    "linenoise-ng": {"license": "BSD-3-Clause",
                     "purl": "pkg:github/arangodb/linenoise-ng",
                     "note": "unmaintained upstream; no releases, so no version"},
}

NATIVE_SUFFIXES = (".so", ".dylib", ".dll", ".pyd", ".exe")


class Error(Exception):
    pass


# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

def _read_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def _rel(root, path):
    return os.path.relpath(path, root).replace(os.sep, "/")


def _walk_files(root):
    """Package-relative paths of every file and symlink under root."""
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames.sort()
        for name in sorted(filenames):
            yield _rel(root, os.path.join(dirpath, name))


def _is_native(path):
    """A binary the loader runs: ELF, Mach-O or PE, symlinks left out (they
    point at a file that is counted itself)."""
    if os.path.islink(path) or not os.path.isfile(path):
        return False
    try:
        with open(path, "rb") as f:
            magic = f.read(4)
    except OSError:
        return False
    return (magic == b"\x7fELF"
            or magic in (b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe",
                         b"\xfe\xed\xfa\xcf", b"\xfe\xed\xfa\xce",
                         b"\xca\xfe\xba\xbe")
            or magic[:2] == b"MZ")


def _git(path, *args):
    try:
        out = subprocess.run(["git", "-C", path, *args], capture_output=True,
                             text=True, check=True)
    except (OSError, subprocess.CalledProcessError):
        return None
    return out.stdout.strip() or None


def _version_file(path):
    """The x.y.z of a "VERSION = x.y.z" file (lsp-server, the plugins)."""
    try:
        with open(path, encoding="utf-8") as f:
            m = re.search(r"^VERSION\s*=\s*(\S+)", f.read(), re.M)
    except OSError:
        return None
    return m.group(1) if m else None


def _cpe(vendor, product, version):
    return f"cpe:2.3:a:{vendor}:{product}:{version}:*:*:*:*:*:*:*"


def _licenses(expression):
    if not expression or expression in ("NOASSERTION", "NONE"):
        return None
    if re.fullmatch(r"[A-Za-z0-9.+-]+", expression):
        return [{"license": {"id": expression}}]
    return [{"expression": expression}]


def _component(ref, name, version, *, ctype="library", purl=None, cpe=None,
               license=None, description=None, supplier=None, source=None,
               occurrences=(), refs=(), hashes=(), properties=()):
    comp = {"type": ctype, "bom-ref": ref, "name": name}
    if supplier:
        comp["supplier"] = supplier
    if version:
        comp["version"] = version
    if description:
        comp["description"] = description
    lic = _licenses(license)
    if lic:
        comp["licenses"] = lic
    if purl:
        comp["purl"] = purl
    if cpe:
        comp["cpe"] = cpe
    if hashes:
        comp["hashes"] = list(hashes)
    if refs:
        comp["externalReferences"] = list(refs)
    props = []
    if source:
        props.append({"name": PROP + "source", "value": source})
    props += [{"name": PROP + k, "value": v} for k, v in properties]
    if props:
        comp["properties"] = props
    occ = sorted(set(occurrences))
    if occ:
        comp["evidence"] = {"occurrences": [{"location": o} for o in occ]}
    return comp


# ---------------------------------------------------------------------------
# Collectors. Each returns a list of top-level components; `files` is the
# list of package-relative paths of the install tree.
# ---------------------------------------------------------------------------

def _vcpkg_components(installed, triplet, files):
    share = os.path.join(installed, triplet, "share")
    info = os.path.join(installed, "vcpkg", "info")
    if not os.path.isdir(share):
        raise Error(f"no vcpkg ports for triplet {triplet} under {installed}")

    # Matched by file name, outside the Connector/C plugin directory: its
    # compression plugin is zstd.dll on Windows, the name of zstd's own DLL.
    by_name = {}
    for f in files:
        if not f.startswith("lib/mariadb/plugins/"):
            by_name.setdefault(f.rsplit("/", 1)[-1], []).append(f)

    comps = []
    for port in sorted(os.listdir(share)):
        spdx_path = os.path.join(share, port, "vcpkg.spdx.json")
        if (port in SKIP_PORTS or port.startswith("vcpkg-")
                or not os.path.isfile(spdx_path)):
            continue
        spdx = _read_json(spdx_path)
        pkg = next(p for p in spdx["packages"] if p["SPDXID"] == "SPDXRef-port")
        # vcpkg writes "<upstream version>#<port version>" once a port has
        # been revised; the upstream version is what advisories name.
        version, _, port_version = pkg["versionInfo"].partition("#")
        purl = next((r["referenceLocator"] for r in pkg.get("externalRefs", [])
                     if r.get("referenceType") == "purl"), None)
        if port in PORT_CPES:
            cpe = _cpe(*PORT_CPES[port], version)
        elif port in PORT_NO_CPE:
            cpe = None
        else:
            raise Error(f"vcpkg port '{port}' has no CPE: add it to PORT_CPES "
                        "in scripts/sbom.py (`grype db search --pkg "
                        f"{port}` shows NVD's vendor and product), or to "
                        "PORT_NO_CPE with the reason")
        refs, hashes = [], []
        for res in spdx["packages"]:
            loc = res.get("downloadLocation", "")
            if res["SPDXID"].startswith("SPDXRef-resource") and loc not in (
                    "", "NONE", "NOASSERTION"):
                refs.append({"type": "distribution", "url": loc})
                hashes += [{"alg": {"SHA512": "SHA-512", "SHA256": "SHA-256",
                                    "SHA1": "SHA-1"}.get(c["algorithm"],
                                                         c["algorithm"]),
                            "content": c["checksumValue"]}
                           for c in res.get("checksums", [])]
        if pkg.get("homepage"):
            refs.append({"type": "website", "url": pkg["homepage"]})

        # The package files that are this port's: the libraries and tools it
        # installs (vcpkg's file list), found by name in the install tree.
        occurrences = []
        lists = [n for n in os.listdir(info)
                 if n.startswith(f"{port}_") and n.endswith(f"_{triplet}.list")]
        for name in lists:
            with open(os.path.join(info, name), encoding="utf-8") as f:
                for line in f:
                    line = line.strip()
                    parts = line.split("/")
                    if (len(parts) < 3 or parts[1] == "debug"
                            or parts[1] not in ("bin", "lib", "tools")
                            or line.endswith("/")):
                        continue
                    occurrences += by_name.get(parts[-1], [])

        comps.append(_component(
            f"vcpkg:{port}", port, version, purl=purl, cpe=cpe,
            license=pkg.get("licenseConcluded"),
            description=pkg.get("description"), source="vcpkg",
            occurrences=occurrences, refs=refs, hashes=hashes,
            properties=[("vcpkg-triplet", triplet)]
            + ([("vcpkg-port-version", port_version)] if port_version else [])))
    return comps


def _python_layout(root, files):
    """(stdlib dir, site-packages dir), package-relative: lib/python3.X and
    its site-packages on Linux and macOS, lib/Python3.X and Lib/site-packages
    on Windows."""
    for f in files:
        m = re.match(r"(.*?/[Pp]ython3\.\d+)/(Lib/)?os\.py$", f)
        if m and "site-packages" not in f:
            stdlib = m.group(1)
            site = f"{stdlib}/{m.group(2) or ''}site-packages"
            return stdlib, site
    raise Error(f"no bundled Python standard library found under {root}")


def _cpython_spdx(source_dir, version):
    """CPython's own SBOM of the code it vendors: from the source tree that
    built it, or else from its release tag (a reused Python install comes
    without its checkout)."""
    url = (f"https://raw.githubusercontent.com/python/cpython/v{version}"
           "/Misc/sbom.spdx.json")
    if source_dir:
        path = os.path.join(source_dir, "Misc", "sbom.spdx.json")
        if os.path.isfile(path):
            # Cited by its URL either way: the same file, and the SBOM names
            # no path of the build machine.
            return _read_json(path), url
    try:
        with urllib.request.urlopen(url, timeout=60) as resp:
            return json.load(resp), url
    except OSError as e:
        raise Error(f"CPython's SBOM is neither in {source_dir} nor at "
                    f"{url}: {e}")


def _cpython_component(root, files, version, source_dir, vcpkg_ports):
    stdlib, site = _python_layout(root, files)
    occurrences = [stdlib + "/"]
    for f in files:
        base = f.rsplit("/", 1)[-1]
        if f.startswith(site + "/") or f.startswith(stdlib + "/"):
            continue
        if re.fullmatch(r"(lib)?python3[\d.]*t?(\.dll|\.dylib|\.so[\d.]*)?"
                        r"|pythonw?(\.exe)?|python3(\.\d+)?", base):
            occurrences.append(f)

    spdx, origin = _cpython_spdx(source_dir, version)
    children = []
    for pkg in spdx.get("packages", []):
        name = pkg["name"]
        # Windows builds _decimal against vcpkg's libmpdec instead of the
        # copy in CPython's tree.
        if name == "mpdecimal" and "mpdecimal" in vcpkg_ports:
            continue
        ext = {r["referenceType"]: r["referenceLocator"]
               for r in pkg.get("externalRefs", [])}
        children.append(_component(
            f"cpython:{name}", name, pkg.get("versionInfo"),
            purl=ext.get("purl"), cpe=ext.get("cpe23Type"),
            license=pkg.get("licenseConcluded"), source="cpython",
            hashes=[{"alg": "SHA-256", "content": c["checksumValue"]}
                    for c in pkg.get("checksums", [])
                    if c.get("algorithm") == "SHA256"],
            properties=[("vendored-by", "CPython")]))

    comp = _component(
        "cpython", "python", version, ctype="application",
        purl=f"pkg:github/python/cpython@v{version}",
        cpe=_cpe("python", "python", version), license="PSF-2.0",
        description="CPython, built from source", source="cpython",
        occurrences=occurrences,
        refs=[{"type": "vcs", "url": "https://github.com/python/cpython"},
              {"type": "bom", "url": origin}])
    if children:
        comp["components"] = children
    return comp, site


def _normalize_dist(name):
    return re.sub(r"[-_.]+", "-", name).lower()


def _nested_sbom_components(sbom_path, parent_ref):
    """The components of a CycloneDX SBOM a wheel ships, with bom-refs made
    unique under the wheel's."""
    try:
        doc = _read_json(sbom_path)
    except (OSError, ValueError):
        return []
    if doc.get("bomFormat") != "CycloneDX":
        return []
    keep = ("type", "name", "version", "group", "description", "purl", "cpe",
            "licenses", "hashes", "externalReferences", "supplier")
    out = []
    for i, c in enumerate(doc.get("components", [])):
        nc = {k: c[k] for k in keep if k in c}
        nc.setdefault("type", "library")
        # A C library built into the wheel (the OpenSSL in cryptography)
        # comes with a generic purl only, which no vulnerability database
        # indexes: give it the CPE its vcpkg port would have. Crates and
        # other typed purls keep what they have (the zstd crate is not
        # the zstd library).
        if ("cpe" not in nc and nc.get("version")
                and nc.get("purl", "").startswith("pkg:generic/")
                and nc.get("name") in PORT_CPES):
            nc["cpe"] = _cpe(*PORT_CPES[nc["name"]], nc["version"])
        nc["bom-ref"] = f"{parent_ref}/{c.get('bom-ref') or i}"
        out.append(nc)
    return out


def _python_package_components(root, site):
    site_abs = os.path.join(root, site)
    if not os.path.isdir(site_abs):
        raise Error(f"no site-packages at {site}")
    comps = []
    for entry in sorted(os.listdir(site_abs)):
        if not entry.endswith(".dist-info"):
            continue
        dist = os.path.join(site_abs, entry)
        with open(os.path.join(dist, "METADATA"), encoding="utf-8") as f:
            meta = email.parser.Parser().parse(f, headersonly=True)
        name, version = meta["Name"], meta["Version"]
        norm = _normalize_dist(name)
        license = meta.get("License-Expression")
        if not license:
            # Free text from older metadata: keep it as a name, not an id.
            text = (meta.get("License") or "").strip()
            license = None
            lic_name = text.splitlines()[0][:100] if text else None
        else:
            lic_name = None

        occurrences = []
        record = os.path.join(dist, "RECORD")
        if os.path.isfile(record):
            with open(record, encoding="utf-8") as f:
                for line in f:
                    path = line.rsplit(",", 2)[0].strip().strip('"')
                    full = os.path.normpath(os.path.join(site_abs, path))
                    if path and _is_native(full):
                        occurrences.append(_rel(root, full))

        ref = f"pypi:{norm}"
        comp = _component(
            ref, name, version, purl=f"pkg:pypi/{norm}@{version}",
            license=license, description=meta.get("Summary"),
            source="pypi", occurrences=occurrences,
            properties=[("dist-info", f"{site}/{entry}")])
        if lic_name:
            comp["licenses"] = [{"license": {"name": lic_name}}]

        nested = []
        sboms = os.path.join(dist, "sboms")
        if os.path.isdir(sboms):
            for sb in sorted(os.listdir(sboms)):
                nested += _nested_sbom_components(os.path.join(sboms, sb), ref)
        if nested:
            comp["components"] = nested
        comps.append(comp)
    return comps


def _mariadb_components(server_dir, server_ref, files):
    if not server_dir or not os.path.isdir(server_dir):
        raise Error(f"no MariaDB server checkout at {server_dir!r}")
    commit = _git(server_dir, "rev-parse", "HEAD")

    version_vars = {}
    with open(os.path.join(server_dir, "VERSION"), encoding="utf-8") as f:
        for line in f:
            k, _, v = line.strip().partition("=")
            version_vars[k] = v
    server_version = ".".join(version_vars[f"MYSQL_VERSION_{p}"]
                              for p in ("MAJOR", "MINOR", "PATCH"))

    cc_cmake = os.path.join(server_dir, "libmariadb", "CMakeLists.txt")
    with open(cc_cmake, encoding="utf-8") as f:
        text = f.read()
    cc_parts = [re.search(rf"SET\(CPACK_PACKAGE_VERSION_{p}\s+(\d+)\)", text)
                for p in ("MAJOR", "MINOR", "PATCH")]
    if not all(cc_parts):
        raise Error(f"no Connector/C version in {cc_cmake}")
    cc_version = ".".join(m.group(1) for m in cc_parts)
    cc_commit = _git(os.path.join(server_dir, "libmariadb"), "rev-parse", "HEAD")

    ref_props = [("git-ref", server_ref)] if server_ref else []
    connector = _component(
        "mariadb-connector-c", "mariadb-connector-c", cc_version,
        supplier=SUPPLIER,
        purl=(f"pkg:github/mariadb-corporation/mariadb-connector-c@{cc_commit}"
              if cc_commit else None),
        cpe=_cpe("mariadb", "connector\\/c", cc_version),
        license="LGPL-2.1-or-later",
        description="MariaDB Connector/C, statically linked, and its client "
                    "plugins", source="mariadb-server",
        occurrences=[f for f in files if f.startswith("lib/mariadb/plugins/")],
        refs=[{"type": "vcs",
               "url": "https://github.com/mariadb-corporation/mariadb-connector-c"}],
        properties=[("commit", cc_commit)] if cc_commit else [])
    server = _component(
        "mariadb-server", "mariadb-server", server_version, supplier=SUPPLIER,
        purl=f"pkg:github/mariadb/server@{commit}" if commit else None,
        license="GPL-2.0-only",
        description="The mysys, strings and dbug libraries of MariaDB Server, "
                    "statically linked (no server code)",
        source="mariadb-server",
        refs=[{"type": "vcs", "url": "https://github.com/MariaDB/server"}],
        properties=ref_props + ([("commit", commit)] if commit else []))
    return [connector, server]


def _lsp_component(lsp_dir, files):
    occurrences = [f for f in files
                   if re.fullmatch(r"bin/mariadb-lsp(\.exe)?", f)]
    if not occurrences:
        return None  # built WITH_LSP=OFF
    version = _version_file(os.path.join(lsp_dir or "", "VERSION"))
    if not version:
        raise Error(f"the package has mariadb-lsp, but {lsp_dir}/VERSION "
                    "gives no version")
    commit = _git(lsp_dir, "rev-parse", "HEAD")
    return _component(
        "mariadb-lsp", "mariadb-lsp", version, ctype="application",
        supplier=SUPPLIER,
        purl=(f"pkg:github/mariadb-corporation/lsp-server@{commit}"
              if commit else None),
        license="GPL-2.0-only", description="MariaDB SQL language server",
        source="lsp-server", occurrences=occurrences,
        refs=[{"type": "vcs",
               "url": "https://github.com/mariadb-corporation/lsp-server"}],
        properties=[("commit", commit)] if commit else [])


def _plugins_component(plugins_dir, revision, files):
    if not plugins_dir or not os.path.isdir(plugins_dir):
        return None
    names = sorted(d for d in os.listdir(plugins_dir)
                   if os.path.isdir(os.path.join(plugins_dir, d))
                   and d != "CMakeFiles")
    if not names:
        return None
    version = _version_file(os.path.join(plugins_dir, "VERSION"))
    occurrences = [f"lib/mariadb-shell/plugins/{n}/" for n in names
                   if any(f.startswith(f"lib/mariadb-shell/plugins/{n}/")
                          for f in files)]
    return _component(
        "mariadb-shell-plugins", "mariadb-shell-plugins", version,
        supplier=SUPPLIER,
        purl=(f"pkg:github/mariadb-corporation/mariadb-shell-plugins@{revision}"
              if revision else None),
        license="GPL-2.0-only",
        description="Bundled plugins: " + ", ".join(names),
        source="mariadb-shell-plugins", occurrences=occurrences,
        refs=[{"type": "vcs",
               "url": "https://github.com/mariadb-corporation/mariadb-shell-plugins"}],
        properties=[("commit", revision)] if revision else [])


def _vendored_components(ext_dir):
    # The directories git tracks, so a leftover of an older checkout is not
    # taken for something the build uses.
    tracked = _git(ext_dir, "ls-files", ".")
    if tracked is not None:
        entries = {line.split("/", 1)[0] for line in tracked.splitlines()
                   if "/" in line}
    else:
        entries = {e for e in os.listdir(ext_dir)
                   if os.path.isdir(os.path.join(ext_dir, e))}
    comps = []
    for entry in sorted(entries):
        m = re.fullmatch(r"(.+?)-(\d[\w.]*)", entry)
        name, version = (m.group(1), m.group(2)) if m else (entry, None)
        lib = VENDORED.get(name)
        if not lib:
            raise Error(f"ext/{entry}: unknown vendored library; add it to "
                        "VENDORED in scripts/sbom.py")
        comps.append(_component(
            f"vendored:{name}", name, version,
            purl=lib["purl"].format(version=version) if version else lib["purl"],
            cpe=_cpe(*lib["cpe"], version) if lib.get("cpe") and version else None,
            license=lib["license"], source="vendored",
            properties=[("path", f"ext/{entry}")]
            + ([("note", lib["note"])] if lib.get("note") else [])))
    return comps


def _shell_occurrences(files):
    """The package files that are the shell's own."""
    own = []
    for f in files:
        if re.fullmatch(r"bin/(mariadb-shell|msh|mariadb-secret-store-[\w-]+)"
                        r"(\.exe)?", f):
            own.append(f)
    own.append("lib/mariadb-shell/python-packages/")
    for name in ("debug", "plugins_plugin", "sandbox", "task_plugin", "util"):
        own.append(f"lib/mariadb-shell/plugins/{name}/")
    return [o for o in own
            if o.endswith("/") and any(f.startswith(o) for f in files)
            or o in files]


def generate(args):
    root = os.path.abspath(args.root)
    files = list(_walk_files(root))

    vcpkg = _vcpkg_components(args.vcpkg_installed, args.triplet, files)
    vcpkg_ports = {c["name"] for c in vcpkg}
    py_version = args.python_version or ".".join(map(str, sys.version_info[:3]))
    cpython, site = _cpython_component(root, files, py_version,
                                       args.python_source_dir, vcpkg_ports)
    components = vcpkg + [cpython]
    components += _python_package_components(root, site)
    components += _mariadb_components(args.mariadb_source_dir,
                                      args.mariadb_ref, files)
    for comp in (_lsp_component(args.lsp_source_dir, files),
                 _plugins_component(args.plugins_dir, args.plugins_revision,
                                    files)):
        if comp:
            components.append(comp)
    components += _vendored_components(os.path.join(args.source_dir, "ext"))

    commit = _git(args.source_dir, "rev-parse", "HEAD")
    shell = _component(
        "mariadb-shell", "mariadb-shell", args.version, ctype="application",
        supplier=SUPPLIER,
        purl=(f"pkg:github/mariadb-corporation/mariadb-shell@{commit}"
              if commit else None),
        license="GPL-2.0-only", description="MariaDB Shell",
        occurrences=_shell_occurrences(files),
        refs=[{"type": "vcs",
               "url": "https://github.com/mariadb-corporation/mariadb-shell"}],
        properties=([("commit", commit)] if commit else [])
        + [("package", os.path.basename(root))])
    shell["licenses"][0]["license"]["acknowledgement"] = "declared"

    epoch = os.environ.get("SOURCE_DATE_EPOCH")
    now = (datetime.datetime.fromtimestamp(int(epoch), datetime.timezone.utc)
           if epoch else datetime.datetime.now(datetime.timezone.utc))
    bom = {
        "$schema": f"http://cyclonedx.org/schema/bom-{SPEC_VERSION}.schema.json",
        "bomFormat": "CycloneDX",
        "specVersion": SPEC_VERSION,
        "serialNumber": f"urn:uuid:{uuid.uuid4()}",
        "version": 1,
        "metadata": {
            "timestamp": now.strftime("%Y-%m-%dT%H:%M:%SZ"),
            "lifecycles": [{"phase": "build"}],
            "tools": {"components": [{
                "type": "application", "name": "scripts/sbom.py",
                "supplier": SUPPLIER,
                "externalReferences": [{
                    "type": "vcs",
                    "url": "https://github.com/mariadb-corporation/mariadb-shell"}]}]},
            "supplier": SUPPLIER,
            "component": shell,
        },
        "components": components,
        "dependencies": [
            {"ref": "mariadb-shell",
             "dependsOn": [c["bom-ref"] for c in components]},
        ],
    }
    out = os.path.join(root, args.out)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        json.dump(bom, f, indent=2)
        f.write("\n")
    nested = sum(len(c.get("components", [])) for c in components)
    print(f"-- SBOM: {args.out}: {len(components)} components "
          f"({nested} more nested)")


# ---------------------------------------------------------------------------
# check
# ---------------------------------------------------------------------------

def _all_components(comps):
    for c in comps:
        yield c
        yield from _all_components(c.get("components", []))


def check(args):
    """Returns a list of problems (empty when the SBOM matches the package)."""
    root = os.path.abspath(args.root)
    path = os.path.join(root, SBOM_PATH)
    if not os.path.isfile(path):
        return [f"no SBOM at {SBOM_PATH}"]
    try:
        bom = _read_json(path)
    except ValueError as e:
        return [f"{SBOM_PATH} is not JSON: {e}"]

    problems = []
    if bom.get("bomFormat") != "CycloneDX" or bom.get("specVersion") != SPEC_VERSION:
        problems.append(f"not a CycloneDX {SPEC_VERSION} document")
    shell = bom.get("metadata", {}).get("component", {})
    if shell.get("name") != "mariadb-shell":
        problems.append("metadata.component is not mariadb-shell")
    if args.expect_version and shell.get("version") != args.expect_version:
        problems.append(f"metadata.component.version is {shell.get('version')!r},"
                        f" expected {args.expect_version!r}")

    comps = [shell] + bom.get("components", [])
    refs = [c.get("bom-ref") for c in _all_components(comps)]
    dupes = sorted({r for r in refs if refs.count(r) > 1})
    if dupes:
        problems.append("duplicate bom-refs: " + ", ".join(dupes))
    known = set(refs)
    for dep in bom.get("dependencies", []):
        for r in [dep.get("ref")] + dep.get("dependsOn", []):
            if r not in known:
                problems.append(f"dependency on unknown bom-ref {r!r}")
    for c in _all_components(comps):
        if not c.get("name") or not c.get("bom-ref"):
            problems.append(f"component without name or bom-ref: {c}")
    # A top-level component has a version, unless the SBOM says why not.
    for c in comps:
        notes = [p for p in c.get("properties", []) if p["name"] == PROP + "note"]
        if not c.get("version") and not notes:
            problems.append(f"{c.get('bom-ref')}: no version")

    files = list(_walk_files(root))
    fileset = set(files)
    exact, prefixes = set(), []
    for c in _all_components(comps):
        for o in c.get("evidence", {}).get("occurrences", []):
            loc = o.get("location", "")
            if loc.endswith("/"):
                prefixes.append(loc)
                if not any(f.startswith(loc) for f in files):
                    problems.append(f"{c['bom-ref']}: {loc} is not in the package")
            else:
                exact.add(loc)
                if loc not in fileset:
                    problems.append(f"{c['bom-ref']}: {loc} is not in the package")

    unowned = [f for f in files
               if f not in exact and not any(f.startswith(p) for p in prefixes)
               and _is_native(os.path.join(root, f))]
    if unowned:
        problems.append(f"{len(unowned)} native files no component accounts "
                        "for: " + ", ".join(unowned[:10])
                        + (" ..." if len(unowned) > 10 else ""))

    # Every installed Python distribution is a component, at its version.
    pypi = {_normalize_dist(c["name"]): c.get("version")
            for c in bom.get("components", [])
            if c.get("bom-ref", "").startswith("pypi:")}
    seen = set()
    for f in files:
        m = re.search(r"/site-packages/([^/]+)-([^-/]+)\.dist-info/METADATA$", f)
        if not m:
            continue
        name, version = _normalize_dist(m.group(1)), m.group(2)
        seen.add(name)
        if name not in pypi:
            problems.append(f"Python package {name} {version} is not in the SBOM")
        elif pypi[name] != version:
            problems.append(f"Python package {name}: SBOM says {pypi[name]}, "
                            f"the package has {version}")
    for name in sorted(set(pypi) - seen):
        problems.append(f"SBOM lists Python package {name}, the package has none")
    return problems


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)

    g = sub.add_parser("generate", help="write the SBOM into an install tree")
    g.add_argument("--root", required=True, help="the install tree")
    g.add_argument("--out", default=SBOM_PATH, help="path in the tree")
    g.add_argument("--version", required=True, help="MariaDB Shell version")
    g.add_argument("--source-dir", required=True, help="the shell's checkout")
    g.add_argument("--vcpkg-installed", required=True,
                   help="vcpkg_installed directory of the build")
    g.add_argument("--triplet", required=True, help="vcpkg target triplet")
    g.add_argument("--python-version",
                   help="bundled CPython version (default: this Python's)")
    g.add_argument("--python-source-dir",
                   help="CPython source tree it was built from, if still there")
    g.add_argument("--mariadb-source-dir", required=True)
    g.add_argument("--mariadb-ref", help="the server ref the build asked for")
    g.add_argument("--lsp-source-dir")
    g.add_argument("--plugins-dir", help="plugins/external of the checkout")
    g.add_argument("--plugins-revision", help="commit of the bundled plugins")

    c = sub.add_parser("check", help="check a package's SBOM against it")
    c.add_argument("root", help="the unpacked package")
    c.add_argument("--expect-version")

    args = ap.parse_args()
    try:
        if args.cmd == "generate":
            generate(args)
            return 0
        problems = check(args)
    except Error as e:
        print(f"sbom.py: {e}", file=sys.stderr)
        return 1
    for p in problems:
        print(p)
    if not problems:
        print("SBOM matches the package")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
