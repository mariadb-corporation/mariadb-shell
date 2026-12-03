#@ {__server_is_maria_db}
# -----------------------------------------------------------------------------
# How ssl-mode maps onto MariaDB Connector/C, per scheme, against a server with
# TLS and one without it.
#
# mariadb://, and a connection with no scheme, behave like the mariadb client:
# TLS is mandatory and the server certificate verified; a self-signed one is
# accepted when the login proves it through the password hash, which
# mysql_native_password can and caching_sha2_password cannot. Connector/C
# treats 127.0.0.1 as local and does not verify there, but "localhost" over
# TCP it does, so the logins below use "localhost". On Windows it treats
# "localhost" as local too, and a sandbox listens on 127.0.0.1 only, so no
# connection to it is verified there. PREFERRED and REQUIRED are
# not modes of that client: they fall back, with a warning.
#
# mysql:// behaves like MySQL Shell. Connector/C carries on in plaintext when
# TLS is only asked for and the server offers none, and its
# caching_sha2_password client then takes the connection for secure and sends
# the password in clear. So REQUIRED must fail against a server without TLS,
# and PREFERRED must connect with TLS off, where the password goes through
# RSA. MariaDB's caching_sha2_password always asks for the full password, so a
# login through it shows which one happened: a cleartext password over plain
# TCP is refused by the server.

# -----------------------------------------------------------------------------
# helpers

def load_server_plugin(name):
    row = session.run_sql("SELECT plugin_status, plugin_library FROM information_schema.all_plugins WHERE plugin_name = ?", [name]).fetch_one()
    if not row:
        return False
    if row[0] != "ACTIVE":
        session.run_sql(f"INSTALL SONAME '{row[1]}'")
    return True

def tls_cipher(s):
    return s.run_sql("SHOW SESSION STATUS LIKE 'Ssl_cipher'").fetch_one()[1]

def uri(scheme, user, password, port, query=""):
    prefix = f"{scheme}://" if scheme else ""
    return f"{prefix}{user}:{password}@localhost:{port}{query}"

def check_login(uri, tls):
    s = shell.open_session(uri)
    EXPECT_EQ(tls, tls_cipher(s) != "", uri)
    s.close()

def check_refused(uri, message):
    EXPECT_THROWS(lambda: shell.open_session(uri), message)

def create_users():
    session.run_sql("CREATE USER native_user@'%' IDENTIFIED BY 'native_pwd'")
    session.run_sql("CREATE USER empty_user@'%'")
    if __have_sha2:
        session.run_sql("CREATE USER sha2_user@'%' IDENTIFIED VIA caching_sha2_password USING PASSWORD('sha2_pwd')")

k_no_tls = "SSL is required, but the server does not support it"
k_preferred_warning = "ssl-mode=PREFERRED is not a mode of the mariadb client: a mariadb:// connection requires TLS and verifies the server certificate."
k_required_warning = "ssl-mode=REQUIRED is not a mode of the mariadb client: using TLS without verifying the server certificate instead"
k_passwordless_warning = "The server certificate is not verified for a login without a password"

# -----------------------------------------------------------------------------
# setup

#@<> setup: a server with TLS and one without
testutil.deploy_sandbox(__mysql_sandbox_port1, "root")
testutil.deploy_sandbox(__mysql_sandbox_port2, "root", {"ssl": 0})

shell.connect(f"mysql://root:root@localhost:{__mysql_sandbox_port2}?ssl-mode=DISABLED")
EXPECT_EQ("DISABLED", session.run_sql("SELECT @@have_ssl").fetch_one()[0])
__have_sha2 = load_server_plugin("caching_sha2_password")
create_users()
__socket2 = session.run_sql("SELECT @@socket").fetch_one()[0]

shell.connect(__sandbox_uri1)
EXPECT_EQ("YES", session.run_sql("SELECT @@have_ssl").fetch_one()[0])
load_server_plugin("caching_sha2_password")
create_users()
session.close()

# -----------------------------------------------------------------------------
# mariadb:// and no scheme: the mariadb client

#@<> mariadb://, server with TLS: TLS, the self-signed certificate proven by the password
for scheme in ["", "mariadb"]:
    check_login(uri(scheme, "native_user", "native_pwd", __mysql_sandbox_port1), True)
EXPECT_OUTPUT_NOT_CONTAINS("WARNING")

#@<> mariadb://, server with TLS: a plugin that cannot prove the certificate is refused {__have_sha2 and __os_type != "windows"}
check_refused(uri("", "sha2_user", "sha2_pwd", __mysql_sandbox_port1), "Failed to verify the server certificate")

#@<> mariadb://, server with TLS: a login without a password is not verified, with a warning
check_login(uri("", "empty_user", "", __mysql_sandbox_port1), True)
EXPECT_OUTPUT_CONTAINS(k_passwordless_warning)
WIPE_OUTPUT()

#@<> mariadb://, PREFERRED: the default, with a warning
check_login(uri("mariadb", "native_user", "native_pwd", __mysql_sandbox_port1, "?ssl-mode=PREFERRED"), True)
EXPECT_OUTPUT_CONTAINS(k_preferred_warning)
WIPE_OUTPUT()
check_refused(uri("mariadb", "native_user", "native_pwd", __mysql_sandbox_port2, "?ssl-mode=PREFERRED"), k_no_tls)
WIPE_OUTPUT()

#@<> mariadb://, REQUIRED: TLS without a certificate check, with a warning {__have_sha2}
check_login(uri("mariadb", "sha2_user", "sha2_pwd", __mysql_sandbox_port1, "?ssl-mode=REQUIRED"), True)
EXPECT_OUTPUT_CONTAINS(k_required_warning)
WIPE_OUTPUT()
check_refused(uri("mariadb", "native_user", "native_pwd", __mysql_sandbox_port2, "?ssl-mode=REQUIRED"), k_no_tls)
WIPE_OUTPUT()

#@<> mariadb://, the warning is printed once per server
check_login(uri("mariadb", "native_user", "native_pwd", __mysql_sandbox_port1, "?ssl-mode=PREFERRED"), True)
EXPECT_OUTPUT_NOT_CONTAINS(k_preferred_warning)

#@<> mariadb://, DISABLED: no TLS
check_login(uri("mariadb", "native_user", "native_pwd", __mysql_sandbox_port1, "?ssl-mode=DISABLED"), False)
check_login(uri("mariadb", "native_user", "native_pwd", __mysql_sandbox_port2, "?ssl-mode=DISABLED"), False)

#@<> mariadb://, server without TLS: refused, also over a socket
for scheme in ["", "mariadb"]:
    check_refused(uri(scheme, "native_user", "native_pwd", __mysql_sandbox_port2), k_no_tls)
# on Windows @@socket names a pipe, and the sandboxes run without named pipes
if __os_type != "windows":
    check_refused({"user": "native_user", "password": "native_pwd", "socket": __socket2}, k_no_tls)

#@<> mariadb://, server without TLS: a login without a password connects without TLS
check_login(uri("", "empty_user", "", __mysql_sandbox_port2), False)
WIPE_OUTPUT()

#@<> mariadb://, mysql.get_classic_session() has the same default
s = mysql.get_classic_session(uri("", "native_user", "native_pwd", __mysql_sandbox_port1))
EXPECT_NE("", tls_cipher(s))
EXPECT_EQ("mariadb", s.get_uri().split(":")[0])
s.close()
EXPECT_THROWS(lambda: mysql.get_classic_session(uri("", "native_user", "native_pwd", __mysql_sandbox_port2)), k_no_tls)

# -----------------------------------------------------------------------------
# mysql://: MySQL Shell

#@<> mysql://, server with TLS: PREFERRED (the default) and REQUIRED accept the certificate
for query in ["", "?ssl-mode=PREFERRED", "?ssl-mode=REQUIRED"]:
    check_login(uri("mysql", "native_user", "native_pwd", __mysql_sandbox_port1, query), True)
    check_login(uri("mysql", "empty_user", "", __mysql_sandbox_port1, query), True)
EXPECT_OUTPUT_NOT_CONTAINS("WARNING")

#@<> mysql://, server with TLS, caching_sha2_password {__have_sha2}
for query in ["", "?ssl-mode=REQUIRED"]:
    check_login(uri("mysql", "sha2_user", "sha2_pwd", __mysql_sandbox_port1, query), True)

#@<> mysql://, server without TLS: REQUIRED fails
check_refused(uri("mysql", "native_user", "native_pwd", __mysql_sandbox_port2, "?ssl-mode=REQUIRED"), k_no_tls)

#@<> mysql://, server without TLS: PREFERRED (the default) connects without TLS
for query in ["", "?ssl-mode=PREFERRED"]:
    check_login(uri("mysql", "native_user", "native_pwd", __mysql_sandbox_port2, query), False)
    check_login(uri("mysql", "empty_user", "", __mysql_sandbox_port2, query), False)

#@<> mysql://, server without TLS: PREFERRED with TLS options still connects without TLS
check_login(uri("mysql", "native_user", "native_pwd", __mysql_sandbox_port2, "?ssl-mode=PREFERRED&ssl-cipher=AES256-SHA"), False)

#@<> mysql://, server without TLS: PREFERRED sends the caching_sha2_password password through RSA {__have_sha2}
for query in ["", "?ssl-mode=PREFERRED"]:
    check_login(uri("mysql", "sha2_user", "sha2_pwd", __mysql_sandbox_port2, query), False)

#@<> mysql://, mysql.get_classic_session() keeps MySQL Shell's REQUIRED default
s = mysql.get_classic_session(uri("mysql", "native_user", "native_pwd", __mysql_sandbox_port1))
EXPECT_NE("", tls_cipher(s))
EXPECT_EQ("mysql", s.get_uri().split(":")[0])
s.close()
EXPECT_THROWS(lambda: mysql.get_classic_session(uri("mysql", "native_user", "native_pwd", __mysql_sandbox_port2)), k_no_tls)

#@<> mysql://, a separate mariadb-shell process does the same {__have_sha2}
testutil.call_mysqlsh([uri("mysql", "sha2_user", "sha2_pwd", __mysql_sandbox_port2), "--sql", "-e", "SELECT concat('logged in as ', current_user())"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS("logged in as sha2_user@%")
WIPE_OUTPUT()
testutil.call_mysqlsh([uri("mysql", "sha2_user", "sha2_pwd", __mysql_sandbox_port2), "--ssl-mode=REQUIRED", "--sql", "-e", "SELECT 1"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS(k_no_tls)
WIPE_OUTPUT()

#@<> no scheme on the command line is mariadb://
testutil.call_mysqlsh([uri("", "native_user", "native_pwd", __mysql_sandbox_port2), "--sql", "-e", "SELECT 1"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS(k_no_tls)
WIPE_OUTPUT()

#@<> command line: --mysql is mysql://, --sqlc keeps the default
testutil.call_mysqlsh([uri("", "native_user", "native_pwd", __mysql_sandbox_port2), "--mysql", "--sql", "-e", "SELECT concat('connected over ', IF(@@have_ssl = 'YES', 'TLS', 'plain TCP'))"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS("connected over plain TCP")
WIPE_OUTPUT()
testutil.call_mysqlsh([uri("", "native_user", "native_pwd", __mysql_sandbox_port2), "--sqlc", "-e", "SELECT 1"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS(k_no_tls)
WIPE_OUTPUT()

#@<> VERIFY_CA checks the chain only, VERIFY_IDENTITY the host name too {__mariadb_build and __os_type != "windows"}
# A server certificate signed by our own CA that names another host. Over TCP
# to "localhost", Connector/C checks the chain and the host name; the shell
# drops the host name check for VERIFY_CA, as MySQL does. (On Windows
# Connector/C, with Schannel, takes "localhost" for local and checks no host
# name at all.) VERIFY_CA without ssl-ca or ssl-capath keeps the host name
# check, since any CA the system trusts would do; a certificate from this CA
# fails there on the chain first, so that case cannot be told apart here.
ca = testutil.ssl_create_ca("verify_ca", "/CN=ShellTestCA")
other_ca = testutil.ssl_create_ca("other_ca", "/CN=AnotherCA")
cert = testutil.ssl_create_cert("verify_ca_server", "verify_ca", "/CN=not-this-host", 0)
key = os.path.join(os.path.dirname(cert), "verify_ca_server-key.pem")
# the server without TLS is not needed any more: it serves this certificate
testutil.change_sandbox_conf(__mysql_sandbox_port2, "ssl", "1")
for option, value in [("ssl-ca", ca), ("ssl-cert", cert), ("ssl-key", key)]:
    testutil.change_sandbox_conf(__mysql_sandbox_port2, option, value)
testutil.restart_sandbox(__mysql_sandbox_port2)

def ca_options(scheme, ca_file, mode=None, option="ssl-ca"):
    o = {"scheme": scheme, "user": "native_user", "password": "native_pwd", "host": "localhost", "port": __mysql_sandbox_port2, option: ca_file}
    if mode:
        o["ssl-mode"] = mode
    return o

# ssl-capath: a directory of CAs named by their subject hash
import subprocess
capath = os.path.join(os.path.dirname(ca), "capath")
os.makedirs(capath, exist_ok=True)
subject_hash = subprocess.run(["openssl", "x509", "-hash", "-noout", "-in", ca], capture_output=True, text=True, check=True).stdout.strip()
testutil.cpfile(ca, os.path.join(capath, f"{subject_hash}.0"))

k_wrong_host = "Hostname verification failed"

for scheme in ["mariadb", "mysql"]:
    check_login(ca_options(scheme, ca, "VERIFY_CA"), True)
    check_refused(ca_options(scheme, ca, "VERIFY_IDENTITY"), k_wrong_host)
    # the chain is still checked
    check_refused(ca_options(scheme, other_ca, "VERIFY_CA"), "TLS/SSL error")

# ssl-ca without ssl-mode: VERIFY_CA on mysql://, as in MySQL; on mariadb://
# the mariadb client's check, the host name included
check_login(ca_options("mysql", ca), True)
check_refused(ca_options("mariadb", ca), k_wrong_host)

# the same with ssl-capath
for scheme in ["mariadb", "mysql"]:
    check_login(ca_options(scheme, capath, "VERIFY_CA", "ssl-capath"), True)
    check_refused(ca_options(scheme, capath, "VERIFY_IDENTITY", "ssl-capath"), k_wrong_host)
check_login(ca_options("mysql", capath, option="ssl-capath"), True)
check_refused(ca_options("mariadb", capath, option="ssl-capath"), k_wrong_host)

#@<> tls-version: the restriction reaches the server, in any case, on both schemes {__mariadb_build}
# Connector/C looks for the names case-sensitively and allows every version
# when it finds none, so the shell normalizes the value and refuses the rest.
def tls_version(opts):
    s = shell.open_session(opts)
    v = s.run_sql("SHOW SESSION STATUS LIKE 'Ssl_version'").fetch_one()[1]
    s.close()
    return v

for scheme in ["mariadb", "mysql"]:
    base = {"scheme": scheme, "user": "native_user", "password": "native_pwd", "host": "localhost", "port": __mysql_sandbox_port1}
    EXPECT_EQ("TLSv1.3", tls_version(base), scheme)
    # the spellings are the unit test's (Ssl_options.normalize_tls_version)
    EXPECT_EQ("TLSv1.2", tls_version(dict(base, **{"tls-version": " tlsv1.2 "})), scheme)
    EXPECT_EQ("TLSv1.3", tls_version(dict(base, **{"tls-version": "tlsv1.2,tlsv1.3"})), scheme)
    # older versions in a list, as in an older server's @@tls_version, are ignored
    EXPECT_EQ("TLSv1.2", tls_version(dict(base, **{"tls-version": "TLSv1.1,TLSv1.2"})), scheme)
    for value in ["TLSv1.4", "TLSv1.1", ""]:
        check_refused(dict(base, **{"tls-version": value}), f"Invalid value '{value}' for 'tls-version'. Allowed values: TLSv1.2, TLSv1.3, or both, separated by a comma.")
# with a warning, printed once per server
EXPECT_OUTPUT_CONTAINS("tls-version: ignoring TLSv1.1, which this client does not support.")
WIPE_OUTPUT()

#@<> tls-version on the command line {__mariadb_build}
testutil.call_mysqlsh([uri("mariadb", "native_user", "native_pwd", __mysql_sandbox_port1), "--tls-version=tlsv1.2", "--sql", "-e", "SHOW SESSION STATUS LIKE 'Ssl_version'"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS("Ssl_version\tTLSv1.2")
WIPE_OUTPUT()

#@<> cleanup
testutil.destroy_sandbox(__mysql_sandbox_port1)
testutil.destroy_sandbox(__mysql_sandbox_port2)
