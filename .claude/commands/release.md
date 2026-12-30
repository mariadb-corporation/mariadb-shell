---
description: Run the MariaDB Shell release end to end -- version bump, lsp-server pin, plugins version and sandbox server index, release/candidate build and verification, publish. Usage: /release [--official] [--dry-run] [--refresh <series>]... [--help]
argument-hint: "[--official] [--dry-run] [--refresh <series>]... [--help]"
---

# Release Command

Arguments as typed: `$ARGUMENTS`

Takes MariaDB Shell from "main is ready" to a published GitHub release, across
two repos:

| Repo | Role |
|---|---|
| `mariadb-corporation/mariadb-shell` (`SHELL`) | `MYSQL_VERSION`; the workflows `shell-release.yml` (build; started by hand only, never by a push, and by `/release` always with the macOS packages signed; its first job and its signing jobs run in the `release-build` environment, whose required reviewers hold the run at each until one of them approves it), `verify-packages.yml` (verification), `publish-release.yml` (publish), `sandbox-server.yml` (server packages), `shell-ci-publish.yml` (runs on every push to main) |
| `mariadb-corporation/mariadb-shell-plugins` (`PLUGINS`) | `VERSION`, the sandbox server index and `npm run update-version` (in `tools/`). Its release/candidate is what the build bundles; a push to it starts nothing |

`scripts/release.py` does the checks and the waiting:
`preflight`, `build-sandboxes`, `shell-bump-pr`, `lsp-pin-pr`, `push-rc`,
`start-build`, `find-run`, `approve-build`, `watch` and `tag-sources`. Run it as
`python3 scripts/release.py <subcommand>`. Run `--help` on a
subcommand for its flags.

## Arguments

Parse `$ARGUMENTS`:

| Flag | Effect | Default |
|---|---|---|
| `--official` | publish with `prerelease=false` | pre-release (`prerelease=true`) |
| `--dry-run` | publish with `dry_run=true`: assembled and checked, nothing released | off |
| `--refresh <series>` | rebuild and republish that series' current server version even though it is unchanged, for a change `preflight` cannot detect (such as the Windows runners' OpenSSL). Repeatable; `<series>` is one of the series `preflight` lists, such as `11.4`. Passed to every `preflight` run. Outdated packaging is detected without it (step 2) | none |
| `--help` | print the help below and stop | — |

With `--help`, print the block below exactly as written and stop. Run
nothing, not even `preflight`, and ignore any other flag given with it. If
there is any other unknown argument, or a `--refresh` without a series
(`<major>.<minor>`), stop and print the usage line,
`Usage: /release [--official] [--dry-run] [--refresh <series>]... [--help]`.
Before step 1, print the mode in effect, for example: `Mode: pre-release, real
publish`, adding `, refresh 13.1` for each `--refresh`.

```
/release [--official] [--dry-run] [--refresh <series>]... [--help]

Takes MariaDB Shell from "main is ready" to a published GitHub release,
across mariadb-shell and mariadb-shell-plugins.

  --official   publish an official release (default: pre-release)
  --dry-run    run everything, but publish-release assembles and checks
               the release without creating it (default: off)
  --refresh <series>
               rebuild and republish the current server version of that
               series (such as 11.4) although it is unchanged, for a change
               preflight cannot see, such as the Windows runners' OpenSSL.
               Repeatable. A series whose packages were built with older
               packaging files is refreshed without it.
  --help       show this help

Steps, in order. Each one checks first and does only what is missing, so
running /release again resumes where the last run stopped.

  0 Preflight   report versions, the lsp-server pin, release/candidate
                branches and sandbox server tags
  1 Shell main  main's MYSQL_VERSION must be newer than the last published
                release and in the current month (yy.mm.p); otherwise open
                and merge a [bypass-ci] bump PR. When lsp-server's main has
                commits the pin lacks, list them and ask whether to move the
                pin; on yes, open and merge the pin PR. Wait for
                MariaDB-Shell-CI-Publish on main after each merge
  2 Plugins &   the server series to ship and their tags vs the sandbox
    sandboxes   index: build only new or pending tags, and published ones
                built with packaging files that have changed since (or named
                with --refresh); others are never rebuilt; ask whether to
                move the Galera pin when MariaDB/galera has a newer
                release; run
                update-version; open and merge a plugins PR if anything
                changed, after Shell Plugins CI passes
  3 Build &     fast-forward release/candidate (plugins, then shell) and
    verify      start a build with the macOS packages signed, or reuse an
                existing signed build; when main has commits that a
                release/candidate at the same version lacks, list them and
                ask whether to include or ignore them; approve the build's
                two release-build environment reviews (start, signing);
                wait for MariaDB-Shell-Release and Verify Packages
  4 Publish     show a pre-publish summary and ask before a real publish;
                tag the plugins and lsp-server commits the build bundled
                (mariadb-shell-v<version>, the release notes' source
                links); run publish-release and report the release

It asks you before: a real publish, an index that disagrees with its
release (rebuild or stop), a version that skips ahead, lsp-server commits
the pin does not have (move the pin or keep it), a release/candidate
that cannot fast-forward, commits on main that a release/candidate at the
same version doesn't have (include or ignore them), and a build that main
has moved past.

It changes: PRs on both repos (version bump, lsp-server pin, plugins
version/index), both
release/candidate branches (fast-forward only, never forced), workflow runs
(including the environment approval of the build), the source tags in
mariadb-shell-plugins and lsp-server (created, never moved), and the release
itself. It never force-pushes, never merges past a failing check, and leaves
a failed run as it is for you to inspect.

Details: .claude/commands/release.md · helper: scripts/release.py --help
```

## Rules for the whole run

- **Steps run in strict order.** A step starts only when the step before it
  ended `done` or `skipped`.
- **Report after every step** in this shape, before starting the next one:

  ```
  ── Step N: <name> — <done | skipped | failed | waiting for you>
     Checks:    <each verification made and what it found>
     Decisions: <each choice made and why>
     Actions:   <PRs opened/merged, branches moved, runs started/cancelled, with links>
  ```

  Each step below lists what its report must show, besides that.
- **Name the workflow with every run number**, in reports and the summary
  alike: `MariaDB-Shell-Release run 39236200396`, never a bare `run
  39236200396` or `BUILD`. The names are:

  | File | Workflow name |
  |---|---|
  | `shell-release.yml` | MariaDB-Shell-Release |
  | `verify-packages.yml` | Verify Packages |
  | `publish-release.yml` | Publish Release |
  | `sandbox-server.yml` | MariaDB-Sandbox-Server |
  | `shell-ci-publish.yml` | MariaDB-Shell-CI-Publish |
  | `shell-ci.yml` | MariaDB-Shell-CI |
  | PLUGINS `shell-plugins-ci.yml` | Shell Plugins CI |

  `release.py` already prints run numbers this way.
- **Every step checks before it acts**, so running `/release` again resumes
  where a previous run stopped. Nothing needs remembering between runs except
  what GitHub already holds.
- **Wait on runs in the background, never with sleep loops.** Start
  `release.py watch <run-id>` (or `gh pr checks … --watch`) with Bash
  `run_in_background: true`. Several independent runs can be watched at
  once, one background command each. When a watch exits, read its output and
  report it. `watch` prints each job as it starts and finishes. It exits at
  the first failed job and prints that job's failed step and the log leading
  up to its first error.
- **On any failure, stop the release.** Report what failed, with the job, the
  failed step, the error excerpt and the run link, and what to fix. Do not
  cancel the failed run, and do not retry on your own. Tell the user that
  `/release` resumes once it is fixed.
- **Never force anything.** No force-push, no `--admin` merges, no merging
  past a failing check, no `git push --force` to release/candidate. When a
  precondition fails in a way these steps don't cover (a diverged
  release/candidate, an open PR that doesn't match), stop and ask.
- Temporary clones go in a fresh directory under the session scratchpad, never
  in the user's checkouts.
- Commits created here carry no `Co-Authored-By` or other attribution
  trailer.
- **Keep a record for the final summary** as you go: every version, tag, run,
  PR, branch move and decision reported along the way.

## Step 0: Preflight

```
python3 scripts/release.py preflight [--refresh <series> ...]          # human summary
python3 scripts/release.py preflight [--refresh <series> ...] --json   # same data, for decisions
```

Pass every `--refresh` given to `/release` to this and to every later
`preflight` run, so all of them decide the same way.

Show the summary to the user. It gives the last published version, the
version for this release, the lsp-server pin against lsp-server's main,
both repos' versions on main and on release/candidate, and the state of
each sandbox server tag. Steps 1–3 take
their decisions from it.

## Step 1: Shell main: version and lsp-server pin

### 1.1 Version bumped

Versions are `yy.mm.p`. The month is written without a leading zero, as
`MYSQL_VERSION_MINOR` and every tag so far write it (`26.9.5`, `26.10.0`).
`p` counts the month's releases from 0. The last published version is the
highest `v<version>` among published releases, prereleases included.

Main's version is **bumped** only when it is newer than the last published
version **and** is not from an earlier month than today. With 26.10.2
published and 26.10.3 on main, the release is 26.10.3 on 2026-10-19. On
2026-11-01, main needs a bump to 26.11.0. `preflight` applies this rule and
gives `release_version`, the version this release goes out as.

The report must show, on lines of their own:

```
   Last published version:   <last_release.version> (<pre-release|release>, <published_at>)
   Version for this release: <release_version>
```

- `step1_shell_version.bumped` is true: **done**. If it carries a note (main
  is newer, but is not the next `yy.mm.p`, for example it skips a number or
  is in a month still to come), show the note and ask before going on.
- Not bumped: open the bump PR to `release_version`:

  ```
  python3 scripts/release.py shell-bump-pr <release_version> --last <last_release.version>
  ```

  This creates branch `wip/version-<v>` with a single commit, `Updated version
  to <v>`, which changes only MYSQL_VERSION. It opens the PR as
  `[bypass-ci] Updated version to <v>`, since no test depends on the version.
  If a previous run already opened that PR, it reuses it.
  1. Wait in the background for the required checks, which `[bypass-ci]`
     reports quickly:
     `gh pr checks <N> -R mariadb-corporation/mariadb-shell --required --watch --fail-fast --interval 60`.
  2. Merge it with
     `gh pr merge <N> -R mariadb-corporation/mariadb-shell --squash --delete-branch`.
  3. Get the merge commit from
     `gh pr view <N> -R mariadb-corporation/mariadb-shell --json mergeCommit --jq .mergeCommit.oid`.
     The push to main starts MariaDB-Shell-CI-Publish. Find that run with
     `find-run --workflow shell-ci-publish.yml --event push --sha <merge sha>`
     and watch it. **Do not go on until it completes successfully.**
  4. Re-run `preflight` and confirm that main now has `<v>`.

### 1.2 lsp-server pin

The packages bundle `mariadb-lsp`, built from the lsp-server commit that
main's `src/lsp-server` submodule pins, and the release notes point at that
commit's tag. `step1_lsp_pin` compares the pin (`pin`) with lsp-server's
`main` (`main_sha`). A release that goes out with an old pin can't be fixed
afterwards without a new version, so the pin is checked on every run.

The report must show the pin and lsp-server's main, each as `<sha 9>`, and
what was decided.

- **`status` is `identical`:** the pin is the latest. **Done.**
- **`status` is `behind`:** the pin is ahead of lsp-server's main (a commit
  not merged there). Show both and ask whether to go on with it or stop;
  never move a pin backwards here.
- **`status` is `ahead` or `diverged`:** lsp-server's main has `ahead_by`
  commits the pin doesn't. `diverged` means the pin is not on main at all,
  which is expected when it was the head of an lsp-server pull request that
  was since squash-merged: say so. Show the commits one per line as
  `<sha 9> <subject>` (with `... and N more` when `ahead_by` exceeds the
  list), whether they change only LICENSE and Markdown files (`non_build`),
  and each `vcpkg_mismatches` entry. Then ask with AskUserQuestion, naming
  the number of commits:
  - **Move the pin (Recommended)** to `main_sha`.
  - **Keep the current pin**: the release bundles `pin`. Record the commits
    as `IGNORED` for the report and the final summary. The choice lives only
    in this run: a later `/release` asks again.

  When `vcpkg_mismatches` is not empty, the shell's configure would refuse
  that commit, so moving the pin needs a change in one of the two repos
  first: offer only **Keep the current pin** and **Stop**, and say what
  differs.

  On *Move the pin*:
  1. Open the PR:

     ```
     python3 scripts/release.py lsp-pin-pr <main_sha>
     ```

     It commits the new gitlink on top of main through the API, on branch
     `wip/lsp-server-<sha 12>`, and opens the PR. When the commits only
     change LICENSE and Markdown files it titles it `[bypass-ci] …`;
     otherwise MariaDB-Shell-CI runs on it in full, since the pin changes
     what is built. If a previous run already opened it, it reuses it.
  2. Wait in the background for its required checks:
     `gh pr checks <N> -R mariadb-corporation/mariadb-shell --required --watch --fail-fast --interval 60`.
     A failure stops the release as any other does: report it, with the
     PR, and leave the PR open.
  3. Merge it with
     `gh pr merge <N> -R mariadb-corporation/mariadb-shell --rebase --delete-branch`:
     it is one commit, and main keeps it without a `(#N)` suffix.
  4. As in 1.1, get the merge commit, find the MariaDB-Shell-CI-Publish
     run it started and watch it. **Do not go on until it completes
     successfully.**
  5. Re-run `preflight` and confirm that `step1_lsp_pin.status` is now
     `identical`.

The report must show the PR (number, link), whether it skipped CI, its
checks, the merge commit and the MariaDB-Shell-CI-Publish run, or the
commits kept out.

## Step 2: Plugins version and sandbox server index

### 2.1 / 2.2 Sandbox server builds

`step2_servers` holds, for each server series to ship (keyed `"11.4"`), the
`mariadb-X.Y.Z` tag to ship it at, which is the same tag `update-version`
picks. The series come from MariaDB's release API: every Stable LTS series
not past its end of life, from 11.4 on, the newest Stable rolling series, and
the newest Preview or RC series newer than those, with its `maturity` (`RC`,
`Preview`; `null` for the GA ones). Each gets its newest tagged point release
of that maturity. `preflight` compares
the tag with the sandbox server index on the plugins' main and gives a
`series_status`, decided the same way `update-version` decides it.

**Sandbox servers are decided by tag and by packaging, never by build
artifacts.** A series whose newest tag is already in the index, from a
published release whose `SERVER_SHA256SUMS` matches, is left alone: no build,
no index change, no tag in `server_tags`. That holds however old its build is,
because release assets don't expire and Actions artifacts do (after 90 days).
Rebuilding it would not even reproduce it: the builds aren't bit-for-bit
reproducible, so the same server version would be shipped again under new
checksums.

There are two exceptions, both reported as `refresh`:

- **Outdated packaging, detected.** The release notes record the commit that
  built each published server package. When any of the packaging files
  (`SANDBOX_PACKAGING_FILES` in `release.py`: the sandbox build workflows, the
  Linux builder, the prune and dependency-check scripts, the macOS deployment
  target in `cmake/macos_deployment_target.cmake`) differs between that
  commit and main, the published packages were made with an older recipe, and
  rebuilding the same version gives different packages on purpose (in
  2026-11, the packages started shipping their own OpenSSL). The reason names
  the files and the commit.
- **Forced with `--refresh <series>`,** for a change in what the build picks
  up that no file in this repo records, such as a new OpenSSL on the Windows
  runners.

If a release's notes don't record the build commit, the series stays
`unchanged` and its decision says so; mention it, and the user can pass
`--refresh` next time.

The report must first list the tags found, one line per series, before any
build starts:

```
   Server series to ship: 11.4 mariadb-11.4.14 · 11.8 mariadb-11.8.10 · 12.3 mariadb-12.3.4 · 13.1 mariadb-13.1.2 · 13.2 mariadb-13.2.1 (RC)
```

Then act on each series:

| `series_status` | Meaning | Action |
|---|---|---|
| `unchanged` | the index has this version, from a published release whose `SERVER_SHA256SUMS` matches, built with main's packaging files | none |
| `refresh` | the index has this version, but its published packages were built with packaging files that differ from main's, or the series was named with `--refresh` | needs packages from a build (below); report its reason |
| `new` | a newer tag than the index's, or a series not in the index | needs packages from a build (below) |
| `pending` | the index has this version, but in a release that isn't published (a resumed or abandoned release) | needs packages from a build (below) |
| `inconsistent` | the index has this version, but the published release doesn't carry it under those checksums: someone edited the index or the release by hand | **ask the user** (below) |
| `problem` | the tag is older than the index | stop: report it |
| `dropped` | the index has the series, but it is no longer among the series to ship (an LTS past its end of life, a rolling, Preview or RC series replaced by a newer one) | none: `update-version` leaves it out of the index |

For `new`, `pending` and `refresh`, `decision` says whether a usable build
exists. A successful run is only usable when it was built with main's
packaging files, and, for a forced `--refresh`, after the release it would
replace was published: `update-version` and publish-release take the newest
successful run of a tag, whatever it was built from.

| `decision` ends with | Action |
|---|---|
| `built by MariaDB-Sandbox-Server run N` | reuse it |
| `still running, wait for it` | watch that run (`pending_run`) |
| `never built`, `no successful build`, `artifacts expired`, `differed from main's, build it again`, `predates the release it would replace, build it again` | build it |

For `inconsistent`, show the reason and ask with AskUserQuestion. Give two
options: **Rebuild `<tag>` (Recommended)**, because a fresh build is the way
to be sure the index and the release agree, or **Stop**, so the user can fix
it by hand. On *Rebuild*, add `--refresh <series>` for it to the build below,
and pass `--refresh <series>` to `update-version` in 2.3, which replaces that
series' packages with the new build's. On *Stop*, stop the release.

Every series to build is started by one command, which makes the same
decision as `preflight` and starts a build only where it says "build it":

```
python3 scripts/release.py build-sandboxes [--refresh <series> ...]
```

Pass every `--refresh` given to `/release`, plus one for each `inconsistent`
series the user chose to rebuild. Before running it, say which tags will be
built and why, one line each: `Building mariadb-12.3.4 (12.3): never built`
(`--dry-run` lists them without starting anything). It starts each build on
main with `sign=true`, since only a signed build is titled `Sandbox Server
<tag>`, which is what `preflight`, `update-version` and Publish Release look
for (an unsigned one is `Sandbox Server <tag> (unsigned)`), and prints one
`<tag> (<series>): MariaDB-Sandbox-Server run N` line per build. A non-zero
exit means a run did not appear, or a series is blocked: report it.

Once its builds finish, each run waits for a `release-build` review that
releases its macOS and Windows signing, so watch every run it started, and
any `still running` one, with `release.py watch <run> --approve`, as for the
shell build in step 3. Start the watchers together, since the series are
independent, and report each build as `<tag>: MariaDB-Sandbox-Server run N —
<result>`.

The same builds can be made ahead of a release with `/sandbox-servers`; this
step then finds them as `built by` and builds nothing. Keep the list of tags built in this step (`BUILT_TAGS`). When
every `new`, `pending` and `refresh` series shows `built by`, and every `inconsistent`
one the user chose to rebuild has a new build, go on. A re-run of `preflight`
confirms it.

#### Galera library pin

The Linux packages ship the Galera library, built by the Linux builder from
one pinned release of MariaDB's fork (`ARG GALERA_TAG` and `ARG
GALERA_COMMIT` in `docker/linux-rocky9-server.Dockerfile`), the same for
every series. `step2_galera` compares that pin on main with the fork's newest
release. Report it on the line after the tags.

| `status` | Action |
|---|---|
| `current` | none |
| `unpinned` | none: main builds no Galera |
| `newer` | **ask the user** whether to move the pin to `latest`, before any sandbox build starts |

On *move*, open a PR on main that sets `GALERA_TAG` to `latest` and
`GALERA_COMMIT` to `latest_commit`, merge it once its checks pass, and
re-run `preflight`. The Dockerfile is a packaging file, so every series then
reports `refresh` and gets rebuilt with the new library. On *keep*, go on; a
later `/release` asks again.

### 2.3 Run update-version, PR the result

Run this even when the versions already match: a new server tag changes the
index without changing a version.

```
gh repo clone mariadb-corporation/mariadb-shell-plugins <scratch>/plugins -- --depth 1
cd <scratch>/plugins/tools && npm run update-version [-- --refresh <series> ...] 2>&1 | tee <scratch>/update-version.log
```

Add `--refresh <series>` for each series `preflight` reports as `refresh`,
and for each series rebuilt from an `inconsistent` state. `update-version`
does not detect outdated packaging itself; with `--refresh` it reports the
series as `refresh` too. It downloads artifacts only for `new`, `pending` and
refreshed series. It prints one `<series> <tag>: <status> -- <reason>` line
per series, and its status must match the one `preflight` gave. If they
differ, stop and report both.

- Non-zero exit: stop. Its "Refusing to write anything" list says why. Report
  it.
- The report must show:
  - **Plugins version: `<before>` → `<after>`.** Take them from update-version's
    `Current version:` and `New plugin version:` lines, and say `unchanged`
    when they match.
  - **Sandbox index changes**, one line per series, from the lines
    update-version prints under each tag:
    - `new or changed, to publish in v<v>: <platforms>`: these packages are
      updated in the index and get this release's URLs.
    - `unchanged, kept in v<x>: <platforms>`: these entries stay as they are.

    Then add the index summary line it prints
    (`sandbox_server_versions.json: <old versions> (from …) -> <new> (from …)`)
    and, when the file changed, the server versions that `git diff` shows
    added or removed.
  - The `server_tags = mariadb-… mariadb-…` line (`INDEX_TAGS`) and the
    artifact-expiry deadline.
- `git status --porcelain` is empty: **skipped**. Main already has this
  version and this index.
- Otherwise check for an open PR from `wip/version-<v>` on PLUGINS. If one is
  open, compare its diff with this one: reuse it if they match, ask if they
  differ. If none is open, create the branch, commit everything as `Updating
  version to <v>` (or `Update the sandbox server index for v<v>` when VERSION
  did not change), push it, and open the PR. **No `[bypass-ci]`**: the
  plugins' tests run on it. Put the update-version summary lines in the PR
  body.
  1. Wait for Shell Plugins CI to complete on the PR: every check, not only
     the required ones, so the `wip/**` push run counts too.
     `gh pr checks <N> -R mariadb-corporation/mariadb-shell-plugins --watch --fail-fast --interval 60`.
     Do not merge until all of them pass.
  2. Merge with `--squash --delete-branch`. Shell Plugins CI does not run on
     main, so the merge itself starts nothing to wait for.
  3. Re-run `preflight`.

The server tags to publish with are **`INDEX_TAGS`**: exactly the `new`,
`pending` and `refresh` series (and any `inconsistent` one rebuilt), whose
index entries now point at this release. `unchanged` series are never passed. Show the set and each tag's
status.

Every tag in `BUILT_TAGS` must be in `INDEX_TAGS`. A build made for a series
the index doesn't take means the two disagree: stop and report it.

## Step 3: Build and verify on release/candidate

From a fresh `preflight`:

1. **Require the versions to match**: `plugins.main_version ==
   shell.main_version`. If they differ, stop. `shell-release.yml`'s
   check-versions job would refuse the build anyway.
2. **Require fast-forwards**: `can_fast_forward` must be true for both
   repos. If release/candidate has diverged from main, stop and ask. Never
   force it.
3. **Decide what each release/candidate is built from (`TARGET`).** Commits
   on main are never left out silently. For each repo, `preflight` gives
   `ahead_by` and `ahead_commits`: what main has that release/candidate
   doesn't, oldest first.
   - **`ahead_by` is 0:** `TARGET` is `rc_sha`; nothing to decide.
   - **`rc_version` differs from `main_version`:** release/candidate must
     move, since main carries this release's version. `TARGET` is
     `main_sha`, and every commit comes with it. List them in the report as
     included; no question.
   - **This run moved the lsp-server pin (1.2):** the same, for the shell.
     The user already chose the new pin, and leaving release/candidate
     behind would build the old one. `TARGET` is `main_sha`; list the
     commits as included, with no question for the shell.
   - **Same version on both, but main is ahead:** ask. Show the commits of
     each such repo, one per line as `<sha 9> <subject>` (with `... and N
     more` when `ahead_by` exceeds the list), then ask with AskUserQuestion,
     one question per repo, in the same call when both need one, each naming
     the repo, the release/candidate version and the number of commits:
     - **Include them**: fast-forward release/candidate to main. `TARGET` is
       `main_sha`.
     - **Ignore them**: release/candidate stays where it is and the release
       is built from it. `TARGET` is `rc_sha`, and the commits are recorded
       as `IGNORED` for that repo.

   Either answer works for either repo: the build is started on the
   shell's release/candidate and bundles the plugins' release/candidate, so
   it builds exactly the two `TARGET`s.

   The decision lives only in this run: a later `/release` asks again, from
   what main has then. The report must show, per repo, `TARGET`, the commits
   it includes, and the commits ignored, if any.
4. **Reuse a signed build that already exists.** If neither release/candidate
   moves (each `TARGET` is its `rc_sha`), list the MariaDB-Shell-Release runs
   for the shell `TARGET`
   (`find-run --workflow shell-release.yml --event workflow_dispatch --sha <sha> --timeout 0`).
   Take the newest one created after the plugins release/candidate head
   commit, whose date is from
   `gh api repos/mariadb-corporation/mariadb-shell-plugins/commits/<plugins rc sha> --jq .commit.committer.date`.
   Only a signed build can be reused. A succeeded run is signed when it
   carries both a `macos-signed-<Team ID>` and a `windows-signed` artifact:
   `gh api repos/mariadb-corporation/mariadb-shell/actions/runs/<run>/artifacts --jq '.artifacts[].name' | grep -E '^(macos|windows)-signed'`.
   - If it succeeded and is signed, use it as `BUILD` and go to 7.
   - If it is still running, use it as `BUILD` and approve and watch it as
     in 6. If it then succeeds without the marker, it was started by hand
     without signing: start a new build as in 6.
   - If there is none, or only failed or unsigned ones, start a build as in
     6 without moving a branch.
5. **Move release/candidate, plugins first, then the shell.** Fast-forward
   each branch whose `TARGET` is not its `rc_sha` to that
   exact SHA. If main moved since `preflight`, re-run it and go back to 3,
   since the commits to decide on have changed.

   ```
   python3 scripts/release.py push-rc plugins <plugins TARGET>
   python3 scripts/release.py push-rc shell   <shell TARGET>
   ```

   A push starts nothing: the build is started in 6.
6. **Start the build**, unless 4 found one to reuse. It always signs the
   macOS and Windows packages, and notarizes the macOS ones:

   ```
   python3 scripts/release.py start-build --expect-sha <shell TARGET>
   ```

   It refuses to start when the shell's release/candidate is not at
   `TARGET`, dispatches `shell-release.yml` on release/candidate with
   `sign=true`, and prints the run it started; that run is `BUILD`. If it
   reports that the run builds another commit, release/candidate moved:
   cancel that run and go back to 3.

   **Approve the build.** The run stops twice in the `release-build`
   environment, whose required reviewers hold it in `waiting` until one of
   them approves: at its first job, and at the signing jobs once every
   platform has built. Approve the first before watching:

   ```
   python3 scripts/release.py approve-build <BUILD>
   ```

   It waits for the review to appear, approves it, and prints that it did.
   If the user running `/release` is not a reviewer, it exits 1 and names who
   is: report that, give the run link, and wait for the approval (`watch`
   keeps polling meanwhile; a run left unapproved for 30 days fails). If it
   reports no review pending, the run is already past the gate: say so and
   go on.

   Then watch `BUILD` with `release.py watch <BUILD> --approve`, which
   approves the signing review when the run reaches it. If the user is not a
   reviewer, the watch says once who is and keeps polling: report that with
   the run link.
7. **Verification.** Verify Packages starts by itself when the build
   finishes. Find its run with
   `find-run --workflow verify-packages.yml --title "Verify build <BUILD>" --timeout 900`.
   If no run appears, start it by hand with
   `gh workflow run verify-packages.yml -R mariadb-corporation/mariadb-shell -f run_id=<BUILD>`.
   Watch it. Success alone is not enough: confirm that the build carries the
   signing markers, which are what made Verify Packages check the macOS
   signatures and Gatekeeper and the Windows Authenticode signatures, and that the verification run carries the
   artifact publish-release gates on:

   ```
   gh api repos/mariadb-corporation/mariadb-shell/actions/runs/<BUILD>/artifacts --jq '.artifacts[].name' | grep -E '^(macos|windows)-signed'
   gh api repos/mariadb-corporation/mariadb-shell/actions/runs/<VERIFY>/artifacts --jq '.artifacts[].name' | grep -x "verified-build-<BUILD>"
   ```

The report must show each release/candidate as `<old sha> → <new sha>` (or
`unchanged`), the commits included and ignored from 3, the build and verification runs with their workflow names, who
approved each of the build's two environment reviews (`/release`, or a
reviewer by hand), the signing markers (the macOS one with its Team ID, the
Windows one with the publisher from its `signed.txt`) and the
verification marker artifact.

## Step 4: Publish

1. Check whether `gh release view v<v> -R mariadb-corporation/mariadb-shell`
   already finds a published release. publish-release would update it.
2. **Check that main has not moved past the build.** A build can take over
   an hour, and PRs keep merging meanwhile. Re-run `preflight` and compare:
   - **Shell:** `shell.main_sha` against the build's `headSha`
     (`gh run view <BUILD> -R mariadb-corporation/mariadb-shell --json headSha`).
   - **Plugins:** `plugins.main_sha` against the plugins commit the build
     bundled. That commit is the plugins release/candidate head when the
     build started: the SHA `push-rc` moved it to, or `plugins.rc_sha` when
     the branch did not move.

   For each repo that moved, list the commits the build does not have, with
   their PR numbers, from
   `gh api repos/<repo>/compare/<built sha>...<main sha> --jq '.commits[] | "\(.sha[0:9]) \(.commit.message | split("\n")[0])"'`.
   Mark the ones the user chose to ignore in step 3 (`IGNORED`) as
   `ignored in step 3`: they are left out by decision. Only the others mean
   main moved past the build. Also note whether the version on main changed.
   That is a warning, not a failure: the build is still valid, it just
   doesn't have those commits.
3. **A real publish needs the user's confirmation; a dry run does not.**
   Without `--dry-run`, first show a **pre-publish summary**. It is the
   final summary table, filled in from steps 1–3, with the Publish row
   holding what is about to be sent:
   - the exact `gh workflow run publish-release.yml …` inputs: `run_id`,
     `prerelease`, `dry_run=false`, and `server_tags`, or "none";
   - the release it creates: tag `v<v>`, title `MariaDB Shell <v>`,
     pre-release or official, at the MariaDB-Shell-Release run's commit;
   - the source tags it creates first (4.4): `mariadb-shell-v<v>` in
     mariadb-shell-plugins and in lsp-server, each with the commit it names;
   - the MCP server image it then pushes to Docker Hub,
     `mariadb/mariadb-shell-mcp-server:<v>` (plus `X.Y` and `latest` when
     `v<v>` is the newest release);
   - anything unusual seen along the way, each on its own line: a version
     note from step 1, an inconsistency and how it was resolved, a series
     republished as `refresh` (with its reason: outdated packaging, or `--refresh`), a cancelled
     run, a release `v<v>` that already exists (it would be updated),
     artifacts that expire within 7 days, the commits ignored in step 3 (per
     repo, as a reminder that the release leaves them out), or **main moved
     past the build** (from 2), with the list of commits the release would
     not include beyond those.

   Then ask with AskUserQuestion. Give two options: **Publish v<v>**, naming
   pre-release or official, and **Stop**, which publishes nothing. When main
   moved past the build (by commits other than those ignored in step 3), add
   a third option between them: **Rebuild with the latest main**. It goes
   back to step 3, which asks again about every commit release/candidate
   lacks, then builds, verifies and shows this summary again. If main's
   version changed, it goes back to step 1 instead. Do not dispatch anything
   until the answer is *Publish*. On *Stop*, end with the summary, state that
   nothing was published, and say that `/release` picks up here again
   because every earlier step is already done.

   With `--dry-run` there is no question, but a main that moved past the
   build is still reported, with its commits, in the step report and the
   final summary.
4. **Tag the bundled sources** (real publish only). The release notes
   point at the source of what the packages bundle from other repos by a tag
   at the exact commit built, and publish-release refuses a real publish
   while either tag is missing or names another commit. Tag them, with the
   plugins commit the build bundled (from 2):

   ```
   python3 scripts/release.py tag-sources <v> --build <BUILD> --plugins-sha <plugins commit>
   ```

   It reads the lsp-server commit from the `src/lsp-server` submodule at the
   build's commit, creates `mariadb-shell-v<v>` in mariadb-shell-plugins and
   lsp-server, and reports each tag as `created` or `already there`.
   Report both. If it exits 1 because a tag already names another commit,
   stop and show it. That tag is left from an earlier `/release` of the same
   version whose build was replaced: when `v<v>` was never published, ask
   with AskUserQuestion whether to delete the stale tag
   (`gh api -X DELETE repos/<repo>/git/refs/tags/mariadb-shell-v<v>`) and
   tag again, or stop. When `v<v>` is published, never touch the tag: stop
   and report it.

   With `--dry-run`, skip this. publish-release only warns about the missing
   tags, and the report says so.
5. Note the time and dispatch:

   ```
   gh workflow run publish-release.yml -R mariadb-corporation/mariadb-shell --ref main \
       -f run_id=<BUILD> -f prerelease=<true unless --official> -f dry_run=<true if --dry-run> \
       [-f server_tags="<tag> <tag> ..."]
   ```

   Pass `server_tags` with exactly the tag set from 2.3, space-separated, and
   leave it out when the set is empty. publish-release fails on a tag it finds
   no successful build for. Report the inputs given. For a real publish they must be
   exactly the ones the user confirmed. If anything changed since, for
   example main moved or a newer build appeared, show the pre-publish
   summary again and ask again.
6. Find the run. Its title is `Publish (version from build) from run <BUILD>`,
   or `Dry run (version from build) from run <BUILD>` for a dry run:

   ```
   find-run --workflow publish-release.yml --event workflow_dispatch --title "<title>" --created-after <time>
   ```

   Then watch it. Report every `::warning::` in its log, because a server line
   it could not resolve is only a warning there.
7. Report the result:
   - **Real publish:** `gh release view v<v> -R mariadb-corporation/mariadb-shell --json url,isPrerelease,assets`,
     giving the URL, the pre-release flag and the asset count. Then the
     run's `mcp-server-image` job: the Docker Hub tags from its summary
     (`X.Y.Z`, plus `X.Y` and `latest` when this is the newest release). The
     image is built from the published release, so when only that job
     failed, the release stands: report the failure, and after the fix
     rebuild the image alone with
     `gh workflow run mcp-server-image.yml -R mariadb-corporation/mariadb-shell -f version=<v>`.
   - **Dry run:** the `dry-run-assets-<BUILD>` artifact on the run. State
     plainly that nothing was published. Running `/release` again without
     `--dry-run` publishes the same build, because every earlier step is
     `skipped` or reused.

## Final summary

End with one table that holds everything the steps reported, so it can be
read on its own. Use one row per item, and `—` when a step had nothing to do:

| Item | What to put |
|---|---|
| Mode | pre-release or official; dry run or real publish |
| Last published version | version, pre-release or not, date |
| Version for this release | the version, and whether main had to be bumped |
| Shell version bump | the PR (number, link) and the MariaDB-Shell-CI-Publish run after its merge, or "already bumped" |
| lsp-server pin | the pin before → after; the pin PR (number, link), whether it skipped CI, and the MariaDB-Shell-CI-Publish run after its merge; or "already the latest"; or the lsp-server commits kept out by the user's choice |
| Server series | each series to ship and its tag (a Preview or RC marked with its maturity), and any series dropped |
| Sandbox server builds | per tag: its `series_status` (for `refresh`, its reason), then not needed (unchanged), reused or built, with its MariaDB-Sandbox-Server run and result; any inconsistency and the user's answer |
| Plugins version | before → after |
| Sandbox index | per series: packages updated (to this release) or kept (in which release) |
| Plugins PR | the PR (number, link) and its Shell Plugins CI result, or "no changes" |
| release/candidate | shell and plugins: old → new SHA, or unchanged; the commits included, and those ignored by the user's choice in step 3 |
| Build | MariaDB-Shell-Release run, link, whether it was reused or new, its two environment approvals (`/release`, by hand, or not needed), and the macOS signing marker with its Team ID |
| Verification | Verify Packages run, link, marker artifact |
| Source tags | `mariadb-shell-v<v>` in mariadb-shell-plugins and lsp-server, each with its commit and `created` or `already there`; "skipped (dry run)" |
| Publish | Publish Release run, link, the inputs given (prerelease, dry_run, server tags); for a real publish, the user's confirmation |
| Server tags shipped | the set from 2.3 and why, or none |
| Result | release URL, pre-release flag and asset count, or "dry run, nothing published" with the assets artifact |
| MCP server image | the Docker Hub tags pushed, or the failure; "—" for a dry run |
| Deadlines | the artifact-expiry date update-version reported, when relevant |
| Runs cancelled | any, with the reason |
