---
description: >-
  Connection Options
---

# Connection Options

## Connection Options

The following options are valid for use either in a URI or in a dictionary:

* ssl-mode: The SSL mode to be used in the connection.
* ssl-ca: The path to the X509 certificate authority file in PEM format.
* ssl-capath: The path to the directory that contains the X509 certificate authority files in PEM format.
* ssl-cert: The path to the SSL public key certificate file in PEM format.
* ssl-key: The path to the SSL private key file in PEM format.
* ssl-crl: The path to file that contains certificate revocation lists.
* ssl-crlpath: The path of directory that contains certificate revocation list files.
* ssl-fp: The server certificate's fingerprint, in hexadecimal (SHA-1 to SHA-512). Requires TLS, and is checked instead of the certificate authority and the host name.
* ssl-fplist: The path to a file with the accepted server certificate fingerprints, one per line. Requires TLS, and is checked instead of the certificate authority and the host name.
* ssl-cipher: The list of permissible encryption ciphers. With OpenSSL, the list also selects the TLS v1.3 cipher suites.
* tls-version: List of protocols permitted for secure connections.
* auth-method: Authentication method.
* enable-cleartext-plugin: Allow mysql\_clear\_password, which sends the password unencrypted, on a mysql:// connection. Boolean option, default value "false".
* server-public-key-path: The path name to a file containing a client-side copy of the public key required by the server for RSA key pair-based password exchange. Use when connecting to MySQL 8.0 servers with classic MySQL sessions with SSL mode DISABLED.
* connect-timeout: The connection timeout in milliseconds. If not provided a default timeout of 10 seconds will be used. Specifying a value of 0 disables the connection timeout.
* compression: Enable compression in client/server protocol.
* connection-attributes: List of connection attributes to be registered at the PERFORMANCE\_SCHEMA connection attributes tables.
* local-infile: Enable/disable LOAD DATA LOCAL INFILE.
* net-buffer-length: The buffer size for TCP/IP and socket communication.
* client-interactive: Enable/disable interactive mode for the session.
* can-handle-expired-passwords: Enable handling of expired account passwords.

When these options are defined in a URI, their values must be URL encoded.

The following options are also valid when a dictionary is used:

## Base Connection Options

* uri: a URI string.
* scheme: the protocol to be used on the connection.
* user: the MySQL user name to be used on the connection.
* password: the password. If omitted or set to `null`, a stored password is used if available; otherwise, it is prompted for.
* no-password: if `true`, sets an empty password and prevents prompting for it.
* password1: alias for password. Takes precedence over password.
* host: the hostname or IP address to be used on the connection.
* port: the port to be used in a TCP connection.
* socket: the socket file name to be used on a connection through unix sockets.
* schema: the schema to be selected once the connection is done.

## SSH Tunnel Connection Options

* ssh: a SSHURI string used when SSH tunnel is required.
* ssh-password: the password the be used on the SSH connection.
* ssh-identity-file: the key file to be used on the SSH connection.
* ssh-identity-file-password: the SSH key file password.
* ssh-config-file: the SSH configuration file, default is the value of shell.options\['ssh.configFile'\]

{% hint style="warning" %}
The connection options have precedence over options specified in the connection options uri
{% endhint %}

The connection options are case insensitive and can only be defined once.

If an option is defined more than once, an error will be generated.
