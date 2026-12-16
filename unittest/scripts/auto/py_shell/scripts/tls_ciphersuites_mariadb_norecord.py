#@ {__mariadb_build and __server_is_maria_db}
# -----------------------------------------------------------------------------
# tls-ciphersuites on MariaDB builds. Connector/C has a single cipher setting,
# which its OpenSSL backend applies to the TLS v1.3 cipher suites when the
# string names any, so the shell passes tls-ciphersuites through it. What would
# not do what MySQL does with the option is refused: ssl-cipher as well, names
# that OpenSSL would take as TLS v1.2 ciphers, and an empty list.

k_suite = "TLS_CHACHA20_POLY1305_SHA256"  # OpenSSL's default is AES-256-GCM

def options(extra):
    o = shell.parse_uri(__mysqluripwd)
    o.update(extra)
    return o

def tls(extra):
    s = shell.open_session(options(extra))
    row = s.run_sql("SHOW SESSION STATUS WHERE Variable_name IN ('Ssl_version', 'Ssl_cipher')").fetch_all()
    s.close()
    return {r[0]: r[1] for r in row}

#@<> the suite is the one TLS v1.3 negotiates, from a dictionary
EXPECT_EQ({"Ssl_cipher": k_suite, "Ssl_version": "TLSv1.3"}, tls({"tls-ciphersuites": k_suite}))

#@<> a list in a URI
s = shell.open_session(__mysqluripwd + "?tls-ciphersuites=[" + k_suite + ",TLS_AES_128_CCM_SHA256]")
EXPECT_EQ(k_suite, s.run_sql("SHOW SESSION STATUS LIKE 'Ssl_cipher'").fetch_one()[1])
s.close()

#@<> names OpenSSL does not know are skipped, as in MySQL
EXPECT_EQ(k_suite, tls({"tls-ciphersuites": "TLS_NO_SUCH_SUITE:" + k_suite})["Ssl_cipher"])

#@<> on the command line
testutil.call_mysqlsh(["--tls-ciphersuites=" + k_suite, __mysqluripwd, "--sql", "-e", "SHOW SESSION STATUS LIKE 'Ssl_cipher'"])
EXPECT_STDOUT_CONTAINS(k_suite)

#@<> TLS v1.2 keeps its own ciphers
EXPECT_EQ("TLSv1.2", tls({"tls-ciphersuites": k_suite, "tls-version": "TLSv1.2"})["Ssl_version"])

#@<> ssl-cipher as well is refused
EXPECT_THROWS(lambda: shell.open_session(options({"tls-ciphersuites": k_suite, "ssl-cipher": "AES256-SHA"})),
              "The ssl-cipher and tls-ciphersuites options cannot be combined")

#@<> TLS v1.2 cipher names are refused
EXPECT_THROWS(lambda: shell.open_session(options({"tls-ciphersuites": "ECDHE-RSA-AES128-GCM-SHA256"})),
              "Invalid value 'ECDHE-RSA-AES128-GCM-SHA256' for 'tls-ciphersuites': expected a colon-separated list of TLS v1.3 cipher suites")

#@<> an empty list is refused
EXPECT_THROWS(lambda: shell.open_session(options({"tls-ciphersuites": ""})),
              "Invalid value '' for 'tls-ciphersuites'")

#@<> the command line reports the refusal too
testutil.call_mysqlsh(["--tls-ciphersuites=AES256-SHA", __mysqluripwd, "--sql", "-e", "SELECT 1"])
EXPECT_STDOUT_CONTAINS("Invalid value 'AES256-SHA' for 'tls-ciphersuites'")
