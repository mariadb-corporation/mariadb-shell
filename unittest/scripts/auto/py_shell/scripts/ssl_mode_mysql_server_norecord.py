#@ {__mariadb_build and not __server_is_maria_db}
# -----------------------------------------------------------------------------
# A mariadb:// connection to a MySQL server. mariadb:// follows the mariadb
# client (see ssl_mode_mariadb_norecord.py): TLS is mandatory and the server
# certificate verified, and a self-signed one passes only through the
# password-hash proof, which MySQL servers never give. So such a connection
# fails, and the error says to use mysql://, which connects as MySQL Shell does.
#
# The harness makes a connection without a scheme mysql:// against a MySQL
# server (MARIADB_SHELL_DEFAULT_SCHEME in test_main.cc), so the URIs here name
# mariadb:// explicitly.

def uri(scheme, port, query=""):
    return f"{scheme}://root:root@localhost:{port}{query}"

k_verify_hint = "The server is MySQL: a mariadb:// connection, the default, verifies the server certificate, which a MySQL server's self-signed certificate cannot pass. Connect with a mysql:// URI, as MySQL Shell does, or, for a certificate signed by a CA that names the server's host, give ssl-ca."
k_no_tls_hint = "The server is MySQL: a mariadb:// connection, the default, requires TLS, which this server does not offer. Connect with a mysql:// URI, as MySQL Shell does, or use ssl-mode=DISABLED."

#@<> setup: a MySQL server with TLS and one without
testutil.deploy_sandbox(__mysql_sandbox_port1, "root")
# an empty tls_version turns TLS off on MySQL
testutil.deploy_sandbox(__mysql_sandbox_port2, "root", {"tls_version": ""})

#@<> mariadb:// fails to verify a MySQL server's certificate, and says to use mysql://
EXPECT_THROWS(lambda: shell.open_session(uri("mariadb", __mysql_sandbox_port1)), k_verify_hint)

#@<> mariadb:// against a MySQL server without TLS says the same
EXPECT_THROWS(lambda: shell.open_session(uri("mariadb", __mysql_sandbox_port2)), k_no_tls_hint)

#@<> mysql:// connects to both
for port, tls in [(__mysql_sandbox_port1, True), (__mysql_sandbox_port2, False)]:
    s = shell.open_session(uri("mysql", port))
    EXPECT_EQ(tls, s.run_sql("SHOW SESSION STATUS LIKE 'Ssl_cipher'").fetch_one()[1] != "", str(port))
    s.close()

#@<> mariadb:// as asked: without the certificate check, or without TLS, it connects
s = shell.open_session(uri("mariadb", __mysql_sandbox_port1, "?ssl-mode=REQUIRED"))
s.close()
s = shell.open_session(uri("mariadb", __mysql_sandbox_port2, "?ssl-mode=DISABLED"))
s.close()
WIPE_OUTPUT()

#@<> mariadb:// with ssl-ca checks the certificate against it, and is not explained as MySQL's
# The sandbox serves MySQL's own certificate, whose CA is in the data
# directory. It names no host, so the host check fails for "localhost"; for
# 127.0.0.1, which Connector/C takes for local, only the CA is checked.
ca = testutil.get_sandbox_path(__mysql_sandbox_port1, "ca.pem")
def ca_options(host):
    return {"scheme": "mariadb", "user": "root", "password": "root", "host": host, "port": __mysql_sandbox_port1, "ssl-ca": ca}

try:
    shell.open_session(ca_options("localhost"))
    testutil.fail("a certificate that names no host passed the host check")
except Exception as e:
    EXPECT_CONTAINS(["Hostname verification failed"], str(e))
    EXPECT_NOT_CONTAINS(["The server is MySQL"], str(e))

s = shell.open_session(ca_options("127.0.0.1"))
EXPECT_NE("", s.run_sql("SHOW SESSION STATUS LIKE 'Ssl_cipher'").fetch_one()[1])
s.close()

#@<> mariadb:// pins a MySQL server's own certificate with ssl-fp
# The fingerprint replaces the CA and host checks, so "localhost" connects
# too; a wrong one is refused, without the advice to use mysql://.
import hashlib, re, ssl
with open(testutil.get_sandbox_path(__mysql_sandbox_port1, "server-cert.pem")) as f:
    # the file may hold more than one certificate; the server's comes first
    pem = re.search(r"-----BEGIN CERTIFICATE-----.+?-----END CERTIFICATE-----", f.read(), re.S).group(0)
fp = hashlib.sha256(ssl.PEM_cert_to_DER_cert(pem)).hexdigest()

s = shell.open_session({"scheme": "mariadb", "user": "root", "password": "root", "host": "localhost", "port": __mysql_sandbox_port1, "ssl-fp": fp})
EXPECT_NE("", s.run_sql("SHOW SESSION STATUS LIKE 'Ssl_cipher'").fetch_one()[1])
s.close()

try:
    shell.open_session({"scheme": "mariadb", "user": "root", "password": "root", "host": "localhost", "port": __mysql_sandbox_port1, "ssl-fp": "00" * 32})
    testutil.fail("a wrong fingerprint was accepted")
except Exception as e:
    EXPECT_CONTAINS(["Fingerprint validation of peer certificate failed"], str(e))
    EXPECT_NOT_CONTAINS(["The server is MySQL"], str(e))

#@<> cleanup
testutil.destroy_sandbox(__mysql_sandbox_port1)
testutil.destroy_sandbox(__mysql_sandbox_port2)
