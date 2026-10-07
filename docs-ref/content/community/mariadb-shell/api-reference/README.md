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
| [`util`](util.md) | Global object that groups miscellaneous tools like upgrade checker and JSON import. |
| [`sandbox`](sandbox.md) | Deploy and manage local MariaDB and MySQL server sandbox instances. |
| [`plugins`](plugins.md) | Plugin to manage MariaDB Shell plugins |
| [`msm`](msm.md) | Plugin to manage database schemas. |
| [`mcp`](mcp.md) | Hosts the MCP Server functionality for the MariaDB AI Plugins. |

## Modules

| Name | Description |
| --- | --- |
| [`mysql`](mysql.md) | Encloses the functions and classes available to interact with a MariaDB server using the traditional MySQL Protocol. |

## Classes

| Name | Description |
| --- | --- |
| [`Column`](column.md) | Represents the metadata for a column in a result. |
| [`Row`](row.md) | Represents a Row in a Result. |

## Help Topics

General topics that the reference refers to, such as the connection data accepted by the functions that open sessions. See [Help Topics](help-topics/README.md).
