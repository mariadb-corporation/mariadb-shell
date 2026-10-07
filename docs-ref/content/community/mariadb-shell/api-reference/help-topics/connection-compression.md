---
description: >-
  Connection Compression
---

# Connection Compression

## Connection Compression

Connection compression is governed by following connection options: "compression", "compression-algorithms", and "compression-level".

"compression" accepts following values:

* REQUIRED: connection will only be made when compression negotiation is succesful.
* PREFERRED: (default for X protocol connections) shell will attempt to establish connection with compression enabled, but if compression negotiation fails, connection will be established without compression.
* DISABLED: (defalut for classic protocol connections) connection will be established without compression.

For convenience "compression" also accepts Boolean: 'True', 'False', '1', and '0' values which map to REQUIRED and DISABLED respectively.

"compression-algorithms" expects comma separated list of algorithms. Supported algorithms include:

* zstd
* zlib
* lz4 (X protocol only)
* uncompressed - special value, which if it appears in the list, causes connection to succeed even if compression negotiation fails.

If "compression" connection option is not defined, its value will be deduced from "compression-algorithms" value when it is provided.

"compression-level" expects an integer value. Valid range depends on the compression algorithm and server configuration, but generally following is expected:

* zstd: 1-22 (default 3)
* zlib: 1-9 (default 3), supported only by X protocol
* lz4: 0-16 (default 2), supported only by X protocol.
