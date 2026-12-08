---
description: >-
  The global objects, modules and classes that MariaDB Shell provides in Python mode, with every function and property.
---

# API Reference

These pages describe the objects that MariaDB Shell makes available in Python mode, and the objects of the plugins included in the release packages. They are generated from the help built into the shell, which you can also read in the shell itself: run `\? <name>`, for example `\? util.dump_instance`, or call the `help()` method of an object, for example `util.help("dump_instance")`.

Names follow the Python convention: functions and properties use snake\_case. Keys of option dictionaries keep their camelCase names, for example `{"threads": 8}`.

## Global Objects

| Name | Description |
| --- | --- |
| [`shell`](shell.md) | Gives access to general purpose functions and properties. |
| `session` | The global session, a [`mysql.ClassicSession`](mysql-classic-session.md), or `None` when the shell is not connected. |
| [`util`](util.md) | Global object that groups miscellaneous tools like dump, load, copy, and table import and export. |
| [`sandbox`](sandbox.md) | Deploy and manage local MariaDB and MySQL server sandbox instances. |
| [`plugins`](plugins.md) | Plugin to manage MariaDB Shell plugins |
| [`msm`](msm.md) | Plugin to manage database schemas. |
| [`mcp`](mcp.md) | Hosts the MCP Server functionality for the MariaDB AI Plugins. |
| [`dba`](dba.md) | Deploys and manages MariaDB Server and MariaDB Galera Cluster deployments. |
| [`rest`](rest.md) | Global object for the MariaDB REST Service (MRS). |
| [`task`](task.md) | Follow and cancel background tasks. |

## Modules

| Name | Description |
| --- | --- |
| [`mysql`](mysql.md) | Encloses the functions and classes available to interact with a MariaDB server using the traditional MySQL Protocol. |

## Classes

| Name | Description |
| --- | --- |
| [`shell.ShellContextWrapper`](shell-shell-context-wrapper.md) | Holds shell context which is used by a thread, gives access to the shell context object through get\_shell(). |
| [`mysql.ClassicResult`](mysql-classic-result.md) | Allows browsing through the result information after performing an operation on the database through the MySQL Protocol. |
| [`mysql.ClassicSession`](mysql-classic-session.md) | Enables interaction with a MariaDB server using the MySQL Protocol. |
| [`mysql.Column`](mysql-column.md) | Represents the metadata for a column in a result. |
| [`mysql.Row`](mysql-row.md) | Represents a Row in a Result. |
| [`mysql.ShellResult`](mysql-shell-result.md) | Encapsulates custom query result and metadata. |

## Help Topics

General topics that the reference refers to, such as the connection data accepted by the functions that open sessions. See [Help Topics](help-topics/README.md).
