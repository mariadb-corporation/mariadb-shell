# Product Issues Found While Writing the Docs

Back to the index: [../PROJECT_CONTEXT.md](../PROJECT_CONTEXT.md). Context for the docs work is in [docs-ref.md](docs-ref.md).

These were found by testing a 26.9.5 build (osx, arm64, for MariaDB 13.1.0) against MariaDB 12.3.2 sandboxes, unless an entry says otherwise. The docs describe the current behavior, so **when one is fixed, update the page named in brackets and delete the entry here** (git history keeps the record). "Help" means the built-in `\?` text.

## Product bugs (behavior)

### Shell, Output and Reports

- **`track_system_variable`** accepts only `sql_mode`, and on MariaDB the shell ignores what tracking reports, since the server misses a bare `SET @@sql_mode` (MDEV-43079, MARIADB_PORT.md §13.2). It is left out of the guides.
- **Argument completion splits the line on spaces only**, so a quoted or tab-separated argument isn't completed. [using-mariadb-shell/autocompletion.md]
