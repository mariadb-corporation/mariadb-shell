#@ {__mariadb_build}
# -----------------------------------------------------------------------------
# Connection compression on the MariaDB build. MariaDB Connector/C has one
# on/off compression option and picks the algorithm itself: zstd when the
# server offers it (MySQL 8.0.18 and later) and the bundled zstd plugin loads,
# zlib otherwise. MariaDB servers have zlib only and no status variable naming
# the algorithm, so the zstd chunks need a MySQL server.
#
# Connector/C turns compression off without an error when the server does not
# offer it, so REQUIRED is checked by the shell after connecting. Every server
# offers compression, so that check is tested through a DBUG fault injection.

def status(s, name):
    row = s.run_sql("SHOW SESSION STATUS LIKE ?", [name]).fetch_one()
    return row[1] if row else None

def compressed(uri):
    s = shell.open_session(uri)
    try:
        return status(s, "Compression") == "ON"
    finally:
        s.close()

def cli_status(*args):
    testutil.call_mysqlsh([__mysqluripwd, *args, "--sql", "-e", "SHOW SESSION STATUS LIKE 'Compression%'"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])

k_range_error = "Valid range for zstd compression level in classic protocol is 1-20."

#@<> compression is off by default
EXPECT_FALSE(compressed(__mysqluripwd))

#@<> REQUIRED and PREFERRED turn compression on, DISABLED keeps it off
for value in ["REQUIRED", "PREFERRED", "true", "1"]:
    EXPECT_TRUE(compressed(f"{__mysqluripwd}?compression={value}"), value)

for value in ["DISABLED", "false", "0"]:
    EXPECT_FALSE(compressed(f"{__mysqluripwd}?compression={value}"), value)

#@<> a compression-level turns compression on, unless it is DISABLED
EXPECT_TRUE(compressed(f"{__mysqluripwd}?compression-level=12"))
EXPECT_TRUE(compressed({"uri": __mysqluripwd, "compression-level": 12}))
EXPECT_FALSE(compressed(f"{__mysqluripwd}?compression=DISABLED&compression-level=12"))

#@<> compression-level must be from 1 to 20
for level in [0, 21, -1]:
    EXPECT_THROWS(lambda: shell.open_session(f"{__mysqluripwd}?compression-level={level}"), k_range_error)
    EXPECT_THROWS(lambda: shell.open_session({"uri": __mysqluripwd, "compression-level": level}), k_range_error)

EXPECT_THROWS(lambda: shell.open_session(f"{__mysqluripwd}?compression-level=high"), "The value of 'compression-level' must be an integer.")

#@<> compression-level survives a URI round trip
EXPECT_EQ(12, shell.parse_uri(f"{__mysqluripwd}?compression-level=12")["compression-level"])
EXPECT_CONTAINS("compression-level=12", shell.unparse_uri({"uri": __mysqluripwd, "compression-level": 12}))

#@<> command line: --compress, --compression-level and --zstd-compression-level
cli_status("--compress")
EXPECT_STDOUT_CONTAINS("Compression\tON")
WIPE_OUTPUT()

for option in ["--compression-level=12", "--zstd-compression-level=12"]:
    cli_status(option)
    EXPECT_STDOUT_CONTAINS("Compression\tON")
    WIPE_OUTPUT()

cli_status("--compress=DISABLED", "--zstd-compression-level=12")
EXPECT_STDOUT_CONTAINS("Compression\tOFF")
WIPE_OUTPUT()

cli_status("--zstd-compression-level=21")
EXPECT_STDOUT_CONTAINS(k_range_error)
WIPE_OUTPUT()

#@<> a MySQL server gets zstd, at the level asked for {not __server_is_maria_db}
s = shell.open_session(f"{__mysqluripwd}?compression=REQUIRED")
EXPECT_EQ("zstd", status(s, "Compression_algorithm"))
EXPECT_EQ("3", status(s, "Compression_level"))
s.close()

s = shell.open_session(f"{__mysqluripwd}?compression-level=12")
EXPECT_EQ("zstd", status(s, "Compression_algorithm"))
EXPECT_EQ("12", status(s, "Compression_level"))
s.close()

cli_status("--zstd-compression-level=7")
EXPECT_STDOUT_CONTAINS("Compression_algorithm\tzstd")
EXPECT_STDOUT_CONTAINS("Compression_level\t7")
WIPE_OUTPUT()

#@<> REQUIRED fails when the connection ends up uncompressed, PREFERRED does not {__dbug}
testutil.dbug_set("+d,connection_not_compressed")
try:
    EXPECT_THROWS(lambda: shell.open_session(f"{__mysqluripwd}?compression=REQUIRED"), "Compression is required, but the server does not support it")
    EXPECT_THROWS(lambda: shell.open_session(f"{__mysqluripwd}?compression=1"), "Compression is required, but the server does not support it")
    shell.open_session(f"{__mysqluripwd}?compression=PREFERRED").close()
    shell.open_session(f"{__mysqluripwd}?compression-level=5").close()
finally:
    testutil.dbug_set("")
