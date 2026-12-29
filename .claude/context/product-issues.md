# Known Product Issues

Back to the index: [../PROJECT_CONTEXT.md](../PROJECT_CONTEXT.md).

The product issues that are known and not fixed yet, and only those. An entry names, in brackets, the docs page that describes the current behaviour, if one does. **When an issue is fixed, update that page and delete the entry** (git history keeps the record).

## Shell, Output and Reports

- **`track_system_variable`** accepts only `sql_mode`, and on MariaDB the shell ignores what tracking reports, since the server misses a bare `SET @@sql_mode` (MDEV-43079, MARIADB_PORT.md §13.2). It is left out of the guides.
