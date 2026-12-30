---
description: Build, ahead of a release, the sandbox server packages the next MariaDB Shell release needs (new, outdated or refreshed series), signed, and nothing else. Usage: /sandbox-servers [--dry-run] [--refresh <series>]... [--help]
argument-hint: "[--dry-run] [--refresh <series>]... [--help]"
---

# Sandbox Servers Command

Arguments as typed: `$ARGUMENTS`

Step 2.1/2.2 of `/release` on its own: builds the sandbox server packages
the next release needs, so the release finds them as `built by` and builds
nothing. It bumps no version, opens no PR, changes no index and builds no
shell. Everything it decides is `scripts/release.py`'s, the same as
`/release` (read that command's step 2 for what each status means).

## Arguments

| Flag | Effect |
|---|---|
| `--dry-run` | list what would be built, and start nothing |
| `--refresh <series>` | rebuild that series (such as `11.4`) even though its published packages are current, for a change `preflight` cannot detect (such as the Windows runners' OpenSSL). Repeatable |
| `--help` | print the usage line below and stop |

With `--help`, or any other argument, print
`Usage: /sandbox-servers [--dry-run] [--refresh <series>]... [--help]`
and stop.

## Steps

1. **Decide.** Run
   `python3 scripts/release.py build-sandboxes --dry-run [--refresh <series> ...]`
   from the shell repository. Show its series lines, then the tags it would
   build, one line each with the reason from its decision:
   `Building mariadb-12.3.4 (12.3): outdated packaging`.
   - Nothing to build: say so, and stop.
   - A series reported `inconsistent` or `problem` is never built by this
     command. Show its reason. For `inconsistent`, the user can run this
     again with `--refresh <series>` to rebuild it; `/release` then needs the
     same `--refresh` for that series.
   - With `--dry-run`, stop here.
2. **Confirm.** The builds take runner time (six platforms each) and their
   signing needs `release-build` approvals. Ask with AskUserQuestion:
   **Build these (Recommended)** or **Stop**. Say that the artifacts are
   kept 90 days, after which the release builds them again, and that a later
   change to the sandbox packaging files outdates them too.
3. **Build.** Run the same command without `--dry-run`. It starts each
   build on main with `sign=true` and prints one
   `<tag> (<series>): MariaDB-Sandbox-Server run N  <url>` line per build. A
   non-zero exit means a run did not appear or a series is blocked: report it.
4. **Watch.** For every run started, and every series whose decision says
   `still running`, run `python3 scripts/release.py watch <run> --approve` in
   the background, all together. `--approve` releases the `release-build`
   review that holds each run's macOS and Windows signing once its builds
   finish. Report each as `<tag>: MariaDB-Sandbox-Server run N — <result>`.
5. **Check.** Run `python3 scripts/release.py preflight` and show its
   step 2 lines: every series built here must now read `built by
   MariaDB-Sandbox-Server run N`. If one does not, report its decision.

## Report

| Item | What to show |
|---|---|
| Series | each series to ship, its tag (a Preview or RC marked), and its decision before the builds |
| Builds | per tag: run number and link, and its result; or "nothing to build" |
| Blocked | any `inconsistent` or `problem` series, with its reason |
| After | the `preflight` step 2 lines once the builds are done |
