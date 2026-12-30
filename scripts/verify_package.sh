#!/usr/bin/env bash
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

#
# Verify an unpacked MariaDB Shell package.
#
#   scripts/verify_package.sh <unpacked-package-root>
#
# Run against a package on a machine that has never built it -- the point is to
# catch what only works on a build host: a dependency resolved from the build
# tree, a stdlib module the bundled Python silently dropped, a plugin that fails
# to load once it is somewhere other than plugins/external.
#
# Environment:
#   EXPECT_VERSION  assert `--version` reports exactly this version
#   EXPECT_TEAM_ID  macOS: assert every binary is signed by this team, with the
#                   hardened runtime, and notarized (Gatekeeper accepts it)
#   EXPECT_WINDOWS_PUBLISHER
#                   Windows: assert every .exe, .dll and .pyd has a valid,
#                   timestamped Authenticode signature from this publisher (the
#                   certificate's CN), or from Microsoft for the files that come
#                   signed (the Visual C++ runtime)
#   CHECKS_FILE     plugin CLI checks (default: package-checks.conf beside this)
#
# Every check runs even after one fails, so a single run reports the full picture
# rather than only the first problem. Exits non-zero if any check failed.

set -uo pipefail

ROOT="${1:-}"
if [ -z "$ROOT" ]; then
  echo "usage: $0 <unpacked-package-root>" >&2
  exit 2
fi
[ -d "$ROOT" ] || { echo "not a directory: $ROOT" >&2; exit 2; }
# Absolute, no trailing slash: the dependency audit decides whether a library is
# bundled by asking whether the loader resolved it to a path under $ROOT, and a
# relative or slash-terminated root would never match one.
ROOT="$(cd "$ROOT" && pwd)"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECKS_FILE="${CHECKS_FILE:-$SCRIPT_DIR/package-checks.conf}"
EXPECT_VERSION="${EXPECT_VERSION:-}"

PASS=0
FAIL=0
SKIP=0
FAILED_NAMES=()

pass() { printf '  \033[32mPASS\033[0m  %s\n' "$1"; PASS=$((PASS + 1)); }
skip() { printf '  \033[33mSKIP\033[0m  %s (%s)\n' "$1" "$2"; SKIP=$((SKIP + 1)); }
fail() {
  printf '  \033[31mFAIL\033[0m  %s\n' "$1"
  [ -n "${2:-}" ] && printf '        %s\n' "$2"
  FAIL=$((FAIL + 1))
  FAILED_NAMES+=("$1")
}

section() { printf '\n== %s\n' "$1"; }

# ---------------------------------------------------------------------------
# Locate the binary and the bundled plugin directory.
#
# Both paths are probed rather than assumed: the install layout differs between
# platforms, and a hard-coded path would turn a layout change into a confusing
# "plugin did not load" instead of "the package is not shaped as expected".
# ---------------------------------------------------------------------------
section "Package layout"

SHELL_BIN=""
for cand in "$ROOT/bin/mariadb-shell" "$ROOT/bin/mariadb-shell.exe"; do
  if [ -x "$cand" ] || [ -f "$cand" ]; then SHELL_BIN="$cand"; break; fi
done
if [ -z "$SHELL_BIN" ]; then
  fail "shell binary present" "no bin/mariadb-shell[.exe] under $ROOT"
  echo ""
  echo "Cannot continue without the shell binary." >&2
  exit 1
fi
pass "shell binary present ($(basename "$SHELL_BIN"))"

# mariadb-lsp (src/lsp-server; release builds use WITH_LSP=ON) must start from
# the package: its OpenSSL and zlib are the package's, found through its RPATH.
LSP_BIN=""
for cand in "$ROOT/bin/mariadb-lsp" "$ROOT/bin/mariadb-lsp.exe"; do
  if [ -f "$cand" ]; then LSP_BIN="$cand"; break; fi
done
if [ -z "$LSP_BIN" ]; then
  fail "mariadb-lsp present" "no bin/mariadb-lsp[.exe] under $ROOT"
elif LSP_VERSION=$("$LSP_BIN" --version 2>&1) && [[ "$LSP_VERSION" == "mariadb-lsp "* ]]; then
  pass "mariadb-lsp runs ($LSP_VERSION)"
else
  fail "mariadb-lsp runs" "$LSP_VERSION"
fi

PLUGIN_DIR=""
for cand in \
  "$ROOT/lib/mariadb-shell/plugins" \
  "$ROOT/share/mariadb-shell/plugins" \
  "$ROOT/lib/mysqlsh/plugins"; do
  if [ -d "$cand" ]; then PLUGIN_DIR="$cand"; break; fi
done
if [ -n "$PLUGIN_DIR" ]; then
  pass "bundled plugin directory (${PLUGIN_DIR#$ROOT/})"
else
  fail "bundled plugin directory" "none of lib/mariadb-shell/plugins, share/mariadb-shell/plugins, lib/mysqlsh/plugins exist"
fi

# The client auth plugins and the zstd compression plugin
# (MARIADB_AUTH_CLIENT_PLUGINS in the top-level CMakeLists.txt). A build that
# can't find one only warns, and without it the shell can't log in to the
# accounts that use it (or compresses with zlib only), so it is checked here.
# The Windows packages once shipped none at all.
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) AUTH_EXT=dll ;; *) AUTH_EXT=so ;; esac
# dialog (PAM) is not one of them: the shell has its own, built in.
for plugin in caching_sha2_password client_ed25519 parsec \
              mysql_clear_password sha256_password auth_gssapi_client zstd; do
  if [ -f "$ROOT/lib/mariadb/plugins/$plugin.$AUTH_EXT" ]; then
    pass "client plugin $plugin bundled"
  else
    fail "client plugin $plugin bundled" "no lib/mariadb/plugins/$plugin.$AUTH_EXT"
  fi
done

# ---------------------------------------------------------------------------
section "SBOM"
# ---------------------------------------------------------------------------
# The CycloneDX SBOM the package carries (cmake/sbom.cmake), checked against
# the package itself by scripts/sbom.py: every native file and every Python
# distribution in it belongs to a component, at the version the package has,
# and every file the SBOM names is there. A dependency added to the build
# without the SBOM knowing fails here. The release publishes this same file.
#
# The runner's Python runs the check, not the package's: the check is about
# the package, from outside it. "python3" is tried with a real run, because on
# Windows it can be the Store's placeholder, which only prints a message.
SBOM_PY=""
for cand in python3 python; do
  if "$cand" -c 'import sys; sys.exit(sys.version_info < (3, 9))' >/dev/null 2>&1; then
    SBOM_PY="$cand"; break
  fi
done
sbom_path() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf '%s' "$1"; fi
}
if [ -z "$SBOM_PY" ]; then
  fail "SBOM matches the package" "no Python 3.9+ on this machine to run scripts/sbom.py"
elif SBOM_OUT=$("$SBOM_PY" "$(sbom_path "$SCRIPT_DIR/sbom.py")" check "$(sbom_path "$ROOT")" \
                  ${EXPECT_VERSION:+--expect-version "$EXPECT_VERSION"} 2>&1); then
  pass "SBOM matches the package (share/mariadb-shell/Docs/sbom.cdx.json)"
else
  fail "SBOM matches the package" "$SBOM_OUT"
fi

# ---------------------------------------------------------------------------
# Run the shell and capture stdout/stderr separately.
#
# stderr is checked as well as the exit status: a plugin that fails to import
# is reported as a warning on stderr while the shell still exits 0, so an
# exit-status-only check would pass a package whose plugins are all broken.
# ---------------------------------------------------------------------------
OUT=""
ERR=""
RC=0
run_shell() {
  local out_f err_f
  out_f="$(mktemp)"; err_f="$(mktemp)"
  "$SHELL_BIN" "$@" >"$out_f" 2>"$err_f"
  RC=$?
  OUT="$(cat "$out_f")"
  ERR="$(cat "$err_f")"
  rm -f "$out_f" "$err_f"
  return $RC
}

# ---------------------------------------------------------------------------
section "Shell startup"
# ---------------------------------------------------------------------------
if run_shell --version; then
  if [ -n "$EXPECT_VERSION" ]; then
    if printf '%s' "$OUT" | grep -qF "$EXPECT_VERSION"; then
      pass "--version reports $EXPECT_VERSION"
    else
      fail "--version reports $EXPECT_VERSION" "got: $OUT"
    fi
  else
    pass "--version runs ($OUT)"
  fi
else
  fail "--version runs" "exit $RC; stderr: $ERR"
fi

# A clean startup is the broadest single signal in this script: anything the
# shell could not load on the way up lands on stderr here.
if run_shell --py -e "print('startup-ok')" && [ "$OUT" = "startup-ok" ]; then
  if [ -z "$ERR" ]; then
    pass "clean startup (nothing on stderr)"
  else
    fail "clean startup (nothing on stderr)" "stderr: $ERR"
  fi
else
  fail "python one-liner runs" "exit $RC; stdout: $OUT; stderr: $ERR"
fi

# ---------------------------------------------------------------------------
section "Bundled Python"
# ---------------------------------------------------------------------------
# Every stdlib module whose C extension needs a library we do not write
# ourselves -- i.e. the ones that go missing when a dependency is not where
# configure looked. Each has been silently dropped by a from-source CPython
# build in this project before (a missing vcpkg dependency or a mis-emitted
# rpath), and each failure only shows up at run time on a machine that is not
# the build host. That is exactly what this script is for.
#
# Same list as _PY_REQUIRED_MODULES in cmake/bootstrap_python.cmake, which
# checks it on the build host; keep the two together. curses and readline are
# deliberately absent from both -- see the curses note in that file.
for mod in ssl hashlib sqlite3 zlib binascii ctypes lzma bz2 decimal; do
  if run_shell --py -e "import $mod; print('ok')" && [ "$OUT" = "ok" ]; then
    pass "bundled Python can import $mod"
  else
    fail "bundled Python can import $mod" "exit $RC; stderr: $ERR"
  fi
done

# ---------------------------------------------------------------------------
section "Bundled plugins load"
# ---------------------------------------------------------------------------
# Assert the shell exposes what each bundled plugin directory registers.
# Enumerating the package rather than a hard-coded list means a newly bundled
# plugin is covered the moment it ships, with no change here.
#
# What a plugin registers cannot be guessed from its directory name: rest_plugin
# registers the global 'rest', debug/ registers 'util.debug' (a member of the
# built-in util object, not a global of its own), and util/ registers no object
# at all -- it only adds functions to util. So read the name out of the plugin's
# own init.py: the @plugin class together with its optional parent=, or, for a
# plugin that only extends an existing object, the first name it registers with
# @plugin_function. A dba vendor plugin (dba_plugin/vendor_<name>) registers
# neither: its init.py calls dba_core's register_vendor_plugin(), which makes
# the object dba.vendor.<name> with the name in camelCase. Either way the result
# is a name that exists only if the plugin actually loaded, which is the point
# of the check.
#
# A folder with neither init.py nor init.js is a plugin group, dba_plugin for
# one: the shell loads each of its subfolders as a plugin, one level down, so
# each of those is checked here instead.
plugin_object() {
  local init="$1/init.py" dir
  [ -f "$init" ] || return 1
  dir="$(basename "$1")"
  case "$dir" in
    vendor_*)
      if grep -q 'register_vendor_plugin(' "$init"; then
        printf 'dba.vendor.%s\n' "$(printf '%s' "${dir#vendor_}" |
          awk -F_ '{ s = $1; for (i = 2; i <= NF; i++) s = s toupper(substr($i, 1, 1)) substr($i, 2); print s }')"
        return 0
      fi
      ;;
  esac
  awk -v q="\"'" '
    !pending && /^[[:space:]]*@plugin([[:space:]]|\(|$)/ {
      parent = ""
      if (match($0, "parent[[:space:]]*=[[:space:]]*[" q "][^" q "]+")) {
        parent = substr($0, RSTART, RLENGTH)
        sub("^parent[[:space:]]*=[[:space:]]*[" q "]", "", parent)
      }
      pending = 1
      next
    }
    pending && /^[[:space:]]*class[[:space:]]/ {
      cls = $2
      sub("[(:].*$", "", cls)
      print (parent == "" ? cls : parent "." cls)
      found = 1
      exit
    }
    !pending && /@plugin_function\(/ {
      if (match($0, "@plugin_function\\([" q "][^" q "]+")) {
        fn = substr($0, RSTART, RLENGTH)
        sub("^@plugin_function\\([" q "]", "", fn)
        print fn
        found = 1
        exit
      }
    }
    END { if (!found) exit 1 }
  ' "$init"
}

# Plugins register camelCase names, and the shell exposes those in Python as
# snake_case, so a name read out of init.py has to be converted before it can
# be looked up through --py.
py_name() {
  printf '%s' "$1" | awk '{ gsub(/[A-Z]/, "_&"); print tolower($0) }'
}

is_plugin_group() {
  [ ! -f "$1/init.py" ] && [ ! -f "$1/init.js" ] || return 1
  local sub
  for sub in "$1"/*/; do
    [ -f "${sub}init.py" ] || [ -f "${sub}init.js" ] && return 0
  done
  return 1
}

PLUGIN_OBJECTS=()
PLUGIN_COUNT=0
if [ -n "$PLUGIN_DIR" ]; then
  PLUGIN_DIRS=()
  for d in "$PLUGIN_DIR"/*/; do
    [ -d "$d" ] || continue
    if is_plugin_group "${d%/}"; then
      for sub in "$d"*/; do
        [ -f "${sub}init.py" ] || [ -f "${sub}init.js" ] && PLUGIN_DIRS+=("${sub%/}")
      done
    else
      PLUGIN_DIRS+=("${d%/}")
    fi
  done

  for d in ${PLUGIN_DIRS[@]+"${PLUGIN_DIRS[@]}"}; do
    name="${d#"$PLUGIN_DIR"/}"
    # A JS plugin, or one this cannot parse, still gets the old guess.
    obj="$(plugin_object "$d")" || obj="$(basename "${d%_plugin}")"
    PLUGIN_COUNT=$((PLUGIN_COUNT + 1))

    # Only a plugin that registers a global object is a CLI entry point, so
    # only those are eligible for the checks below; util.debug is reachable as
    # `-- util debug ...`, but through util, which no plugin owns.
    case "$obj" in
      *.*) ;;
      *) PLUGIN_OBJECTS+=("$obj") ;;
    esac

    if run_shell --py -e "print(type($(py_name "$obj")).__name__)"; then
      if [ -n "$ERR" ]; then
        fail "plugin '$name' registers '$obj'" "stderr: $ERR"
      else
        pass "plugin '$name' registers '$obj'"
      fi
    else
      fail "plugin '$name' registers '$obj'" "exit $RC; stderr: $ERR"
    fi
  done

  if [ "$PLUGIN_COUNT" -eq 0 ]; then
    fail "package bundles at least one plugin" "$PLUGIN_DIR is empty"
  else
    pass "package bundles $PLUGIN_COUNT plugin(s)"
  fi
fi

# ---------------------------------------------------------------------------
section "Plugin CLI checks"
# ---------------------------------------------------------------------------
has_object() {
  local want="$1" o
  for o in ${PLUGIN_OBJECTS[@]+"${PLUGIN_OBJECTS[@]}"}; do
    [ "$o" = "$want" ] && return 0
  done
  return 1
}

if [ ! -f "$CHECKS_FILE" ]; then
  fail "checks file present" "no such file: $CHECKS_FILE"
else
  # Read through `tr -d '\r'`: on Windows the conf file is checked out with CRLF
  # line endings, which would otherwise leave a carriage return on the last
  # field of every line -- a regex ending in \r matches nothing, and a blank
  # line reads as "\r" rather than as empty. Process substitution rather than a
  # pipe keeps the loop in this shell, so the pass/fail counters survive it.
  # The `|| [ -n "$obj" ]` picks up a last line with no trailing newline.
  while IFS='|' read -r obj args regex || [ -n "${obj:-}" ]; do
    obj="$(printf '%s' "${obj:-}" | tr -d '[:space:]')"
    case "$obj" in ''|'#'*) continue ;; esac
    label="$obj $args"

    # A plugin the package does not bundle is skipped: the plugins repo may
    # not have it yet.
    if ! has_object "$obj"; then
      skip "$label" "plugin not bundled in this package"
      continue
    fi

    # shellcheck disable=SC2086  # args is intentionally word-split
    if run_shell -- $obj $args; then
      if [ -n "$ERR" ]; then
        fail "$label" "wrote to stderr: $ERR"
      elif printf '%s' "$OUT" | grep -Eq "$regex"; then
        pass "$label -> $OUT"
      else
        fail "$label" "output '$OUT' does not match /$regex/"
      fi
    else
      fail "$label" "exit $RC; stdout: $OUT; stderr: $ERR"
    fi
  done < <(tr -d '\r' < "$CHECKS_FILE")
fi

# ---------------------------------------------------------------------------
section "Self-contained (no external dependencies)"
# ---------------------------------------------------------------------------
# The package must run on a minimal install of a supported OS: everything it
# links, apart from what such an install is guaranteed to already have, is
# shipped inside it. Nothing above proves that. A module can import perfectly on
# a machine that happens to have the library the build host had -- which is how
# _decimal and _lzma shipped in a macOS package pointing at /opt/homebrew, and
# how two mysql-secret-store helpers shipped pointing at a path under
# /Users/runner. Both work on the build host. Neither works on a user's.
#
# So walk every binary in the package and look at what it asks the loader for.
# A dependency is acceptable only if it is resolved inside the package (a
# relative reference, or a path under the package root) or is part of the OS
# baseline below. Anything else -- a build-tree path, a package manager prefix,
# an unresolved SONAME -- is a dependency that left the package.
#
# The baseline is deliberately short. Add to it with ALLOW_SYSTEM_LIBS (an
# extended regex matched against the whole dependency string) only for
# something a minimal install genuinely always has.
EXTRA_ALLOW="${ALLOW_SYSTEM_LIBS:-}"

# The one binary that may use the OS beyond the baseline, per platform. Its
# dependencies still have to resolve on this machine.
system_dep_allowed() { return 1; }
AUDIT_BROKEN=""

# A symlink is checked first and separately: one whose target is missing is, by
# definition, pointing outside the package. The Windows packages ship
# lib/Python3.14/python3.exe as a link into the runner's hosted tool cache, which
# no dependency scan would catch because the file cannot be read at all.
DANGLING=0
while IFS= read -r link; do
  [ -e "$link" ] && continue
  fail "symlink '${link#$ROOT/}' resolves" "dangling, target: $(readlink "$link")"
  DANGLING=$((DANGLING + 1))
done < <(find "$ROOT" -type l 2>/dev/null)
if [ "$DANGLING" -eq 0 ]; then
  pass "no dangling symlinks"
fi

case "$(uname -s)" in
  Darwin)
    BIN_RE='Mach-O'
    list_binaries() {
      # One `file` pass over the tree rather than one per candidate: a package
      # has thousands of files and only a few hundred are binaries.
      find "$ROOT" -type f -print0 | xargs -0 file 2>/dev/null \
        | grep -E "$BIN_RE" | sed 's/:[[:space:]].*//'
    }
    list_deps() { otool -L "$1" 2>/dev/null | tail -n +2 | awk '{print $1}'; }
    # The LC_RPATH entries, one per line ("path <value> (offset N)").
    list_rpaths() { otool -l "$1" 2>/dev/null | awk '$1 == "path" { print $2 }'; }
    # /usr/lib and /System/Library are the dyld shared cache: part of macOS
    # itself, on every machine, neither installable nor removable.
    dep_allowed() {
      case "$1" in
        @rpath/*|@loader_path/*|@executable_path/*) return 0 ;;
        /usr/lib/*|/System/Library/*)               return 0 ;;
      esac
      return 1
    }
    ;;
  Linux)
    BIN_RE='ELF'
    list_binaries() {
      find "$ROOT" -type f -print0 | xargs -0 file 2>/dev/null \
        | grep -E "$BIN_RE" | sed 's/:[[:space:]].*//'
    }
    list_deps() {
      # ldd prints "libfoo.so.1 => /path/libfoo.so.1 (0x...)", "libfoo.so.1 =>
      # not found", or a bare "/lib64/ld-linux.so.2 (0x...)" / "linux-vdso.so.1
      # (0x...)". Emit the resolved path where there is one, so a dependency met
      # from inside the package is recognisable as such, and mark the ones the
      # loader could not resolve at all.
      ldd "$1" 2>/dev/null | while IFS= read -r line; do
        case "$line" in
          *"not found"*) printf '%s [UNRESOLVED]\n' "$(printf '%s' "$line" | awk '{print $1}')" ;;
          *"=>"*)        printf '%s\n' "$(printf '%s' "$line" | sed 's/.*=>[[:space:]]*//; s/[[:space:]]*(0x[0-9a-f]*)$//')" ;;
          *)             printf '%s\n' "$(printf '%s' "$line" | sed 's/[[:space:]]*(0x[0-9a-f]*)$//; s/^[[:space:]]*//')" ;;
        esac
      done
    }
    # The DT_RPATH/DT_RUNPATH entries, one per line. readelf is binutils, which
    # a machine that only unpacked a package may not have; without it the
    # check below is skipped there, and fails in CI.
    if command -v readelf >/dev/null 2>&1; then
      list_rpaths() {
        readelf -d "$1" 2>/dev/null | grep -E '\((RPATH|RUNPATH)\)' \
          | sed -E 's/.*\[(.*)\]$/\1/' | tr ':' '\n'
      }
    fi
    # glibc and the compiler runtime, matched on the SONAME: ldd reports these
    # as resolved paths (/lib64/libc.so.6), so the basename is what carries the
    # identity. Everything else -- libffi, xz, bzip2, sqlite, OpenSSL, ncurses
    # -- is the package's job to carry. An unresolved dependency is never
    # acceptable, not even a baseline one: it means this machine cannot run it.
    dep_allowed() {
      case "$1" in *"[UNRESOLVED]") return 1 ;; esac
      printf '%s' "${1##*/}" | grep -Eq \
        '^(linux-vdso|ld-linux[^/]*|libc|libm|libdl|libpthread|librt|libresolv|libutil|libnsl|libgcc_s|libstdc\+\+)\.so(\.[0-9.]+)?$'
    }
    # The Kerberos client plugin links the system Kerberos (libgssapi_krb5 and
    # what it pulls in) on purpose: it has to read the system's krb5.conf and the
    # credential cache kinit writes, as MariaDB's own packages do. The shell
    # loads it only for a gssapi login, so a machine without Kerberos loses
    # those logins and nothing else.
    system_dep_allowed() {
      case "$1" in *"[UNRESOLVED]") return 1 ;; esac
      case "${2#$ROOT/}" in lib/mariadb/plugins/auth_gssapi_client.so) ;; *) return 1 ;; esac
      case "$1" in /lib/*|/lib64/*|/usr/lib/*|/usr/lib64/*) return 0 ;; esac
      return 1
    }
    ;;
  MINGW*|MSYS*|CYGWIN*)
    BIN_RE='PE'
    # By extension, not by `file`: that is not part of Git for Windows, and a PE
    # has no type marker a shell can cheaply read anyway.
    list_binaries() {
      find "$ROOT" -type f \
        \( -iname '*.exe' -o -iname '*.dll' -o -iname '*.pyd' -o -iname '*.drv' \) 2>/dev/null
    }

    # Native Windows programs cannot read the MSYS paths this script works in.
    winpath() {
      if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf '%s' "$1"; fi
    }

    # One pass over the whole tree up front, because reading a PE import table
    # needs a real program and starting it 300 times would dominate the runtime.
    # The reader is the package's own Python -- dumpbin and objdump are not on a
    # machine that has only unpacked a package. See scripts/pe_imports.py.
    PE_DEPS="$(mktemp)"
    "$SHELL_BIN" --py -f "$(winpath "$SCRIPT_DIR/pe_imports.py")" "$(winpath "$ROOT")" \
      > "$PE_DEPS" 2>/dev/null
    # No output at all means the reader did not run. Say so: an audit with no
    # dependency data to look at would otherwise report a clean package.
    if [ ! -s "$PE_DEPS" ]; then
      AUDIT_BROKEN="$SCRIPT_DIR/pe_imports.py produced no output via $SHELL_BIN"
    fi
    list_deps() { awk -F'\t' -v f="${1#$ROOT/}" '$1 == f { print $2 }' "$PE_DEPS"; }

    # A PE names its imports without a path, and the loader looks beside the
    # importing binary before anywhere else, so "shipped anywhere in the package"
    # is the right test -- Windows filenames are case-insensitive, hence the fold.
    PKG_DLLS="$(list_binaries | sed 's|.*/||' | tr 'A-Z' 'a-z' | sort -u)"

    # The Visual C++ runtime is the one dependency allowed to come from outside
    # both the package and the OS. It is not on a stock Windows, so this is not
    # an OS guarantee: it is the redistributable every MSVC-built program on the
    # platform expects, it is a documented install prerequisite, and bundling it
    # is a deliberate opt-in here (BUNDLE_RUNTIME_LIBRARIES, off by default), so
    # flagging it made every Windows package fail on a dependency nobody intends
    # to carry. The list is what vc_redist installs of the C/C++ runtime proper.
    #
    # MFC (mfc140*.dll) is NOT in it, on purpose: it is a separate redist
    # component, and the only thing that ever pulled it in was pywin32's
    # pythonwin (win32ui.pyd) -- which the bundled pywin32 is pruned of in the
    # top-level CMakeLists.txt for exactly that reason, the win_arm64 wheel not
    # even carrying a copy of mfc140u.dll to bundle. Leave it flagged so a
    # regression there is still caught.
    VCRUNTIME_RE='^(vcruntime140|vcruntime140_1|vcruntime140_threads|msvcp140|msvcp140_1|msvcp140_2|msvcp140_atomic_wait|msvcp140_codecvt_ids|concrt140|vcomp140|vcamp140)\.dll$'

    # DLLs Windows itself provides. The api-ms-win-* / ext-ms-win-* families are
    # the API sets, and the rest is the classic Win32 surface.
    dep_allowed() {
      local d
      d="$(printf '%s' "$1" | tr 'A-Z' 'a-z')"
      printf '%s\n' "$PKG_DLLS" | grep -qxF "$d" && return 0
      printf '%s' "$d" | grep -Eq "$VCRUNTIME_RE" && return 0
      printf '%s' "$d" | grep -Eq \
        '^(api-ms-win-|ext-ms-win-)|^(aclui|activeds|advapi32|bcrypt|bcryptprimitives|cabinet|cfgmgr32|combase|comctl32|comdlg32|credui|crypt32|cryptbase|d3d9|dbghelp|dnsapi|dsound|dwmapi|gdi32|gdiplus|imagehlp|imm32|iphlpapi|kernel32|kernelbase|ktmw32|loadperf|lz32|mpr|msi|msimg32|msvcrt|mswsock|ncrypt|netapi32|normaliz|ntdll|ntdsapi|odbc32|ole32|oleacc|oleaut32|pdh|powrprof|profapi|propsys|psapi|query|rasapi32|rpcrt4|sechost|secur32|setupapi|sfc|shell32|shlwapi|urlmon|user32|userenv|usp10|uxtheme|version|win32u|winhttp|wininet|winmm|wintrust|wldap32|wsock32|wtsapi32|ws2_32)\.dll$|^winspool\.drv$'
    }
    ;;
  *)
    BIN_RE=''
    ;;
esac

if [ -n "$AUDIT_BROKEN" ]; then
  fail "dependency audit can run" "$AUDIT_BROKEN"
elif [ -z "$BIN_RE" ]; then
  skip "no dependency escapes the package" "no dependency lister for $(uname -s)"
else
  VIOLATIONS="$(mktemp)"
  SCANNED=0
  while IFS= read -r bin; do
    [ -n "$bin" ] || continue
    SCANNED=$((SCANNED + 1))
    while IFS= read -r dep; do
      [ -n "$dep" ] || continue
      # The lister could not read this one. Reported against the binary rather
      # than aggregated, because there is no dependency name to group under --
      # and staying silent would count an unread binary as a clean one.
      case "$dep" in
        '!'*) fail "dependencies of '${bin#$ROOT/}' are readable" "${dep#!}"; continue ;;
      esac
      # Resolved inside the package: fine however it got there.
      case "$dep" in "$ROOT"/*) continue ;; esac
      dep_allowed "$dep" && continue
      system_dep_allowed "$dep" "$bin" && continue
      if [ -n "$EXTRA_ALLOW" ] && printf '%s' "$dep" | grep -Eq "$EXTRA_ALLOW"; then
        continue
      fi
      printf '%s\t%s\n' "$dep" "${bin#$ROOT/}" >> "$VIOLATIONS"
    done < <(list_deps "$bin")
  done < <(list_binaries)

  if [ "$SCANNED" -eq 0 ]; then
    fail "package contains binaries to check" "found no $BIN_RE files under $ROOT"
  elif [ ! -s "$VIOLATIONS" ]; then
    pass "all $SCANNED binaries resolve within the package or the OS baseline"
  else
    # Reported per dependency, not per binary: the thing to fix is the library,
    # and one missing DLL can be imported by every binary in the package. A
    # hundred identical failures would bury the handful of distinct causes.
    while IFS='|' read -r dep count examples; do
      fail "'$dep' is bundled or provided by the OS" "$count: $examples"
    done < <(sort "$VIOLATIONS" | awk -F'\t' '
      { n[$1]++; if (n[$1] <= 3) ex[$1] = ex[$1] (ex[$1] == "" ? "" : ", ") $2 }
      END {
        for (d in n) {
          more = (n[d] > 3) ? sprintf(", +%d more", n[d] - 3) : ""
          label = (n[d] == 1) ? "1 binary" : sprintf("%d binaries", n[d])
          printf "%s|%s|%s%s\n", d, label, ex[d], more
        }
      }' | sort)
  fi
  rm -f "$VIOLATIONS"
fi
rm -f "${PE_DEPS:-}" 2>/dev/null

# A search path baked into a binary must be relative to the binary itself
# (@loader_path/@executable_path, $ORIGIN). An absolute one names a directory on
# the build machine: it is dead weight on a user's machine, it can hide a
# library missing from the package on any machine that still has that directory
# (the build host, a CI runner), and it lets whoever can create that path there
# inject a library. 26.10.1 shipped 77 such binaries on macOS and libpython on
# Linux. Windows has no equivalent.
if [ -z "$BIN_RE" ] || ! declare -F list_rpaths >/dev/null; then
  # Missing readelf is a skip only on a developer's machine. In CI it would
  # turn this check into a silent no-op the day a runner image drops binutils,
  # so there it fails.
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*)
      skip "no absolute library search paths" "Windows has no rpaths" ;;
    *)
      if [ -n "${GITHUB_ACTIONS:-}" ]; then
        fail "no absolute library search paths" "no rpath lister for $(uname -s) (install binutils for readelf)"
      else
        skip "no absolute library search paths" "no rpath lister for $(uname -s) (readelf missing?)"
      fi ;;
  esac
else
  ABS_RPATHS="$(mktemp)"
  while IFS= read -r bin; do
    [ -n "$bin" ] || continue
    while IFS= read -r rp; do
      case "$rp" in
        ''|@loader_path*|@executable_path*|'$ORIGIN'*|'${ORIGIN}'*) ;;
        *) printf '%s\t%s\n' "$rp" "${bin#$ROOT/}" >> "$ABS_RPATHS" ;;
      esac
    done < <(list_rpaths "$bin")
  done < <(list_binaries)

  if [ ! -s "$ABS_RPATHS" ]; then
    pass "no absolute library search paths (rpath/runpath)"
  else
    # Grouped by path, like the dependency audit: the fix is per build step,
    # and one leaked directory is usually shared by many binaries.
    while IFS='|' read -r rp count examples; do
      fail "no binary searches '$rp'" "$count: $examples"
    done < <(sort "$ABS_RPATHS" | awk -F'\t' '
      { n[$1]++; if (n[$1] <= 3) ex[$1] = ex[$1] (ex[$1] == "" ? "" : ", ") $2 }
      END {
        for (d in n) {
          more = (n[d] > 3) ? sprintf(", +%d more", n[d] - 3) : ""
          label = (n[d] == 1) ? "1 binary" : sprintf("%d binaries", n[d])
          printf "%s|%s|%s%s\n", d, label, ex[d], more
        }
      }' | sort)
  fi
  rm -f "$ABS_RPATHS"
fi

# ---------------------------------------------------------------------------
# Minimum macOS. The package is named after the oldest macOS it supports
# ("macos15"), and every binary in it must ask for no newer one: macOS will not
# start a program stamped with a newer minimum, and a library stamped newer was
# built against a newer system, so it may need functions an older one lacks.
# Each component takes its stamp from its own build settings, the build
# machine's version when it has none (cmake/macos_deployment_target.cmake), so
# one missed component shows up here rather than on a user's older Mac.
# ---------------------------------------------------------------------------
if [ "$(uname -s)" = "Darwin" ]; then
  section "Minimum macOS"
  PKG_MACOS="$(basename "$ROOT" | sed -n 's/.*-macos\([0-9][0-9]*\)-.*/\1/p')"
  if [ -z "$PKG_MACOS" ]; then
    skip "binaries ask for macOS <= the package's" "no macos<N> in the package name"
  else
    MINOS_BAD="$(mktemp)"
    CHECKED=0
    while IFS= read -r bin; do
      [ -n "$bin" ] || continue
      # LC_BUILD_VERSION gives "minos X"; binaries built before it was
      # introduced carry LC_VERSION_MIN_MACOSX's "version X" instead.
      minos="$(otool -l "$bin" 2>/dev/null | awk '
        $1 == "cmd" { cmd = $2 }
        cmd == "LC_BUILD_VERSION"      && $1 == "minos"   { print $2; exit }
        cmd == "LC_VERSION_MIN_MACOSX" && $1 == "version" { print $2; exit }')"
      [ -n "$minos" ] || continue
      CHECKED=$((CHECKED + 1))
      # The target is always <N>.0, so anything that sorts after it is newer:
      # a library stamped 26.7 in a "macos26" package fails on 26.0 to 26.6.
      if [ "$minos" != "$PKG_MACOS.0" ] \
         && [ "$(printf '%s\n%s\n' "$minos" "$PKG_MACOS.0" | sort -V | tail -1)" = "$minos" ]; then
        printf '%s\t%s\n' "${bin#$ROOT/}" "$minos" >> "$MINOS_BAD"
      fi
    done < <(list_binaries)

    if [ "$CHECKED" -eq 0 ]; then
      fail "binaries ask for macOS <= $PKG_MACOS.0" "found no Mach-O files under $ROOT"
    elif [ ! -s "$MINOS_BAD" ]; then
      pass "all $CHECKED binaries ask for macOS $PKG_MACOS.0 or older"
    else
      # Grouped by version: a component built without the target usually
      # leaves many files with its build machine's version.
      while IFS='|' read -r ver label examples; do
        fail "binaries ask for macOS <= $PKG_MACOS.0: $label ask for $ver" "$examples"
      done < <(sort -k2 "$MINOS_BAD" | awk -F'\t' '
        { n[$2]++; if (n[$2] <= 3) ex[$2] = ex[$2] (ex[$2] == "" ? "" : ", ") $1 }
        END {
          for (v in n) {
            more = (n[v] > 3) ? sprintf(", +%d more", n[v] - 3) : ""
            label = (n[v] == 1) ? "1 binary" : sprintf("%d binaries", n[v])
            printf "%s|%s|%s%s\n", v, label, ex[v], more
          }
        }' | sort)
    fi
    rm -f "$MINOS_BAD"
  fi
fi

# ---------------------------------------------------------------------------
# Code signatures, for a signed macOS package (EXPECT_TEAM_ID set).
#
# Everything but object files must be signed by the expected team with the
# hardened runtime: under it, a binary only loads libraries signed by its own
# team, so one file signed differently breaks whatever loads it. Gatekeeper is
# asked about each of them too. Its verdict needs Apple's notarization record,
# which it looks up online, so this is what proves notarization covered them.
# ---------------------------------------------------------------------------
EXPECT_TEAM_ID="${EXPECT_TEAM_ID:-}"
if [ -n "$EXPECT_TEAM_ID" ]; then
  section "Code signatures"
  if [ "$(uname -s)" != "Darwin" ]; then
    skip "binaries signed by team $EXPECT_TEAM_ID" "signatures are only checked on macOS"
  else
    SIG_BAD="$(mktemp)"
    SIGNED=0
    while IFS= read -r bin; do
      [ -n "$bin" ] || continue
      # Object files cannot be signed, and the notary service does not ask
      # for them to be.
      case "$(file -b "$bin")" in *object*) continue ;; esac
      SIGNED=$((SIGNED + 1))
      rel="${bin#$ROOT/}"
      if ! codesign --verify --strict "$bin" 2>/dev/null; then
        printf '%s\tinvalid signature\n' "$rel" >> "$SIG_BAD"; continue
      fi
      info="$(codesign -dv "$bin" 2>&1)"
      team="$(printf '%s\n' "$info" | sed -n 's/^TeamIdentifier=//p')"
      if [ "$team" != "$EXPECT_TEAM_ID" ]; then
        printf '%s\tTeam ID %s\n' "$rel" "${team:-none}" >> "$SIG_BAD"; continue
      fi
      if ! printf '%s\n' "$info" | grep -Eq '^CodeDirectory .*flags=0x[0-9a-f]+\([^)]*runtime'; then
        printf '%s\tno hardened runtime\n' "$rel" >> "$SIG_BAD"; continue
      fi
      # Gatekeeper's verdict needs Apple's notarization record, looked up
      # online, so this is what proves notarization covered every file.
      # `--type execute` assesses app bundles only and rejects every
      # command-line binary ("does not seem to be an app"); `--type open` with
      # the primary-signature context assesses the file's own signature.
      GK="$(spctl --assess --type open --context context:primary-signature -vv "$bin" 2>&1 || true)"
      if ! printf '%s\n' "$GK" | grep -q ': accepted' \
         || ! printf '%s\n' "$GK" | grep -qx 'source=Notarized Developer ID'; then
        printf '%s\tnot accepted by Gatekeeper as notarized\n' "$rel" >> "$SIG_BAD"
      fi
    done < <(list_binaries)

    if [ "$SIGNED" -eq 0 ]; then
      fail "binaries signed by team $EXPECT_TEAM_ID" "found no Mach-O files under $ROOT"
    elif [ ! -s "$SIG_BAD" ]; then
      pass "all $SIGNED binaries signed by team $EXPECT_TEAM_ID, hardened runtime, notarized"
    else
      # Grouped by problem: an unsigned build step usually leaves many files.
      while IFS='|' read -r problem count examples; do
        fail "binaries signed by team $EXPECT_TEAM_ID: $problem" "$count: $examples"
      done < <(sort "$SIG_BAD" | awk -F'\t' '
        { n[$2]++; if (n[$2] <= 3) ex[$2] = ex[$2] (ex[$2] == "" ? "" : ", ") $1 }
        END {
          for (p in n) {
            more = (n[p] > 3) ? sprintf(", +%d more", n[p] - 3) : ""
            label = (n[p] == 1) ? "1 binary" : sprintf("%d binaries", n[p])
            printf "%s|%s|%s%s\n", p, label, ex[p], more
          }
        }' | sort)
    fi
    rm -f "$SIG_BAD"
  fi
fi

# ---------------------------------------------------------------------------
# Authenticode signatures, for a signed Windows package (EXPECT_WINDOWS_PUBLISHER
# set).
#
# Windows checks a signature against the machine's trusted roots, so "Valid"
# here, on a machine that never signed anything, is what a user's machine will
# say too. A test profile's signatures chain to an untrusted root and fail: a
# test-signed package is never publishable.
# ---------------------------------------------------------------------------
EXPECT_WINDOWS_PUBLISHER="${EXPECT_WINDOWS_PUBLISHER:-}"
if [ -n "$EXPECT_WINDOWS_PUBLISHER" ]; then
  section "Authenticode signatures"
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*)
      PS1="$(mktemp --suffix=.ps1)"
      SIG_LIST="$(mktemp)"
      # One line per PE file: path, status, signer CN, timestamped (1/0).
      cat > "$PS1" <<'PS'
param([string]$Root)
$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path $Root).Path
Get-ChildItem $Root -Recurse -File -Include *.exe,*.dll,*.pyd | Where-Object { -not $_.LinkType } | ForEach-Object {
  $s = Get-AuthenticodeSignature $_.FullName
  $cn = if ($s.SignerCertificate) { $s.SignerCertificate.GetNameInfo('SimpleName', $false) } else { '' }
  $ts = if ($s.TimeStamperCertificate) { 1 } else { 0 }
  "{0}`t{1}`t{2}`t{3}" -f $_.FullName.Substring($Root.Length + 1).Replace('\', '/'), $s.Status, $cn, $ts
}
PS
      if ! powershell -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$PS1")" \
             -Root "$(cygpath -w "$ROOT")" | tr -d '\r' > "$SIG_LIST"; then
        fail "PE files signed by $EXPECT_WINDOWS_PUBLISHER" "listing the signatures failed"
      else
        TOTAL=$(grep -c . "$SIG_LIST" || true)
        OURS=$(awk -F'\t' -v p="$EXPECT_WINDOWS_PUBLISHER" '$3 == p' "$SIG_LIST" | grep -c . || true)
        SIG_BAD="$(mktemp)"
        awk -F'\t' -v p="$EXPECT_WINDOWS_PUBLISHER" '
          $2 != "Valid"                       { printf "%s\tstatus %s (%s)\n", $1, $2, ($3 == "" ? "unsigned" : $3); next }
          $3 != p && $3 !~ /^Microsoft /      { printf "%s\tsigned by %s\n", $1, $3; next }
          $3 == p && $4 != 1                  { printf "%s\tno timestamp\n", $1 }
        ' "$SIG_LIST" > "$SIG_BAD"
        if [ "$TOTAL" -eq 0 ]; then
          fail "PE files signed by $EXPECT_WINDOWS_PUBLISHER" "found no .exe, .dll or .pyd under $ROOT"
        elif [ ! -s "$SIG_BAD" ] && [ "$OURS" -eq 0 ]; then
          fail "PE files signed by $EXPECT_WINDOWS_PUBLISHER" "none of the $TOTAL PE files is"
        elif [ ! -s "$SIG_BAD" ]; then
          pass "all $TOTAL PE files validly signed and timestamped ($OURS by $EXPECT_WINDOWS_PUBLISHER, $((TOTAL - OURS)) by Microsoft)"
        else
          # Grouped by problem: an unsigned build step usually leaves many files.
          while IFS='|' read -r problem count examples; do
            fail "PE files signed by $EXPECT_WINDOWS_PUBLISHER: $problem" "$count: $examples"
          done < <(sort "$SIG_BAD" | awk -F'\t' '
            { n[$2]++; if (n[$2] <= 3) ex[$2] = ex[$2] (ex[$2] == "" ? "" : ", ") $1 }
            END {
              for (p in n) {
                more = (n[p] > 3) ? sprintf(", +%d more", n[p] - 3) : ""
                label = (n[p] == 1) ? "1 file" : sprintf("%d files", n[p])
                printf "%s|%s|%s%s\n", p, label, ex[p], more
              }
            }' | sort)
        fi
        rm -f "$SIG_BAD"
      fi
      rm -f "$PS1" "$SIG_LIST"
      ;;
    *)
      skip "PE files signed by $EXPECT_WINDOWS_PUBLISHER" "Authenticode signatures are only checked on Windows"
      ;;
  esac
fi

# ---------------------------------------------------------------------------
printf '\n== Summary\n'
printf '  %d passed, %d failed, %d skipped\n' "$PASS" "$FAIL" "$SKIP"
if [ "$FAIL" -gt 0 ]; then
  printf '\nFailed checks:\n'
  printf '  - %s\n' "${FAILED_NAMES[@]}"
  exit 1
fi
echo "  package OK"
