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
# Check the code signatures of an unpacked package, such as a sandbox server
# package signed by sign-macos.yml or sign-windows.yml.
#
#   scripts/check_package_signatures.sh <package root>
#
# Environment (give the one for the platform this runs on):
#   EXPECT_TEAM_ID            macOS: every Mach-O file (object files aside) is
#                             signed by this team, with the hardened runtime,
#                             and Gatekeeper accepts it as notarized
#   EXPECT_WINDOWS_PUBLISHER  Windows: every .exe and .dll carries a valid
#                             signature from this publisher, timestamped, or
#                             one from Microsoft (the Visual C++ runtime)
#
# The same rules as the "Code signatures" and "Authenticode signatures"
# sections of verify_package.sh, which checks the shell packages. A signature
# is checked against this machine's trust, so "valid" here is what a user's
# machine will say. Gatekeeper looks the notarization record up online.

set -euo pipefail

ROOT="${1:-}"
[ -n "$ROOT" ] && [ -d "$ROOT" ] || { echo "usage: $0 <package root>" >&2; exit 2; }
ROOT="$(cd "$ROOT" && pwd)"
EXPECT_TEAM_ID="${EXPECT_TEAM_ID:-}"
EXPECT_WINDOWS_PUBLISHER="${EXPECT_WINDOWS_PUBLISHER:-}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
BAD="$WORK/bad"
: > "$BAD"

# Prints the problems grouped, a few files each, and fails when there are any.
report() {
  local what="$1" total="$2" detail="${3:-}"
  if [ ! -s "$BAD" ]; then
    echo "OK: all $total $what${detail:+ ($detail)}"
    return 0
  fi
  echo "FAIL: $(wc -l < "$BAD" | tr -d ' ') of $total files are not $what:" >&2
  sort "$BAD" | awk -F'\t' '
    { n[$2]++; if (n[$2] <= 3) ex[$2] = ex[$2] (ex[$2] == "" ? "" : ", ") $1 }
    END { for (p in n) printf "  %s: %d (%s%s)\n", p, n[p], ex[p], (n[p] > 3 ? ", ..." : "") }' >&2
  return 1
}

case "$(uname -s)" in
  Darwin)
    [ -n "$EXPECT_TEAM_ID" ] || { echo "EXPECT_TEAM_ID is required on macOS" >&2; exit 2; }
    TOTAL=0
    while IFS= read -r f; do
      TOTAL=$((TOTAL + 1))
      rel="${f#"$ROOT"/}"
      if ! codesign --verify --strict "$f" 2>/dev/null; then
        printf '%s\tinvalid signature\n' "$rel" >> "$BAD"; continue
      fi
      info="$(codesign -dv "$f" 2>&1)"
      team="$(printf '%s\n' "$info" | sed -n 's/^TeamIdentifier=//p')"
      if [ "$team" != "$EXPECT_TEAM_ID" ]; then
        printf '%s\tTeam ID %s\n' "$rel" "${team:-none}" >> "$BAD"; continue
      fi
      if ! printf '%s\n' "$info" | grep -Eq '^CodeDirectory .*flags=0x[0-9a-f]+\([^)]*runtime'; then
        printf '%s\tno hardened runtime\n' "$rel" >> "$BAD"; continue
      fi
      # `--type open` with the primary-signature context: `--type execute`
      # assesses app bundles only and rejects every command-line binary.
      gk="$(spctl --assess --type open --context context:primary-signature -vv "$f" 2>&1 || true)"
      if ! printf '%s\n' "$gk" | grep -q ': accepted' \
         || ! printf '%s\n' "$gk" | grep -qx 'source=Notarized Developer ID'; then
        printf '%s\tnot accepted by Gatekeeper as notarized\n' "$rel" >> "$BAD"
      fi
    done < <(find "$ROOT" -type f -print0 | xargs -0 file 2>/dev/null \
               | grep 'Mach-O' | grep -v 'Mach-O[^:]* object' | sed 's/:[[:space:]].*//' | sort)
    [ "$TOTAL" -gt 0 ] || { echo "FAIL: no Mach-O files under $ROOT" >&2; exit 1; }
    report "Mach-O files signed by team $EXPECT_TEAM_ID, hardened runtime, notarized" "$TOTAL"
    ;;

  MINGW*|MSYS*|CYGWIN*)
    [ -n "$EXPECT_WINDOWS_PUBLISHER" ] || { echo "EXPECT_WINDOWS_PUBLISHER is required on Windows" >&2; exit 2; }
    # One line per PE file: path, status, signer CN, timestamped (1/0).
    cat > "$WORK/list.ps1" <<'PS'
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
    powershell -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$WORK/list.ps1")" \
      -Root "$(cygpath -w "$ROOT")" | tr -d '\r' > "$WORK/list"
    TOTAL=$(grep -c . "$WORK/list" || true)
    [ "$TOTAL" -gt 0 ] || { echo "FAIL: no .exe or .dll under $ROOT" >&2; exit 1; }
    OURS=$(awk -F'\t' -v p="$EXPECT_WINDOWS_PUBLISHER" '$3 == p' "$WORK/list" | grep -c . || true)
    awk -F'\t' -v p="$EXPECT_WINDOWS_PUBLISHER" '
      $2 != "Valid"                  { printf "%s\tstatus %s (%s)\n", $1, $2, ($3 == "" ? "unsigned" : $3); next }
      $3 != p && $3 !~ /^Microsoft / { printf "%s\tsigned by %s\n", $1, $3; next }
      $3 == p && $4 != 1             { printf "%s\tno timestamp\n", $1 }
    ' "$WORK/list" > "$BAD"
    if [ ! -s "$BAD" ] && [ "$OURS" -eq 0 ]; then
      echo "FAIL: none of the $TOTAL PE files is signed by $EXPECT_WINDOWS_PUBLISHER" >&2
      exit 1
    fi
    report "PE files validly signed by $EXPECT_WINDOWS_PUBLISHER or Microsoft, timestamped" "$TOTAL" \
      "$OURS by $EXPECT_WINDOWS_PUBLISHER, $((TOTAL - OURS)) by Microsoft"
    ;;

  *)
    echo "signatures are only checked on macOS and Windows" >&2
    exit 2
    ;;
esac
