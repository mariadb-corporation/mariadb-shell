---
description: >-
  Hosts the MCP Server functionality for the MariaDB AI Plugins.
---

# mcp

This global object provides the Model Context Protocol (MCP) server that exposes MariaDB AI Plugin capabilities to MCP-compatible clients such as AI assistants and agent frameworks.

## Functions

| Function | Description |
| --- | --- |
| [`info()`](#info) | Returns basic information about this plugin. |
| [`setup()`](#setup) | Configures the MariaDB MCP server, interactively or from options. |
| [`start_server()`](#start_server) | Starts the MariaDB MCP server. |
| [`version()`](#version) | Returns the version number of the plugin. |

## info()

Returns basic information about this plugin.

```python
mcp.info()
```

### Returns

str

## setup()

Configures the MariaDB MCP server, interactively or from options.

```python
mcp.setup([options])
```

| Parameter | Description |
| --- | --- |
| `options` | Dictionary - Options saying what to configure. |

Called without options this is an interactive walkthrough. On the first run it walks through adding connections and allowed paths; on subsequent runs it presents a menu to add or delete connections and paths and to install or remove the MySQL-to-MariaDB migration tooling.

Called with any option it does exactly what the options say and asks nothing else, so it can run where there is no terminal - a provisioning script or a CI job. Every menu item has an option. Deletions are carried out before additions, and the migration tooling last, so passing both removeMigrator and installMigrator reinstalls it. Anything that fails stops the run, leaving what already succeeded in place and reported.

For each connection the URI is stored normalized, the password is verified by opening a session unless noVerify is given, and the password is kept in the shell's secret store rather than in any file. The allowed directories go into a settings.json file in the plugin data directory. The migration tooling is downloaded into '~/.local/share/mariadb-migrator/&lt;version&gt;', given a virtual environment built with the interpreter this shell bundles, and wrapped at '~/.local/bin/mariadb-migrator' so it can be run by name; no system Python is required, and as a POSIX shell program it is not offered on Windows at all.

### Returns

None

The options parameter accepts the following options:

* add\_connection: String - The URI of one connection to verify and store, for example user@host:3306. One per call, since each needs its own password. A URI carrying a password is refused: pass the password with one of the options below instead. Storing a connection that is already configured updates its password.
* password: String - The password for add\_connection. Discouraged: a command line is visible to other processes and lands in shell history. One of the three password options at most.
* password\_env: String - The NAME of an environment variable holding the password for add\_connection, so that the password itself never appears in the command line. The variable must be set; an empty value is taken as an empty password.
* password\_stdin: Bool - Read the password for add\_connection from the first line of stdin, for piping it in from a secret manager. Refused when stdin is a terminal, where it would wait for input nobody knows to type.
* no\_verify: Bool - Store the connection without opening a session to check it first, for configuring a server that is not up yet.
* delete\_connections: String - Comma-separated URIs of connections to delete. Any spelling that names a configured connection works.
* add\_paths: String - Comma-separated directories the MCP server may access. Each must already exist.
* delete\_paths: String - Comma-separated directories to stop allowing.
* install\_migrator: Bool - Download the configured release of the MySQL-to-MariaDB migration tooling, build its virtual environment and install its wrapper.
* remove\_migrator: Bool - Remove every installed release of the migration tooling, and its wrapper.
* non\_interactive: Bool - Never prompt. A password that was not supplied is an error rather than a question, so an automated run fails instead of waiting.
* show: Bool - Print the current configuration and do nothing else. Cannot be combined with the options that change something.
* json: Bool - Print what show reports as JSON. Only applies to show.

## start_server()

Starts the MariaDB MCP server.

```python
mcp.start_server([options])
```

| Parameter | Description |
| --- | --- |
| `options` | Dictionary - Options controlling how the server is started. |

Starts the Model Context Protocol server that exposes the MariaDB AI Plugin capabilities to MCP-compatible clients. This is meant to be launched from the command line; it serves in the foreground and blocks for the lifetime of the server.

With the default "streamable-http" transport it serves over HTTP on the given host and port. With the "stdio" transport it communicates over stdin/stdout and exits when stdin is closed.

The shell's interactive mode is disabled while the server runs.

### Returns

None

The options parameter accepts the following options:

* host: String - The host address to bind the server to. Only used by the streamable-http transport. Defaults to 127.0.0.1.
* port: Integer - The TCP port to listen on. Only used by the streamable-http transport. Defaults to 8080.
* transport: String - The MCP transport to use, either "streamable-http" or "stdio". Defaults to streamable-http.
* function\_groups: Array - The function groups to expose, allowing them to be loaded independently. Supported groups are "db", "msm", "sandbox" and "migrator". Defaults to all groups. The "migrator" group registers its tools only where the MySQL-to-MariaDB migration tooling is installed (see mcp.setup).
* gui: Bool - Serve for the MariaDB VS Code extension. The extension is a user interface the user drives directly on this machine, not an autonomous client, so two things the allow-lists exist to ask such a client about are turned on: every local path is accessible without being added to the allowed paths with mcp.setup, and the configured connections can be managed over the protocol with the db.add\_connection and db.delete\_connection tools that only this mode serves. Those tools, and db.list\_connections, then take a "kind" naming which list of connections to work on: "mcp", the shared one mcp.setup curates, or "gui", the one the extension manages for itself. db.connect opens a connection from either, preferring the "gui" one where both name the same server.
* allowed\_hosts: Array - Additional values of the HTTP Host header to accept, for a server reached under a name that cannot be derived from the host it binds to - through a reverse proxy, a port forward or a DNS alias. Only used by the streamable-http transport. The names the bind address itself implies are always accepted, so this is only needed for those extra names; a request whose Host is none of them is refused, which is what protects an unauthenticated server from being driven by a page in a browser.

## version()

Returns the version number of the plugin.

```python
mcp.version()
```

### Returns

str
