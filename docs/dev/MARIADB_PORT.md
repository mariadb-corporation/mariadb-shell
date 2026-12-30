# MariaDB Shell — Port from MySQL Shell

This document describes the port of MySQL Shell to build and run against
**MariaDB** (server sources + MariaDB Connector/C) instead of MySQL. It covers
the build setup, what was dropped, the notable engineering decisions, and the
items that still need validation against a live MariaDB server.

The port is gated behind the **`MARIADB_BUILD`** macro (defined automatically
when `MARIADB_SOURCE_DIR` is set — see [CMakeLists.txt](../../CMakeLists.txt)). A
normal MySQL build is unaffected: every change is wrapped in
`#ifdef MARIADB_BUILD` / `#ifndef MARIADB_BUILD` or `IF(MARIADB_BUILD)` in CMake.

### Feature-specific gating macros

`MARIADB_BUILD` is still the master switch, but feature exclusions that are
*not* intrinsic to the build (Connector/C, mysys, Python, …) are
gated on dedicated **`HAVE_*`** macros so the intent of each guard is explicit.
These are defined in [CMakeLists.txt](../../CMakeLists.txt) **exactly when
`MARIADB_BUILD` is not** (i.e. on normal MySQL builds):

| Macro | Gates | Convention |
|---|---|---|
| `HAVE_UPGRADE_CHECKER` | the Upgrade Checker | `#ifdef HAVE_UPGRADE_CHECKER` = MySQL-only code |
| `HAVE_ADMIN_API` | AdminAPI (`dba`, Cluster/ReplicaSet/ClusterSet, InnoDB Cluster, metadata) | `#ifdef HAVE_ADMIN_API` = MySQL-only code; `#ifndef HAVE_ADMIN_API` = MariaDB stub |
| `HAVE_X_PROTOCOL` | X protocol / X DevAPI (`mysqlx://`, X sessions, collections, X expr parser, `importJson`, the `db` global variable, the `--mx`/`--mysqlx`/`--sqlx` options, and `--sqlc` and `--mc`, which only pick the classic protocol over X; `--mysql`, which also makes a connection `mysql://`, stays) | `#ifdef HAVE_X_PROTOCOL` = MySQL-only code; `#ifndef HAVE_X_PROTOCOL` = MariaDB stub |
| `HAVE_BINLOG_UTILS` | `util.dumpBinlogs()` / `util.loadBinlogs()` and the binlog streaming under them | `#ifdef HAVE_BINLOG_UTILS` = MySQL-only code |
| `HAVE_HEATWAVE` | migration to MySQL HeatWave Service: the dump options that prepare a dump for it, detecting a HeatWave target and what it turns on, and the load options and dump capabilities made for it | `#ifdef HAVE_HEATWAVE` = MySQL-only code; scripted tests use `__have_heatwave` |

A bare `#ifdef MARIADB_BUILD` / `#ifndef MARIADB_BUILD` now denotes a guard that
is **neither** AdminAPI nor X-protocol — i.e. an intrinsic build difference
(Connector/C client-API gaps, mysys lifecycle, Python macro conflicts,
version/error-code macros, the
`.mylogin.cnf` implementation behind the login-path helper). See §10 for the
full inventory.

---

## 1. Building

### 1.1 Prerequisites

| Dependency | Notes |
|---|---|
| MariaDB server sources | provides `include/`, `sql/`, and the bundled Connector/C under `libmariadb/` |
| MariaDB build dir | must contain the built static libs: `libmariadb/libmariadb/libmariadbclient.a`, `mysys/libmysys.a`, `mysys_ssl/libmysys_ssl.a`, `strings/libstrings.a`, `dbug/libdbug.a`, and `client/mariadb-binlog` |
| OpenSSL | the shell links OpenSSL; **the Connector/C must be built with the same OpenSSL** (see §1.3) |
| RapidJSON, ANTLR4, libssh, zstd, googletest | same as the MySQL build |
| SQLite3 | needed by the bundled Python's `_sqlite3` stdlib module; supplied via the vcpkg manifest (`vcpkg.json`), not the system. See §12.4 |

### 1.2 Configure & build the shell

The build is driven by `-DMARIADB_SOURCE_DIR` / `-DMARIADB_BUILD_DIR` (instead of
`-DMYSQL_SOURCE_DIR` / `-DMYSQL_BUILD_DIR`). Example (matches `.vscode/settings.json`):

```bash
cmake -G Ninja \
  -DCMAKE_BUILD_TYPE=Debug \
  -DMARIADB_SOURCE_DIR=/path/to/server \
  -DMARIADB_BUILD_DIR=/path/to/server/mariadb-build \
  -DWITH_RAPIDJSON=/path/to/rapidjson \
  -DWITH_GOOGLE_TEST=/path/to/googletest \
  -DBUNDLED_OPENSSL_DIR=/path/to/openssl/install/usr/local \
  -DBUNDLED_SSH_DIR=/path/to/libssh/.../lib/cmake/libssh \
  -DBUNDLED_ANTLR_DIR=/path/to/antlr4/.../install/usr/local \
  -DWITH_ZSTD=/path/to/zstd \
  -DHAVE_PYTHON=1 \
  -DBUNDLED_PYTHON_DIR=/path/to/Python/install/usr/local \
  <path-to-mysql-shell-source>

ninja all      # produces bin/mariadb-shell
```

> JavaScript stays off (dropped). Python is optional: pass `-DHAVE_PYTHON=1` +
> `-DBUNDLED_PYTHON_DIR=...` to enable `--py` (the flag is `HAVE_PYTHON`, not
> `WITH_PYTHON`). The Python scripting layer is not MySQL-specific and works.
> The bundled Python must have **`certifi`** installed (the plugin manager
> imports it) — otherwise plugin loading logs a non-fatal warning.

### 1.3 Rebuild MariaDB Connector/C with OpenSSL (required once)

By default the Connector/C picks **GnuTLS** on macOS/Linux
(`server/cmake/mariadb_connector_c.cmake`: `SET(CONC_WITH_SSL "GNUTLS")`), which
clashes with the shell's OpenSSL at link time (undefined `gnutls_*` symbols).
Rebuild only the connector against the shell's OpenSSL — the server's own
`WITH_SSL` (bundled WolfSSL) is irrelevant, since the shell never links the
server:

```bash
cd /path/to/server/mariadb-build
cmake -DCONC_WITH_SSL=OPENSSL \
      -DOPENSSL_ROOT_DIR=/path/to/openssl/install/usr/local .
ninja mariadbclient

# verify (should print 0 gnutls refs, and >0 OpenSSL refs):
nm libmariadb/libmariadb/libmariadbclient.a | grep -c gnutls
nm libmariadb/libmariadb/libmariadbclient.a | grep -c -iE "SSL_connect|SSL_CTX_new"
```

Then relink the shell: `ninja bin/mariadb-shell`.

> **Windows note:** the connector's TLS backend does not matter for reaching a
> MariaDB **wolfSSL** server — *both* OpenSSL and Schannel connectors fail the
> handshake against it (see §11.5.1). Schannel was tried as a fix and ruled out.
> OpenSSL remains fine to build the Windows connector with; keep it for parity
> with POSIX.

---

## 2. Dropped features

These are gated out for MariaDB (the rest of the shell — SQL mode, dump/load,
`util.copy*`, import/export, etc. — is supported):

| Feature | Why | Effect on MariaDB build |
|---|---|---|
| **JavaScript** | GraalVM/Truffle not provided | `HAVE_JS` off (already the default) |
| **X protocol / X DevAPI** | libmysqlxclient + protobuf are MySQL-only | `mysqlx://` (not in `IConnection`'s scheme set, so the URI parser rejects it), collections, X sessions removed; `db/mysqlx/*`, `modules/devapi/*` (X parts), protobuf, lz4 excluded from the build |
| **AdminAPI** | InnoDB Cluster/ReplicaSet/ClusterSet are MySQL-specific | `dba` global, `cluster`/`rs`/`clusterset`, `modules/adminapi/*` excluded |
| **Upgrade Checker** | its checks are MySQL's upgrade rules | `util.checkForServerUpgrade()` and `modules/util/upgrade_checker/*` excluded (`HAVE_UPGRADE_CHECKER`), and with them dump's `skipUpgradeChecks` option |
| **`util.upgradeAuthMethod()`** | migrates accounts off `mysql_native_password`, which MySQL deprecated (8.0) and removed (9.0); in MariaDB it is the default and not deprecated | the Python plugin skips registering it (`common.is_mariadb_build()` in `python/plugins/util`), `util.changePassword()` no longer warns about `mysql_native_password`, and the `\help mysql_native_password` topic is compiled out (`#ifndef MARIADB_BUILD`). Against a MariaDB server the MySQL build's `upgradeAuthMethod()` decides by vendor, not version, and refuses, saying why (it used to report a native account as not using `mysql_native_password`, since MariaDB's `SHOW CREATE USER` writes `IDENTIFIED BY PASSWORD` for one) |
| **`util.changePassword()` `random`, `dual`, `discardOld`** | MySQL 8.0 statements MariaDB does not have (`IDENTIFIED BY RANDOM PASSWORD`, `RETAIN CURRENT PASSWORD`, `DISCARD OLD PASSWORD`); MariaDB has no dual passwords | the MariaDB build registers `changePassword` with only `account` and `newPassword`, so the others are rejected as invalid options. Changing the current user's own password uses `SET PASSWORD = PASSWORD(?)`, since MariaDB requires `CREATE USER` for any `ALTER USER`, and another account's uses `SET PASSWORD FOR ... = PASSWORD(?)`, since `ALTER USER ... IDENTIFIED BY` switches the account to `mysql_native_password` while `SET PASSWORD` keeps its authentication plugins (`ed25519`, `parsec`). Against a MariaDB server the MySQL build refuses the three options by vendor |
| **MySQL HeatWave Service migration** | HeatWave is a MySQL cloud service | excluded (`HAVE_HEATWAVE`): the dump utilities' `ocimds`, `compatibility` and `lakehouseTarget` options, with the `mdsCompatibility` and `compatibilityOptions` manifest keys, InnoDB vector store dumps and dump directory redirection (`modules/util/common/dump/{vector_store_info,resource_principals_info}.cc`, `modules/util/dump/lakehouse_target_option.cc`, `modules/util/dump/compatibility_option.cc`), and with them the schema dumper's rewriting and checks for HeatWave (the `compatibility.cc` helpers and the `Compatibility_issue`s only they produce); `util.loadDump()`'s `heatwaveLoad`, `convertInnoDbVectorStore` and `lakehouseSource` options and `modules/util/load/{convert_vector_store,heatwave_load,lakehouse_source_option}.cc`, the detection of a HeatWave target with everything it turns on in loads and copies (the copy's HeatWave checks, and `target_has_mysql_native_password` for a MySQL 8.4 target), and the secondary load of vector store tables; a dump made for HeatWave with InnoDB vector store tables or redirected to another directory is refused (`SHERR_LOAD_UNSUPPORTED_DUMP_CAPABILITIES`) |
| **Binlog utilities** | MySQL client binlog API and libbinlogevents (§4) | `util.dumpBinlogs()` / `util.loadBinlogs()` excluded (`HAVE_BINLOG_UTILS`); porting them is [AIPL-24](https://jira.mariadb.org/browse/AIPL-24) |

Only the **shared** DevAPI base classes (`base_constants`, `base_resultset`,
`dynamic_object`) are still compiled — the classic resultset/object model needs
them.

The `threads` report's `--where` condition is parsed by `Sql_condition`
(`modules/reports/utils.cc`), which is built on the X expression parser. Builds
without the X protocol have a small parser of their own behind the same
interface: identifiers, literals, the comparison operators, `LIKE`, `AND`/`OR`/
`NOT` and parentheses, checked by the same identifier and operator validators.
It reads the tokens of the X tokenizer (`mysqlx/tokenizer.cc`, which has no X
protocol dependency and is compiled in every build), so both parsers agree on
names, keywords, numbers and strings, and report errors the same way. It writes
`AND`/`OR`/`NOT` rather than `&&`/`||`, as `||` concatenates strings under
`PIPES_AS_CONCAT` and the `ORACLE` mode. One difference: a `NOT` prefix applies
to the whole comparison, as in SQL (`NOT tid = 1` is `NOT (tid = 1)`), where the
X parser applies it to the operand that follows (`(NOT tid) = 1`).

The rest of the report depends on the server, checked at run time
(`modules/reports/threads.cc`). Its columns all come from the Performance
Schema, so with `performance_schema=OFF` (MariaDB's default) it stops with an
error instead of returning no rows. `system.NAME` is not a column on MariaDB:
MySQL reads it from `performance_schema.variables_by_thread`, and MariaDB keeps
no system variables per thread anywhere (only the current session's, in
`information_schema.SESSION_VARIABLES`); `status.NAME` works on both. Without
`--foreground`, `--background` or `--all` the report lists the threads of the
user and host the server recorded for this session (its `performance_schema.
threads` row), where upstream compared those given to connect, so a session to
`127.0.0.1`, recorded as `localhost`, listed nothing.

The `thread` report (`modules/reports/thread.cc`) checks the Performance Schema
the same way, instead of failing with "The specified thread does not exist."
`--vars` reads `information_schema.SESSION_VARIABLES` on MariaDB, which holds
only the current session's values, so it refuses another thread there and
`--all` leaves the section out. `--raw-locks` chose its data-locks part by
`version >= 8.0.0` and put `metadata_locks.COLUMN_NAME` behind `/*!80000*/`,
both of which every MariaDB version passes, though MariaDB has neither
`data_locks` nor that column: both are now MySQL 8.0+ only, and on MariaDB the
part is "InnoDB Locks in Contention", from `information_schema.INNODB_LOCKS`
joined to `INNODB_TRX` (only locks waited for or blocking, unlike
`data_locks`), with a status worked out from `INNODB_LOCK_WAITS`.

### Features that throw "not supported" at runtime
(Their backends are X- or MySQL-specific; they compile but are stubbed or refused.)

- `util.importJson` — used the X document store
- cluster `--redirect-primary` / `--redirect-secondary` — used AdminAPI

---

## 3. Classic protocol → MariaDB Connector/C

The classic session ([mysqlshdk/libs/db/mysql/session.cc](../../mysqlshdk/libs/db/mysql/session.cc))
was adapted to libmariadb, which lacks several MySQL 8.x client APIs:

| MySQL API | MariaDB handling |
|---|---|
| `MYSQL_OPT_SSL_MODE` | mapped onto `MYSQL_OPT_SSL_ENFORCE`, `MYSQL_OPT_SSL_VERIFY_SERVER_CERT` and `MARIADB_OPT_TLS_VERIFICATION_CALLBACK` (`Session_impl::setup_ssl()`), per scheme. TLS asked for is never optional to the connector, whose caching_sha2_password client sends the password in clear on a plaintext connection it was asked to encrypt. `mariadb://`, and a connection without a scheme (`Connection_options::set_classic_scheme()` defaults to it), follow the `mariadb` client: TLS mandatory and verified by the connector (self-signed accepted through the password-hash proof), no plaintext retry, verification off with a warning for a passwordless TCP login; `PREFERRED` and `REQUIRED` fall back, with a warning, to the default and to TLS without a certificate check. `mysql://` follows MySQL Shell: `PREFERRED` and `REQUIRED` accept any certificate, `REQUIRED` fails without TLS, `PREFERRED` then connects again with TLS off (`Session_impl::connect()`); `mysql.get_classic_session()` keeps the X DevAPI `REQUIRED` default there only. The connector has no chain-only check: once verification is on it checks the host name of a non-local address. So for `VERIFY_CA` with `ssl-ca` or `ssl-capath` (without them Connector/C trusts the system's CAs, which would then vouch for any host), asked for on either scheme or implied on `mysql://`, `setup_ssl()` installs `verify_ca_only()`, which calls Connector/C's own `ma_pvio_tls_verify_server_cert()` without `MARIADB_TLS_VERIFY_HOST` (declared in `ma_tls.h`, which is not public and includes headers an install doesn't ship, so `session.cc` repeats the prototype; reachable because Connector/C is linked statically). On `mariadb://`, `ssl-ca` without `ssl-mode` keeps the host name check, as the `mariadb` client. Its exceptions also hold on `mysql://`: it checks nothing for `127.0.0.1`, `::1` or a socket unless `ssl-ca` is given (then the chain only), and without `ssl-ca` it accepts a self-signed certificate the password hash proves, where MySQL's `VERIFY_*` would fail. A `mariadb://` TLS failure against a MySQL server (one that sets `CLIENT_MYSQL` in its greeting, which MariaDB 10.2 and later clear; the capabilities outlive a failed connect) is explained in `Session_impl::connect()`, with the advice to use `mysql://`. `ssl-fp` and `ssl-fplist` (MariaDB builds only; libmysqlclient has no pinning) map to `MARIADB_OPT_TLS_PEER_FP` / `_LIST` on both schemes: Connector/C then requires TLS and its own callback checks the fingerprint instead of the chain and host name, so `setup_ssl()` installs no accept-any callback, `connect()` makes no plaintext retry, and neither the passwordless warning nor the MySQL/password-proof explanations apply. The undocumented environment variable `MARIADB_SHELL_DEFAULT_SCHEME=mysql` makes a connection without a scheme `mysql://`; the test harness (`test_main.cc`) sets it when the target server is MySQL, so the upstream tests, which write URIs without a scheme, keep working against MySQL's self-signed certificates |
| `MYSQL_OPT_TLS_VERSION` | Connector/C looks for `TLSv1.1`, `TLSv1.2` and `TLSv1.3` case-sensitively with `strstr()` and, when none matches, allows every version its TLS library does, where libmysqlclient refuses the connection. So `setup_ssl()` passes the value through `normalize_tls_version()` (`ssl_options.cc`): a comma-separated list of `TLSv1.2` and `TLSv1.3`, in any case, rewritten in Connector/C's spelling; `TLSv1`, `TLSv1.0` and `TLSv1.1` items are dropped with a connection warning (lists copied from an older server's `@@tls_version` keep working, without the old versions Connector/C would have allowed); anything else, an empty value, or nothing left, fails the connection. Checked at connect, as libmysqlclient does, so `shell.parse_uri()` still takes any value |
| query attributes (`mysql_bind_param`) | not built: no `\query_attributes`, no `set_query_attributes()`, no attribute parameter in the session API |
| MFA (`MAX_AUTH_FACTORS`, `MYSQL_OPT_USER_PASSWORD`) | primary password routed through `mysql_real_connect`; `password2`/`password3` and `--password2`/`--password3` are not built (`password1` stays, an alias of `password`) |
| compression (`MYSQL_OPT_COMPRESS`) | libmariadb has one on/off option and picks the algorithm: zstd when the server offers it (MySQL 8.0.18+) and its `zstd` plugin loads (built against the bundled zstd by `cmake/bootstrap_mariadb.cmake`, shipped in `lib/mariadb/plugins`), zlib (built in) otherwise. So no `compression-algorithms`. `compression-level` maps to `MYSQL_OPT_ZSTD_COMPRESSION_LEVEL`, which libmariadb sends only for 1-20 (it replaces other values with 3), so `Session_impl::connect()` refuses the rest; libmariadb compresses its own packets at its default level, only the server uses the one given. A level without `compression` turns compression on. libmariadb drops compression silently when the server lacks it, so `connect()` fails a `REQUIRED` connection that came up uncompressed (`net.compress`), with MySQL's error 2066 |
| `MYSQL_OPT_COMPRESSION_ALGORITHMS`, `MYSQL_OPT_TLS_KEX`, `MYSQL_OPT_FORCE_PQC`, `MYSQL_OPT_USE_PQC_SIGN` | not in libmariadb — the matching connection options and command-line flags are not built: an invalid option, not an ignored one |
| `MYSQL_OPT_TLS_CIPHERSUITES` | not in libmariadb, but its OpenSSL backend tries the `MYSQL_OPT_SSL_CIPHER` string as TLS v1.3 suites first (`SSL_CTX_set_ciphersuites()`, then `SSL_CTX_set_cipher_list()` if that fails), so `tls-ciphersuites` goes through it (`Session_impl::setup_ssl()`). Refused there: together with `ssl-cipher`, an empty list (OpenSSL's way to turn TLS v1.3 off, which Connector/C ignores), a name without the `TLS_` prefix (which OpenSSL would apply as a TLS v1.2 cipher list), and a Connector/C not built with OpenSSL |
| `MYSQL_OPT_GET_SERVER_PUBLIC_KEY` | not in libmariadb, whose `caching_sha2_password` and `sha256_password` ask the server for the key whenever they have no key file. `get-server-public-key` (option, URI/dictionary key, `--get-server-public-key`) is accepted for MySQL Shell's option files and scripts; `true` is what happens anyway, `false` adds a warning (`Connection_options::set()`). They also ask the server when the `MYSQL_SERVER_PUBLIC_KEY` file can't be read, without an error, which would undo the point of the file (a key not taken from a connection without TLS), so `Session_impl::connect()` opens the file first and fails the connection if it can't |
| FIDO device registration (`register-factor`, `fido::register_device`) and the OCI, WebAuthn, OpenID Connect and Kerberos auth plugin options | need MySQL client auth plugins — the options are not built |
| `read_user_name()` (the default user) | libmysqlclient asks `getlogin()` first and Connector/C the effective uid's passwd entry first. `shcore::get_system_user()` ([utils_general.cc](../../mysqlshdk/libs/utils/utils_general.cc)), upstream a copy of libmysqlclient's order, follows Connector/C, in both builds. It gives the default database user, the default SSH user of every tunnel (as with OpenSSH) and `%system_user%`. `getlogin()` names the owner of the login session, which is another account, often `root`, when another account opened it: `sudo -u`, CI runners, agents |
| `MYSQL_OPT_LOCAL_INFILE` | set only when `local-infile` is given (`Session_impl::connect()`), so otherwise the library's default applies: off in libmysqlclient (`ENABLED_LOCAL_INFILE` OFF since MySQL 8.0), AUTO in Connector/C (its build default `ENABLED_LOCAL_INFILE=AUTO`), which offers `CLIENT_LOCAL_FILES` but honors a file request only after a statement that starts with `LOAD` (`mariadb_lib.c`), so a server can't ask for files unprompted. `local-infile=1` passes ON, which Connector/C turns into accepting every request, and `0` turns the capability off, both as the `mariadb` client's `--local-infile`. The utilities set it to 1 on their own sessions, behind upstream's handlers that reject unexpected requests (`reject_local_infile_requests`) |
| `mysql_real_escape_string_quote` | falls back to `mysql_real_escape_string` |
| `CR_*` client error codes | `#include <errmsg.h>`; MySQL-only `CR_*`/`ER_*` constants gated out |
| `MYSQL_TYPE_VECTOR` | gated out (MySQL 9 type) |

---

## 4. Binlog utilities (`util.dumpBinlogs` / `util.loadBinlogs`) — MySQL-only

Not built for MariaDB. `HAVE_BINLOG_UTILS` is defined only on a MySQL build and
gates `modules/util/binlog/*`, [db/mysql/binary_log.cc](../../mysqlshdk/libs/db/mysql/binary_log.cc)
and the two `util` methods. The code is upstream's, unchanged: it streams with
MySQL's client binlog API (`MYSQL_RPL`, `mysql_binlog_open/fetch/close`) and
decodes with **libbinlogevents** (`mysql::binlog::event`, `mysql::gtids`),
neither of which exists in MariaDB Connector/C or the MariaDB server tree.
Connector/C's counterpart is `mariadb_rpl_*`; nothing is written against it.

What that costs on MariaDB:

- `util.dumpBinlogs()` / `util.loadBinlogs()` do not exist, and their scripted
  suites are not registered (`auto_script_py_t.cc`).

The dumper's own binary log check, which verifies that no DDL ran during a dump
taken without a lock, does not use this streaming. It reads `SHOW BINLOG EVENTS`
and works on MariaDB ([MARIADB_DUMP_LOAD.md](MARIADB_DUMP_LOAD.md) §4.4).

A port needs streaming on `mariadb_rpl_*`, MariaDB event decoding, and a GTID
model built on domain positions. The last of those exists for dump/load in
`mysqlshdk/libs/mysql/mariadb_gtid.h` (MARIADB_DUMP_LOAD.md §4.2). The port is
tracked in [AIPL-24](https://jira.mariadb.org/browse/AIPL-24).

---

## 5. Build wiring (CMake)

- **Client libraries** ([CMakeLists.txt](../../CMakeLists.txt)): `MYSQL_LIBRARIES` =
  `libmariadbclient.a` + `libmysys.a` + `libmysys_ssl.a` + `libstrings.a` +
  `libdbug.a` (the shell calls `get_charset`, `my_load_defaults`, `my_convert`,
  DBUG, … directly — these live in the server's mysys/strings/dbug, not in the
  client lib). mysys/strings are listed twice for the linker's circular refs.
- **zstd / zlib** ([mysqlshdk/CMakeLists.txt](../../mysqlshdk/CMakeLists.txt)): linked
  explicitly (`libzstd_static`, `z`); X-only `lz4`/`protobuf`/`mysqlx` libs
  dropped.
- **yparser** ([mysqlshdk/libs/yparser/CMakeLists.txt](../../mysqlshdk/libs/yparser/CMakeLists.txt)):
  the runtime plugin *loader* (`parser.cc`) is built so `yacc::Parser` symbols
  resolve, but the per-version MySQL-grammar plugins under `mysql/` are **not**
  built (they need MySQL's `sql_yacc.yy`). Syntax-check upgrade checks therefore
  have no parser plugin to load at runtime.
- **adminapi_modules** removed from the `api_modules` / `mysqlsh` link.
- **macOS deployment target** ([cmake/macos_deployment_target.cmake](../../cmake/macos_deployment_target.cmake)):
  `CMAKE_OSX_DEPLOYMENT_TARGET` defaults to the older of the two latest macOS
  releases (15.0), set before the bootstraps, which build before `project()`.
  Each component needs it its own way: vcpkg only from the triplet (an overlay
  copy with `VCPKG_OSX_DEPLOYMENT_TARGET`, generated in the build dir by
  `bootstrap_vcpkg.cmake`, which also puts it in each port's ABI hash), CPython's
  configure from `MACOSX_DEPLOYMENT_TARGET` (a cached Python built for another
  target is rebuilt), the MariaDB client libraries and `mariadb-lsp` as a CMake
  argument. Without it each takes the build machine's version. The package tag
  and the server's `SYSTEM_TYPE` are `macos<major>` of the target, and
  `scripts/verify_package.sh` fails a package with any binary stamped newer.
  The macOS sandbox server packages (`sandbox-server.yml`) read the same target
  from that file: their OpenSSL is the shell's vcpkg port built through an
  overlay triplet with it, the server gets it as `CMAKE_OSX_DEPLOYMENT_TARGET`,
  the tag is its major, and `scripts/check_sandbox_server_deps.sh` fails any
  binary stamped newer.
- **Linux RPATH of bundled binaries** ([cmake/exeutils.cmake](../../cmake/exeutils.cmake)):
  upstream's `get_linux_rpath_command()` removes the RPATH from bundled shared
  libraries and gives a bundled executable the relative `$ORIGIN` RPATH only
  when it ships its own OpenSSL, which it detects as `BUNDLED_OPENSSL`. A vcpkg
  build ships OpenSSL and the rest of its dependency closure in `INSTALL_LIBDIR`
  without setting it, so the test is `BUNDLED_OPENSSL OR USING_VCPKG`;
  otherwise the bundled `openssl` CLI and `mariadb-lsp` load the system's older
  `libssl.so.3`. When it holds, shared libraries and plugins get the RPATH too,
  so each resolves its bundled dependencies by itself, not only through the
  RPATH of the executable that loads it (the package audit,
  `scripts/verify_package.sh`, checks every binary on its own). The function
  also skips inspecting a binary that does not exist yet at configure time
  (`mariadb-lsp`, built later by the lsp-server ExternalProject) and emits its
  command as is.
- **SBOM** ([cmake/sbom.cmake](../../cmake/sbom.cmake), new): `WITH_SBOM=ON`
  (the release builds) adds a last install rule that runs `scripts/sbom.py`
  over the staged tree, so every CPack package carries a CycloneDX SBOM in
  `share/mariadb-shell/Docs/sbom.cdx.json`; Publish Release puts the same file
  next to the package. It is made from the build's inputs (vcpkg's SPDX files
  and file lists, CPython's own SBOM, the dist-info of every Python
  distribution and the SBOMs wheels carry, the server checkout, lsp-server,
  the plugins, `ext/`). It relies on install rules running in declaration
  order (CMP0082, NEW from the unconditional 3.14.6 minimum).
  `scripts/verify_package.sh` checks it against the package. Upstream has no
  SBOM.

---

## 6. Runtime initialization (mysys lifecycle)

libmariadb's `mysql_library_init()` does **not** initialize the *server* mysys
library the shell links separately. Handled in
[shell_init.cc](../../mysqlshdk/shellcore/shell_init.cc):

- `my_init()` is called early in `global_init()` (before `my_load_defaults`
  parses the command line / `my.cnf`), otherwise mysys' thread-local error state
  is null and the first mysys call segfaults.
- Right after `my_init()`, `set_mysys_charsets_dir()` points mysys'
  `charsets_dir` at `<install>/share/mariadb-shell/charsets` (no files there).
  mysys reads `<charsets_dir>/Index.xml` on its first character set lookup, and
  the compiled-in default is `SHAREDIR` of the server build the shell links,
  `/usr/local/mysql/share/charsets`: wherever MySQL is installed there,
  MySQL's `Index.xml` names ids 33 and 83 `UTF8`, and the dump of a routine,
  trigger or event under another database collation (`switch_db_collation()`
  in the schema dumper) printed `Charset id '33' csname 'UTF8' trying to
  replace existing csname 'utf8mb3'`. Every character set is compiled in
  (`WITH_EXTRA_CHARSETS=all`), so mysys needs no file; the `mariadb` client
  likewise reads only its own installation's directory.
- `my_end()` is registered via `atexit()` (and called from `global_end()`) so it
  runs on **every** exit path — including early exits like `--version` that
  bypass `global_end()` — before mysys' own safemalloc atexit handler.
- The `my_load_defaults()` argv buffer is released with `free_defaults()` after
  option parsing ([option_file_loader.cc](../../mysqlshdk/shellcore/option_file_loader.cc)).
  MySQL frees it via a caller `MEM_ROOT`; MariaDB requires `free_defaults()`.
  (Without this, the debug-build safemalloc leak reporter crashes at exit.)
- A stub `FI_DEFINE(mysqlx)` fault-injection handler is provided in session.cc
  (the X session normally defines it) so the `FI_SUPPRESS(mysqlx)` calls in
  shared code paths have a valid target.
- **Threads registered with mysys have to be gone before `my_end()`.**
  `my_end()` calls `my_thread_global_end()`, which waits `my_thread_end_wait_time`
  seconds — **five** by default — for every thread that called `my_thread_init()`,
  then prints `Error in my_thread_global_end(): N threads didn't exit`, suppresses
  the leak report and leaves mysys' internal mutexes undestroyed
  ([mysys/my_thr_init.c](https://github.com/MariaDB/server/blob/main/mysys/my_thr_init.c)).
  `mysqlshdk::utils::Mysys_thread_scope` registers every thread spawned through
  `spawn_scoped_thread()`, and `Interrupts`' background helper thread runs for the
  whole session — so **every** shell process paid a flat five seconds at exit, and
  every scripted test that spawns child shells paid it once per child
  (`util_dump_chunking` took 25s instead of 4s; a trivial `-e "print(1)"` took
  5.2s instead of 0.15s). `global_end()` now calls
  `Interrupts::stop_background_thread()` before `mysql_library_end()`, which is
  also what the pre-existing `mysqlsh_module_norecord.py` assertion
  ("`EXPECT_STDOUT_NOT_CONTAINS("Error in my_thread_global_end()")`") is there to
  catch. The SSH tunnel threads (the tunnel manager and one per tunnel) live as
  long as their tunnel, so `global_end()` also calls
  `Ssh_manager::stop_threads()`. It stops the threads but keeps the manager,
  because Python is destroyed after `global_end()` and a session it still holds
  releases its tunnel then. Any future long-lived thread needs the same
  treatment.

### Python scripting (`-DHAVE_PYTHON=1`)

- **Macro conflict:** MariaDB's `my_config.h` and Python's `pyconfig.h` both
  define autoconf size/`HAVE_*` macros (`SIZEOF_SIZE_T`, …) with identical
  values, tripping `-Werror,-Wmacro-redefined`. Suppressed at both include
  sites: `debug.h` (around `my_global.h`) and `python_utils.h` (around
  `Python.h`) — they cover the two include orderings.
- **REPL/startup imports:** `base_shell.cc` no longer runs
  `from mysqlsh import mysqlx` at Python startup, and the bundled
  `mysqlsh/__init__.py` looks up `mysql`/`mysqlx` defensively (the X module is
  absent on MariaDB).
- **Plugin parameters declared `=None`:** `parse_parameter()` in
  [mod_extensible_object.cc](../../modules/mod_extensible_object.cc) keeps a null
  default instead of dropping it, and `Cpp_function` (`cpp.cc`) accepts null for
  a parameter whose declared default is null. Upstream dropped the null, so an
  omitted parameter arrived as the type's empty value (`{}` for a dict, from the
  command line) and an explicit `None` failed the type check. Only plugin
  parameters declare defaults; built-in functions are unaffected.

Also note: MariaDB has no MySQL-style **args-separator** in `my_load_defaults`,
and its signature takes 5 args (no `MEM_ROOT`). The option-file reading lives in
`Option_file_loader`
([option_file_loader.cc](../../mysqlshdk/shellcore/option_file_loader.cc)), a file of
the port's own, so that `Shell_options::handle_mycnf_options()` stays a short
call site in an upstream file. On MariaDB it finds the config/cmdline boundary by
pointer identity instead of scanning for `----args-separator----`.

---

## 7. Verified working

- `mariadb-shell --version` → `Ver <version> for macos15 on arm64 - for MariaDB
  13.1.2-MariaDB (MariaDB Server)` (exit 0). The platform and the comment come
  from the linked server build (`SYSTEM_TYPE`, `COMPILATION_COMMENT`), which
  `cmake/bootstrap_mariadb.cmake` sets to `macos<major>` of the deployment
  target on macOS (the server's
  own reads `osx10.21`) and `MariaDB Server`; a build against a server tree of
  one's own keeps that tree's values
- `mariadb-shell --help`
- Classic-protocol connect (e.g. to an unreachable host) → proper libmariadb
  error (`Error 2002: Can't connect to server`), no crash
- `ninja all` — clean

---

## 8. Open items / to validate

1. **Binlog utilities** — not built for MariaDB (§4); porting them is
   [AIPL-24](https://jira.mariadb.org/browse/AIPL-24).
2. **Replication channel error mapping** — `ER_REPLICA_CHANNEL_DOES_NOT_EXIST`
   was mapped to `ER_MASTER_INFO`; verify against a live server (AdminAPI-adjacent
   path, unlikely to be hit by core flows).
3. **Scripting modes** — JavaScript is dropped (no `--js`). **Python is enabled**
   (`-DHAVE_PYTHON=1 -DBUNDLED_PYTHON_DIR=...`) and `--py` works. For clean
   plugin loading, install `certifi` into the bundled Python (otherwise a
   non-fatal "errors loading plugins" warning appears).

---

## 9. Unit tests (`-DWITH_TESTS=1`)

The test tree (`unittest/`) was not gated for the port the way `modules/` was, so
enabling tests surfaced X-protocol, AdminAPI and server-header dependencies. The
build now produces `run_unit_tests` (and `mariadb-shell-rec`) cleanly. The suite has
**not** yet been run against a live MariaDB — only verified to build and load
(`run_unit_tests --gtest_list_tests`).

### Approach
- **Shared test infra → gated inline** (`#ifndef MARIADB_BUILD`):
  `test_utils/shell_test_env.{h,cc}` (X `create_mysqlx_session`, AdminAPI
  `check_min_version_skip_test`), `test_utils/mod_testutils.{h,cc}` (sandbox
  `ProvisioningInterface`/`dba::Instance`/metadata → throw "not supported"),
  `shell_script_tester.cc` (`supports_paxos_single_leader`, `LIBMYSQL_VERSION_ID`
  → `MYSQL_VERSION_ID`), `db_session_t.cc` / `modules/mod_shell_t.cc`
  (classic-only), `shell_cmdline_options_t.cc` (`SessionType::X`),
  `mysqlshdk/libs/utils/utils_general_t.cc` (`LIBMYSQL_VERSION` →
  `MYSQL_SERVER_VERSION`).
- **Whole X/AdminAPI test files → excluded** in `unittest/CMakeLists.txt` under
  `if(MARIADB_BUILD)` (mirrors the existing JS/Python `REMOVE_ITEM` blocks):
  expr/orderby/proj parsers, devapi tests, AdminAPI tests + mocks +
  `admin_api_test.cc`, the yparser `parser_t.cc` (no grammar plugins, see §5).
- **`test_main.cc` capi rename** — the test target's `-I` order resolves
  `<mysql.h>` to the *server* header, which applies `mariadb_capi_rename.h`
  (prefixes the client API with `server_*`). `detect_mysql_environment()` was
  rewritten to use the shell's classic `mysqlshdk::db::mysql::Session` instead of
  the raw client API (queries wrapped in try/catch since some vars, e.g.
  `@@mysqlx_port`, don't exist on MariaDB); `delete_sandbox()`'s raw block is
  gated out.
- **Link**: X-only libs (`MYSQLX_LIBRARIES`/`PROTOBUF_LIBRARY`/`LZ4_LIBRARY`)
  dropped from the `run_unit_tests` link.
- **Compiler flags** (MariaDB test target only): `-Wno-error=deprecated-declarations`
  (newer bundled googletest deprecates `testing::Invoke(callable)`) and
  `-Wno-macro-redefined` (Python 3.x `pyconfig.h` vs server `my_config.h`
  `SIZEOF_*`).
- **SSH tests against a MariaDB target**: the `shell_ssh_*_norecord.py` tests
  need an sshd with a server behind it, given by `SSH_URI`, `SSH_USER_URI` and
  `MYSQL_OVER_SSH_URI`. The image
  ([unittest/data/docker/sshd_pw_login/Dockerfile](../../unittest/data/docker/sshd_pw_login/Dockerfile))
  is `mariadb:11.4` plus openssh-server, where upstream's was a MySQL 8.0 one,
  and tcsh with a user whose login shell it is, for the remote-command tests;
  CI starts it for every test run. The `mysqlx` parts are gated with
  `__have_x_protocol`, the AdminAPI test with `__have_admin_api`, and the
  upstream `__version_num >= __mysh_version_num` condition is gone (it assumed
  the shell and server versions move together). The MySQL build can't run them
  against this image: it needs a MySQL server behind the sshd.

### Deferred — lost coverage to revisit
These were **excluded**, not ported, and remove MariaDB-relevant coverage:
`completion_frontend_t`, `mysqlshdk/shellcore/interrupt_t` (heavily X-coupled
fixtures), and `mysqlshdk/libs/mysql/{clone_t,replication_t}` +
`mysqlshdk/libs/gr/group_replication_t` (pull `clone.cc`/`repl_config.cc`, which
still reference `mysqlsh::dba::` helpers that live in the unbuilt AdminAPI).
Re-enabling them needs either an X-free rewrite or porting those `dba` helpers.

---

## 10. Leftover `MARIADB_BUILD` usage (intrinsic build differences)

After the AdminAPI / X-protocol guards were migrated to `HAVE_ADMIN_API` /
`HAVE_X_PROTOCOL` (§1), the `MARIADB_BUILD` macro remains **only** for guards
that are neither — intrinsic differences between the MySQL and MariaDB builds.
These are intentional and should stay as `MARIADB_BUILD`:

| Area | Files | Reason |
|---|---|---|
| Connector/C client API | `libs/db/mysql/session.cc` (most guards), `libs/db/mysql/result.cc`, `libs/mysql/utils.{h,cc}`, `libs/mysql/async_replication.cc`, `mod_mysql.cc`, query attributes (`commands/command_query_attributes.cc` not built; `mysqlsh/mysql_shell.cc`, `shellcore/base_session.{h,cc}`, `shellcore/shell_sql.cc`, `mod_mysql_session.{h,cc}`, `libs/db/session.{h,cc}`, `libs/db/mysql/session.{h,cc}`, `libs/db/replay/{recorder,replayer}.{h,cc}`, the session mocks), option tracking (`libs/utils/option_tracker.cc` not built; `libs/db/session.h`, `libs/db/mysql/session.{h,cc}`, `mod_mysql_session.{h,cc}`, `mod_utils.{h,cc}` (`establish_session`'s `feature_id`), `util/mod_util.cc`, `dump/dumper.cc`, `dump/dump_options.h`, `copy/copy_operation.h`, `mysqlsh/mysql_shell.cc`, `shellcore/shell_options.{h,cc}` (`--execution-context`)), `import_table/load_data.cc`, `dump/dumper.cc`, `load/dump_loader.cc` | libmariadb lacks MySQL 8.x client APIs (ssl-mode, query attributes, MFA, compression/cipher opts, `MYSQL_TYPE_VECTOR`, `CR_*`/`ER_*` codes, escape-quote) |
| Header include order | `dump/schema_dumper.cc`, `upgrade_checker/{custom_check,upgrade_check_creators}.cc` | `my_global.h` / `m_ctype.h` / `my_dbug.h` ordering for libmariadb |
| Secret store `.mylogin.cnf` | `mysql-secret-store/login-path/login_path_helper.h` (which header, which class backs `m_invoker`) + `login_path_helper.cc` (the mysys includes, the `store()` preamble, the `load()` body) + the new `login_file.{h,cc}` | MariaDB has no `.mylogin.cnf` support and no `mysql_config_editor`, so both halves are implemented in-tree on OpenSSL (§12.7) |
| mysys lifecycle | `shellcore/shell_init.cc`, `shellcore/option_file_loader.cc` (defaults), `include/shellcore/shell_options.h` | `my_init`/`my_end`/`my_load_defaults`/`free_defaults`, `MEM_ROOT` differences |
| Python macro conflicts | `include/scripting/python_utils.h`, `libs/utils/debug.h` | `pyconfig.h` vs `my_config.h` `SIZEOF_*` redefinition; DBUG API differences |
| UUID / version macros | `libs/utils/uuid_gen.cc`, `libs/utils/utils_general.cc`, `shell_script_tester.cc`, `utils_general_t.cc` | `my_rnd_*` rename; `LIBMYSQL_VERSION*` → `MYSQL_*` |
| Misc build glue | `src/mysqlsh/cmdline_shell.cc` (`STDERR_FILENO`), `src/mysqlsh/main.cc` (FIDO/WebAuthn auth plugin) | not a feature module |
| Test harness | `unittest/test_main.cc` (raw client probe) | Connector/C environment detection |

The `unittest/CMakeLists.txt` yparser-grammar exclusion also stays
`IF(MARIADB_BUILD)` (a build-artifact concern — the per-MySQL-version grammar
plugins aren't built, §5 — not a feature gate), as do the MariaDB-only test
compiler flags (`-Wno-error=deprecated-declarations`, `-Wno-macro-redefined`).

---

## 11. Windows platform notes

### 11.1 Python bundling under vcpkg (CMake)

`FindPython3` may resolve vcpkg's Python, which has a **split layout** (headers
under `<prefix>/include/pythonX.Y`, runtime under `<prefix>/tools/python3`)
unlike a python.org install (self-contained root). The Windows bundling logic in
`CMakeLists.txt` derives `PYTHON_ROOT` from the **interpreter** (`dirname
Python3_EXECUTABLE`), not the headers, so both layouts work; deriving from the
headers lands on `<prefix>/include` and bundles empty `Lib`/`DLLs`. A python.org
install is still preferred (it also ships `pip`/`ensurepip`, which vcpkg's does
not — bootstrap those with `mariadb-shell --pym ensurepip` / `get-pip.py`, or pre-stage
`certifi`/`pyyaml`/`antlr4-python3-runtime`/`mcp` via `-DPYTHON_DEPS=<dir>`).
This is the fallback: the release packages bundle Python built from source on
every platform, Windows included (`-DWITH_PYTHON_SOURCE` in shell-release.yml,
§11.11), which ships `pip`.

### 11.2 `run_unit_tests` link — keep `PYTHON_LIBRARIES` unquoted

vcpkg installs both release and debug libs, so `FindPython3` sets
`PYTHON_LIBRARIES` to a `optimized;<rel>;debug;<dbg>` keyword list. In
`unittest/CMakeLists.txt` it must be passed to `target_link_libraries`
**unquoted** — quoting collapses the keyword list into one argument and link.exe
gets a bare `optimized`/`debug` token → `LNK1104: cannot open file
'optimized.lib'`.

### 11.3 Sandbox plugin — `mariadb-install-db.exe` options

Windows ships `mariadb-install-db.exe` as a native C++ tool (not the POSIX shell
script) with a smaller option set: it infers `basedir` from its own location and
does **not** read `--defaults-file` / `--basedir` /
`--auth-root-authentication-method` (they fail as `unknown variable ...`). The
sandbox plugin (`python/plugins/sandbox/sandboxlib.py`, `_init_data_dir`) passes
only `--datadir` on Windows. Consequence: the throwaway InnoDB-sizing option file
isn't applied at boilerplate-init time, so the per-version boilerplate is built
with default file sizes; the sandbox's own `my.cnf` still carries the sizing, so
the redo log shrinks on the sandbox's first start.

### 11.4 Sandbox plugin — SSL cert generation is config-independent

`openssl req` always loads an openssl config, falling back to the build's
compiled-in `OPENSSLDIR` (vcpkg's points at a nonexistent
`C:\Program Files\Common Files\SSL\`). `_generate_ssl_certs` writes a minimal
`openssl-req.cnf` and passes it via `-config` to every `req` call, with
`x509_extensions = v3_ca` (`basicConstraints=critical,CA:TRUE`, `keyUsage`) so the
self-signed CA is valid — the config-less path was implicitly relying on the stock
`openssl.cnf` for that, which also produced unverifiable CAs on any OpenSSL whose
default config lacks it.

### 11.5 Stock MariaDB Windows builds can't serve TLS (wolfSSL); the sandbox packages can

Stock MariaDB Windows builds bundle **wolfSSL** (`WITH_SSL=bundled`). The
sandbox server packages this project publishes do not: `sandbox-server.yml` builds
them with the default `WITH_SSL=yes` and `OPENSSL_ROOT_DIR` pinned to the shell's
OpenSSL (its vcpkg port, on macOS too), so `server.dll` imports `libssl-3-<arch>.dll`, which the package ships in
`bin/`. They serve TLS like any other platform (measured on Windows ARM64 with the
11.8.10 and 13.1.1 packages: `version_ssl_library` OpenSSL, TLS with generated and
with self-made certificates). The rest of this section is about stock builds.

This wolfSSL's
server-side TLS **cannot complete a handshake with the shell's OpenSSL connector
nor with a Windows Schannel client**: every ClientHello is rejected regardless of
TLS version or key-exchange group. **Both client stacks confirmed to fail
(2026-07-18):** OpenSSL via `openssl s_client` (below), and Schannel via the stock
`mariadb.exe` itself — pointed at a TLS-enabled my.cnf it fails with
`SEC_E_ILLEGAL_MESSAGE (0x80090326)`, and the shell's Schannel-built connector
fails identically (`SEC_E_INVALID_TOKEN` when pinned to TLS 1.2). `mariadb.exe`
only ever appeared to "work" because it was connecting **in plaintext**. Diagnosis
(exhaustive, all client / config levers ruled out):

- The generated certs are valid — they complete a full TLS 1.3 handshake against
  an OpenSSL `s_server` (`rsa_pss_rsae_sha256`, verify OK).
- Server-side `have_ssl=YES`; certs load; paths resolve. Not a load/config issue.
  With valid v3 certs provided, the server now reaches `ready for connections`
  with TLS enabled — the handshake wall is separate from the startup abort below.
- Every client offer fails. **Re-confirmed 2026-07-18 via `openssl s_client
  -starttls mysql`** (authoritative; the STARTTLS handshake is done correctly,
  unlike an earlier raw-ClientHello probe whose "plaintext MySQL packet" result
  was an artifact of poking a STARTTLS port with a bare ClientHello):
  - TLS 1.3 default (PQC `X25519MLKEM768`, ~1906-byte ClientHello) → `unexpected eof`
  - TLS 1.3 `-groups x25519` → `illegal parameter` (TLS alert 47)
  - TLS 1.3 `-groups secp256r1` → `wrong version number` (server replies non-TLS)
  - TLS 1.2 default → `wrong version number` (server replies non-TLS)

  All end `no peer certificate available`, `Cipher is (NONE)`. Not the OpenSSL-3.5
  post-quantum group — classical groups fail identically.

**Cert-version theory ruled out (do not re-investigate).** MariaDB's doc
`security/…/certificate-creation-with-openssl` warns that wolfSSL rejects X.509
**v1** leaf certs and needs **v3** for TLS 1.2+. Investigated 2026-07-18: not our
failure — every handshake dies at *key exchange*, **before** any certificate is
sent (`no peer certificate available`). Our CA + server certs were already v3 (CA
via `x509_extensions=v3_ca`, server via `-extfile` SAN); only the client leaf was
v1 on OpenSSL 1.x (auto-v3 on OpenSSL 3.x through SKID/AKID). `_generate_ssl_certs`
now makes the client leaf explicitly v3 (throwaway `client-ext.cnf` with
`basicConstraints`/`keyUsage`/`extendedKeyUsage=clientAuth`) — correctness
hardening for `REQUIRE X509`, unrelated to this wall.

This is a MariaDB server-side wolfSSL TLS-interop limitation; with the server
build fixed there is no cert-side, config-side, or client-group workaround.
`sandbox.deploy()` recognizes such a build by the missing `libssl*.dll` next to
the server (`_uses_wolfssl` in `python/plugins/sandbox/sandboxlib.py`) and then
defaults `ssl` to **false**, runs the sandbox without TLS and prints a note
(`ssl:true` still honored). Every other server keeps TLS on.

**Whose certificate, and when a sandbox runs without TLS.** `ssl` decides whose
certificate the sandbox serves: generated ones (true, the default: a private CA,
server and client certificates, which needs the openssl CLI), or the server's own
self-signed one (false): MariaDB 11.4 and later makes one at startup when TLS is
on and none is configured, and MySQL during `--initialize-insecure`.
`_build_option_file` writes `skip_ssl` into `[mysqld]` (`disable_ssl` arg) only for
a server that can do neither, `_makes_own_certificate()`: with `ssl:false`, a
MariaDB older than 11.4, and a wolfSSL build. Merely leaving the `ssl_*` options
out is not enough there: such a server tries to bring TLS up anyway and aborts
(`SSL error: Unable to get private key`, `Failed to setup SSL`). A sandbox
without TLS must be reached with `ssl-mode=DISABLED` or `mysql://`, since a
`mariadb://` connection refuses a server without TLS; `deploy()` prints the URI.

**`caching_sha2_password` RSA keypair (MariaDB-only).** MariaDB ships
`caching_sha2_password` (for MySQL client compat) as a built-in plugin that
initializes at startup and looks for `private_key.pem`/`public_key.pem` in the
data directory. Unlike MySQL's `--initialize`, `mariadb-install-db` does not
auto-generate them, so every start logs a spurious
`[ERROR] caching_sha2_password: failed to read private_key.pem`. The sandbox
creates root with `mysql_native_password`, so nothing depends on the keys and
auth (including non-TLS) works regardless — the error is
cosmetic. `_deploy` provisions the pair anyway for MariaDB
(`_generate_caching_sha2_keypair`, `openssl genrsa` + `rsa -pubout` into the
datadir): it silences the startup error and lets a user-created
`caching_sha2_password` account authenticate over a non-TLS connection.
Best-effort — needed independently of TLS, so openssl is resolved on its own and
a missing openssl or a generation failure is non-fatal (the cosmetic error just
remains). MySQL is unaffected (it auto-generates the pair during
`--initialize-insecure`).

### 11.5.1 Schannel ruled out as a fix; only wolfSSL-client remains (unverified)

**Schannel was investigated as a fix and ruled out (2026-07-18).** Because the
stock `mariadb.exe` links Schannel (`dumpbin` shows `Secur32`/`bcrypt`/`CRYPT32`,
no OpenSSL DLLs) and appeared to connect, the hypothesis was that Schannel ↔
wolfSSL works and the shell just needed its Connector/C built with
`CONC_WITH_SSL=SCHANNEL`. **Tested and false:** a Schannel-built shell connector
fails with `SEC_E_ILLEGAL_MESSAGE`, and — decisively — `mariadb.exe` itself fails
with the *same* error the moment it is pointed at a TLS-enabled my.cnf. It only
appeared to work because it was connecting in plaintext. So Schannel is not a
workaround; both OpenSSL and Schannel clients fail identically.

**Root cause confirmed — it is server-side, not a client-library mismatch
(2026-07-18).** Querying the server over a plaintext session (`mariadb.exe
--skip-ssl`, `SHOW GLOBAL STATUS/VARIABLES LIKE '%ssl%'`) shows:

```
have_ssl             = YES          version_ssl_library = WolfSSL 5.9.1
have_openssl         = NO           ssl_ca/ssl_cert/ssl_key = (our certs, loaded)
Ssl_accepts          = 13           <- 13 TLS handshakes were started
Ssl_finished_accepts = 0            <- ZERO ever completed
Ssl_cipher / Ssl_version = (empty)  <- nothing ever negotiated
```

TLS is enabled and advertised, the certs are loaded, but the server's wolfSSL
**begins every handshake and finishes none** — for OpenSSL, Schannel, and its own
`mariadb.exe` alike. This is a **server-side wolfSSL 5.9.1 handshake bug in the
MariaDB 12.3.2 Windows build**, not something any shell-side change can fix.

**Consequence:** every client-side avenue is dead, *including a wolfSSL-built
connector* (the original bundling idea) — you cannot fix a server that completes a
handshake with no one, including itself, so that effort buys nothing and is off
the table. The only real fix is server-side: rebuild MariaDB with
`-DWITH_SSL=<openssl>` (or use a Windows build with a working TLS lib). Worth an
upstream report: `Ssl_accepts` climbs while `Ssl_finished_accepts` stays 0 and the
server logs only "Got an error reading communication packets" with no SSL
diagnostic. `ssl=false` stays the MariaDB-on-Windows default.

### 11.6 Server start must use `CREATE_NO_WINDOW`, not `DETACHED_PROCESS`

`_spawn_detached` launches the sandbox on Windows with `CREATE_NO_WINDOW`.
`DETACHED_PROCESS` gives the process **no console at all**, which makes the
console-mode `mariadbd.exe` allocate its own **visible** console window on every
start. `CREATE_NO_WINDOW` runs it under a hidden console it (and its children)
inherit — no window pops up, and the server still outlives the shell.
(`DETACHED_PROCESS | CREATE_NO_WINDOW` does *not* help: `CREATE_NO_WINDOW` is
documented to be ignored when combined with `DETACHED_PROCESS`, so you get the
DETACHED behavior — the window returns.)

### 11.7 Packaging (CPack) misses find_package/vcpkg runtime DLLs

On Windows only the shell's own bundling options run `install()` for a
dependency's DLL — `WITH_CURL_PATH` (curl.cmake, `MYSQL_CHECK_CURL_DLLS`, gated
`IF (WITH_CURL_PATH AND WIN32)`) and `BUNDLED_SSH_DIR` (src/CMakeLists.txt).
When the deps come from `find_package` instead (the vcpkg toolchain case),
`vcpkg z-applocal` copies the DLLs next to the **build** output at build time, so
running from `bld/bin` works, but they never enter the **install/CPack** tree —
so the produced package is missing `libcurl.dll`, `ssh.dll`,
`antlr4-runtime.dll`, zlib (`z.dll`), and the OpenSSL DLLs
(`libcrypto-*/libssl-*`). A `WIN32` block in `src/CMakeLists.txt` (right after the
`BUNDLED_SSH_DIR` block) installs them: libssh via `$<TARGET_FILE:ssh>`, and
curl/zlib/antlr4/OpenSSL located in vcpkg's per-triplet `bin` (derived as the
`../bin` sibling of a resolved import library's dir). Each is guarded so it never
double-handles the option-based paths (`WITH_CURL_PATH`, `BUNDLED_SSH_DIR`,
`BUNDLED_OPENSSL`) and is a no-op when a DLL isn't found (statically linked deps).
Note: this covers the direct deps; if a vcpkg feature pulls extra transitive DLLs
(e.g. brotli/zstd/nghttp2 for some curl builds), extend the same block or switch
to CMake's `install(RUNTIME_DEPENDENCY_SET)` for a full scan.

### 11.8 No `socket` option on Windows

The sandbox `my.cnf` omits `socket` (in both `[mysqld]` and `[client]`) on
Windows. Windows has no Unix domain sockets; there `--socket` only names a named
pipe, and only when the server is started with `--named-pipe` (the sandbox is
not), so the value is inert — the server even reports `socket: ''` for it — and
all connections go over TCP (`127.0.0.1:port`). The old AdminAPI/mysql_gadgets
sandbox always wrote `socket = mysqld.sock` regardless of platform; the port
keeps that on Linux/macOS (where it's the primary local endpoint) but drops it on
Windows rather than writing a meaningless Unix-style path. `_socket_path` is
therefore POSIX/macOS-only now (`_build_option_file`, `_open_root_session`, and
the `delete_sandbox` socket cleanup all guard with `os.name != "nt"`).

### 11.9 vcpkg manifest — pin the *port-version*, not just the version

When building via vcpkg (`-DWITH_VCPKG_TRIPLET=…`, `vcpkg.json`), a version
override like `{ "name": "antlr4", "version": "4.13.2" }` resolves to
**port-version 0** — the version-string alone does *not* pick up later
port-versions that carry vcpkg's own patches. antlr4 `4.13.2#0` misses the
`add-include-chrono.patch` that upstream added in `4.13.2#1`: its
`runtime/Cpp/.../atn/ProfilingATNSimulator.cpp` does `using namespace
std::chrono;` and calls `high_resolution_clock::now()` without ever
`#include <chrono>`. This is a latent bug on every platform, but it only *fails
to compile* on **arm64-windows** — the arm64 MSVC STL doesn't pull `<chrono>` in
transitively the way x64 MSVC / libc++ / libstdc++ do, so the names are
undefined only there (`error C2653: 'high_resolution_clock' is not a class or
namespace name`). Fix: pin the port-version in the override —

```json
{ "name": "antlr4", "version": "4.13.2", "port-version": 1 }
```

Changing the port-version alters the port's ABI hash, so a plain reconfigure
rebuilds just that port (no cache wipe). General rule: when a vcpkg port fails
to build, check `versions/<x>-/<port>.json` in the cloned vcpkg tree for a higher
port-version — it usually already carries the fix, and pinning to it is cheaper
and more maintainable than a local overlay port. This applies to all triplets;
arm64-windows is just the canary.

The one overlay port is OpenSSL (`vcpkg-ports/openssl`, see its README): vcpkg's
port follows the newest OpenSSL line, which is short-lived, and the shell stays on
the 3.5 LTS line. It has no entry in `overrides`; its version is in the port.

Related trap: Visual Studio 2022's developer environment sets `VCPKG_ROOT` to its
own **bundled, non-git** vcpkg (`…/VC/vcpkg`). `bootstrap_vcpkg.cmake` used to
honor `$ENV{VCPKG_ROOT}`, try to `git clone` into it (`destination path already
exists and is not an empty directory`), and then, in its full-clone fallback,
**delete that directory**; ports built with autotools also fail under its
"Program Files" path. It now honors the environment variable only when it names
a vcpkg git checkout (otherwise it says so and uses `../vcpkg`), and never
replaces an existing directory that isn't a checkout (configure stops instead),
so neither `set VCPKG_ROOT=` nor `-DVCPKG_ROOT` is needed any more.

### 11.10 Use the Ninja generator on Windows (single-config)

Configure the shell (and therefore the auto-bootstrapped server) with
**`-G Ninja`** on Windows. The shell links the server's static libraries by
**explicit path at configure time** (`FIND_LIBRARY` +
`${MARIADB_BUILD_DIR}/mysys/mysys.lib`, … — see CMakeLists.txt ~L1247/L1262). A **multi-config**
generator (the Windows default, Visual Studio / MSBuild) writes every library
into a per-config subdirectory (`…/libmariadb/libmariadb/RelWithDebInfo/mariadbclient.lib`),
which those lookups don't search — configure dies with `Could not find
libmariadbclient in …/libmariadb/libmariadb`. `CMAKE_BUILD_TYPE` is also empty for
multi-config generators, so the subdir can't be derived. Ninja is single-config:
libraries land directly in the target dir where everything expects them (this is
also why the runtime `CONFIG_BINARY_DIR` handling keys off `CMAKE_CONFIGURATION_TYPES`).
Run from an **arm64 native** VS developer prompt (`vcvarsall.bat arm64`) so `cl`
and `ninja` resolve and target arm64; the generator can't be changed in an
existing build dir, so delete `bld/` when switching.

Configure-time DLL trap on the nested server build: with a **dynamic** vcpkg
triplet (arm64-windows), the server runs freshly-built **host tools** during its
own build — `comp_err` generates `mysqld_error.h`, charset generators run, etc. —
and those tools link vcpkg DLLs (zlib → `zlib1.dll`, OpenSSL → `libcrypto-3-arm64.dll`).
Those DLLs live in the vcpkg per-triplet `bin` dir, which is neither beside the
tool exes nor on `PATH`, so the loader aborts the tool with
`STATUS_DLL_NOT_FOUND` (exit `-1073741515` / `0xC0000135`) before it runs — the
nested build fails at, e.g., `GenError`. `bootstrap_mariadb.cmake` prepends that
bin dir (`<prefix>/bin` for release, `<prefix>/debug/bin` for Debug) to `PATH`
for the nested build via `cmake -E env --modify PATH=path_list_prepend:` (needs
CMake ≥ 3.25).

### 11.11 Python from source: PCbuild against the vcpkg tree

With `-DWITH_PYTHON_SOURCE`, `cmake/bootstrap_python_windows.cmake` builds CPython
with its own Visual Studio projects (PCbuild), but links every extension module
against the shell's vcpkg tree instead of the copies PCbuild downloads into
`externals/`. A python.org install ships whatever OpenSSL, SQLite, zlib (inside
Tcl) etc. its CPython release was built with, frozen, and those were most of the
CVEs a scan finds in the Windows package; this way each library is the one
`vcpkg.json` pins, as on Linux/macOS.

PCbuild itself is not modified. `msbuild PCbuild\pcbuild.proj` is called directly
(`build.bat` would fetch the externals) with `IncludeExternals=true` (without it
`_ssl`, `_sqlite3`, `_bz2`, ... are not built at all), plus two hooks from
`cmake/python-windows/`:

- `vcpkg-deps.props`, through PCbuild's `ExternalProps` property, sets the library
  properties before PCbuild's defaults: OpenSSL and libffi at vcpkg's tree, and the
  libraries PCbuild compiles from source (SQLite, bzip2, xz, zstd, mpdecimal,
  zlib-ng) at a folder that never exists. `zlib-ng.vcxproj` then drops out of the
  build on its own (it is included only when its folder exists).
- `vcpkg-deps.targets`, through `ForceImportAfterCppTargets` (imported at the end
  of every C++ project), removes the source items under that folder and the
  project references to `sqlite3`/`liblzma`/`zlib-ng`, and links vcpkg's import
  libraries.

Non-obvious parts:

- **Hardcoded import library names.** `libffi.props` links `libffi-8.lib`,
  `pythoncore` `zlib-ng.lib`, `_lzma` `$(OutDir)liblzma.lib`. Copies of vcpkg's
  (`ffi.lib`, `libz.lib`, `lzma.lib`) under those names work: the DLL a module
  imports is recorded inside the import library, not taken from its file name.
- **DLL copy targets.** `libffi.props` and `openssl.props` copy python.org's DLLs by
  name (`libffi-8.dll`, `libcrypto-3.dll` on x64, where vcpkg's is
  `libcrypto-3-x64.dll`); `SkipCopySSLDLL` and removing `_LIBFFIDLL` turn them off,
  and the bootstrap places vcpkg's own.
- **mpdecimal.** `_decimal.vcxproj` defines `BUILD_LIBMPDEC` (it normally compiles
  libmpdec in), which makes vcpkg's `mpdecimal.h` declare everything `dllexport`.
  A forced-include `#undef BUILD_LIBMPDEC` makes it `dllimport` again, which
  `_decimal` needs because it assigns libmpdec's global variables. vcpkg's include
  dir must come before `Modules\_decimal\windows`, whose `mpdecimal.h` is a wrapper
  around PCbuild's per-configuration headers.
- **Where the DLLs go.** An extension module's dependencies are searched for in
  its own directory (`DLLs\`), but `python314.dll`'s (zlib is linked into the core)
  only beside `python314.dll`. Without `libz.dll` there, `python.exe` exits with
  `0xC0000135` before running anything.
- **Release only.** A Debug CPython is another ABI (`python314_d.dll`, `_d`
  modules); the interpreter is built Release whatever `CMAKE_BUILD_TYPE` is.
- **Toolset.** A newer Visual Studio's MSBuild builds with its own default toolset;
  the bootstrap passes the `PlatformToolset` that matches the developer
  environment's `VCToolsVersion` (14.44 in CI, see the workflow's toolset pin).

`PC\layout` (CPython's packaging script), run with the built interpreter, then
writes the install tree the rest of the build uses in place of a python.org
install (handed over as `Python3_ROOT_DIR`/`Python3_EXECUTABLE`, not
`BUNDLED_PYTHON_DIR`, which would switch the runtime to the Unix bundled mode).
Tcl/Tk and the test modules are not built.

## 12. Linux platform notes

Verified working: a full `arm64-linux-dynamic` (vcpkg) build with a from-source
bundled Python (`-DWITH_PYTHON_SOURCE=3.14.6`) on Ubuntu (GCC 15, aarch64).
`mariadb-shell`, `mariadb-shell-rec`, and `run_unit_tests` all link;
`mariadb-shell --version`
reports the MariaDB build and the embedded interpreter imports the bundled
`certifi`/`pyyaml`/`antlr4`/`antlr4-python3-runtime`/`mcp` packages.

### 12.1 From-source `--enable-shared` Python must RUNPATH its own lib dir

`bootstrap_python.cmake` builds CPython `--enable-shared`, so the interpreter
loads `libpython<ver>.so` from `<prefix>/lib`. That dir is not on the system
loader path, and distros that ship their own system Python of the same version
(Ubuntu: `/usr/lib/<arch>/libpython3.14.so.1.0`) will win the `ld.so` lookup
unless we say otherwise. The result is a **Frankenstein interpreter**: our
executable + our stdlib on `sys.path`, but the *system* (Debian-patched)
`libpython` driving `site`/`sysconfig`. Its `getsitepackages()` returns the
Debian `dist-packages` scheme while `ensurepip`/pip install into the vanilla
`site-packages`, so the two never meet and `import pip` fails with
**`No module named pip`** even though pip was "successfully installed". `ldd`
on the interpreter is the tell — `libpython3.14.so.1.0 => /usr/lib/...` instead
of `<prefix>/lib`.

Fix: bake `<prefix>/lib` into the interpreter's `RUNPATH` (via
`-Wl,-rpath,<prefix>/lib`, ours first then the vcpkg lib dir). `DT_RUNPATH` is
searched before the ldconfig cache, so it loads its own `libpython`. NOTE: the
`RUNPATH` is set at *link* time — after changing it you must force a **relink**
(delete the install *and* build trees; `make` alone won't relink cached binaries
just because `LDFLAGS` changed). Verify with `ldd <prefix>/bin/python<ver> | grep
python` (must point into `<prefix>/lib`) and `python -m pip --version`. The
bundled shell inherits this correctly: `ldd bin/mariadb-shell` resolves libpython to
`lib/mariadb-shell/libpython3.14.so.1.0`.

(The `ensurepip` self-heal in the top-level CMakeLists — `import pip`, else
`python -m ensurepip --upgrade` before the bundled-package install — remains as
a belt-and-suspenders for interpreters that simply lack pip; it needs no network
since ensurepip installs from a stdlib-bundled wheel.)

### 12.2 Neutralize the MariaDB server C-API rename (link)

MariaDB's `include/mariadb_capi_rename.h` (pulled in by `include/mysql.h`)
rewrites the client C API with a `server_` prefix (`mysql_get_ssl_cipher` →
`server_mysql_get_ssl_cipher`, plus `mysql_init`/`_real_connect`/`_options`/…)
for the server's *own* internal use. The shell links the Connector/C, which
exports the **unprefixed** symbols, but any shell TU that transitively includes
a server header gets the rename — so a call to a renamed function links against
the missing `server_*` symbol. On Linux this surfaced as `undefined reference to
server_mysql_get_ssl_cipher` from `Session_impl::get_ssl_cipher` (the only
renamed C-API function called *inline* in `session.h`; the rest are out-of-line
in `session.cc`, a TU that pulls the connector header instead). The rename block
is guarded by `#if !defined(EMBEDDED_LIBRARY) && !defined(MYSQL_DYNAMIC_PLUGIN)`,
but neither is appropriate for the shell. Fix (CMakeLists.txt, `MARIADB_BUILD`
branch): pre-define the header's own include guard,
`ADD_DEFINITIONS(-DMARIADB_CAPI_RENAME_INCLUDED)`, so the rename is a no-op for
every shell TU and all C-API calls resolve to the connector's unprefixed
symbols. Cross-platform safe — the shell always links the connector, which is
why macOS/Windows (where that TU happened to get the connector header) never
tripped it.

### 12.3 GCC 15 `-Werror=free-nonheap-object` false positive

GCC 15 raises a false-positive `free-nonheap-object` inside libstdc++
(`new_allocator.h`) when it inlines a `std::vector<std::tuple<...>>` destructor
(seen in `unittest/json_shell_t.cc`), which `-Werror` turns into a hard failure.
`cmake/compiler.cmake` downgrades it to a warning for GCC
(`-Wno-error=free-nonheap-object`, understood by all supported GCC versions),
alongside the existing `-Wno-error=type-limits`. Not MariaDB-specific — any
GCC-15 build hits it.

### 12.4 Bundled Python needs SQLite3 from the vcpkg closure (`_sqlite3`)

CPython builds its `_sqlite3` stdlib module only if `configure` finds `sqlite3.h`
+ `-lsqlite3` at build time. `bootstrap_python.cmake` intentionally points the
Python build **only** at the vcpkg dependency closure (`CPPFLAGS=-I<vcpkg>/include`,
`LDFLAGS=-L<vcpkg>/lib -Wl,-rpath,<vcpkg>/lib`) so extension modules link the same
libraries as the shell rather than the host's. SQLite was originally absent from
that closure, so the interpreter came up without `_sqlite3` and `import sqlite3`
failed with **`ModuleNotFoundError: No module named '_sqlite3'`** (surfaced by
`unittest/scripts/auto/py_shell/scripts/sqlite_support_norecord.py`).

Fix: add `sqlite3` to `vcpkg.json` (pinned in `overrides`, port-version included, per §11.9).
It then lands in `<vcpkg>/include` + `<vcpkg>/lib`, CPython's configure detects it
(via the header/`-lsqlite3` fallback — `PKG_CONFIG_PATH` is not set), and builds
`_sqlite3` with the vcpkg lib dir baked into its RUNPATH like `_ssl`/`zlib`/`_zstd`.
NOTE: the bundled Python is **cached** (`bootstrap_python.cmake` reuses an existing
`Python-<ver>` install), so adding the dep alone won't rebuild it — delete the
cached install (`$PYTHON_INSTALL_ROOT/Python-<ver>`, default alongside the shell
source) so the next configure re-runs vcpkg + the Python bootstrap. Verify with
`lib/mariadb-shell/bin/python<ver> -c "import sqlite3; print(sqlite3.sqlite_version)"`.
Cross-platform: the same manifest entry gives macOS builds `_sqlite3` too, and
Windows builds that use `-DWITH_PYTHON_SOURCE` (§11.11).

The manifest enables the port features `fts3`, `fts4`, `fts5`, `math` and `rtree`:
the port's default is JSON only, while python.org builds in all five, so without
them the bundled `sqlite3` module lacks SQL that a stock Python has.
`sqlite_support_norecord.py` fails if any is missing.

### 12.5 GCC 15 `-Werror=array-bounds` false positive (linenoise-ng)

GCC 15 (e.g. Fedora 44) raises a false-positive `array-bounds` in the vendored
`ext/linenoise-ng/src/ConvertUTF.cpp` — `offsetsFromUTF8[extraBytesToRead]`, where
`extraBytesToRead` is bounded to 0..5 (array size 6) but GCC's range analysis
assumes a possible subscript 6 — which `-Werror` turns into a hard failure. Same
treatment as §12.3: `cmake/compiler.cmake` adds `-Wno-error=array-bounds` for GCC
(alongside `-Wno-error=type-limits` / `-Wno-error=free-nonheap-object`) rather than
patching third-party code. Not MariaDB-specific — any GCC-15 build hits it.

### 12.6 Fedora build prerequisites — Perl modules for the vcpkg OpenSSL build

On a fresh Fedora host (44) the vcpkg OpenSSL port builds from source and runs
OpenSSL's Perl `Configure`, which needs several standard Perl modules that Fedora's
minimal Perl does not ship: the build aborts with `Can't locate IPC/Cmd.pm`
(and `FindBin`, `File::Compare`, `File::Copy`, `Pod::Html` are missing next).
Install the full standard set with `sudo dnf install -y perl-core` (Ubuntu's
`perl-modules-*` already covers this). The "openssl requires Linux kernel headers"
message is a non-fatal notice as long as `/usr/include/linux` is present
(`kernel-headers`, installed by default).

### 12.7 The credential store: native `.mylogin.cnf`, and `secret-service` notes

#### `login-path` is the Linux default and reads/writes `.mylogin.cnf` in-tree

The `login-path` helper is built for both vendors, on every platform except
Windows (upstream's own `if (WIN32)` in
[mysql-secret-store/CMakeLists.txt](../../mysql-secret-store/CMakeLists.txt)). It is
therefore the default credential helper on Linux, exactly as upstream, and
`get_default_helper_name()` carries **no** MariaDB guard. macOS still defaults to
`keychain` (that function tests `__APPLE__` first) with `login-path` merely
available. The helper needs no external binary and no daemon: only OpenSSL, which
the shell already links.

The difference from upstream is *how* the login file is accessed. Upstream drives
`mysql_config_editor` to write it and `my_load_defaults()` to read it; neither
works here. MariaDB ships no `mysql_config_editor`, and libmariadb has no
`.mylogin.cnf` support at all — `grep -rniE
"mylogin|login_file|LOGIN_KEY_LEN|MAX_CIPHER_STORE" mysys/ include/ libmariadb/`
in the server tree returns nothing — so `my_load_defaults()` compiles but hands
back an argv with no password, and `load()` throws `"Failed to read the secret"`.
Both halves are consequently implemented in
`mysql-secret-store/login-path/login_file.{h,cc}` (new files, so they cannot
conflict on merge). `config_editor_invoker.{h,cc}` are untouched and still back
the MySQL build. `login_file.cc` is compiled into `mysql-secret-store-api`
(`mysqlshdk/libs/secret-store-api/CMakeLists.txt`), not into the helper: the
shell reads the file too (see below), and the helper gets it through
`mysqlshdk-static`.

`Login_file` exposes **exactly** the method signatures of `Config_editor_invoker`
(`validate`/`list`/`store`/`erase`/`erase_port`/`erase_socket`/`version`, plus a
`get_secret()` that the MySQL build has no use for), so every `m_invoker.foo()`
call site is unchanged and the drift in upstream files is five guards: two in
`login_path_helper.h` (which header to include, which class backs `m_invoker`)
and three in `login_path_helper.cc` (the
`<my_alloc.h>`/`<my_default.h>`/`<mysql.h>` includes, the `store()` preamble, the
`load()` body).

The include guard is not cosmetic. `my_default.h` needs `my_global.h` ahead of it
under libmariadb, so those three headers do not compile here at all; only `load()`
ever needed them, so they are excluded outright. (§10 previously listed this file
under "header include order" — that entry described an ordering which does not in
fact work, and had never been exercised because the helper was not built.)

`list()` returns the option-file *text*, masked and stripped exactly as
`mysql_config_editor print --all` piped through `str_strip()` would be, so
upstream's `parse_ini()` needs no change. Serializing to INI only to re-parse it
is silly, and deliberate: it protects the merge path. The strip is load-bearing —
`parse_ini()` indexes `line.substr(pos + 3)` with `pos == npos` on an empty
trailing line.

The two details that silently produce a corrupt-but-plausible file:

* **The 20→16 byte key fold.** `mysql_config_editor` hands a 20-byte key
  (`LOGIN_KEY_LEN`) to a 128-bit cipher; mysys folds it inside
  `my_aes_create_key()` (`mysys/my_aes.cc`) by XOR-ing every key byte into a zeroed
  16-byte buffer, cycling. Calling OpenSSL EVP directly means reproducing that.
* **Key generation.** MySQL's `generate_login_key()` fills all 20 bytes with
  `(char)((int)(my_rnd_ssl(&failed) * 100000) % 32)` — values 0-31 only. We use
  `RAND_bytes` and apply the same `% 32`.

We deliberately do **not** use MariaDB's `my_aes_crypt`: `include/mysql/service_my_crypt.h`
only exposes it through the plugin-service indirection (`my_crypt_service->my_aes_crypt`),
which is server plumbing and the wrong fit for a standalone helper executable.

Beyond format compatibility the implementation is stricter than MySQL's where it
costs nothing: the file is created `0600` (its directory `0700`), updates go to a
temporary file in the same directory and are `rename()`d over the original so an
interrupted operation cannot destroy the store, and an advisory `flock` is held
across the read-modify-write (re-checking after acquisition that the descriptor
still refers to the path, since a competing `rename()` would otherwise leave us
holding a lock on an unlinked inode). A group/other-readable file is read anyway,
as MySQL does — refusing would lock out anybody with an existing `0644` file.
There is no warning for it, because the helper protocol has no channel for one:
`Process_launcher` folds the helper's stderr into the stdout the shell parses, so
anything printed there would corrupt every command's output.

Two upstream workarounds do not apply, both being
`mysql_config_editor` bugs rather than format properties: the
`Version(m_invoker.version()) < Version(8, 0, 24)` quoting sniff, and the
78-character secret cap (the editor reads the password into a fixed 80-byte buffer
and fails to null-terminate past 78). The backslash escaping (`"\\"` → `"\\\\"`)
**stays** — the format still needs it, since a mysys reader expands `\s` to a
space. `validate_secret()`'s control-code blacklist also stays: a newline in a
secret would still break the INI structure.

#### The shell reads the login file at startup (`--login-path`)

In the MySQL build, `my_load_defaults()` also reads `.mylogin.cnf`, and takes
`--login-path=` and `--no-login-paths` among the leading option-file options.
MariaDB's mysys does neither, so `Option_file_loader` does it on MariaDB, with
MySQL's rules (`mysys/my_default.cc`):

* `load()` removes the two options from the command line before
  `my_load_defaults()` sees it, which would otherwise stop at them and leave a
  later `--defaults-file=` unconsumed. They count only within the leading run of
  option-file options, once each, and not both: as in MySQL, anywhere else
  `--login-path` is an unknown option.
* The login file's options go after the option files' ones and before the
  command line, so they override the files. The groups are the same as for the
  option files, plus the `--login-path` one, each also with the group suffix
  (read from `my_defaults_group_suffix` after `my_load_defaults()`). The file is
  read even with `--no-defaults`. `Login_file::options()` returns them as
  `--name=value`, unquoted and unescaped as mysys does.
* Like the shell's own groups, the `--login-path` group may not set an option
  the shell does not have; the client groups' unknown options are skipped as for
  the option files.
* Unlike the helper, the shell ignores a login file that anyone but its owner
  can read or write, with a warning, as `check_file_permissions()` does.
* `--print-defaults` lists the login file's options, the password masked.

**Verified interoperable at the byte level** against `mysql_config_editor` from
both MySQL 9.7.1 and 26.7.0: seeded with the same login key, the two writers
produce byte-identical files for every secret tried (spaces, `#`, embedded double
and single quotes, UTF-8, empty, punctuation), and each reads what the other
writes. The one intentional divergence is a secret longer than 78 characters,
which the editor truncates to 79 and we store in full.

In-tree, the interop coverage is the five `login_path_*` cases in
`unittest/mysql_secret_store_t.cc`, which drive the real binary in both
directions. Two test-side differences from upstream: they `return` early when
`mysql_config_editor` is not on `PATH` (`has_config_editor()`) — avoiding an
external binary is the whole point, so it must not become a test requirement —
and `k_login_path_limits_secret_length` guards the 78-character expectation, as
does the `{has_login_path and not __mariadb_build}` gate in
`unittest/scripts/auto/py_shell/scripts/shell_secrets_norecord.py`.

**Caveat on that in-tree coverage:** the whole `Parametrized_helper_test` family
(`Mysql_secret_store*`, `Shell_secret_api*`, `Helper_executable_test`) skips in a
MariaDB build, because `SetUp()` requires the target server version to be ≥ the
shell version and the shell is versioned 26.x. It was exercised by temporarily
defeating that gate: 119/119 `Helper_executable_test` (including
`valid_id_characters` and `valid_secret_characters` over all 256 byte values),
37/37 `Mysql_secret_store_api_test*`, and 54/54
`Shell_secret_api*`/`Shell_all_api*`/`Mysqlsh_credential_store*` pass for
`login-path`. `unittest/scripts/auto/js_credential/` cannot be run in this build
tree at all: `HAVE_JS` is off, so `auto_script_js_t.cc` is not compiled.

#### `secret-service`: built and selectable, but not the default

`secret-service` is fully buildable and selectable on Linux; it is simply not the
default. A keyring daemon is therefore **not** a runtime requirement for
credential storage, nor a CI requirement: `get_available_helpers()` omits
`secret-service` when `check_requirements()` (a real `secret-tool search`) fails,
and `login-path` is used instead. Keeping the
`dbus-run-session` / `gnome-keyring-daemon --unlock --components=secrets` setup in
CI now buys **`secret-service` test coverage** rather than making the suites pass,
which is why it has been kept rather than dropped. End-user setup instructions:
[docs/CREDENTIAL_STORE.md](../../docs/CREDENTIAL_STORE.md).

The notes below still apply to `secret-service` whenever it is selected.

##### Store retry (gnome-keyring transient encryption error)

The `secret-service` helper shells out to `secret-tool`, which talks to the D-Bus
Secret Service (gnome-keyring). Newer gnome-keyring (seen with **50.0 / libsecret
0.21.7 / libgcrypt 1.12.2** on Fedora 44) intermittently fails an otherwise valid
store — roughly 0.5% of requests — with `secret-tool: Couldn't create item: The
secret was transferred or encrypted in an invalid way.` (libsecret
`SECRET_ERROR_PROTOCOL`): the per-request D-Bus session's DH-encrypted secret
transfer occasionally fails server-side. It is **not** input-specific (any id can
hit it) and **not** FIPS/crypto-policy related; the older gnome-keyring on the
Ubuntu VM does not exhibit it, so `mysql_secret_store_t`'s `valid_id_characters`
(which does ~360 store/get/erase ops) failed only on Fedora. A fresh invocation
negotiates a new session and succeeds, so `Secret_service_helper::store` now retries
the store on a `Helper_exception` with the same bounded backoff (`{200, 400}` ms) as
`get()`. The store is idempotent (`secret-tool` overwrites the item with matching
attributes), and it still throws after the retries are exhausted. Verified: 780
store ops across the full id range with 0 helper-visible failures after the change.

Related crash uncovered while testing the above: `parse_list` (the parser for
`secret-tool search --all` output) split each line on `=` and unconditionally read
the second field. A secret id containing a newline — which `store()` accepts, since
it is valid UTF-8, and which `valid_id_characters` exercises — makes secret-tool wrap
the value onto a following line with no `=`, so the parser indexed a missing field
(**out-of-bounds → SIGSEGV**). The helper died with no output, surfacing to the shell
as an empty `RuntimeError: Failed to list secrets:` and failing
`Shell_secret_api_test.store_and_check`. It only bites when such an item lingers in
the store (e.g. a transient erase failure on Fedora's flaky keyring leaves one), but
it is a self-inconsistency: the helper can create items it then cannot list. Fix:
`parse_list` now skips continuation lines (`option.size() < 2`) instead of indexing
them. Verified: listing with a newline-id item present returns cleanly and still
reports the other credentials.

### 12.8 Bundled Python extension modules need a relative `DT_RPATH` (not `RUNPATH`)

`bootstrap_python.cmake` links the bundled interpreter and its extension modules
with `-Wl,-rpath,<abs vcpkg lib dir>` so they load the same OpenSSL/zlib/zstd/
sqlite3 as the shell (§12.4). Modern linkers emit that as **`DT_RUNPATH`**, which
`ld.so` searches *after* `LD_LIBRARY_PATH`, and the path is absolute into the
*build* tree. Both properties bite:

* any `LD_LIBRARY_PATH` naming a system lib dir wins over it, and
* it resolves nothing once the build tree is cleaned, moved, or packaged.

Either way the module falls through to the ldconfig cache and loads the *system*
library of the same SONAME. For `_ssl`/`_hashlib` that is the distro's
`libcrypto.so.3`, which does not carry the symbol versions of the newer vcpkg
OpenSSL they were built against, so `import ssl` fails with **`ImportError:
/lib/x86_64-linux-gnu/libcrypto.so.3: version `OPENSSL_3.3.0' not found (required
by .../lib-dynload/_ssl.cpython-314-x86_64-linux-gnu.so)`**. This failed
`Shell_scripted/Auto_script_py.run_and_check/mysqlsh_python_norecord` on the
self-hosted Ubuntu CI runner, at the `sys.executable`/`import ssl` check
(`unittest/scripts/auto/py_shell/scripts/mysqlsh_python_norecord.py`) — a
*subprocess* of the bundled interpreter, so only that module's own search path
applies. Reproduce/confirm the mechanism with
`LD_LIBRARY_PATH=/lib/x86_64-linux-gnu lib/mariadb-shell/bin/python<ver> -c "import ssl"`
(fails) versus the same command without it (silent).

macOS already handled this (strip every absolute `LC_RPATH`, add
`@loader_path/../../..`); the Linux side did not, and only worked as long as the
build tree stayed intact *and* `LD_LIBRARY_PATH` was unset. On macOS "every
absolute" matters: stripping only this tree's vcpkg dir left CPython's own
`<prefix>/lib`, and a cached Python built by another tree carries that tree's
vcpkg dir, which then still resolved on the build machine and hid a missing
bundled library. `install_bundled_binaries()` strips them from every bundled
copy too (the auth plugins kept the MariaDB build's vcpkg dir). On Linux the one
leak was libpython, installed with `WRITE_RPATH FALSE` (meant for macOS), so it
kept its link-time RUNPATH; it now gets `$ORIGIN` like the other bundled
libraries. scripts/verify_package.sh fails any package whose binaries carry an
absolute LC_RPATH or DT_RPATH/DT_RUNPATH entry. Fix:

* `cmake/linux_fix_bundled_rpath.cmake` + `get_force_rpath_command()`
  (`cmake/exeutils.cmake`) run `patchelf --force-rpath --set-rpath
  '$ORIGIN/../../..'` over the copied `lib-dynload/*.so` (and top-level
  `site-packages/*.so`), pointing them at `INSTALL_LIBDIR`, where the same
  libraries are bundled. The relative form is valid in the build tree *and* in the
  package.
* `get_rpath_command()` (used for every individually bundled binary — `libpython`,
  the `python<ver>` launcher, the vcpkg/libssh/krb5 libraries) now also passes
  `--force-rpath`.

`--force-rpath` writes the legacy `DT_RPATH` tag, the only one searched *before*
`LD_LIBRARY_PATH` — the same reason `add_shell_executable()` links the shell's own
executables with `-Wl,--disable-new-dtags`. Bundled copies now beat a system
library of the same SONAME regardless of the environment.

NOTE: the copy is a `make` target keyed on timestamps, so an incremental build will
not re-patch existing copies — delete `<build>/lib/mariadb-shell/lib/python<ver>` (or
rebuild from a clean tree, as CI does) to force the re-copy. Verify with
`readelf -d lib/mariadb-shell/lib/python<ver>/lib-dynload/_ssl*.so | grep -i rpath`
(expect `RPATH` — not `RUNPATH` — with `$ORIGIN/../../..`) and the
`LD_LIBRARY_PATH=/lib/x86_64-linux-gnu` import above, which must now succeed.

---

## 13. MariaDB server behavior differences

### 13.1 `COLLATE utf8_bin` breaks once `utf8` means utf8mb4

`Query_helper::case_sensitive_compare()` forced a binary collation on
information_schema name columns with `COLLATE utf8_bin`, to compare identifiers
case-sensitively regardless of `lower_case_table_names`. That construct is not
portable: I_S name columns are **utf8mb3**, while the character set `utf8` — and
therefore the collation `utf8_bin` — is an alias for **utf8mb4** unless `old_mode`
contains `UTF8_IS_UTF8MB3`. Where it is absent, every such query fails with

```
ERROR 1253: COLLATION 'utf8mb4_bin' is not valid for CHARACTER SET 'utf8mb3'
```

which failed `Db_tests.query_helper_bug37207914` (8 assertions) on the CI runner.
This is a **server**, not a platform, difference — the shell sends the same SQL
everywhere — and it is not decided by the version string: `UTF8_IS_UTF8MB3` is
"deprecated since 13.1" (`sql/sys_vars.cc`) and `OLD_MODE_DEFAULT_VALUE` is now `0`
(`sql/sql_class.h`), but the flip landed *within* the 13.1 alpha series, so two
builds both reporting `13.1.0` can differ. Probe the build, not the version:

```bash
mariadbd --no-defaults --verbose --help | grep '^old-mode'   # empty => utf8 is utf8mb4
```

Observed: `12.3.2` and one macOS `13.1.0` tarball default to `UTF8_IS_UTF8MB3`
(queries work), a newer Linux `13.1.0` build defaults to empty (queries fail).
A server-side `old_mode=UTF8_IS_UTF8MB3` unblocks it, but the flag is deprecated,
so it only defers the problem.

Fix: compare the binary representation instead of naming a collation —
`STRCMP(CAST(<column> AS BINARY),?)` (`query_helper.cc`, and the same construct in
`dump/dump_options.cc`). It is charset-agnostic, so it works on either
`old_mode` setting and on MySQL; it keeps the comparison byte-exact (case- and
accent-sensitive); and unlike an explicit `utf8mb3_bin` it does not fail with
`1267 Illegal mix of collations` when a *filter value* holds a 4-byte character.
The `NO PAD` semantics of a binary comparison are irrelevant here because
identifiers cannot contain trailing spaces (`1102`). Verified passing against both
a `UTF8_IS_UTF8MB3` server (12.3.2) and an empty-`old_mode` server (13.1.0).

Scope note: `Query_helper`'s only product consumers are dump/load and the Upgrade
Checker. Dump/load is now built for MariaDB too, so this code is live there; the
Upgrade Checker remains MySQL-only (`HAVE_UPGRADE_CHECKER`). The 66 SQL-literal expectations in the (MySQL-only)
Upgrade-Checker tests were updated to match the generated SQL.

### 13.2 `SET @@sql_mode` is not reported via session state tracking

On connect, the shell appends `sql_mode` to `session_track_system_variables`
(`track_system_variable("sql_mode")` in
[src/mysqlsh/mysql_shell.cc](../../src/mysqlsh/mysql_shell.cc)), and on MySQL it then
trusts the OK packet's tracker for the cached `sql_mode` the SQL splitter and
auto-completion use (`ANSI_QUOTES`, `NO_BACKSLASH_ESCAPES`): it never queries
the server again.

MariaDB reports the change for `SET sql_mode=`, `SET SESSION|LOCAL sql_mode=`,
`SET @@session.|@@local.sql_mode=` and multi-variable `SET`s, but not for a bare
`SET @@sql_mode=` without a scope, and the same goes for every tracked variable
(MDEV-43079: the bare `@@` form keeps `OPT_DEFAULT`, and `sys_var::update()` in
`sql/set_var.cc` reports a change only for `OPT_SESSION`). Trusting the tracker
would leave the cache stale after that form, with nothing to show it was missed,
which broke `SELECT "acte` + TAB completing to `"actest"` after
`SET @@sql_mode='ANSI_QUOTES'`.

So `ShellBaseSession::track_system_variable()`
([mysqlshdk/shellcore/base_session.cc](../../mysqlshdk/shellcore/base_session.cc))
sets `m_tracking_sql_mode = false` when the server is MariaDB, a runtime vendor
check rather than `MARIADB_BUILD`, since either build can connect to either
server. The shell then refreshes as it does without tracking:
`ShellBaseSession::get_sql_mode()` queries `@@sql_mode` each time, and
`shell_sql.cc` queries it after a `SET ... sql_mode` statement in SQL mode. Once
a release with MDEV-43079 fixed exists, the shell can trust tracking from that
version on.

### 13.3 libmariadb dereferences a NULL `MYSQL*` where libmysqlclient does not

A class of port bug rather than a single defect: C-API accessors that hand `_mysql`
straight to a `mysql_*()` function crash when the session was never connected,
where libmysqlclient returned safely.

Concrete instance: `Session_impl::get_mysql_info()`
([mysqlshdk/libs/db/mysql/session.h](../../mysqlshdk/libs/db/mysql/session.h)) called
`mysql_info(_mysql)` with no null guard, unlike every adjacent accessor
(`get_ssl_cipher`, `get_server_version`, … all test `_mysql` first). With a mock
session (`testing::Mock_mysql_session`, which never connects, so `_mysql == nullptr`),
`Load_data_worker::execute` reached `mysql_info(nullptr)` and took a SIGSEGV,
crashing `Load_dump_mocked.chunk_scheduling_more_threads` and `_more_tables`
(rc=139). The call site already handled a null return.

The guard is unconditional — no `MARIADB_BUILD` gate — since it simply makes the
accessor consistently null-safe. **When a "this worked on MySQL" segfault appears in
`db/` session code, look first for an unguarded `_mysql` passed to a `mysql_*()`
call.**

### 13.4 `my_load_defaults()` and `--print-defaults`

MariaDB's mysys `my_load_defaults()` (the 5-arg form the shell links, from
`mysys/my_default.c`) diverges from MySQL's for `--print-defaults`:

| | MySQL mysys | MariaDB mysys |
|---|---|---|
| Return code | 0 | **4** |
| Password in output | masked to `--password=*****` | **printed in clear text** |
| After printing | `exit(0)` | returns, does not exit |

Read as a plain `if (my_load_defaults(...)) throw`, rc 4 is a failure. That
produces three faults at once: a bogus "Could not read my.cnf files" error, a
leaked argv buffer (safemalloc "bytes lost" plus a SIGSEGV at exit, unless the
buffer is recorded before the success check), and an unmasked password on stdout.

So `Option_file_loader::load()`
([mysqlshdk/shellcore/option_file_loader.cc](../../mysqlshdk/shellcore/option_file_loader.cc))
records the buffer when rc is 0 **or** 4 so it is always reclaimed, and handles
`--print-defaults` itself: it strips the option from the argv handed to
`my_load_defaults()` so mysys stays quiet, loads the defaults, then prints the
list with `--password*` masked and calls `exit(0)`, matching MySQL.

### 13.5 InnoDB bulk insert drops rows on `LOAD DATA ... IGNORE`

With both `unique_checks = 0` and `foreign_key_checks = 0`, MariaDB loads the
first statement into an **empty** InnoDB table through its bulk-insert path
(MDEV-24621), which does not honor `IGNORE` (MDEV-31985). A duplicate key makes
it throw away other rows, sometimes the whole statement, and it reports no error
and no warning. Measured on 12.3.2, primary key `id`, loading into an empty
table:

| Rows in the file | `IGNORE` (and no keyword, same for `LOCAL`) | `REPLACE` |
|---|---|---|
| `1,2,2` | *(none)* | `1,2` |
| `1,2,3,3,2,1` | `1,2` | `1,2,3` |
| `1..20000,20000..1` | `1..19999` | — |

Turning off either check alone, loading into a table that isn't empty, or using
`REPLACE` all give the correct result. MySQL has no such path.

`util.importTable()` ignores duplicates by default, so it hit this on any file
with a duplicate key. `Load_data_worker::init_session()` therefore leaves
`unique_checks` on for a MariaDB target unless duplicates are replaced
(`replaceDuplicates: true`). The cost is the bulk-insert speedup for those
imports. `util.loadDump()` and the copy utilities load with `REPLACE`, so they keep
`unique_checks = 0`. They use `IGNORE` only for a table with a `WITHOUT OVERLAPS`
key, and such a table only receives duplicates on a resumed load, when it's
no longer empty.

### 13.6 Diagnostics collectors (`util.debug`)

The `debug` plugin (`python/plugins/debug/`) branches on
`InstanceSession.is_mariadb`, from `ClassicSession.get_server_vendor()`, where
MariaDB has no equivalent of what the MySQL statement reads:

| MySQL | MariaDB |
|---|---|
| `@@server_uuid` | none; the `instance` file has no UUID line |
| `performance_schema.global_variables` joined with `variables_info` | `information_schema.global_variables`, no source column |
| `XA RECOVER CONVERT xid` | `XA RECOVER FORMAT='SQL'` |
| `SHOW REPLICAS`, `SHOW BINARY LOG STATUS`, `SHOW REPLICA STATUS` | `SHOW REPLICA HOSTS`, `SHOW BINLOG STATUS`, `SHOW ALL REPLICAS STATUS` |
| `mysql.slave_master_info`, `mysql.slave_relay_log_info` | absent (the state is in files and `mysql.gtid_slave_pos`); skipped |
| `performance_schema.error_log` | absent; a remote error log is not collected |
| `performance_schema.setup_threads` | absent; skipped |
| `optimizer_trace_offset`, `optimizer_trace_limit` | absent; MariaDB keeps the last trace only |
| `EXPLAIN ANALYZE` | `ANALYZE FORMAT=JSON`, only for `SELECT`/`WITH`: it also runs any DML, which the profiled run would repeat |

The minimum version is MariaDB 10.6, which bundles the `sys` schema, against
MySQL 5.7. Measured on 12.3.2: `SHOW REPLICA HOSTS` needs `REPLICATION MASTER
ADMIN` and `SHOW ALL REPLICAS STATUS` needs `REPLICA MONITOR`, neither of which
`REPLICATION CLIENT` (`BINLOG MONITOR`) or `REPLICATION SLAVE` implies; the
server starts with `performance_schema=OFF` and, once on, with only the
`global_instrumentation`, `thread_instrumentation` and `statements_digest`
consumers enabled; there is no `events_statements_cpu` consumer; and `SET
sql_log_bin = 0` needs `BINLOG ADMIN`, which the collectors reach on MariaDB
because its default `binlog_format` is MIXED, not ROW (a denial is a warning there, the
collection goes on with logging left on; on MySQL it still stops the collection). The
scripted test (`util_debug_diags_norecord.py`, `diags_common.inc`) deploys its
MariaDB sandbox with the Performance Schema on, grants the "minimal" account the
two privileges, and marks the MySQL-only expected files with
`"vendor": "mysql"`, since its `"version"` requirements are MySQL versions.

One client-library difference surfaced too: on a MySQL 8+ server libmariadb's
connection collation is `utf8mb4_general_ci`, so `sys.ps_is_consumer_enabled(...)
= 'YES'` failed with 1267 (illegal mix with the function's `utf8mb4_0900_ai_ci`
result). The plugin compares the result in Python instead.

---

## 14. Product rename: `mysqlsh` → `mariadb-shell`

The shell is renamed from `mysqlsh` to **`mariadb-shell`**. The rename is
**unconditional** — deliberately *not* gated on `MARIADB_BUILD` — so a
MySQL-linked build produces the same names. There is therefore no `#ifdef` to
maintain, and no divergence between the two builds' on-disk layouts.

### 14.1 Single source of truth

Every user-visible name derived from the product name lives in
[mysqlshdk/libs/utils/shell_naming.h](../../mysqlshdk/libs/utils/shell_naming.h):

| Constant | Value |
|---|---|
| `k_shell_binary_name` | `mariadb-shell` (also the name other programs see: HTTP `User-Agent`, dump/load query comments, the manifest's `dumper`, the default AWS assumed-role session, the `\edit` temp file, the load's temporary table marker) |
| `k_shell_identifier_name` | `mariadb_shell` (SQL identifier form: the `mariadb_shell_tmp_` temporary tables of a load) |
| `k_shell_vendor_name` | `MariaDB` (vendor named while no session is open, see §14.11) |
| `k_shell_user_config_dir_unix` | `.mariadb-shell` |
| `k_shell_config_dir_win_vendor` / `k_shell_config_dir_win` | `MariaDB` / `mariadb-shell` |
| `k_shell_global_config_dir_unix` | `/etc/mysql/mariadb-shell` |
| `k_shell_log_file_name` | `mariadb-shell.log` |
| `k_shell_sandbox_dir_name` | `sandboxes` (leaf of the default `sandboxDir`, see §14.7) |
| `k_shell_startup_script_name` | `mariadb-shellrc` |
| `k_shell_option_group` | `mariadb-shell` (my.cnf group, syslog ident, `program_name` attribute) |
| `k_shell_install_dir_name` | `mariadb-shell` (leaf of `share/`, `lib/`, `libexec/`, `include/`) |
| `k_shell_env_prefix` / `k_shell_legacy_env_prefix` | `MARIADB_SHELL_` / `MYSQLSH_` |
| `k_secret_store_helper_prefix` | `mariadb-secret-store-` (helper executables, see §14.4) |

The CMake half of the same names is `INSTALL_LIBDIR` / `INSTALL_SHAREDIR` /
`INSTALL_LIBEXECDIR` / `INSTALL_INCLUDEDIR` in the top-level
[CMakeLists.txt](../../CMakeLists.txt) plus [cmake/packaging.cmake](../../cmake/packaging.cmake).
**These must be changed together with the header** — the C++ resolves installed
data at runtime by joining those same leaf names onto `MARIADB_SHELL_HOME`.

### 14.2 Environment variables — legacy fallback

`MYSQLSH_*` became `MARIADB_SHELL_*`, but the old names are still honored:
`shcore::getenv_shell()` ([utils_general.cc](../../mysqlshdk/libs/utils/utils_general.cc))
looks up the `MARIADB_SHELL_`-prefixed name and, only if unset, retries under the
`MYSQLSH_` prefix. Options that declare an `environment_variable` route through
the same helper in
[libs/utils/options.cc](../../mysqlshdk/libs/utils/options.cc) when the declared name
carries the new prefix.

The my.cnf reader likewise reads `[mariadb-shell]`, `[mysqlsh]` **and** the client
groups (`k_client_option_groups` in `shell_options.h`) so existing option files keep
working. MariaDB builds read `[client]`, `[client-server]` and `[client-mariadb]`, as
the `mariadb` client does (RPM's `/etc/my.cnf` sets the socket in `[client-server]`);
MySQL builds only `[client]`. Options in a client group that the shell lacks are
skipped with a startup warning, never an error. A client group's `connect-timeout`
is in seconds, as for the clients, where upstream reads it in milliseconds:
`Option_file_loader` multiplies the winning value by 1000 unless the shell's groups
set the same value (mysys does not say which group an option came from).

### 14.3 Compatibility aliases

The `mariadb` client's spellings of options the shell has under other names are
accepted, hidden from `--help`, so `[client]` groups written for it keep working:
`--default-auth` (`--auth-method`), `--plugin-dir` (`--mysql-plugin-dir`),
`--ssl-verify-server-cert` (`--ssl-mode=VERIFY_IDENTITY`) and `--ssl` (on by
default in the client, so only `--skip-ssl`/`--ssl=0` does something:
`--ssl-mode=DISABLED`). The two SSL ones turned back on restore only the mode they
set themselves (`Shell_options`), so a `--ssl-mode` given after them stays.

`bin/msh` is installed alongside the real binary as a short alias — a symlink on
Unix, a `.cmd` shim on Windows (a symlink needs privileges the installer may not
have). See `SHELL_BINARY_ALIASES` in [src/CMakeLists.txt](../../src/CMakeLists.txt).
The install uses `install(CODE ...)` rather than `install(FILES ...)`: CPack's
DESTDIR staging dereferences symlinks, which would ship an extra full copy of
the ~12 MB binary. `man/msh.1` is a one-line `.so` stub pointing at
`mariadb-shell.1`.

No `mysqlsh` alias is installed. MySQL Shell owns that name, and an alias would
overwrite or collide with its binary and man page on any system that has it;
scripts written against the old name are expected to be updated. The `MYSQLSH_*`
environment variables and the `[mysqlsh]` my.cnf group (§14.2) remain honored.

### 14.4 Secret store helpers

The secret store helper executables are `mariadb-secret-store-<helper>`, renamed
from upstream's `mysql-secret-store-<helper>` — MySQL Shell installs helpers
under the old prefix into the same `/usr/bin`, so the names collided.

The prefix is load-bearing, not cosmetic:
`api::get_available_helpers()` ([api.cc](../../mysqlshdk/libs/secret-store-api/api.cc))
finds helpers by scanning the shell's own binary folder for it and takes whatever
follows as the helper name. Sharing the prefix with MySQL Shell in a shared
bindir would have made *its* helpers appear as this shell's. It therefore lives
in `shell_naming.h` as `k_secret_store_helper_prefix`, used by that scan, by
`Helper::name()` ([helper.cc](../../mysql-secret-store/core/helper.cc)) for the name a
helper reports about itself, and mirrored by `exec_name` in
[mysql_secret_store.cmake](../../mysql-secret-store/cmake/mysql_secret_store.cmake),
which every helper's `add_helper_executable()` goes through.

Only the executables were renamed. The source directory `mysql-secret-store/`,
the `mysql::secret_store` namespace, the public header path
`mysql-secret-store/api.h` and the `mysql-secret-store-core` / `-api`
convenience libraries keep their names, the same way §14.9 leaves the internal
`mysqlsh` namespace alone.

The names under which secrets are stored are MariaDB Shell's own too, so a
store that both shells use keeps their secrets apart:

| Helper | Stored name | MySQL Shell's |
|---|---|---|
| `keychain` | creator code `MDBS`, kind `mariadb-shell <type>`, service of non-password secrets `mariadb-shell:/<type>` | `MYSH`, `mysql <type>`, `mysqlsh:/<type>` |
| `login-path` | section of the shell's own secrets `[mariadb-shell+<type>:/<id>]` | `[mysqlsh+<type>:/<id>]` |
| `windows-credential` | `MariaDB\|mariadb-secret-store-windows-credential\|<type>\|<id>` | `Oracle\|mysql-secret-store-windows-credential\|…` |
| `secret-service` | attribute `secret_store=mariadb-secret-store-secret-service` | `mysql-secret-store-secret-service` |
| all | internal secret IDs `mariadb-shell:` (reserved), e.g. `mariadb-shell:mfa-password:<factor>:<url>` | `mysqlsh:` |

The keychain and login-path names and the internal prefix come from
`k_secret_store_name` and `k_secret_store_keychain_creator_code` in
`shell_naming.h`. The keychain helper finds and lists only items with its
creator code, so that code alone separates the two shells there, connection
passwords included. In `~/.mylogin.cnf` two kinds of entry stay shared on
purpose: connection passwords, which are ordinary login paths that the `mysql`
and `mariadb` clients read too, and SSH passwords and key passphrases
(`[ssh://…]`, `[file:/…]` sections).

These names changed without migration (the windows-credential and
secret-service names in 26.8.0 and 26.9.3, the others after 26.12.2): a secret
saved under an older name stays in the store, where MySQL Shell still finds
its own, but MariaDB Shell no longer sees it and asks for it again. Changing
any of these names again has the same effect.

The user-facing
`shell.options['credentialStore.helper']` values are the unprefixed names
(`login-path`, `secret-service`, `keychain`, `windows-credential`) and are
unaffected.

### 14.5 Client authentication plugins

The bundled client authentication plugins install into `lib/mariadb/plugins`,
renamed from upstream's `lib/mysql/plugins` — MySQL Shell bundles its own plugins
under that exact path (note the plural `plugins`, which is what made it a
mysql-shell collision rather than a server-package one; MySQL and MariaDB servers
use `lib/mysql/plugin`).

`INSTALL_MYSQL_PLUGINS_DIR` in the top-level [CMakeLists.txt](../../CMakeLists.txt) is
the single definition. It is both the `install_bundled_binaries()` destination
([src/CMakeLists.txt](../../src/CMakeLists.txt)) and, compiled in as
`DEFAULT_MYSQL_PLUGIN_DIR`, the default the shell resolves against its own home
at run time in `shcore::get_default_mysql_plugin_dir()`
([utils_file.cc](../../mysqlshdk/libs/utils/utils_file.cc)) — so the two packaging file
lists are the only other places that spell the path out.

What goes in it is the Connector/C's loadable auth plugins, the ones MariaDB's
own `mariadb` client ships: `client_ed25519`, `parsec`,
`mysql_clear_password`, `caching_sha2_password`, `sha256_password` and
`auth_gssapi_client`. `mysql_native_password` is built into libmariadbclient,
and `dialog` into the shell (below).

Connector/C lets the server switch the login to any of them, and ignores
`MYSQL_ENABLE_CLEARTEXT_PLUGIN`, which is how libmysqlclient keeps
`mysql_clear_password` off. On `mariadb://` that is the `mariadb` client's
behavior: the connector itself refuses the plugins that cannot prove a
self-signed certificate through the password hash, and the shell only explains
the refusal (`Session_impl::connect()`). On `mysql://`,
`Session_impl::setup_auth_plugins()` restores MySQL Shell's rule through
`MARIADB_OPT_RESTRICTED_AUTH`: `mysql_clear_password` and `dialog` only when
`auth-method` names them with `ssl-mode` REQUIRED or stricter (or a socket), or
`enable-cleartext-plugin` (MySQL's option) allows `mysql_clear_password`.

Connector/C's `dialog` asks every question of the server but a first password
one (PAM one-time codes, a retry after a wrong password) on raw stdin/stdout,
unless the executable exports `mariadb_auth_dialog()`. The shell exports
nothing; it registers its own `dialog` plugin instead
([auth_plugins/dialog.cc](../../mysqlshdk/libs/db/mysql/auth_plugins/dialog.cc)),
once, before the first connection, where MySQL builds register their tracer.
Connector/C keeps one plugin per name and looks there before loading a
`dialog.so`, so the shell's is used, and `dialog.so` is not bundled; it asks
through the console (proper prompts for `--json`, `shell.connect()` and the
stdio MCP server). Keeping the name keeps Connector/C's guards on it
(`restricted_auth`, the TLS check, which has no password hash from it).
Its public `mysql/client_plugin.h` includes the internal `ma_compress.h`, which
installs lack and C++ cannot compile, so `dialog.cc` skips it.

`auth_gssapi_client` is built only where the connector finds `krb5-config`
(on Windows it uses SSPI and needs nothing). Linux builds need `krb5-devel` /
`libkrb5-dev`. macOS has `/usr/bin/krb5-config`, but the connector searches
with `ONLY_CMAKE_FIND_ROOT_PATH`, which there means inside the SDK, so the
bootstrap passes `-DKRB5_CONFIG` itself. The plugin links the system Kerberos
on purpose (Kerberos.framework on macOS, `libgssapi_krb5.so.2` on Linux): it
must read the system's `krb5.conf` and the credential cache `kinit` writes.
It never uses the password, so `can_prompt_password()` (`mod_utils.cc`) does not
prompt when `auth-method` names it. MySQL Shell's own client plugins (Kerberos,
LDAP SASL, OCI, OpenID Connect) are not bundled: `auth-method` naming one is
refused when the option is set (`Connection_options::set()`), not left to fail
as "could not be loaded" after skipping the default user and the prompt.
That makes it the one binary scripts/verify_package.sh lets depend on Linux
libraries outside its baseline; the same script fails a package that lacks any
of the plugins. The list is
`MARIADB_AUTH_CLIENT_PLUGINS` in the top-level CMakeLists.txt, and
cmake/bootstrap_mariadb.cmake builds the same targets. A `MARIADB_BUILD_DIR`
built by hand without them configures with a warning, and the shell then can't
log in to `ed25519` or `parsec` accounts (`Plugin client_ed25519 could not be
loaded`).

The user-facing names for it are unchanged: the `mysqlPluginDir` shell option,
`--mysql-plugin-dir` and libmysqlclient's own `LIBMYSQL_PLUGIN_DIR` all still
mean what they meant, only the default value moved.

### 14.6 Co-installable with mysql-shell

The three renames above (`mysqlsh` alias, secret store helpers, plugin dir) were
what the `.deb`/`.rpm` `Conflicts: mysql-shell` existed for. Every path this
package owns is now namespaced to mariadb, so the declaration is gone and the two
packages can be installed side by side.

Still deliberately **not** `Provides: mysql-shell`: this build drops AdminAPI,
X DevAPI, JavaScript and the Upgrade Checker, so it must not satisfy dependencies
on the upstream package.

### 14.7 Sandbox directory

Deployed sandboxes moved out of `~/mysql-sandboxes/` and under the per-user shell
directory, so everything the shell writes to `$HOME` lives in one place:

| Platform | Default `sandboxDir` |
|---|---|
| Unix / macOS | `~/.mariadb-shell/sandboxes` |
| Windows | `%userprofile%\MariaDB\mariadb-shell\sandboxes` |
| `MARIADB_SHELL_USER_CONFIG_HOME` set | `$MARIADB_SHELL_USER_CONFIG_HOME/sandboxes` |

The value is the default of the `sandboxDir` shell option, built from
`MARIADB_SHELL_USER_CONFIG_HOME` when it is set, else from
`k_shell_user_config_dir_unix` (or the two Windows constants), plus
`k_shell_sandbox_dir_name` in
[shell_options.cc](../../mysqlshdk/shellcore/shell_options.cc). The sandbox plugin
normally just reads `shell.options["sandboxDir"]`, but
`default_sandbox_base_dir()` in
[sandboxlib.py](../../python/plugins/sandbox/sandboxlib.py) duplicates the same default
as a fallback for when the option is unavailable (unit tests, plugin loaded
outside the shell) — **the two must be changed together.**

The boilerplates, the bootstrapped data directories every deployment is copied
from, live under the sandbox directory too, unless the
`MARIADB_SANDBOX_BOILERPLATE_DIR` environment variable names another one
(`_boilerplate_base()`). `scripts/run_unit_tests.py` builds one boilerplate per
run under its logs dir before any worker starts and points every sandbox call and
test process at it. Each test process has its own `TMPDIR`, which is its sandbox
directory, so otherwise every process would run `mariadb-install-db` again.

A sandbox listens on `127.0.0.1` only (`bind_address`, plus `mysqlx_bind_address`
for MySQL), and `_set_root_password()` sets the password on every `root` row in
`mysql.user`, which includes the `root@<hostname>` that `mariadb-install-db`
creates. Both test harnesses (`deploy_sandbox_with_plugin()` in
[mod_testutils.cc](../../unittest/test_utils/mod_testutils.cc) and the runner's own
deploy in `scripts/run_unit_tests.py`) pass `bind_address=*` and
`loose_mysqlx_bind_address=*` back, because tests may reach a server through the
machine's hostname, which need not resolve to `127.0.0.1`.

This is not a compatibility-preserving change: sandboxes deployed by an older
build under `~/mysql-sandboxes/<port>` are not migrated and are no longer listed
or found by `sandbox.*` unless the old path is passed explicitly
(`{sandboxDir: "~/mysql-sandboxes"}`), which still works. Simply moving the
directory does **not** work: each sandbox's `my.cnf`, start script and stop
script carry absolute paths written at deploy time, and `start_sandbox()`
regenerates the scripts only when `mariadbdPath` is given or the script is
missing — never the `my.cnf`. Redeploy, or keep using the old path.

The AdminAPI `dba.*Sandbox*` help text still documents `~/mysql-sandboxes`
([mod_dba.cc](../../modules/adminapi/mod_dba.cc)), as does
`DEFAULT_SANDBOX_DIR` in
[mysql_gadgets/command/sandbox.py](../../python/packages/mysql_gadgets/command/sandbox.py);
both are left out of MariaDB builds and were left untouched to keep the upstream
diff small: the AdminAPI is compiled out by `HAVE_ADMIN_API`, and the
`mysql_gadgets` package, which only the AdminAPI uses, is copied to the build
tree but not installed ([python/CMakeLists.txt](../../python/CMakeLists.txt)).

### 14.8 Help text

The built-in help (`\?`, `<object>.help()`, and the API Reference generated from
it in `docs-ref/`) names the product **MariaDB Shell** and the server
**MariaDB server** wherever it talks about the shell itself or the server it
connects to: the `mysql` module and `ClassicSession`, `mysql.ErrorCode`, the
`get_session()`/`get_classic_session()` functions, the ShellAPI category, the
connection topics, the Command Line and Extension Objects topics,
`shell.version`, `shell.register_sql_handler()`, the `\connect`, `\exit`,
`\quit` and `\history` commands, and the `plugins` plugin
([init.py](../../python/plugins/plugins_plugin/init.py),
[repositories.py](../../python/packages/mysqlsh/plugin_manager/repositories.py)).
The protocol is named only where it is the point, as "the MariaDB client/server
protocol" (`\connect --mc` on builds with the X protocol); elsewhere a session is simply "to a MariaDB server".

Without X Protocol (`HAVE_X_PROTOCOL` undefined), the `Row` and `Column` classes
are listed under the `mysql` module instead of the ShellAPI category
([base_resultset.cc](../../modules/devapi/base_resultset.cc)): upstream puts them at
the top because X DevAPI results share them, and here only `mysql` results
return them. `\? Row` still finds them; the API Reference calls them
`mysql.Row` and `mysql.Column`.

Help that this build shows but that only holds with X Protocol or JavaScript
is gated on `HAVE_X_PROTOCOL` / `HAVE_JS`, with text for this build in the
`#else`: the `mysql` module's details, the X DevAPI sentence of
`shell.unparse_uri()`, the socket and named-pipe remarks and the
authentication method of the connection topics, the naming note of
`shell.register_global()`, the JavaScript parts of the Extension Objects
topic, and the values of the `defaultMode` option, which `parse_mode()`
(`mysqlshdk/shellcore/ishell_core.cc`) also refuses as `js` without
JavaScript. The MySQL build, which has X Protocol, keeps upstream's text; neither
build has JavaScript. Shared memory connections, which MariaDB Connector/C never
makes, are described per client library (`MARIADB_BUILD`) in the Connection
Types topic. A long help text embeds the per-build paragraphs as
`REGISTER_HELP_DETAIL_TEXT` blocks through `${TOKEN}`; a token that is not
registered expands to nothing.

Left as upstream wrote it, to keep the diff small:

- Other text about features this build does not have — the upgrade checker in
  the `util` description, the `mysqlsh` command name in the Command Line topic,
  and AdminAPI options in `shell.options`.
- The help of code excluded from MariaDB builds (`mysqlx`, AdminAPI).
- `"fileType": "MySQL Shell Plugin Repositories"` in the plugin repositories
  file, an on-disk format identifier.

The JS, X DevAPI and AdminAPI test expectations were updated along with the
Python ones, so the tests of a MySQL build agree with the same strings. Text
gated per build is matched with `?{__have_x_protocol}` / `?{__mariadb_build}`
blocks in the shared Python expectations; the JS expectations keep the
JavaScript-enabled text.

### 14.9 Deliberately not renamed

- The scripting API module **`mysqlsh`** (`from mysqlsh import ...`) and its
  package directory `python/packages/mysqlsh` — renaming it would break every
  existing plugin and user script.
- The C++ `mysqlsh` namespace and the `src/mysqlsh/` source directory.
- The secret store internals — `mysql-secret-store/`, the `mysql::secret_store`
  namespace, the `mysql-secret-store/api.h` header path and the
  `mysql-secret-store-{core,api}` libraries. Only the installed executables were
  renamed (§14.4).
- Test-harness-only variables: `MYSQLSH_TEST_HOME`, `MYSQLSH_S3_*`,
  `MYSQLSH_AWS_*`.
- A load still drops temporary tables marked with MySQL Shell's comment
  `mysqlsh-tmp-218ffeec-…`, left by an interrupted load of an older version.

Note that the Windows installer GUIDs *were* changed
([cmake/packaging.cmake](../../cmake/packaging.cmake),
[cmake/WIX.template.in](../../cmake/WIX.template.in)): MariaDB Shell is a separate
product, so `CPACK_WIX_UPGRADE_GUID` and the `UpdatePath` component GUID both
differ from MySQL Shell's. The MSI therefore never sees an installed MySQL Shell
as an upgradeable predecessor, the two can coexist, and uninstalling one does not
strip the other's `PATH` entry or event-log registration.

### 14.10 Test-expectation fallout

Two classes of test breakage are worth knowing about when touching these names:

1. **Word wrapping.** Help text is wrapped to a fixed width, so a longer name
   shifts wrap points in unrelated lines. `~/.mariadb-shell/init.d` and
   `mariadb-shell.log` both re-flowed paragraphs in
   `unittest/scripts/auto/*/validation/shell_help_norecord.*`.
2. **The prompt.** `unittest/shell_prompt_t.cc` asserts the exact
   escape-sequence string a sample theme renders, so any edit to
   `samples/prompt/*.json` lands there. The themes no longer name the product
   at all — they read `%vendor%` (§14.11) — and the tests build their
   expectations with `format_vendor()`. Note the tests read the themes from the
   **build** tree (`Shell_prompt_exe::SetUpTestCase` copies
   `get_share_folder()/prompt`), which only `ninja prompt_files` (or a full
   build) refreshes; a targeted `ninja run_unit_tests` leaves stale copies and
   the tests then pass or fail for the wrong reason.

Also note `mysqlshrec` → **`mariadb-shell-rec`**: the name appears both in
`prepare_mysqlsh_cmdline` (`unittest/test_utils/mod_testutils.cc`) and as a bare
string in several `unittest/scripts/` test scripts — a mismatch makes the child
shell launch hang rather than fail loudly.

### 14.11 `%vendor%` prompt variable

The shell talks to both vendors, so the product name baked into a prompt theme
is not necessarily the server's. `%vendor%` (set in
`Base_shell::update_prompt_variables()`,
[mysqlshdk/shellcore/base_shell.cc](../../mysqlshdk/shellcore/base_shell.cc)) resolves
to the vendor the **connected server** reports — `ISession::get_server_vendor()`,
i.e. `MariaDB` or `MySQL` — and falls back to `shcore::k_shell_vendor_name`
(`MariaDB`) while no session is open. Like the other connection-derived
variables it is evaluated once per connection and cached.

All sample themes but one use it for their leading segment, replacing the
literal product name (in the 256-colour ones, a `" Maria"` + `"DB "` pair of
differently colored segments, now merged into one). The exception is
`prompt_classic.json`, which renders `mariadb-sql>` from a lowercase literal:
`%vendor%` is proper-case, and a lowercase companion (`%vendor%`/`%Vendor%`, as
`%mode%`/`%Mode%`) was judged not worth the rename, so that one theme stays
vendor-blind.

The sample set also gains `prompt_256_nerd-fonts.json` and
`prompt_dbl_256_nerd-fonts.json`, which upstream has no equivalent of: Nerd
Fonts (github.com/ryanoasis/nerd-fonts) supersedes the Powerline and
awesome-terminal-fonts patched fonts the `_256pl` / `_256pl+aw` themes need.
Like those, they are opt-in — `pick_prompt_theme()`
([src/mysqlsh/main.cc](../../src/mysqlsh/main.cc)) only ever auto-selects a theme
that needs no patched font.

Without a theme (`MARIADB_SHELL_PROMPT_THEME` empty, or naming a file that is
missing or not valid JSON), the shell shows its plain prompt, which upstream
spells `mysql-sql [schema]>`/`mysql-py>`: `Prompt_manager`'s default style
([src/mysqlsh/prompt_manager.cc](../../src/mysqlsh/prompt_manager.cc)), and
`Base_shell::prompt()` for shells without a prompt manager. Both take the first
word from `shcore::k_shell_plain_prompt_prefix` instead: `mariadb-sql [shop]>`,
`mariadb-py>`, as `prompt_classic.json` does.

### 14.12 Error names follow the Python classes

Upstream names the same error differently in each output. A server or
client-library error is `MySQL Error 1146 (42S02): …` on the command line and
from `\connect`, `"type":"MySQL Error"` in `--json` output, and
`mysqlsh.DBError: MySQL Error (1146): …` in Python, whichever server it came
from (Connector/C's own errors, 2xxx, come from no server at all). A shell error
with a code (50000 and up) is `MYSQLSH 53025: …` on the command line, the
internal type of `Exception(message, code)`, and
`mysqlsh.Error: Shell Error (53025): …` in Python.

Each kind now has one name, the Python class that scripts catch, in both builds:

| Kind | Command line | `--json` type | Python |
|---|---|---|---|
| database error | `DBError 1146 (42S02): …` | `DBError` | `mysqlsh.DBError: (1146) …` |
| shell error with a code | `Error 53025: …` | `Error` | `mysqlsh.Error: (53025) …` |
| a plugin's `mysqlsh.Error` without a code | `Error: …` | `Error` | `mysqlsh.Error: …` |
| invalid argument or value | `ValueError: …` | `ValueError` | `ValueError: …` |
| wrong type | `TypeError: …` | `TypeError` | `TypeError: …` |
| any other error | `RuntimeError: …` | `RuntimeError` | `RuntimeError: …` |
| a plugin's Python exception | its class, `KeyError: …` | its class | the same exception |

- The exception types: `Exception::mysql_error_with_code[_and_state]()`
  ([mysqlshdk/include/scripting/types.h](../../mysqlshdk/include/scripting/types.h))
  and `Exception(message, code)`
  ([mysqlshdk/scripting/types.cc](../../mysqlshdk/scripting/types.cc)). A plain
  `shcore::Error` with a code already formatted as `Error <code>: …`.
- Errors without a code: upstream prints the internal type of the exception
  (`ArgumentError: …`, `LogicError: …`, `MetadataError: …`, `ParserError: …`) on
  the command line and in JSON output, while Python raises `ValueError` for an
  `ArgumentError` and `RuntimeError` for the others, with the type written into
  the message (`RuntimeError: LogicError: …`, and `RuntimeError: ValueError: …`
  for the internal `ValueError`). A plugin's built-in Python exception, such as
  `ValueError`, also reached a Python caller as `RuntimeError: ValueError: …`, as
  did the shell's own argument errors once they had passed through a plugin.
  `Exception::python_type()` now maps each internal type to the Python class it
  reaches Python as (`ArgumentError` and `ValueError` to `ValueError`; `LogicError`,
  `MetadataError`, `ParserError` and `ScriptingError` to `RuntimeError`), and
  `format()`, the JSON error object (`output_error()`, printed by `Base_shell` and
  `Shell_sql`) and `Python_context::set_python_error()` use it; Python raises the
  built-in class of that name, and names any other class in the message. The
  internal types stay for the code that checks them (`is_metadata()`,
  `is_runtime()` in the AdminAPI). The help says `ValueError` and `RuntimeError`
  where it said `ArgumentError` and `LogicError`.
- An exception that Python code raises, a plugin's, reached a Python caller
  that called the plugin through the shell as a new exception built from its
  text: `RuntimeError: PluginError: …` for the plugin's own class, losing its
  attributes, `mysqlsh.Error` for a subclass of it, and a built-in exception with
  its text quoted again (`KeyError('x')` read `"'x'\n"`). `throw_python_error()`
  ([mysqlshdk/scripting/python_types.cc](../../mysqlshdk/scripting/python_types.cc))
  now keeps the exception object in the `shcore::Exception`
  (`python_exception()`), and `set_python_error()` raises that object again, so
  the caller gets the plugin's exception itself.
- `Exception::is_mysql()` tells a database error by its code, below 50000, as
  Python does when it picks `DBError`, instead of comparing the type: a Python
  exception that a plugin raises passes through with its class name as type, so
  a class named like the database type was taken for a database error.
- `mysqlshdk::db::Error::format()`
  ([mysqlshdk/libs/db/session.h](../../mysqlshdk/libs/db/session.h)), which
  `main.cc` and `Mysql_shell::cmd_connect()` now call instead of building the
  same text themselves.
- Python's `str()` holds no kind word, since the class name says it, as with
  Python's own `OSError` (`[Errno 2] No such file or directory`): `(1146) …`,
  `(53025) …`, and the message alone without a code (`Error.__str__`,
  [python/packages/mysqlsh/__init__.py](../../python/packages/mysqlsh/__init__.py),
  which `DBError` now inherits). Places that show `str()` alone, such as an MCP
  tool error, no longer carry a `Shell Error: ` prefix. The code stays in
  parentheses, so code that looks for it, such as the VS Code extension's check
  for `(1227)`, keeps working.

SQL mode already printed errors as the `mariadb` client does
(`ERROR: 1146 (42S02): …`), and still does. The JavaScript, `py_oci` and `py_aws`
suites, which no build runs, keep upstream's expectations.

Upstream meant to hide shell error codes: `Exception::format()` skipped the code
when `is_mysqlsh()` was true. In 2019 `is_mysqlsh()` was changed to compare
`MySQL Shell Error`, a type nothing creates, so the codes have been shown since,
and the guides refer to them. `is_mysqlsh()` and its check are removed.

A plugin's `mysqlsh.Error("message")`, without a code, printed as
`Error: Shell Error: message` (`RuntimeError: Error: Shell Error: …` in Python
mode): it stored `args` as `("message", None)`, which
`get_code_and_msg()` ([mysqlshdk/scripting/python_context.cc](../../mysqlshdk/scripting/python_context.cc))
does not read, so the shell printed the Python exception as such.
`Error.__init__` now stores `(None, "message")`, and the error is a
`mysqlsh.Error` without a code: `Error: message` on the command line, and the
plugin's own exception in Python (see below).

## 15. Shell behavior changes

Changes to the shell's own behavior, in both builds, that are not tied to the
MariaDB server or the rename.

### 15.1 `shell.create_result()` column types

Upstream maps a column declared `"type": "float"` to `Type::Double` and has no
decimal type, so a SQL handler could return an exact amount only as a double,
losing digits (`1.2345678901234568e16`), or as a string, printed as text and as
a JSON string. `db_type()`
([mysqlshdk/shellcore/custom_result.cc](../../mysqlshdk/shellcore/custom_result.cc))
now maps `float` to `Type::Float` and the new `decimal` to `Type::Decimal`,
both numeric (`NUM` flag, right-aligned), so the printer formats them as it does
server columns: a float with float precision, a decimal as its exact text, which
JSON output writes as a number. `Custom_row::get_as_string()` refuses a decimal
value that isn't an integer, a finite number or a string of the form
`-?digits[.digits]` with no leading zeros, since anything else would make that
JSON invalid. Python `Decimal` values are still refused, as any other object:
the value conversion has no decimal type, and the string does the same job.
The MRS SQL handler builds its results from values alone, none of them decimal.

### 15.2 Database errors keep their SQLSTATE through Python

Upstream drops the SQLSTATE whenever a database error crosses the Python
boundary. `Python_context::set_shell_error()` builds `mysqlsh.DBError` from the
code and message only, so `DBError.sqlstate` is always `None`, and
`throw_if_mysqlsh_error()` turns a `DBError` back into an exception without a
state, so a query error that a plugin lets through, or a `DBError` it raises
with a SQLSTATE, prints without it (`MySQL Error 1146: …`).
On the way the error also passes through `Cpp_object_bridge::call_function()`
([mysqlshdk/scripting/types/cpp.cc](../../mysqlshdk/scripting/types/cpp.cc)) and the
`CATCH_AND_TRANSLATE` macros
([modules/mysqlxtest_utils.h](../../modules/mysqlxtest_utils.h)), which also dropped it.
All four now carry it: `set_shell_error()` takes the SQLSTATE and passes it as
the third argument of `DBError`, and `throw_if_mysqlsh_error()` reads
`DBError.sqlstate` back
([mysqlshdk/scripting/python_context.cc](../../mysqlshdk/scripting/python_context.cc)).
`str(DBError)` has no SQLSTATE: `(1146) …` (§14.12).

### 15.3 UTF-8 locale fallback

Upstream sets `LC_ALL` to `en_US.UTF-8` at startup, in the process and its
environment, and warns on every run where that locale isn't installed, as in
slim container images, leaving the process in the `C` locale.
`shcore::set_utf8_locale()`
([mysqlshdk/libs/utils/utils_general.cc](../../mysqlshdk/libs/utils/utils_general.cc)),
called by `main()` and the test harness (`unittest/test_main.cc`), falls back
to `C.UTF-8`, which glibc 2.35 and later have built in, and warns only when
neither exists; `LC_ALL` is then `C`, the locale the process is in.

### 15.4 `\source` path completion and quotes

`\source` splits its arguments at whitespace with `"` as the only quote
character, so a path with spaces runs only in double quotes. Upstream's
completion took everything after the command as an unquoted path: it offered a
path with spaces without quotes, which then failed to open, and completed
nothing after an opening quote. `Shell_command_provider::complete_source_path()`
([src/mysqlsh/mysql_shell.cc](../../src/mysqlsh/mysql_shell.cc)) looks the path up
without a typed `"` or `'` and gives back in `"` every completion that was
quoted or contains whitespace, closed for a file and open for a directory.

### 15.5 `*SECRET*` in the default ignore patterns

`history.sql.ignorePattern` (also `--histignore`, which the system log uses
too) and `logSql.ignorePatternUnsafe` default to
`*IDENTIFIED*:*PASSWORD*:*SECRET*`; upstream's default has no `*SECRET*`. It
keeps the REST statements that take an `APP SECRET` (`CREATE` and `ALTER REST
AUTH APP`) out of the history, the system log and the SQL log, as
`*IDENTIFIED*` does for `CREATE REST USER ... IDENTIFIED BY`
([mysqlshdk/shellcore/shell_options.cc](../../mysqlshdk/shellcore/shell_options.cc)).
The statements the REST module runs for them write the app secret and the
password hash with `sql::Value::secret()`
([mysqlshdk/libs/mrs/sql.h](../../mysqlshdk/libs/mrs/sql.h)), between the
`/*((*/ ... /*))*/` markers that the SQL log shows as `****`.

