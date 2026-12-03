<!-- Copyright (c) 2024, 2025, Oracle and/or its affiliates.
Copyright (c) 2026, MariaDB plc.

This program is free software; you can redistribute it and/or modify
it under the terms of the GNU General Public License, version 2.0,
as published by the Free Software Foundation.

This program is designed to work with certain software (including
but not limited to OpenSSL) that is licensed under separate terms, as
designated in a particular file or component or in included license
documentation.  The authors of MySQL hereby grant you an additional
permission to link the program and your derivative works with the
separately licensed software that they have either included with
the program or referenced in the documentation.

This program is distributed in the hope that it will be useful,  but
WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See
the GNU General Public License, version 2.0, for more details.

You should have received a copy of the GNU General Public License
along with this program; if not, write to the Free Software Foundation, Inc.,
51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA -->

# MRS Metadata Schema

The MariaDB REST Service metadata schema is managed by the MariaDB Schema Management (`msm`) plugin of MariaDB Shell. Please make sure to install the MariaDB Shell for VS Code extension before working with the MRS metadata schema.

The SQL in `./mariadb_rest_service.msm.project/development/` is the source of truth for the schema. Change tables, views, routines, triggers and events in that SQL, preferably through msm: the schema diagrams of the VS Code extension's MSM Projects view, or `msm.set.schema_statements()` with plain `CREATE` and `DROP` statements. msm then keeps the schema snapshot, the diagrams and the next update script in step. The EER diagrams `MRS` and `MRS Status` are MSM schema diagrams, kept in `./mariadb_rest_service.msm.project/development/sections/160_schema_diagrams.sql` (MSM Section 160). The MySQL Workbench model they came from is no longer used.

## Audit log triggers

MRS relies on a dedicated audit log table that tracks all changes to the MRS metadata. The audit log is implemented via triggers on each table that holds relevant data, in `./mariadb_rest_service.msm.project/development/sections/150-40_audit_log_triggers.sql`.

The triggers used to be generated from the Workbench model by `./mariadb_rest_service.msm.project/development/wb/Audit_Log_Triggers_grt.py`, which is kept for reference until an msm extension generates them from the schema. Until then, when a column of a tracked table changes, update that table's `AFTER INSERT`, `AFTER UPDATE` and `AFTER DELETE` audit log triggers by hand.

## Generating the defaultStaticContent for config.data

In order to serve a welcome landing page when the root URI of a MariaDB REST Daemon configured for MRS is accessed (e.g. https://localhost:8440), a list of static files are defined in the `defaultStaticContent` section of the configuration JSON options as well as the `directoryIndexDirective` is set to `index.html`.

These static files are stored in the `./mariadb_rest_service.msm.project/development/default_static_content/` directory.

Please Note: Whenever changes are made to any of those files the following script needs the be run.

The script `./prepare_default_static_content.sh` and the corresponding NPM SCRIPTS entry can be used to generate a `./mariadb_rest_service.msm.project/development/sections/140-40_default_static_content.sql` file.

Please note, that the `./prepare_default_static_content.sh` script requires the installation of the following dependencies.

```sh
$ sudo npm install html-minifier-terser -g
$ brew install gettext
$ brew link --force gettext
```

## Process to update the MRS Metadata Schema

1. Change the schema objects in the development SQL, preferably through msm (see above). New id columns and foreign keys to them use the `UUID` type; single-column primary keys get the default `UUID_v7()`.
2. If a table tracked in the audit log changed, update its audit log triggers in `./mariadb_rest_service.msm.project/development/sections/150-40_audit_log_triggers.sql`.
3. Update other files in the `./mariadb_rest_service.msm.project/development/sections/` directory as needed.
4. In MariaDB Shell with the msm plugin, run `msm.prepare_release(schema_project_path="./mariadb_rest_service.msm.project", version=..., next_version=...)` (`msm.prepareRelease()` in JavaScript, `msm prepare-release` on the command line). This will create the release file and in the `./mariadb_rest_service.msm.project/releases/versions/` folder, as well as an update script in the `./mariadb_rest_service.msm.project/releases/updates/` folder.
5. Update the content of the new update file in the `./mariadb_rest_service.msm.project/releases/updates/` folder.
6. Run `msm.generate_deployment_script(schema_project_path="./mariadb_rest_service.msm.project", version=...)`. This will create the final deployment script file and in the `./mariadb_rest_service.msm.project/releases/deployment/` folder.
7. The `k_schema_version` constant in `mysqlshdk/libs/mrs/metadata.h` needs to be updated to reflect the new version.

The scripts are schema-agnostic: the schema is named only in `CREATE SCHEMA` and `USE`, and the schema and role names carry the `/*<msm:schema_prefix>*/` and `/*<msm:schema_postfix>*/` placeholders (see `msm.project.json`). Do not qualify object names with the schema anywhere else, including routine and trigger bodies.
