---
description: >-
  Connection Compression
---

# Connection Compression

## Connection Compression

Connection compression is governed by the "compression" connection option. Compressed connections use zlib.

"compression" accepts following values:

* REQUIRED: connection will be established with compression enabled.
* PREFERRED: same as REQUIRED.
* DISABLED: (default) connection will be established without compression.

For convenience "compression" also accepts Boolean: 'True', 'False', '1', and '0' values which map to REQUIRED and DISABLED respectively.
