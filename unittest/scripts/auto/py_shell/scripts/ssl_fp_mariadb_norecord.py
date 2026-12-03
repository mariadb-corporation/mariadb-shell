#@ {__server_is_maria_db}
# -----------------------------------------------------------------------------
# Certificate pinning with ssl-fp and ssl-fplist, as in the mariadb client.
# Connector/C then requires TLS and checks the server certificate's
# fingerprint instead of the CA chain and the host name, on either scheme. So
# the shell must not install its own "accept any certificate" callback (which
# would skip the fingerprint), must not retry without TLS, and doesn't warn
# about a passwordless login, whose certificate the fingerprint proves.

import hashlib
import re
import ssl

def fingerprint(cert_file, colons=False):
    with open(cert_file) as f:
        # the file may hold more than one certificate; the server's comes first
        pem = re.search(r"-----BEGIN CERTIFICATE-----.+?-----END CERTIFICATE-----", f.read(), re.S).group(0)
    der = ssl.PEM_cert_to_DER_cert(pem)
    digest = hashlib.sha256(der).hexdigest()
    if colons:
        return ":".join(digest[i:i + 2] for i in range(0, len(digest), 2)).upper()
    return digest

def options(scheme, user, password, port, extra={}):
    o = {"user": user, "password": password, "host": "localhost", "port": port}
    if scheme:
        o["scheme"] = scheme
    o.update(extra)
    return o

def tls_cipher(s):
    return s.run_sql("SHOW SESSION STATUS LIKE 'Ssl_cipher'").fetch_one()[1]

def check_login(opts):
    s = shell.open_session(opts)
    EXPECT_NE("", tls_cipher(s), str(opts))
    s.close()

def check_refused(opts, message):
    EXPECT_THROWS(lambda: shell.open_session(opts), message)

k_wrong_fp = "Fingerprint validation of peer certificate failed"
k_no_tls = "SSL is required, but the server does not support it"
k_wrong = "00" * 32

#@<> setup: a server with TLS and one without
testutil.deploy_sandbox(__mysql_sandbox_port1, "root")
testutil.deploy_sandbox(__mysql_sandbox_port2, "root", {"ssl": 0})

shell.connect(f"mysql://root:root@localhost:{__mysql_sandbox_port1}")
session.run_sql("CREATE USER native_user@'%' IDENTIFIED BY 'native_pwd'")
session.run_sql("CREATE USER empty_user@'%'")
session.close()

__cert = os.path.join(testutil.get_sandbox_path(__mysql_sandbox_port1), "server-cert.pem")
__fp = fingerprint(__cert)
__fp_colons = fingerprint(__cert, colons=True)

#@<> the right fingerprint connects, plain and with colons, on both schemes
for scheme in [None, "mariadb", "mysql"]:
    for fp in [__fp, __fp_colons]:
        check_login(options(scheme, "native_user", "native_pwd", __mysql_sandbox_port1, {"ssl-fp": fp}))
EXPECT_OUTPUT_NOT_CONTAINS("WARNING")

#@<> a wrong fingerprint is refused on both schemes
for scheme in [None, "mariadb", "mysql"]:
    check_refused(options(scheme, "native_user", "native_pwd", __mysql_sandbox_port1, {"ssl-fp": k_wrong}), k_wrong_fp)

#@<> also where the shell would otherwise accept any certificate
# mysql:// PREFERRED and REQUIRED, and mariadb:// REQUIRED, install an
# accept-any callback without a fingerprint; with one, it decides
check_refused(options("mysql", "native_user", "native_pwd", __mysql_sandbox_port1, {"ssl-fp": k_wrong, "ssl-mode": "PREFERRED"}), k_wrong_fp)
check_refused(options("mysql", "native_user", "native_pwd", __mysql_sandbox_port1, {"ssl-fp": k_wrong, "ssl-mode": "REQUIRED"}), k_wrong_fp)
check_refused(options("mariadb", "native_user", "native_pwd", __mysql_sandbox_port1, {"ssl-fp": k_wrong, "ssl-mode": "REQUIRED"}), k_wrong_fp)
check_login(options("mariadb", "native_user", "native_pwd", __mysql_sandbox_port1, {"ssl-fp": __fp, "ssl-mode": "REQUIRED"}))
WIPE_OUTPUT()

#@<> a passwordless login is verified through the fingerprint, without the warning
check_login(options("mariadb", "empty_user", "", __mysql_sandbox_port1, {"ssl-fp": __fp}))
EXPECT_OUTPUT_NOT_CONTAINS("is not verified for a login without a password")
check_refused(options("mariadb", "empty_user", "", __mysql_sandbox_port1, {"ssl-fp": k_wrong}), k_wrong_fp)

#@<> a fingerprint requires TLS, also on mysql:// PREFERRED, which otherwise retries without it
check_refused(options("mariadb", "root", "root", __mysql_sandbox_port2, {"ssl-fp": __fp}), k_no_tls)
check_refused(options("mysql", "root", "root", __mysql_sandbox_port2, {"ssl-fp": __fp}), k_no_tls)
check_refused(options("mysql", "root", "root", __mysql_sandbox_port2, {"ssl-fp": __fp, "ssl-mode": "PREFERRED"}), k_no_tls)

#@<> ssl-mode=DISABLED and a fingerprint are refused together
check_refused(options("mariadb", "root", "root", __mysql_sandbox_port1, {"ssl-fp": __fp, "ssl-mode": "DISABLED"}), "SSL options are not allowed when ssl-mode is set to 'disabled'.")

#@<> ssl-fplist: a file of accepted fingerprints, one per line
__fplist = os.path.join(__tmp_dir, "fplist.txt")
testutil.create_file(__fplist, f"{k_wrong}\n{__fp_colons}\n")
check_login(options("mariadb", "native_user", "native_pwd", __mysql_sandbox_port1, {"ssl-fplist": __fplist}))
testutil.create_file(__fplist, f"{k_wrong}\n")
check_refused(options("mariadb", "native_user", "native_pwd", __mysql_sandbox_port1, {"ssl-fplist": __fplist}), k_wrong_fp)
testutil.rmfile(__fplist)

#@<> in a URI
s = shell.open_session(f"mariadb://native_user:native_pwd@localhost:{__mysql_sandbox_port1}?ssl-fp={__fp}")
EXPECT_NE("", tls_cipher(s))
s.close()
EXPECT_THROWS(lambda: shell.open_session(f"mariadb://native_user:native_pwd@localhost:{__mysql_sandbox_port1}?ssl-fp={k_wrong}"), k_wrong_fp)
EXPECT_EQ(__fp, shell.parse_uri(f"mariadb://root@localhost:3306?ssl-fp={__fp}")["ssl-fp"])

#@<> the command line, and [client] in an option file
testutil.call_mysqlsh([f"mariadb://native_user:native_pwd@localhost:{__mysql_sandbox_port1}", f"--ssl-fp={__fp}", "--sql", "-e", "SELECT 'pinned ok'"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS("pinned ok")
WIPE_OUTPUT()
testutil.call_mysqlsh([f"mariadb://native_user:native_pwd@localhost:{__mysql_sandbox_port1}", f"--ssl-fp={k_wrong}", "--sql", "-e", "SELECT 'pinned ok'"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS(k_wrong_fp)
WIPE_OUTPUT()
testutil.create_file("fp_options.cnf", f"[client]\nssl-fp={k_wrong}\n")
testutil.call_mysqlsh(["--defaults-file=fp_options.cnf", f"mariadb://native_user:native_pwd@localhost:{__mysql_sandbox_port1}", "--sql", "-e", "SELECT 'pinned ok'"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_NOT_CONTAINS("unknown option")
EXPECT_STDOUT_CONTAINS(k_wrong_fp)
WIPE_OUTPUT()
testutil.rmfile("fp_options.cnf")

#@<> cleanup
testutil.destroy_sandbox(__mysql_sandbox_port1)
testutil.destroy_sandbox(__mysql_sandbox_port2)
