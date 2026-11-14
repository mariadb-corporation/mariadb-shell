---
description: >-
  Connection Types
---

# Connection Types

The options specified in the connection data determine the type of connection to be used.

The scheme option defines the protocol to be used on the connection, the following are the accepted values:

* mariadb: for connections using the MariaDB client-server protocol, the default.
* mysql: the same as mariadb, so that URIs written for MySQL Shell keep working.

Either scheme takes the +ssh extension, as in mariadb+ssh://user@host, to connect through an SSH tunnel to that host. The ssh-\* options of the URI then configure the tunnel.

In general, the Shell connects to the server using TCP connections, unless the connection data contains the options required to create any of the connections described below.

## Unix-domain Socket Connections

To connect to a local MariaDB server using a Unix-domain socket, the host must be set to 'localhost', no port number should be provided and the socket path should be provided.

When using the MySQL protocol, the socket path might not be provided, in such case a default path for the socket file will be used.

When using a connection dictionary, the socket path is set as the value for the socket option.

When using a URI, the socket path must be URL encoded as follows:

* user@/path%2Fto%2Fsocket.sock
* user@./path%2Fto%2Fsocket.sock
* user@../path%2Fto%2Fsocket.sock

It is possible to skip the URL encoding by enclosing the socket path in parenthesis:

* user@(/path/to/socket.sock)
* user@(./path/to/socket.sock)
* user@(../path/to/socket.sock)

## Windows Named Pipe Connections

To connect to MariaDB server using a named pipe the host must be set to '.', no port number should be provided.

If the pipe name is not provided the default pipe name will be used: MySQL.

When using a connection dictionary, the named pipe name is set as the value for the socket option.

When using a URI, if the named pipe has invalid characters for a URL, they must be URL encoded. URL encoding can be skipped by enclosing the pipe name in parenthesis:

* user@\\\\.\\named.pipe
* user@(\\\\.\\named.pipe)

Named pipe connections are only supported on the MySQL protocol.

## Windows Shared Memory Connections

Shared memory connections are only allowed if the server has shared memory connections enabled using the default shared memory base name: MySQL.

To connect to a local MariaDB server using shared memory the host should be set to 'localhost' and no port should be provided.

If the server does not have shared memory connections enabled using the default base name, the connection will be done using TCP.

Shared memory connections are only supported on the MySQL protocol.
