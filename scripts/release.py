#!/usr/bin/env python3
# Copyright (c) 2026, MariaDB plc.
#
# The deterministic half of the /release command (.claude/commands/release.md):
# every check the release procedure makes against GitHub, and the waiting it
# does on workflow runs. The procedure itself -- what to do with each answer --
# lives in the command.
#
# Subcommands:
#   preflight            Versions on both repos, the last release, the
#                        release/candidate branches and the sandbox server
#                        builds, with the decision each one leads to, and
#                        the lsp-server pin against lsp-server's main. A
#                        published server built with packaging files that
#                        have changed since is reported as "refresh", as is
#                        one named with --refresh SERIES.
#   build-sandboxes      Starts, on main and signed, the sandbox server builds
#                        preflight says the next release needs (new, pending,
#                        outdated or --refresh series without a usable build),
#                        and nothing else; --dry-run only lists them. Lets them
#                        be built ahead of a release, which then reuses them.
#   series               The supported server series and the tag of each, the
#                        ones a release ships sandbox servers for; --json for
#                        server-matrix.yml, which tests against each one.
#   shell-bump-pr V      Opens the PR that sets MYSQL_VERSION on main to V (or
#                        finds the one already open).
#   lsp-pin-pr SHA       Opens the PR that moves main's src/lsp-server pin to
#                        an lsp-server commit (or finds the one already open).
#   push-rc REPO SHA     Fast-forwards release/candidate. Starts no build:
#                        MariaDB-Shell-Release only runs when started by hand.
#   start-build          Starts MariaDB-Shell-Release on the shell's
#                        release/candidate with the macOS and Windows packages
#                        signed, and
#                        prints the run it started.
#   find-run             Waits for a workflow run matching some filters to
#                        appear, and prints its id.
#   approve-build RUN_ID Approves the release-build environment review that
#                        holds a MariaDB-Shell-Release run, once the run is
#                        waiting for it.
#   watch RUN_ID         Polls a run until it finishes, reporting every job as
#                        it starts and ends, and stops at the first failed job.
#                        With --approve, also approves each release-build
#                        review the run reaches (a signed build has a second
#                        one, for signing, once the builds finish).
#   tag-sources V        Tags, in mariadb-shell-plugins and lsp-server, the
#                        commits a build bundled, as mariadb-shell-vV: the
#                        release notes point at those tags for the source.
#
# Needs git and the GitHub CLI (gh), logged in with access to both repos.

import argparse
import base64
import datetime
import json
import re
import subprocess
import sys
import textwrap
import time
import urllib.request

import update_lsp_server  # this directory: the vcpkg manifest check

SHELL_REPO = "mariadb-corporation/mariadb-shell"
PLUGINS_REPO = "mariadb-corporation/mariadb-shell-plugins"
LSP_REPO = "mariadb-corporation/lsp-server"
LSP_SUBMODULE = "src/lsp-server"
SERVER_SOURCE_REPO = "https://github.com/MariaDB/server"
# The Galera library in the Linux sandbox server packages: the Linux builder
# pins one release of MariaDB's fork (GALERA_TAG and GALERA_COMMIT), shared by
# every series. Preflight compares the pin with the fork's newest release.
GALERA_REPO = "MariaDB/galera"
GALERA_PIN_FILE = "docker/linux-rocky9-server.Dockerfile"
RC_BRANCH = "release/candidate"

# Files whose change cannot affect a build: when a pin move only brings in
# changes to these, its PR skips CI ([bypass-ci]).
LSP_NON_BUILD_FILES = re.compile(r"(^|/)(LICENSE[^/]*|[^/]*\.md)$")
# The compare API lists at most this many files; a longer list is incomplete.
COMPARE_FILES_LIMIT = 300

# Kept in step with MARIADB_RELEASES_API, OLDEST_SERIES, PRERELEASE_NAMES,
# SERVER_TAG_PATTERN, RUN_SEARCH_LIMIT, EXPECTED_PLATFORMS, choose_series() and
# classify_series() in the plugins repo's tools/update_version/update_version.py:
# this decides which sandbox servers to build, that script decides what the
# index says about them, and the two have to agree on the series, the tags, each
# series' status and the runs. Only this side detects outdated packaging: for
# every series preflight reports as "refresh", the release passes
# --refresh <series> to update_version.py, which then reports it as "refresh" too.
#
# The series to ship come from MariaDB's release API: every Stable LTS series not
# past its end of life, from OLDEST_SERIES on, the newest Stable rolling series,
# and the newest Preview or RC series newer than those, with that maturity.
MARIADB_RELEASES_API = "https://downloads.mariadb.org/rest-api/mariadb/"
# The oldest series the shell supports.
OLDEST_SERIES = (11, 4)
# A point release whose name carries one of these is not GA.
PRERELEASE_NAMES = ("Preview", "RC", "Alpha", "Beta")
SERVER_TAG_PATTERN = re.compile(r"^mariadb-(\d+)\.(\d+)\.(\d+)$")
RUN_SEARCH_LIMIT = 50
EXPECTED_PLATFORMS = ("darwin-arm64", "darwin-x64", "linux-arm64", "linux-x64", "win32-arm64", "win32-x64")
SERVER_INDEX_FILE = "dba_plugin/dba_core/lib/sandbox_server_versions.json"
SERVER_CHECKSUMS_ASSET = "SERVER_SHA256SUMS"

# The files of this repo that decide what goes into a sandbox server package:
# the build workflows, the Linux builder and the scripts they run. A published
# server whose packages were built while any of these differed from main is
# outdated: rebuilding the same version with today's recipe gives different
# packages (2026-11: the version that started shipping its own OpenSSL). Keep
# the list current when a file is added to, or dropped from, the packaging.
# The signing is part of it: the macOS and Windows packages are signed.
SANDBOX_PACKAGING_FILES = (
    ".github/workflows/sandbox-server.yml",
    ".github/workflows/sandbox-server-rocky-linux.yml",
    ".github/workflows/sign-macos.yml",
    ".github/workflows/sign-windows.yml",
    "scripts/sign_macos_package.sh",
    "docker/linux-rocky9-server.Dockerfile",
    "docker/entrypoint-sandbox-server.sh",
    "scripts/prune_sandbox_server.sh",
    "scripts/check_sandbox_server_deps.sh",
    "scripts/sbom.py",
    "cmake/macos_deployment_target.cmake",
)

# A row of publish-release.yml's "Sandbox server packages" table in the release
# notes: | 13.2 (RC) | `mariadb-13.2.1` | `e0802cd` | `<package>` |, or, in
# releases published before the table was per series, | 13.x | ... |.
SERVER_NOTES_ROW = re.compile(r"^\|\s*\d+\.(?:x|\d+)(?:\s*\([A-Za-z]+\))?\s*\|\s*`(mariadb-[0-9.]+)`\s*\|"
                              r"\s*`([0-9a-f]{7,40})`\s*\|")

# Workflow display names, for reporting: a run number is always printed with
# the name of the workflow it belongs to.
SANDBOX_WORKFLOW_NAME = "MariaDB-Sandbox-Server"

BUILD_WORKFLOW = "shell-release.yml"
BUILD_WORKFLOW_NAME = "MariaDB-Shell-Release"
# The environment of shell-release.yml's first job, and of its sign-macos and
# sign-windows approval jobs, which wait in it together after the builds. Its
# required reviewers hold the run at each of them until one approves it.
BUILD_ENVIRONMENT = "release-build"

SHELL_VERSION_PATTERN = re.compile(r"^(\d{2})\.(\d{1,2})\.(\d+)$")


def run(command, check=True, stdin=None):
    try:
        result = subprocess.run(command, capture_output=True, text=True, input=stdin)
    except FileNotFoundError:
        raise SystemExit(f"'{command[0]}' is needed but was not found.")
    if check and result.returncode != 0:
        raise SystemExit(f"{' '.join(command)} failed:\n{result.stderr.strip()}")
    return result


def gh(*args, check=True):
    return run(["gh", *args], check=check).stdout


# gh's answers that mean "it does not exist", as opposed to "the call failed".
GH_RELEASE_MISSING = re.compile(r"^release not found$", re.MULTILINE)
GH_ASSET_MISSING = re.compile(r"^no assets match the file pattern$", re.MULTILINE)
GH_CONTENT_MISSING = re.compile(r"^gh: Not Found \(HTTP 404\)$", re.MULTILINE)

LOOKUP_ATTEMPTS = 4
LOOKUP_BACKOFF = 5  # seconds, doubled after each failed attempt


def gh_lookup(*args, missing):
    """gh's stdout, or None when its stderr matches `missing`: GitHub answered
    that the thing does not exist.

    Any other failure (a reset connection, a timeout, a 5xx, a rate limit) is
    retried, and exits once the attempts are used up. It must never read as
    "missing": the callers decide sandbox server rebuilds from the answer, and
    a dropped connection taken for an absent file or an unpublished release
    made preflight report packages as outdated that were not."""
    delay = LOOKUP_BACKOFF
    for attempt in range(1, LOOKUP_ATTEMPTS + 1):
        result = run(["gh", *args], check=False)
        if result.returncode == 0:
            return result.stdout
        error = result.stderr.strip()
        if missing.search(error):
            return None
        if attempt == LOOKUP_ATTEMPTS:
            raise SystemExit(f"gh {' '.join(args)} failed {LOOKUP_ATTEMPTS} times, last with:\n{error}")
        print(f"[{stamp()}] gh {' '.join(args)} failed, retrying in {delay}s: {error.splitlines()[-1] if error else ''}",
              file=sys.stderr, flush=True)
        time.sleep(delay)
        delay *= 2


def gh_json(*args):
    return json.loads(gh(*args))


def now_utc():
    return datetime.datetime.now(datetime.timezone.utc)


def stamp():
    return now_utc().strftime("%H:%M:%S")


def parse_time(value):
    return datetime.datetime.fromisoformat(value.replace("Z", "+00:00"))


# ---------------------------------------------------------------------------
# Versions
# ---------------------------------------------------------------------------

def version_tuple(version):
    match = SHELL_VERSION_PATTERN.match(version)
    return tuple(int(part) for part in match.groups()) if match else None


def raw_file(repo, path, ref):
    return gh("api", f"repos/{repo}/contents/{path}?ref={ref}", "-H", "Accept: application/vnd.github.raw")


def shell_version(ref):
    """The shell version on a ref, derived the way publish-release derives it."""
    raw = raw_file(SHELL_REPO, "MYSQL_VERSION", ref)
    fields = {}
    for key in ("MAJOR", "MINOR", "PATCH", "EXTRA"):
        match = re.search(rf"^MYSQL_VERSION_{key}=(.*)$", raw, re.MULTILINE)
        fields[key] = match.group(1).strip() if match else ""
    return f"{fields['MAJOR']}.{fields['MINOR']}.{fields['PATCH']}{fields['EXTRA']}"


def plugins_version(ref):
    match = re.search(r"^VERSION\s*=\s*(\S+)", raw_file(PLUGINS_REPO, "VERSION", ref), re.MULTILINE)
    return match.group(1) if match else None


def last_release():
    """The newest published release (prereleases count, drafts do not)."""
    releases = gh_json(
        "release", "list", "-R", SHELL_REPO, "--exclude-drafts", "--limit", "50",
        "--json", "tagName,isPrerelease,publishedAt",
    )
    best = None
    for release in releases:
        version = version_tuple(release["tagName"].lstrip("v"))
        if version and (best is None or version > best[0]):
            best = (version, release)
    if best is None:
        return None
    release = best[1]
    return {
        "tag": release["tagName"],
        "version": release["tagName"].lstrip("v"),
        "prerelease": release["isPrerelease"],
        "published_at": release["publishedAt"],
    }


def expected_next_version(last, today):
    """yy.mm.p: p counts the releases of the month, from 0.

    The month is written the way MYSQL_VERSION_MINOR and every release tag so
    far write it, without a leading zero (26.9.5, 26.10.0).
    """
    yy, mm = today.year % 100, today.month
    if last is not None:
        last_yy, last_mm, last_p = version_tuple(last["version"])
        if (last_yy, last_mm) == (yy, mm):
            return f"{yy}.{mm}.{last_p + 1}"
    return f"{yy}.{mm}.0"


def check_shell_version(main_version, last, today):
    """Decides whether main's version can be this release's version.

    Being newer than the last release is not enough: the version also has to
    be in the current month. 26.10.3 on main is newer than a released 26.10.2,
    but on 2026-11-01 the release is 26.11.0 and main still needs a bump.

    Returns release_version, the version this release goes out as: main's when
    it is bumped, expected_next when it is not.
    """
    notes = []
    expected = expected_next_version(last, today)
    main = version_tuple(main_version)
    if main is None:
        return {"bumped": False, "expected_next": expected, "release_version": expected,
                "notes": [f"main's version '{main_version}' is not yy.mm.p"]}

    last_version = version_tuple(last["version"]) if last else None
    current_month = (today.year % 100, today.month)
    if last_version is not None and main <= last_version:
        bumped = False
        notes.append(f"main's {main_version} is not newer than the last release {last['version']}")
    elif main[:2] < current_month:
        bumped = False
        notes.append(f"main's {main_version} is newer than the last release, but from an earlier month "
                     f"than today's {today.isoformat()}")
    else:
        bumped = True
        if main_version != expected:
            # Newer and not from a past month, but not the version this
            # procedure would have picked: a skipped patch number, or a month
            # still to come.
            notes.append(f"newer than the last release, but the next version by yy.mm.p would be {expected}")
    return {"bumped": bumped, "expected_next": expected,
            "release_version": main_version if bumped else expected, "notes": notes}


# ---------------------------------------------------------------------------
# Branches
# ---------------------------------------------------------------------------

def branch_sha(repo, branch):
    return gh("api", f"repos/{repo}/git/ref/heads/{branch}", "--jq", ".object.sha").strip()


PR_NUMBER_PATTERN = re.compile(r"\(#(\d+)\)\s*$")


def rc_state(repo):
    """Where release/candidate stands against main: identical, behind (can be
    fast-forwarded to main) or diverged/ahead (cannot), and the commits on
    main that release/candidate does not have, oldest first."""
    main_sha = branch_sha(repo, "main")
    rc_sha = branch_sha(repo, RC_BRANCH)
    # compare/BASE...HEAD: status is HEAD relative to BASE, so "ahead" means
    # main is ahead of release/candidate -- a fast-forward.
    compare = gh_json("api", f"repos/{repo}/compare/{rc_sha}...{main_sha}")
    status = compare["status"]
    meaning = {"identical": "identical", "ahead": "behind main (fast-forward)"}.get(status, status)
    ahead = []
    for commit in compare.get("commits", []) if status == "ahead" else []:
        subject = commit["commit"]["message"].split("\n", 1)[0]
        pr = PR_NUMBER_PATTERN.search(subject)
        ahead.append({"sha": commit["sha"], "subject": subject, "pr": int(pr.group(1)) if pr else None})
    return {"main_sha": main_sha, "rc_sha": rc_sha, "rc_vs_main": meaning,
            "can_fast_forward": status in ("identical", "ahead"),
            # The compare API lists at most 250 commits; ahead_by is the count.
            "ahead_by": compare.get("ahead_by", 0) if status == "ahead" else 0,
            "ahead_commits": ahead}


# ---------------------------------------------------------------------------
# lsp-server pin
# ---------------------------------------------------------------------------

def lsp_pin(shell_ref):
    """The lsp-server commit the shell pins at a ref: the submodule entry's sha."""
    return gh("api", f"repos/{SHELL_REPO}/contents/{LSP_SUBMODULE}?ref={shell_ref}", "--jq", ".sha").strip()


def repo_reader(repo, ref):
    """read(path): a file's text in a repo at a ref, or None when it has none."""
    def read(path):
        return gh_lookup("api", f"repos/{repo}/contents/{path}?ref={ref}",
                         "-H", "Accept: application/vnd.github.raw", missing=GH_CONTENT_MISSING)
    return read


def lsp_vcpkg_mismatches(shell_sha, lsp_sha):
    """How lsp-server's vcpkg.json at lsp_sha differs from the shell's at
    shell_sha in the ways the shell's configure refuses (cmake/lsp_server.cmake)."""
    read_ours, read_theirs = repo_reader(SHELL_REPO, shell_sha), repo_reader(LSP_REPO, lsp_sha)
    ours, theirs = read_ours("vcpkg.json"), read_theirs("vcpkg.json")
    if ours is None or theirs is None:
        return []
    return update_lsp_server.manifest_mismatches(json.loads(ours), read_ours, json.loads(theirs), read_theirs)


def lsp_move(pin, target, shell_sha):
    """What moving the pin from `pin` to `target` brings in.

    status is the compare API's, of target against pin: "ahead" when target
    has commits the pin lacks (a fast-forward), "diverged" when both have some
    (expected when the pin is the head of an lsp-server pull request that was
    since squash-merged), "behind" when target is older than the pin. commits
    are those target has and the pin lacks, oldest first; files the paths they
    change. non_build is true when every one of those files is a LICENSE or
    Markdown file, so the PR can skip CI."""
    if pin == target:
        return {"status": "identical", "ahead_by": 0, "commits": [], "files": [],
                "non_build": False, "vcpkg_mismatches": []}
    compare = gh_json("api", f"repos/{LSP_REPO}/compare/{pin}...{target}")
    commits = [{"sha": c["sha"], "subject": c["commit"]["message"].split("\n", 1)[0]}
               for c in compare.get("commits", [])]
    files = [f["filename"] for f in compare.get("files", [])]
    return {
        "status": compare["status"],
        "ahead_by": compare.get("ahead_by", 0),
        "commits": commits,
        "files": files,
        "non_build": (0 < len(files) < COMPARE_FILES_LIMIT
                      and all(LSP_NON_BUILD_FILES.search(f) for f in files)),
        "vcpkg_mismatches": lsp_vcpkg_mismatches(shell_sha, target),
    }


def lsp_pin_state(shell_sha):
    """The shell's pin at shell_sha against lsp-server's main."""
    pin = lsp_pin(shell_sha)
    main_sha = branch_sha(LSP_REPO, "main")
    state = {"pin": pin, "main_sha": main_sha}
    state.update(lsp_move(pin, main_sha, shell_sha))
    return state


LSP_PR_REF = re.compile(r"(?<![\w/])#(\d+)\b")
BYPASS_CI_TAG = re.compile(r"\s*\[bypass-ci\]\s*", re.IGNORECASE)


def lsp_subject(subject):
    """An lsp-server commit subject as the shell repo quotes it: every #N
    pointed at lsp-server's pull request (written bare, GitHub links it to
    the shell's), and no [bypass-ci], which belongs in a PR title only."""
    subject = BYPASS_CI_TAG.sub(" ", subject).strip()
    return LSP_PR_REF.sub(lambda m: f"{LSP_REPO}#{m.group(1)}", subject)



# ---------------------------------------------------------------------------
# Sandbox servers
# ---------------------------------------------------------------------------

def server_tag_versions():
    """The versions, as tuples, that have a mariadb-X.Y.Z tag in MariaDB/server."""
    output = run(["git", "ls-remote", "--tags", "--refs", SERVER_SOURCE_REPO, "mariadb-*"]).stdout
    versions = set()
    for line in output.splitlines():
        match = SERVER_TAG_PATTERN.match(line.rpartition("refs/tags/")[2])
        if match is not None:
            versions.add(tuple(int(part) for part in match.groups()))
    return versions


def fetch_json(url):
    with urllib.request.urlopen(url, timeout=60) as response:
        return json.load(response)


def release_maturity(name):
    """The maturity a point release's name gives ("MariaDB Server 13.2.1 RC"
    gives "RC"), or None for a GA release."""
    words = (name or "").split()
    return next((word for word in PRERELEASE_NAMES if word in words), None)


def series_key(series):
    return tuple(int(part) for part in series.split("."))


def choose_series(major_releases, series_releases, tagged, today):
    """The series to ship and the release of each, as update_version.py
    decides them: a list of {"series", "tag", "maturity"} in version order,
    "maturity" None for a GA release, else MariaDB's word ("Preview", "RC").

    major_releases is the release API's major_releases list, series_releases a
    function from a series ("11.4") to the API's releases of it, tagged the
    versions (tuples) that have a mariadb-X.Y.Z tag. The Stable LTS series not
    past end of life from OLDEST_SERIES on, the newest Stable rolling series and
    the newest Preview or RC series newer than those, each with its newest
    tagged release of that maturity. A series with no such release is left
    out."""
    def newest_release(series, prerelease):
        found = []
        for version, info in series_releases(series).items():
            parts = series_key(version)
            maturity = release_maturity(info.get("release_name"))
            if parts in tagged and (maturity is not None) == prerelease:
                found.append((parts, maturity))
        return max(found, default=None)

    supported = [r for r in major_releases if series_key(r["release_id"]) >= OLDEST_SERIES]
    chosen = []
    for r in supported:
        eol = r.get("release_eol_date")
        if (r.get("release_support_type") == "Long Term Support" and r.get("release_status") == "Stable"
                and (not eol or datetime.date.fromisoformat(eol) >= today)):
            chosen.append(r["release_id"])
    rolling = [r["release_id"] for r in supported
               if r.get("release_support_type") == "Rolling" and r.get("release_status") == "Stable"]
    if rolling:
        chosen.append(max(rolling, key=series_key))

    result = []
    for series in chosen:
        release = newest_release(series, False)
        if release is not None:
            result.append({"series": series, "tag": "mariadb-{}.{}.{}".format(*release[0]), "maturity": None})

    newest_stable = max((series_key(item["series"]) for item in result), default=())
    for r in sorted(supported, key=lambda r: series_key(r["release_id"]), reverse=True):
        if r.get("release_status") not in ("Preview", "RC") or series_key(r["release_id"]) <= newest_stable:
            continue
        release = newest_release(r["release_id"], True)
        if release is not None:
            result.append({"series": r["release_id"], "tag": "mariadb-{}.{}.{}".format(*release[0]),
                           "maturity": release[1]})
            break
    return sorted(result, key=lambda item: series_key(item["series"]))


def select_series(today):
    """The series to ship, from MariaDB's release API: see choose_series()."""
    major_releases = fetch_json(MARIADB_RELEASES_API)["major_releases"]
    return choose_series(major_releases, lambda series: fetch_json(f"{MARIADB_RELEASES_API}{series}/")["releases"],
                         server_tag_versions(), today)


def galera_pin_state(main_sha):
    """The Galera release main's Linux builder pins, against the newest release
    of MariaDB's fork. status: "current", "newer" (a newer release exists, so
    ask whether to move the pin), or "unpinned" (main builds no Galera)."""
    raw = raw_file(SHELL_REPO, GALERA_PIN_FILE, main_sha)
    tag = re.search(r"^ARG GALERA_TAG=(\S+)", raw, re.MULTILINE)
    commit = re.search(r"^ARG GALERA_COMMIT=(\S+)", raw, re.MULTILINE)
    latest = gh_json("api", f"repos/{GALERA_REPO}/releases/latest")
    state = {
        "pin": tag.group(1) if tag else None,
        "pin_commit": commit.group(1) if commit else None,
        "latest": latest["tag_name"],
        "latest_published": latest["published_at"],
        "latest_commit": gh("api", f"repos/{GALERA_REPO}/commits/{latest['tag_name']}",
                            "--jq", ".sha").strip(),
    }
    if state["pin"] is None:
        state["status"] = "unpinned"
    elif state["pin"] == state["latest"]:
        state["status"] = "current"
    else:
        state["status"] = "newer"
    return state


def index_series(index):
    """{"major.minor": (version tuple, {platform key: package})}, the newest
    patch of each series in the sandbox server index."""
    series = {}
    for entry in index.get("serverVersions", []):
        name = f"{entry['major']}.{entry['minor']}"
        for patch_group in entry.get("patches", []):
            for patch, packages in patch_group.items():
                version = (entry["major"], entry["minor"], int(patch))
                if name not in series or version > series[name][0]:
                    series[name] = (version, {package["os"]: package for package in packages})
    return series


def package_release(url):
    """(release tag, package name) from an index entry's URL."""
    tag, _, name = url.partition("/releases/download/")[2].partition("/")
    return tag, name


_release_cache = {}


def release_checksums(tag):
    """None when the release is not published; otherwise {package: sha256}
    from its SERVER_SHA256SUMS, empty when it has none."""
    if tag not in _release_cache:
        is_draft = gh_lookup("release", "view", tag, "-R", SHELL_REPO, "--json", "isDraft", "--jq", ".isDraft",
                             missing=GH_RELEASE_MISSING)
        if is_draft is None or is_draft.strip() != "false":
            _release_cache[tag] = None
        else:
            sums = gh_lookup("release", "download", tag, "-R", SHELL_REPO, "-p", SERVER_CHECKSUMS_ASSET,
                             "-O", "-", missing=GH_ASSET_MISSING)
            checksums = {}
            for line in (sums or "").splitlines():
                sha256sum, _, name = line.strip().partition("  ")
                if name:
                    checksums[name.lstrip("*")] = sha256sum
            _release_cache[tag] = checksums
    return _release_cache[tag]


_release_info_cache = {}


def release_info(tag):
    """(published_at, {server tag: {build commits}}) of a published release,
    the commits from its notes' sandbox server table; (None, {}) for one that
    does not exist yet. A --refresh preflight run after step 2.3 asks about
    this release's own tag: the index already points there, and the release
    is published only in step 4."""
    if tag not in _release_info_cache:
        found = gh_lookup("release", "view", tag, "-R", SHELL_REPO, "--json", "publishedAt,body",
                          missing=GH_RELEASE_MISSING)
        info = json.loads(found) if found is not None else {}
        commits = {}
        for line in (info.get("body") or "").splitlines():
            match = SERVER_NOTES_ROW.match(line.strip())
            if match:
                commits.setdefault(match.group(1), set()).add(match.group(2))
        _release_info_cache[tag] = (info.get("publishedAt"), commits)
    return _release_info_cache[tag]


_packaging_cache = {}


def packaging_blobs(ref):
    """{path: blob sha, or None when absent} of SANDBOX_PACKAGING_FILES at ref.

    Compared by content, not by ancestry: a build made from a branch that was
    then squash-merged has the same files as main, but its commit is not an
    ancestor of main's."""
    if ref not in _packaging_cache:
        blobs = {}
        for path in SANDBOX_PACKAGING_FILES:
            # Only a 404 for the file itself means absent. An unknown ref is a
            # different 404 ("No commit found for the ref"), and fails loudly.
            sha = gh_lookup("api", f"repos/{SHELL_REPO}/contents/{path}?ref={ref}", "--jq", ".sha",
                            missing=GH_CONTENT_MISSING)
            blobs[path] = sha.strip() if sha is not None else None
        _packaging_cache[ref] = blobs
    return _packaging_cache[ref]


def packaging_changes(ref, main_sha):
    """The packaging files that differ between ref and main."""
    at_ref, at_main = packaging_blobs(ref), packaging_blobs(main_sha)
    return [path for path in SANDBOX_PACKAGING_FILES if at_ref[path] != at_main[path]]


def published_build_state(tag, packages, main_sha):
    """Whether an unchanged series' published packages were built with main's
    packaging files: ("current", None), ("outdated", reason), or ("unknown",
    reason) when a release's notes do not record the commit that built them."""
    for release in sorted({package_release(p["url"])[0] for p in packages.values()}):
        commits = release_info(release)[1].get(tag)
        if not commits:
            return "unknown", f"the notes of {release} do not record the commit that built {tag}"
        for commit in sorted(commits):
            changed = packaging_changes(commit, main_sha)
            if changed:
                return "outdated", (f"outdated: {', '.join(changed)} changed on main since {commit} "
                                    f"built the packages in {release}")
    return "current", None


def published_at(packages):
    """The latest publish time of the releases an index entry's packages are
    in."""
    times = [release_info(package_release(p["url"])[0])[0] for p in packages.values()]
    return max(t for t in times if t) if any(times) else None


def classify_series(tag_version, indexed):
    """What a series needs, from its newest tag and its index entry, as
    update_version.py decides it: unchanged, new, pending, inconsistent or
    problem, with the reason."""
    if indexed is None:
        return "new", "not in the index yet"
    version, packages = indexed
    indexed_text = "{}.{}.{}".format(*version)
    if tag_version > version:
        return "new", f"newer than the index's {indexed_text}"
    if tag_version < version:
        return "problem", f"older than the index's {indexed_text}"

    missing = [key for key in EXPECTED_PLATFORMS if key not in packages]
    if missing:
        return "inconsistent", f"the index has {indexed_text} without {', '.join(missing)}"

    unpublished, wrong = set(), []
    for key, package in sorted(packages.items()):
        tag, name = package_release(package.get("url", ""))
        published = release_checksums(tag)
        if published is None:
            unpublished.add(tag)
        elif not published:
            wrong.append(f"{key}: {tag} has no {SERVER_CHECKSUMS_ASSET}")
        elif name not in published:
            wrong.append(f"{key}: {tag} does not carry {name}")
        elif published[name] != package.get("sha256sum"):
            wrong.append(f"{key}: {tag} carries {name} under another checksum")
    if wrong:
        return "inconsistent", f"the index has {indexed_text}, but " + "; ".join(wrong)
    if unpublished:
        return "pending", f"the index has {indexed_text} in {', '.join(sorted(unpublished))}, not published yet"
    releases = sorted({package_release(p["url"])[0] for p in packages.values()})
    return "unchanged", f"the index has {indexed_text} from {', '.join(releases)} ({SERVER_CHECKSUMS_ASSET} matches)"


def sandbox_status(selected, index, main_sha, refresh=()):
    """For each series to ship (select_series()), keyed by "major.minor": its
    status against the index, and for a series that needs packages from a
    build, the run publish-release would attach or why there is none. A series
    the index has but no longer ships is reported as "dropped": update_version.py
    leaves it out of the index, and it needs nothing.

    New and pending series need a build, and so does a refreshed one: the same
    version again, because the packages published for it were built while the
    packaging files differed from main's (detected), or because it was named
    in 'refresh' (forced, for a change outside this repo, such as the Windows
    runners' OpenSSL). Otherwise an unchanged series is left alone -- no build,
    no artifacts, no index change -- however old its build is: the published
    release carries it, and release assets do not expire.

    A build is only reused when it was made with main's packaging files, since
    update_version.py and publish-release take the newest successful run of a
    tag whatever it was built from.
    """
    fields = "databaseId,displayTitle,createdAt,conclusion,status,url,headSha"
    successful = recent = None
    indexed = index_series(index)

    status = {}
    for item in selected:
        name, tag = item["series"], item["tag"]
        entry = {"tag": tag, "maturity": item["maturity"], "needs_build": False, "blocked": False}
        status[name] = entry

        tag_version = tuple(int(part) for part in tag.split("-")[1].split("."))
        series_status, reason = classify_series(tag_version, indexed.get(name))
        not_before = None
        # Same rule as update_version.py's --refresh: it turns an unchanged,
        # inconsistent or pending series into a refreshed one.
        if name in refresh and series_status in ("unchanged", "inconsistent", "pending"):
            not_before = published_at(indexed[name][1])
            series_status, reason = "refresh", f"--refresh: replacing the index's packages ({reason})"
        elif series_status == "unchanged":
            state, why = published_build_state(tag, indexed[name][1], main_sha)
            if state == "outdated":
                series_status, reason = "refresh", why
            elif state == "unknown":
                entry.update(series_status=series_status, reason=reason, note=why,
                             decision=f"unchanged: {reason} -- no build, no index change "
                                      f"(but {why}; pass --refresh {name} to rebuild it)")
                continue
        entry.update(series_status=series_status, reason=reason)
        if series_status == "unchanged":
            entry["decision"] = (f"unchanged: {reason}, built with main's packaging files "
                                 "-- no build, no index change")
            continue
        if series_status == "problem":
            entry.update(blocked=True, decision=f"problem: {reason}")
            continue
        if series_status == "inconsistent":
            entry.update(blocked=True, decision=f"INCONSISTENT: {reason} -- ask the user")
            continue

        # new, pending or refresh: the packages come from a build.
        if successful is None:
            successful = gh_json("run", "list", "-R", SHELL_REPO, "--workflow", "sandbox-server.yml",
                                 "--status", "success", "--limit", str(RUN_SEARCH_LIMIT), "--json", fields)
            recent = gh_json("run", "list", "-R", SHELL_REPO, "--workflow", "sandbox-server.yml",
                             "--limit", "100", "--json", fields)
        prefix = f"{series_status}: {reason}"
        title = f"Sandbox Server {tag}"
        pending = [r for r in recent if r["displayTitle"] == title and r["status"] != "completed"]
        success = next((r for r in successful if r["displayTitle"] == title), None)
        failed = next((r for r in recent if r["displayTitle"] == title and r["status"] == "completed"
                       and r["conclusion"] != "success"), None)

        if pending:
            entry.update(pending_run=pending[0]["databaseId"], pending_url=pending[0]["url"],
                         decision=f"{prefix} -- {SANDBOX_WORKFLOW_NAME} run {pending[0]['databaseId']} "
                                  "is still running, wait for it")
            continue

        if success:
            run_name = f"{SANDBOX_WORKFLOW_NAME} run {success['databaseId']}"
            entry.update(success_run=success["databaseId"], success_created=success["createdAt"])
            changed = packaging_changes(success["headSha"], main_sha)
            if changed:
                entry.update(needs_build=True,
                             decision=f"{prefix} -- {run_name} was built while {', '.join(changed)} "
                                      "differed from main's, build it again")
                continue
            if not_before and parse_time(success["createdAt"]) <= parse_time(not_before):
                entry.update(needs_build=True,
                             decision=f"{prefix} -- {run_name} predates the release it would replace "
                                      f"(published {not_before}), build it again")
                continue
            artifacts = gh_json("api", f"repos/{SHELL_REPO}/actions/runs/{success['databaseId']}/artifacts?per_page=100")
            expired = [a["name"] for a in artifacts["artifacts"] if a["expired"]]
            if not artifacts["artifacts"] or expired:
                entry.update(needs_build=True,
                             decision=f"{prefix} -- {SANDBOX_WORKFLOW_NAME} run {success['databaseId']} succeeded "
                                      "but its artifacts expired, build it again")
            else:
                entry["decision"] = f"{prefix} -- built by {SANDBOX_WORKFLOW_NAME} run {success['databaseId']}"
            continue

        entry["needs_build"] = True
        if failed:
            entry.update(last_failed_run=failed["databaseId"],
                         decision=f"{prefix} -- no successful build ({SANDBOX_WORKFLOW_NAME} run "
                                  f"{failed['databaseId']} concluded {failed['conclusion']}), build it")
        else:
            entry["decision"] = f"{prefix} -- never built, build it"

    for name in sorted(set(indexed) - set(status), key=series_key):
        version = "{}.{}.{}".format(*indexed[name][0])
        status[name] = {"tag": f"mariadb-{version}", "maturity": None, "needs_build": False, "blocked": False,
                        "series_status": "dropped", "reason": "no longer among the series to ship",
                        "decision": f"dropped: the index has {version}, no longer among the series to ship "
                                    "-- no build; update_version leaves it out of the index"}
    return dict(sorted(status.items(), key=lambda pair: series_key(pair[0])))


def series_to_ship(today, refresh):
    """select_series(), after checking that every --refresh names one."""
    selected = select_series(today)
    unknown = sorted(set(refresh) - {item["series"] for item in selected})
    if unknown:
        raise SystemExit(f"--refresh {', '.join(unknown)}: not among the series to ship "
                         f"({', '.join(item['series'] for item in selected)}).")
    return selected


# ---------------------------------------------------------------------------
# build-sandboxes
# ---------------------------------------------------------------------------

def series_label(name, entry):
    return name + (f" ({entry['maturity']})" if entry.get("maturity") else "")


def start_sandbox_build(tag, main_sha, timeout, interval):
    """Dispatches a signed MariaDB-Sandbox-Server build of a tag on main and
    waits for its run to appear. Returns the run, or None when none appeared.
    The run builds main as it is when it starts: a run of another commit is
    reported, since its packaging files may not be the ones checked."""
    start = now_utc()
    gh("workflow", "run", "sandbox-server.yml", "-R", SHELL_REPO, "--ref", "main",
       "-f", f"mariadb_version={tag}", "-f", "sign=true")
    title = f"Sandbox Server {tag}"
    deadline = time.monotonic() + timeout
    while True:
        runs = gh_json("run", "list", "-R", SHELL_REPO, "--workflow", "sandbox-server.yml",
                       "--event", "workflow_dispatch", "--limit", "20",
                       "--json", "databaseId,displayTitle,headSha,createdAt,url")
        # Listed with the time GitHub created it, which can be a second or two
        # before our clock read `start`.
        new = [r for r in runs if r["displayTitle"] == title
               and parse_time(r["createdAt"]) >= start - datetime.timedelta(seconds=5)]
        if new:
            run_info = new[-1]
            if run_info["headSha"] != main_sha:
                print(f"  note: {SANDBOX_WORKFLOW_NAME} run {run_info['databaseId']} builds "
                      f"{run_info['headSha'][:9]}, not {main_sha[:9]}: main moved since the check", flush=True)
            return run_info
        if time.monotonic() >= deadline:
            return None
        time.sleep(interval)


def cmd_build_sandboxes(args):
    """Starts the sandbox server builds the next release needs, and only those:
    the same decision as preflight's step 2 (series from MariaDB's release API
    against the plugins' main index, main's packaging files), so /release finds
    them later as "built by" and builds nothing again. Starts no other release
    step. A series that is blocked (inconsistent, a problem) is reported and not
    built; a build already running is not started again."""
    main_sha = branch_sha(SHELL_REPO, "main")
    plugins_main = branch_sha(PLUGINS_REPO, "main")
    index = json.loads(raw_file(PLUGINS_REPO, SERVER_INDEX_FILE, plugins_main))
    servers = sandbox_status(series_to_ship(now_utc().date(), args.refresh), index, main_sha, set(args.refresh))

    to_build, blocked = [], []
    print(f"Sandbox server series (shell main {main_sha[:9]}, plugins main {plugins_main[:9]}):")
    for name, entry in servers.items():
        print(f"  {series_label(name, entry):<12} {entry['tag']:<16} {entry['decision']}")
        if entry["blocked"]:
            blocked.append(name)
        elif entry["needs_build"]:
            to_build.append((name, entry))

    print()
    if not to_build:
        print("Nothing to build.")
    elif args.dry_run:
        print("Would build (dry run, nothing started):")
        for name, entry in to_build:
            print(f"  {entry['tag']} ({name}{' ' + entry['maturity'] if entry.get('maturity') else ''})")
    else:
        print("Starting signed builds on main:")
        failed = False
        for name, entry in to_build:
            run_info = start_sandbox_build(entry["tag"], main_sha, args.timeout, args.interval)
            if run_info is None:
                failed = True
                print(f"  {entry['tag']}: the dispatch was accepted, but no run appeared within {args.timeout}s",
                      flush=True)
                continue
            print(f"  {entry['tag']} ({name}{' ' + entry['maturity'] if entry.get('maturity') else ''}): "
                  f"{SANDBOX_WORKFLOW_NAME} run "
                  f"{run_info['databaseId']}\t{run_info['url']}", flush=True)
        if failed:
            return 1
    if blocked:
        print(f"\nNot built, blocked: {', '.join(blocked)} -- see the decisions above.")
        return 1
    return 0


# ---------------------------------------------------------------------------
# series
# ---------------------------------------------------------------------------

def cmd_series(args):
    """Prints the supported server series, the same ones a release ships
    sandbox servers for (select_series()), each with its newest release:
    server-matrix.yml tests against each one's version. Needs only git and
    MariaDB's release API, not gh."""
    selected = select_series(now_utc().date())
    if not selected:
        raise SystemExit("MariaDB's release API gave no supported series.")
    for entry in selected:
        entry["version"] = entry["tag"].removeprefix("mariadb-")
    if args.json:
        print(json.dumps(selected))
    else:
        for entry in selected:
            print(f"{series_label(entry['series'], entry):<12} {entry['tag']}")
    return 0


# ---------------------------------------------------------------------------
# preflight
# ---------------------------------------------------------------------------

def cmd_preflight(args):
    today = now_utc().date()
    shell = rc_state(SHELL_REPO)
    plugins = rc_state(PLUGINS_REPO)
    shell["main_version"] = shell_version(shell["main_sha"])
    shell["rc_version"] = shell_version(shell["rc_sha"])
    plugins["main_version"] = plugins_version(plugins["main_sha"])
    plugins["rc_version"] = plugins_version(plugins["rc_sha"])
    last = last_release()
    version_check = check_shell_version(shell["main_version"], last, today)
    lsp = lsp_pin_state(shell["main_sha"])
    index = json.loads(raw_file(PLUGINS_REPO, SERVER_INDEX_FILE, plugins["main_sha"]))
    servers = sandbox_status(series_to_ship(today, args.refresh), index, shell["main_sha"], set(args.refresh))
    galera = galera_pin_state(shell["main_sha"])

    report = {
        "today": today.isoformat(),
        "last_release": last,
        "shell": shell,
        "plugins": plugins,
        "step1_shell_version": version_check,
        "step1_lsp_pin": lsp,
        "step2_plugins_in_sync": plugins["main_version"] == shell["main_version"],
        "step2_servers": servers,
        "step2_galera": galera,
    }

    if args.json:
        print(json.dumps(report, indent=2))
        return 0

    def short(sha):
        return sha[:9]

    print("Step 1 - shell version")
    print(f"  last published version:   "
          f"{last['version'] + (' (pre-release)' if last['prerelease'] else '') if last else 'none'}")
    print(f"  main MYSQL_VERSION:       {shell['main_version']}  -> "
          f"{'bumped' if version_check['bumped'] else 'NOT bumped'} (today {today.isoformat()})")
    print(f"  version for this release: {version_check['release_version']}"
          f"{'' if version_check['bumped'] else '  (main needs a bump PR to it)'}")
    for note in version_check["notes"]:
        print(f"  note: {note}")
    print()
    print("Step 1 - lsp-server pin")
    print(f"  main pins {short(lsp['pin'])}, lsp-server main is {short(lsp['main_sha'])}: ", end="")
    if lsp["status"] == "identical":
        print("the latest")
    elif lsp["status"] == "behind":
        print("the pin is AHEAD of lsp-server's main -- ask")
    else:
        print(f"{lsp['ahead_by']} newer commit(s) on lsp-server's main"
              + (" (diverged: the pin is not on main, likely a squash-merged pull request's head)"
                 if lsp["status"] == "diverged" else "")
              + " -- ask whether to move the pin:")
        for commit in lsp["commits"]:
            print(f"    {short(commit['sha'])} {commit['subject']}")
        if lsp["ahead_by"] > len(lsp["commits"]):
            print(f"    ... and {lsp['ahead_by'] - len(lsp['commits'])} more")
        print(f"  changes: {len(lsp['files'])} file(s)"
              + (", LICENSE/Markdown only: the pin PR skips CI" if lsp["non_build"] else ""))
        for problem in lsp["vcpkg_mismatches"]:
            print(f"  vcpkg.json mismatch, the configure would fail: {problem}")
    print()
    print("Step 2 - plugins version and sandbox servers")
    print(f"  plugins main VERSION: {plugins['main_version']}  -> "
          f"{'in sync with' if report['step2_plugins_in_sync'] else 'differs from'} "
          f"the shell's {shell['main_version']}")
    print("  newest MariaDB/server tag of each series, against the plugins main sandbox index:")
    for name, entry in servers.items():
        label = name + (f" ({entry['maturity']})" if entry["maturity"] else "")
        print(f"  {label:<12} {entry['tag']:<16} {entry['decision']}")
    print(f"  Galera library (Linux packages), newest {GALERA_REPO} release "
          f"{galera['latest']} ({galera['latest_published'][:10]}): ", end="")
    if galera["status"] == "current":
        print("pinned by main")
    elif galera["status"] == "unpinned":
        print(f"main's {GALERA_PIN_FILE} pins none")
    else:
        print(f"main pins {galera['pin']} -- ask whether to move the pin to it "
              f"(GALERA_TAG={galera['latest']}, GALERA_COMMIT={galera['latest_commit']})")
    print()
    print("Step 3 - release/candidate")
    for name, repo in (("shell", shell), ("plugins", plugins)):
        print(f"  {name:<8} main {short(repo['main_sha'])} ({repo['main_version']}), "
              f"rc {short(repo['rc_sha'])} ({repo['rc_version']}): rc is {repo['rc_vs_main']}")
        if repo["ahead_by"]:
            same = repo["main_version"] == repo["rc_version"]
            print(f"           {repo['ahead_by']} commit(s) on main that release/candidate does not have"
                  + (" -- same version on both, so ask whether to include them" if same else "") + ":")
            for commit in repo["ahead_commits"]:
                print(f"             {short(commit['sha'])} {commit['subject']}")
            if repo["ahead_by"] > len(repo["ahead_commits"]):
                print(f"             ... and {repo['ahead_by'] - len(repo['ahead_commits'])} more")
    return 0


# ---------------------------------------------------------------------------
# shell-bump-pr
# ---------------------------------------------------------------------------

def cmd_shell_bump_pr(args):
    """Opens the PR that sets MYSQL_VERSION on main to a version, or finds the
    one a previous attempt opened. Done through the API, so no checkout of the
    shell repo is touched."""
    match = SHELL_VERSION_PATTERN.match(args.version)
    if match is None:
        raise SystemExit(f"'{args.version}' is not yy.mm.p")
    major, minor, patch = match.groups()
    branch = f"wip/version-{args.version}"

    existing = gh_json("pr", "list", "-R", SHELL_REPO, "--head", branch, "--state", "open",
                       "--json", "number,url")
    if existing:
        print(f"{existing[0]['number']}\t{existing[0]['url']}\t(already open)")
        return 0

    main_sha = branch_sha(SHELL_REPO, "main")
    old = raw_file(SHELL_REPO, "MYSQL_VERSION", main_sha)
    new = old
    for key, value in (("MAJOR", major), ("MINOR", minor), ("PATCH", patch)):
        new = re.sub(rf"^MYSQL_VERSION_{key}=.*$", f"MYSQL_VERSION_{key}={value}", new, count=1,
                     flags=re.MULTILINE)
    if new == old:
        raise SystemExit(f"MYSQL_VERSION on main already says {args.version}")

    blob = gh("api", f"repos/{SHELL_REPO}/contents/MYSQL_VERSION?ref={main_sha}", "--jq", ".sha").strip()
    gh("api", f"repos/{SHELL_REPO}/git/refs", "-f", f"ref=refs/heads/{branch}", "-f", f"sha={main_sha}")
    payload = {
        "message": f"Updated version to {args.version}",
        "content": base64.b64encode(new.encode()).decode(),
        "sha": blob,
        "branch": branch,
    }
    run(["gh", "api", "-X", "PUT", f"repos/{SHELL_REPO}/contents/MYSQL_VERSION", "--input", "-"],
        stdin=json.dumps(payload))

    # No test depends on MYSQL_VERSION, so the PR skips CI. The push to main
    # it merges into still runs MariaDB-Shell-CI-Publish, which /release waits
    # for.
    url = gh("pr", "create", "-R", SHELL_REPO, "--base", "main", "--head", branch,
             "--title", f"[bypass-ci] Updated version to {args.version}",
             "--body", f"Sets MYSQL_VERSION to {args.version} for the next release "
                       f"(last release: {args.last or 'none'}).").strip()
    print(f"{url.rstrip('/').rpartition('/')[2]}\t{url}\t(created)")
    return 0


# ---------------------------------------------------------------------------
# lsp-pin-pr
# ---------------------------------------------------------------------------

def cmd_lsp_pin_pr(args):
    """Opens the PR that moves main's lsp-server pin to a commit, or finds the
    one a previous attempt opened. Done through the API (a tree with the new
    gitlink on top of main), so no checkout is touched. The PR skips CI when
    the move only changes LICENSE and Markdown files, and is refused when
    lsp-server's vcpkg.json at the target would fail the shell's configure."""
    target = args.sha
    if re.fullmatch(r"[0-9a-f]{40}", target) is None:
        raise SystemExit(f"'{target}' must be a full commit SHA")
    branch = f"wip/lsp-server-{target[:12]}"

    existing = gh_json("pr", "list", "-R", SHELL_REPO, "--head", branch, "--state", "open",
                       "--json", "number,url")
    if existing:
        print(f"{existing[0]['number']}\t{existing[0]['url']}\t(already open)")
        return 0

    main_sha = branch_sha(SHELL_REPO, "main")
    pin = lsp_pin(main_sha)
    if pin == target:
        raise SystemExit(f"main already pins {LSP_SUBMODULE} at {target}")
    move = lsp_move(pin, target, main_sha)
    if move["vcpkg_mismatches"]:
        raise SystemExit(f"lsp-server's vcpkg.json at {target[:12]} would fail the shell's configure:\n  "
                         + "\n  ".join(move["vcpkg_mismatches"])
                         + "\nThat needs a change on one side or the other, not just a pin move.")
    if move["status"] == "behind":
        raise SystemExit(f"{target[:12]} is older than the current pin {pin[:12]}")

    latest = target == branch_sha(LSP_REPO, "main")
    title = "lsp-server: pin the latest main" if latest else f"lsp-server: pin {target[:12]}"
    subjects = [lsp_subject(c["subject"]) for c in move["commits"]]
    more = move["ahead_by"] - len(subjects)

    def bullets(width):
        lines = []
        for subject in subjects:
            lines += textwrap.wrap(subject, width, initial_indent="- ", subsequent_indent="  ",
                                   break_on_hyphens=False)
        if more > 0:
            lines.append(f"- ... and {more} more")
        return "\n".join(lines)

    message = f"{title}\n\nBrings in these lsp-server commits:\n\n{bullets(72)}\n"
    body = (f"Moves the `{LSP_SUBMODULE}` pin from `{pin[:9]}` to `{target[:9]}`"
            f"{', lsp-server' + chr(39) + 's latest `main`' if latest else ''}, for the release. "
            f"It brings in:\n\n{bullets(1000)}\n")
    if move["status"] == "diverged":
        body += ("\nThe current pin is not on lsp-server's `main` (the head of a pull request "
                 "since squash-merged), so this is not a fast-forward.\n")
    if move["non_build"]:
        body += "\n`[bypass-ci]`: only LICENSE and Markdown files change in lsp-server.\n"
    title = ("[bypass-ci] " if move["non_build"] else "") + title
    if args.dry_run:
        print(f"Would open, on branch {branch} from main {main_sha[:12]}:\n\nPR title: {title}\n\n"
              f"Commit message:\n{message}\nPR body:\n{body}")
        return 0

    tree = gh_json("api", f"repos/{SHELL_REPO}/git/commits/{main_sha}")["tree"]["sha"]
    new_tree = json.loads(run(
        ["gh", "api", "-X", "POST", f"repos/{SHELL_REPO}/git/trees", "--input", "-"],
        stdin=json.dumps({"base_tree": tree, "tree": [
            {"path": LSP_SUBMODULE, "mode": "160000", "type": "commit", "sha": target}]})).stdout)["sha"]
    commit = json.loads(run(
        ["gh", "api", "-X", "POST", f"repos/{SHELL_REPO}/git/commits", "--input", "-"],
        stdin=json.dumps({"message": message, "tree": new_tree, "parents": [main_sha]})).stdout)["sha"]
    gh("api", f"repos/{SHELL_REPO}/git/refs", "-f", f"ref=refs/heads/{branch}", "-f", f"sha={commit}")

    url = gh("pr", "create", "-R", SHELL_REPO, "--base", "main", "--head", branch,
             "--title", title, "--body", body).strip()
    print(f"{url.rstrip('/').rpartition('/')[2]}\t{url}\t(created{', bypass-ci' if move['non_build'] else ''})")
    return 0


# ---------------------------------------------------------------------------
# push-rc
# ---------------------------------------------------------------------------

def cmd_push_rc(args):
    """Fast-forwards a repo's release/candidate to a SHA. Nothing builds on a
    push any more: the build is started afterwards with start-build."""
    repo = SHELL_REPO if args.repo == "shell" else PLUGINS_REPO
    gh("api", "-X", "PATCH", f"repos/{repo}/git/refs/heads/{RC_BRANCH}",
       "-f", f"sha={args.sha}", "-F", "force=false")
    print(f"{repo} {RC_BRANCH} -> {args.sha}")
    return 0


# ---------------------------------------------------------------------------
# start-build
# ---------------------------------------------------------------------------

def cmd_start_build(args):
    """Dispatches MariaDB-Shell-Release on the shell's release/candidate with
    sign=true, then waits for the run to appear and prints it the way find-run
    does. The run builds the head of release/candidate at the moment it starts,
    so the head is read first and the run's headSha checked against it: a
    branch that moved in between would build something nobody chose."""
    head = gh("api", f"repos/{SHELL_REPO}/commits/{RC_BRANCH}", "--jq", ".sha").strip()
    if args.expect_sha and head != args.expect_sha:
        print(f"{SHELL_REPO} {RC_BRANCH} is at {head}, not {args.expect_sha}: not starting a build.",
              file=sys.stderr)
        return 1
    start = now_utc()
    gh("workflow", "run", BUILD_WORKFLOW, "-R", SHELL_REPO, "--ref", RC_BRANCH, "-f", "sign=true")
    print(f"[{stamp()}] started {BUILD_WORKFLOW_NAME} on {RC_BRANCH} ({head[:9]}) with sign=true", flush=True)

    deadline = time.monotonic() + args.timeout
    while True:
        runs = gh_json("run", "list", "-R", SHELL_REPO, "--workflow", BUILD_WORKFLOW, "--event", "workflow_dispatch",
                       "--limit", "10", "--json", "databaseId,headSha,createdAt,status,conclusion,url")
        # A run is listed with the time GitHub created it, which can be a
        # second or two before our clock read `start`.
        new = [r for r in runs if parse_time(r["createdAt"]) >= start - datetime.timedelta(seconds=5)]
        if new:
            r = new[-1]  # the oldest new one: ours, if someone else also started one since
            if r["headSha"] != head:
                print(f"{BUILD_WORKFLOW_NAME} run {r['databaseId']} builds {r['headSha']}, not {head}: "
                      f"{RC_BRANCH} moved. Cancel it and decide again.\n{r['url']}", file=sys.stderr)
                return 1
            print(f"{BUILD_WORKFLOW_NAME} run {r['databaseId']}\tworkflow_dispatch\t"
                  f"{r['status']}/{r['conclusion'] or '-'}\t{r['createdAt']}\t{r['url']}", flush=True)
            return 0
        if time.monotonic() >= deadline:
            print(f"The dispatch was accepted, but no {BUILD_WORKFLOW_NAME} run appeared within {args.timeout}s.",
                  file=sys.stderr)
            return 1
        time.sleep(args.interval)


# ---------------------------------------------------------------------------
# find-run
# ---------------------------------------------------------------------------

def cmd_find_run(args):
    """Waits for a run to appear. A run is only listed once GitHub has queued
    it, which for workflow_run- and dispatch-triggered runs can take a while."""
    after = parse_time(args.created_after) if args.created_after else None
    deadline = time.monotonic() + args.timeout
    while True:
        runs = gh_json("run", "list", "-R", args.repo, "--workflow", args.workflow, "--limit", "30",
                       "--json", "databaseId,displayTitle,event,headSha,createdAt,status,conclusion,url,workflowName")
        matches = [
            r for r in runs
            if (args.event is None or r["event"] == args.event)
            and (args.sha is None or r["headSha"] == args.sha)
            and (args.title is None or r["displayTitle"] == args.title)
            and (after is None or parse_time(r["createdAt"]) >= after)
        ]
        if matches:
            # gh lists newest first; with several matches, report them all so
            # duplicates (a second trigger of the same build) are visible.
            for r in matches:
                print(f"{r['workflowName']} run {r['databaseId']}\t{r['event']}\t{r['status']}/{r['conclusion'] or '-'}\t"
                      f"{r['createdAt']}\t{r['url']}")
            return 0
        if time.monotonic() >= deadline:
            print(f"No {args.workflow} run matched within {args.timeout}s.", file=sys.stderr)
            return 1
        time.sleep(args.interval)


# ---------------------------------------------------------------------------
# approve-build
# ---------------------------------------------------------------------------


def approve_pending_review(repo, run_id, name):
    """Approves the run's pending release-build review, if there is one.
    Returns "approved", "none" (nothing pending), or the reviewers who can
    approve it when the current user cannot."""
    pending = gh_json("api", f"repos/{repo}/actions/runs/{run_id}/pending_deployments")
    ours = [d for d in pending if d["environment"]["name"] == BUILD_ENVIRONMENT]
    if not ours:
        return "none"
    review = ours[0]
    if not review["current_user_can_approve"]:
        return ", ".join(r["reviewer"].get("slug") or r["reviewer"].get("login") for r in review["reviewers"])
    run(["gh", "api", "-X", "POST", f"repos/{repo}/actions/runs/{run_id}/pending_deployments", "--input", "-"],
        stdin=json.dumps({"environment_ids": [review["environment"]["id"]],
                          "state": "approved", "comment": "/release"}))
    print(f"[{stamp()}] approved the {BUILD_ENVIRONMENT} review of {name}", flush=True)
    return "approved"


def cmd_approve_build(args):
    """The build's first job runs in the release-build environment, whose
    required reviewers hold the run in `waiting` until one of them approves.
    Run by a reviewer, this approves it; run by anyone else, it says who can.
    The run only shows the pending review once GitHub has queued the job, so
    wait for it rather than fail on the first look."""
    deadline = time.monotonic() + args.timeout
    while True:
        info = gh_json("run", "view", str(args.run_id), "-R", args.repo,
                       "--json", "status,conclusion,url,workflowName")
        name = f"{info['workflowName']} run {args.run_id}"
        outcome = approve_pending_review(args.repo, args.run_id, name)
        if outcome == "approved":
            return 0
        if outcome != "none":
            print(f"{name} is waiting for the {BUILD_ENVIRONMENT} review, which you cannot approve.\n"
                  f"Ask one of: {outcome}\n{info['url']}", file=sys.stderr)
            return 1
        if info["status"] not in ("queued", "waiting", "pending"):
            # Past the gate already (approved by hand, or an older workflow
            # without the environment), or finished: nothing to approve.
            print(f"{name} is {info['status']}/{info['conclusion'] or '-'}: no {BUILD_ENVIRONMENT} review pending.",
                  flush=True)
            return 0
        if time.monotonic() >= deadline:
            print(f"{name} showed no {BUILD_ENVIRONMENT} review within {args.timeout}s.", file=sys.stderr)
            return 1
        time.sleep(args.interval)


# ---------------------------------------------------------------------------
# watch
# ---------------------------------------------------------------------------

def cmd_watch(args):
    seen = {}
    name = None
    told_reviewers = False
    print(f"[{stamp()}] watching run {args.run_id}", flush=True)
    while True:
        result = run(["gh", "run", "view", str(args.run_id), "-R", args.repo,
                      "--json", "status,conclusion,jobs,url,displayTitle,workflowName"], check=False)
        if result.returncode != 0:
            # A transient API error must not end the watch: report and retry.
            print(f"[{stamp()}] gh run view failed, retrying: {result.stderr.strip()}", flush=True)
            time.sleep(args.interval)
            continue
        run_info = json.loads(result.stdout)
        if name is None:
            name = f"{run_info['workflowName']} run {args.run_id}"
            print(f"[{stamp()}] {name}: {run_info['displayTitle']}\n           {run_info['url']}", flush=True)

        # A run held at an environment review is "waiting". With --approve, the
        # review is approved here; when the user cannot approve it, say once
        # who can and keep polling, as GitHub keeps the run waiting for 30 days.
        if args.approve and run_info["status"] == "waiting":
            outcome = approve_pending_review(args.repo, args.run_id, name)
            if outcome not in ("approved", "none") and not told_reviewers:
                print(f"[{stamp()}] {name} is waiting for a {BUILD_ENVIRONMENT} review you cannot approve. "
                      f"Ask one of: {outcome}", flush=True)
                told_reviewers = True
            elif outcome == "approved":
                told_reviewers = False

        failed = []
        for job in run_info["jobs"]:
            state = job["conclusion"] or job["status"]
            if seen.get(job["name"]) != state:
                seen[job["name"]] = state
                print(f"[{stamp()}] {job['name']}: {state}", flush=True)
            if job["conclusion"] in ("failure", "timed_out", "startup_failure"):
                failed.append(job)

        if failed and not args.keep_going and run_info["status"] != "completed":
            report_failures(args, failed)
            print(f"[{stamp()}] RESULT: {name} failure (still {run_info['status']}; "
                  "not cancelled)", flush=True)
            return 1

        if run_info["status"] == "completed":
            conclusion = run_info["conclusion"]
            if failed:
                report_failures(args, failed)
            print(f"[{stamp()}] RESULT: {name} {conclusion}", flush=True)
            return 0 if conclusion == "success" else 1
        time.sleep(args.interval)


def report_failures(args, failed):
    for job in failed:
        print(f"\n=== FAILED: {job['name']} ({job['conclusion']})\n    {job['url']}", flush=True)
        failed_steps = [s["name"] for s in job.get("steps", []) if s.get("conclusion") == "failure"]
        if failed_steps:
            print(f"    failed step: {', '.join(failed_steps)}", flush=True)
        log = run(["gh", "run", "view", "-R", args.repo, "--job", str(job["databaseId"]), "--log-failed"],
                  check=False)
        # Each line is "<job>\t<step>\t<timestamp> <text>": keep only the text.
        lines = [line.split("\t", 2)[-1].split(" ", 1)[-1] for line in log.stdout.splitlines()]
        # The end of a failed step's log is the runner's post-job cleanup, so
        # show the lines leading up to the first error instead, when there is one.
        first_error = next((i for i, line in enumerate(lines) if line.startswith("##[error]")), None)
        if first_error is not None:
            excerpt = lines[max(0, first_error - args.log_lines + 1):first_error + 1]
        else:
            excerpt = lines[-args.log_lines:]
        if excerpt:
            print("    --- failed step's log, up to its first error ---", flush=True)
            for line in excerpt:
                print(f"    {line}", flush=True)


# ---------------------------------------------------------------------------
# tag-sources
# ---------------------------------------------------------------------------

def source_tag(version):
    """The tag naming, in the plugins and lsp-server repos, the commit a shell
    release bundles. publish-release.yml looks for the same name."""
    return f"mariadb-shell-v{version}"


def tag_commit(repo, tag):
    """The commit a tag names (peeled, for an annotated tag), or None."""
    ref = gh_lookup("api", f"repos/{repo}/git/ref/tags/{tag}", missing=GH_CONTENT_MISSING)
    if ref is None:
        return None
    obj = json.loads(ref)["object"]
    if obj["type"] == "tag":
        obj = gh_json("api", f"repos/{repo}/git/tags/{obj['sha']}")["object"]
    return obj["sha"]


def cmd_tag_sources(args):
    """Tags the plugins and mariadb-lsp commits a build bundled, so the release
    notes can point at their source by a name that does not move. The shell
    itself gets v<version> from publish-release, and the server is named by its
    own tag. A tag that already exists is left alone when it names the same
    commit, and is never moved when it names another: that is reported, for
    the user to decide."""
    if SHELL_VERSION_PATTERN.match(args.version) is None:
        raise SystemExit(f"'{args.version}' is not yy.mm.p")
    build = gh_json("run", "view", str(args.build), "-R", SHELL_REPO, "--json", "headSha,workflowName")
    if build["workflowName"] != BUILD_WORKFLOW_NAME:
        raise SystemExit(f"run {args.build} is {build['workflowName']}, not {BUILD_WORKFLOW_NAME}")
    shell_sha = build["headSha"]
    built = shell_version(shell_sha)
    if built != args.version:
        raise SystemExit(f"{BUILD_WORKFLOW_NAME} run {args.build} built {built}, not {args.version}")
    if re.fullmatch(r"[0-9a-f]{40}", args.plugins_sha) is None:
        raise SystemExit(f"--plugins-sha must be a full commit SHA, not '{args.plugins_sha}'")
    lsp_sha = lsp_pin(shell_sha)

    tag = source_tag(args.version)
    failed = False
    for repo, sha in ((PLUGINS_REPO, args.plugins_sha), (LSP_REPO, lsp_sha)):
        have = tag_commit(repo, tag)
        if have == sha:
            print(f"{repo} {tag} -> {sha}\t(already there)")
        elif have is not None:
            print(f"{repo} already has {tag} at {have}, but the build bundled {sha}. Not moving it.",
                  file=sys.stderr)
            failed = True
        else:
            gh("api", f"repos/{repo}/git/refs", "-f", f"ref=refs/tags/{tag}", "-f", f"sha={sha}")
            print(f"{repo} {tag} -> {sha}\t(created)")
    return 1 if failed else 0


def main():
    parser = argparse.ArgumentParser(description="Release checks and run watching for /release.")
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("preflight", help="Report the state every release step depends on.")
    p.add_argument("--json", action="store_true", help="Print the report as JSON.")
    p.add_argument("--refresh", action="append", default=[], metavar="SERIES",
                   help="Rebuild and republish this series' (\"11.4\") current version even though it is unchanged, "
                        "for a change preflight cannot detect (such as the Windows runners' OpenSSL). "
                        "Repeatable. Outdated packaging is detected without it.")
    p.set_defaults(func=cmd_preflight)

    p = sub.add_parser("build-sandboxes",
                       help="Start the signed sandbox server builds the next release needs (and nothing else).")
    p.add_argument("--refresh", action="append", default=[], metavar="SERIES",
                   help="Rebuild this series (\"11.4\") even though its published packages are current, as "
                        "preflight's --refresh. Repeatable.")
    p.add_argument("--dry-run", action="store_true", help="Say what would be built, and start nothing.")
    p.add_argument("--timeout", type=int, default=300, help="Seconds to wait for each run to appear (default 300).")
    p.add_argument("--interval", type=int, default=10)
    p.set_defaults(func=cmd_build_sandboxes)

    p = sub.add_parser("series", help="List the supported server series and the tag of each.")
    p.add_argument("--json", action="store_true", help="Print them as a JSON list of {series, tag, version, maturity}.")
    p.set_defaults(func=cmd_series)

    p = sub.add_parser("shell-bump-pr", help="Open (or find) the PR setting MYSQL_VERSION on main.")
    p.add_argument("version", help="The new version, yy.mm.p.")
    p.add_argument("--last", help="The last released version, for the PR description.")
    p.set_defaults(func=cmd_shell_bump_pr)

    p = sub.add_parser("lsp-pin-pr", help="Open (or find) the PR moving main's lsp-server pin.")
    p.add_argument("sha", help="The lsp-server commit to pin, in full: preflight's step1_lsp_pin.main_sha.")
    p.add_argument("--dry-run", action="store_true", help="Make every check and print the PR, but create nothing.")
    p.set_defaults(func=cmd_lsp_pin_pr)

    p = sub.add_parser("push-rc", help="Fast-forward release/candidate (starts no build).")
    p.add_argument("repo", choices=("shell", "plugins"))
    p.add_argument("sha", help="The exact main commit preflight reported.")
    p.set_defaults(func=cmd_push_rc)

    p = sub.add_parser("start-build",
                       help="Start MariaDB-Shell-Release on release/candidate, macOS signing on, and print its run.")
    p.add_argument("--expect-sha", help="Refuse to start unless the shell's release/candidate is at this commit.")
    p.add_argument("--timeout", type=int, default=300, help="Seconds to wait for the run to appear (default 300).")
    p.add_argument("--interval", type=int, default=10)
    p.set_defaults(func=cmd_start_build)

    p = sub.add_parser("find-run", help="Wait for a matching workflow run and print it.")
    p.add_argument("--repo", default=SHELL_REPO)
    p.add_argument("--workflow", required=True, help="Workflow file name, e.g. shell-release.yml.")
    p.add_argument("--event", help="workflow_dispatch, workflow_run, push...")
    p.add_argument("--sha", help="Head commit of the run.")
    p.add_argument("--title", help="Exact run display title.")
    p.add_argument("--created-after", help="ISO-8601 UTC time; older runs are ignored.")
    p.add_argument("--timeout", type=int, default=900, help="Seconds to wait (default 900).")
    p.add_argument("--interval", type=int, default=20)
    p.set_defaults(func=cmd_find_run)

    p = sub.add_parser("approve-build", help="Approve the release-build environment review holding a build run.")
    p.add_argument("run_id", type=int)
    p.add_argument("--repo", default=SHELL_REPO)
    p.add_argument("--timeout", type=int, default=300, help="Seconds to wait for the review to appear (default 300).")
    p.add_argument("--interval", type=int, default=15)
    p.set_defaults(func=cmd_approve_build)

    p = sub.add_parser("watch", help="Poll a run until it finishes or a job fails.")
    p.add_argument("run_id", type=int)
    p.add_argument("--repo", default=SHELL_REPO)
    p.add_argument("--interval", type=int, default=60, help="Seconds between polls (default 60).")
    p.add_argument("--keep-going", action="store_true",
                   help="Do not stop at the first failed job; wait for the whole run.")
    p.add_argument("--approve", action="store_true",
                   help="Approve each release-build environment review the run waits for.")
    p.add_argument("--log-lines", type=int, default=40)
    p.set_defaults(func=cmd_watch)

    p = sub.add_parser("tag-sources",
                       help="Tag the plugins and lsp-server commits a build bundled as mariadb-shell-v<version>.")
    p.add_argument("version", help="The version being released, yy.mm.p.")
    p.add_argument("--build", type=int, required=True, help="The MariaDB-Shell-Release run being published.")
    p.add_argument("--plugins-sha", required=True,
                   help="The plugins commit the build bundled: the plugins release/candidate head it started from.")
    p.set_defaults(func=cmd_tag_sources)

    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
