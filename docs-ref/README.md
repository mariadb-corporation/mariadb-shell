# Reference docs (GitBook source + offline preview)

`docs-ref/` holds the **reference documentation** for MariaDB Shell, written
for the MariaDB documentation at <https://mariadb.com/docs/>. That site is
GitBook, which cannot build offline, so this folder also carries a small
[Docusaurus](https://docusaurus.io/) site that renders the same files in the
mariadb.com/docs theme.

The setup, theme and npm scripts are the same as those of `docs-ref/` in the
[MariaDB AI Plugins](https://github.com/mariadb/ai-plugins) repository; keep
the two in step when either changes. The one addition here is the generated
[API Reference](#api-reference).

| Path | What it is |
| --- | --- |
| `content/` | **The GitBook source.** Markdown plus GitBook blocks, laid out as a GitBook space. This is what gets ported. |
| `content/SUMMARY.md` | GitBook's navigation. The preview's sidebar is generated from it, so it is the only place the page tree is defined. |
| `content/README.md` | A stand-in for the Tools space landing page. Only its `### MariaDB Shell` and `### MariaDB REST Service` sections, under `## Community Tools`, are meant for porting. |
| `content/community/README.md` | A stand-in for the Community Tools page. Only its `## MariaDB Shell` and `## MariaDB REST Service` sections are meant for porting. |
| `content/community/mariadb-shell/` | The MariaDB Shell docs. |
| `content/community/mariadb-rest-service/` | The MariaDB REST Service (MRS) docs. Its REST SQL reference is checked against the ANTLR grammar in `mysqlshdk/libs/mrs/antlr_grammar/`, whose railroad diagrams go to `content/.gitbook/assets/mariadb-rest-service/sql/` (see below). |
| `content/community/mariadb-shell/api-reference/` | **Generated** from the shell's built-in help by `npm run api`. Never edit these pages: change the help text in the sources and regenerate. |
| `content/.gitbook/assets/` | Images, as GitBook stores them. Reference them as `.gitbook/assets/<file>` (with the right `../` depth). |
| `docusaurus.config.js`, `sidebars.js`, `src/`, `static/` | The preview site only. Never ported. |
| `scripts/api_reference.py` | The API Reference generator. Never ported. |

## Preview

```sh
cd docs-ref
npm ci            # once
npm start         # live reload  → http://localhost:3000/docs/tools/community/mariadb-shell
npm run build     # static build → build/, then: npm run serve
```

From the repository root: `npm run docs-ref`, `npm run docs-ref:build`,
`npm run docs-ref:serve`.

The build fails on a broken link, a missing `content-ref` target, a link to a
heading anchor that GitBook doesn't publish, or a `description` over 200
characters, so a clean build is a useful check before porting.

## API Reference

The pages under `content/community/mariadb-shell/api-reference/` document every global
object, module and class of the Python API, function by function. They are
generated from the help built into the shell, the same text `\? <topic>`
prints, so they only describe what the build actually provides. Regenerate them
after changing any help text, and commit the result with that change:

```sh
cd docs-ref
npm run api       # or, from the repository root: npm run docs-ref:api
```

The script runs `bld/bin/mariadb-shell --export-help=<file>`, a hidden option
that writes the help of the Python API as JSON, so build the shell first. It
then rewrites the whole `api-reference/` folder and its subtree in
`content/SUMMARY.md`.

The pages also cover the plugins included in the release packages, which live
in the `mariadb-shell-plugins` repository and are listed in
`plugins/external-plugins.txt` (the release workflows bundle the same list).
The script takes them from `origin/release/candidate`, the branch the release
bundles, of a clone next to this repository (`../mariadb-shell-plugins`), whatever branch
that clone has checked out; run `git fetch` there first. It runs the shell
with a temporary configuration folder that holds only those plugins, so other
plugins installed on the machine are left out. Run
`python3 scripts/api_reference.py --help` for the options that change the
binary and where the plugins come from.

CI checks that the committed pages are current: after building the shell, it
runs the script with `--check` against `release/candidate` of the plugins
repository, and fails if any page differs. When it fails, regenerate and
commit the pages. A change on `release/candidate` that touches the help of a
plugin also makes this check fail, on the next pull request of this
repository, until someone regenerates the pages.

The script, with or without `--check`, also fails when a global object or
module of the reference is missing from the table of the hand-written
[Global Objects](content/community/mariadb-shell/getting-started/global-objects.md)
page, so a newly bundled plugin global gets an introduction there too. That
page describes what each object is for and links to the guides; leave the
lists of functions to the reference.

It fails as well when the table of objects and operations in
[Command Line Integration](content/community/mariadb-shell/using-mariadb-shell/command-line-integration.md)
differs from what command line integration exposes: an object or operation
missing from the table, or listed but not available. The shell's
`--export-help` writes that list too, built the same way as the objects of a
`mariadb-shell -- <object> <operation>` call, bundled plugins included.

### Help topics in the guides

The general topics of the shell's help, such as `\? connection compression`,
are placed in the guide pages that cover the same ground, not in the API
Reference. A guide marks where a topic goes, or one section of a topic, and the
script fills in the text between the markers:

```markdown
<!-- help: Connection Compression -->
<!-- /help -->

<!-- help: Connection > SSL Mode -->
<!-- /help -->
```

Never edit between the markers; `--check` fails when a region differs from the
help. Write what the guide adds to the topic, such as examples and
MariaDB-specific notes, before or after the region. The topic's headings
are nested under the guide heading the region sits in. The section name
`(introduction)` selects the text before a topic's first heading, and
`First .. Last` a run of sections; the run is how to reach a section whose
name the topic repeats, such as the "Description" after each provider's
options in Remote Storage. A nested heading named just "Description" is left
out, since the guide's heading already says what the text is about.

A topic placed in the guides links to the top of the guide page when all of its
regions are on that page. A topic spread over several pages names the page its
links go to, usually their parent, with `<!-- help-home: Remote Storage -->`.

A topic placed in the guides, whole or by sections, gets no page of its own:
`\? <topic>` in the API Reference points to its whole-topic region, or else to
the region of its first section. So that nothing is lost with the page, the
script fails when such a topic has a section that no guide places. A section
that is wrong or irrelevant for MariaDB Shell is marked where it would have
gone, and the guide's own text stands in for it:

```markdown
<!-- help-skipped: Connection > Authentication method -->
```

When a guide page already covers a whole topic better than the help does, it
names the topic without a section. The topic then gets no page, and its links
point to that guide page:

```markdown
<!-- help-skipped: Command Line -->
```

Every topic of the help is placed or skipped in a guide. A topic added to the
help later, and not placed yet, becomes a page under `api-reference/help-topics/`
until a guide takes it in; the folder and its entries exist only while there is
such a topic.

The script stops when the help contains markup it cannot convert. The
conversion mirrors the console formatting in `mysqlshdk/libs/textui/textui.cc`
(`format_markup_text()`); extend both when the help gains new markup.

## Publishing the preview on a web server

`npm run build` writes a self-contained static site to `build/`. Every page is
a directory with an `index.html`, so no rewrite rules are needed.

The site is built for the path **`/docs/`**, like mariadb.com/docs. To serve it
from somewhere else, set the path at build time; it must match where the
files end up:

```sh
DOCS_BASE_URL=/mariadb-shell-docs/ npm run build
```

### Apache httpd

Copy the **contents** of `build/` into the directory served at that path, for
example `DocumentRoot/docs/`. Include `.htaccess`, which the build generates
with the matching `ErrorDocument 404` line:

```sh
rsync -a --delete build/ user@host:/var/www/html/docs/
```

Apache's defaults do the rest: `mod_dir` serves `index.html` and redirects
`/docs/tools/community/mariadb-shell` to the trailing-slash URL. For `.htaccess` to
take effect, the directory needs `AllowOverride FileInfo` (or `All`). Without
it, everything still works except that unknown URLs get Apache's own 404 page.

## Writing pages

Follow the MariaDB documentation conventions, since the pages go there
unchanged. The canonical guides live in the `mariadb-docs` repository:
`dev-docs/gitbook-syntax.md` and `dev-docs/style-guide.md`. The short version:

- Every page starts with frontmatter carrying a `description:`. GitBook shows it
  under the title, and so does the preview.
- One `#` title per page, sections from `##`, headings in Title Case.
- Use GitBook blocks — `{% hint %}`, `{% tabs %}`, `{% code %}`,
  `{% content-ref %}`, `{% columns %}` — not plain-Markdown lookalikes. Hint
  styles are `info`, `warning`, `danger` and `success` only.
- Links within the space are relative `.md` links. Add every new page to
  `content/SUMMARY.md`, or it is not in the navigation.
- American English, second person, present tense, no "simply"/"currently".
  `scripts/check_spelling.py` (codespell) checks the spelling of every
  Markdown file of the repository, and CI runs it on every pull request. A
  generated API Reference page is fixed in the help text or docstring it
  comes from.

Specific to MariaDB Shell:

- Document only what this build ships. JavaScript mode, the X DevAPI,
  AdminAPI, the upgrade checker and the binlog utilities are not part of
  MariaDB Shell; [`differences-from-mysql-shell.md`](content/community/mariadb-shell/getting-started/differences-from-mysql-shell.md)
  is the one page that names them.
- Python is the only scripting language, so API names are snake_case
  (`util.dump_instance`), while option dictionary keys stay camelCase
  (`{"threads": 8}`).
- The shell's built-in help (`\? <topic>`) is the authority on options and
  defaults; check a page against it, and against the code, rather than against
  the MySQL Shell manual.

## MariaDB REST Service Grammar Tools

The REST SQL reference in `content/community/mariadb-rest-service/rest-sql-reference/`
follows the ANTLR reference grammar `mysqlshdk/libs/mrs/antlr_grammar/MRSParser.g4`
(kept rule for rule in step with the shell's bison grammar). After a grammar
change, run from the repository root:

```sh
npm run docs-ref:mrs-grammar-docs   # update the ```antlr rule blocks, list undocumented rules
npm run docs-ref:mrs-diagrams       # re-render the railroad diagrams, delete those of removed rules
```

Both need only Python 3. See `mysqlshdk/libs/mrs/antlr_grammar/README.md`.

## How the preview renders GitBook blocks

[`docusaurus-plugin-gitbook`](https://github.com/jasny/docusaurus-plugin-gitbook)
does most of the work. [`src/remark/gitbook-extras.js`](src/remark/gitbook-extras.js)
fills three gaps, without patching the package:

- **`{% content-ref %}`** has no transformer in the plugin, and its tokenizer
  does not accept a hyphen in a block name. A pre-pass renames the block, and a
  transformer renders it as a link card titled after the target page.
- **Blocks nested in other blocks** (a `content-ref` inside a `column`) are
  dropped by the plugin's own transformers; each block is given its full inner
  source instead.
- **The `description`** is rendered as the lead paragraph, and **directory
  links** (`[x](dir/)`) are resolved to the directory's `README.md`.

[`src/remark/gitbook-heading-ids.js`](src/remark/gitbook-heading-ids.js)
makes the preview's checks match GitBook's:

- **Heading ids** follow GitBook's rules, not Docusaurus's. GitBook keeps dots
  and underscores (`### View.find` → `#view.find`, where Docusaurus makes
  `#viewfind`), numbers duplicates in one namespace with `{% tab %}` titles,
  and gives h5 and h6 no id. With `onBrokenAnchors: 'throw'`, a link to an
  anchor that GitBook doesn't publish fails the build. The rules are a port of
  the fragment checker in mariadb-docs (`.claude/hooks/fragcheck.py`).
- **A `description` over 200 characters** fails the build, because GitBook
  cuts it there, mid-word.

[`src/theme/Navbar`](src/theme/Navbar/index.js) adds the space-tab row of the
mariadb.com/docs header, and [`src/css/mariadb-gitbook.css`](src/css/mariadb-gitbook.css)
carries the theme, with the color scales copied from the live site in both
light and dark mode.

Not rendered: `{% include %}` (shown as a placeholder by the plugin), Font
Awesome page icons in the sidebar, and GitBook's search.

## Porting to mariadb-docs

The target is the **Community Tools** folder of the Tools space
(`tools/community/` in `mariadb-corporation/mariadb-docs`, published at
`https://mariadb.com/docs/tools/community/`). `content/` mirrors the space
(`tools/`), so the preview uses the same URL layout, and the images stay in
the space's `.gitbook/assets/`.

1. Copy `content/community/mariadb-shell/` to `tools/community/mariadb-shell/`
   and `content/community/mariadb-rest-service/` to
   `tools/community/mariadb-rest-service/`, and any images from
   `content/.gitbook/assets/` to `tools/.gitbook/assets/` (including the
   `mariadb-rest-service/` folder).
2. Add the `* [MariaDB Shell](community/mariadb-shell/README.md)` and
   `* [MariaDB REST Service](community/mariadb-rest-service/README.md)`
   subtrees from `content/SUMMARY.md` to the `* [Community Tools]` entry of
   `tools/SUMMARY.md`.
3. Add the `## MariaDB Shell` and `## MariaDB REST Service` sections of
   `content/community/README.md` to `tools/community/README.md`, and the
   `### MariaDB Shell` and `### MariaDB REST Service` sections of
   `content/README.md` to the `## Community Tools` section of
   `tools/README.md`.
4. Copy the files unchanged. Keep links to other spaces as absolute URLs
   (`https://mariadb.com/docs/server/security/cve`), not link aliases. In
   mariadb-docs, a bot rewrites aliases on every PR, and the synced files must
   stay identical to these, so that a contributor's edit to a synced page in
   mariadb-docs can be applied here as a PR.
5. Run `docs-check` in mariadb-docs before opening the PR.
