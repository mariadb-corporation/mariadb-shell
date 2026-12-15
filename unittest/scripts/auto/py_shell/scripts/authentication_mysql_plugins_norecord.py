#@ {not __server_is_maria_db}
# -----------------------------------------------------------------------------
# Logging in to MySQL accounts that use sha256_password and
# caching_sha2_password. The MariaDB build's client side of both is a loadable
# plugin bundled in lib/mariadb/plugins; MariaDB has no server side of
# sha256_password, so this is the only place it is exercised (the MariaDB side
# of caching_sha2_password is in authentication_mariadb_plugins_norecord.py).
# Each login is checked in-process and in a separate mariadb-shell, over TLS and
# without it: without TLS the password goes RSA-encrypted with the server's
# public key, which the client asks the server for.

# -----------------------------------------------------------------------------
# helpers

def check_login(user, password, options=""):
    uri = f"{user}:{password}@{__host}:{__mysql_port}{options}"
    s = mysql.get_classic_session(uri)
    EXPECT_EQ(f"{user}@%", s.run_sql("SELECT current_user()").fetch_one()[0])
    s.close()
    testutil.call_mysqlsh([uri, "--sql", "-e", "SELECT concat('logged in as ', current_user())"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
    EXPECT_STDOUT_CONTAINS(f"logged in as {user}@%")
    EXPECT_STDOUT_NOT_CONTAINS("could not be loaded")
    WIPE_OUTPUT()

def check_wrong_password(user):
    EXPECT_THROWS(lambda: mysql.get_classic_session(f"{user}:wrong@{__host}:{__mysql_port}"), f"Access denied for user '{user}'")

# MariaDB Connector/C asks the server for the key by itself (the MariaDB build
# has no get-server-public-key option); libmysqlclient only when told to.
__no_tls = "?ssl-mode=DISABLED" if __mariadb_build else "?ssl-mode=DISABLED&get-server-public-key=true"

# -----------------------------------------------------------------------------
# setup

#@<> setup
shell.connect(__mysqluripwd)
session.run_sql("DROP USER IF EXISTS sha256_user@'%', sha2_user@'%'")
session.run_sql("CREATE USER sha256_user@'%' IDENTIFIED WITH sha256_password BY 'sha256_pwd'")
session.run_sql("CREATE USER sha2_user@'%' IDENTIFIED WITH caching_sha2_password BY 'sha2_pwd'")

#@<> sha256_password
check_login("sha256_user", "sha256_pwd")

#@<> sha256_password, without TLS
check_login("sha256_user", "sha256_pwd", __no_tls)

#@<> sha256_password, wrong password
check_wrong_password("sha256_user")

#@<> caching_sha2_password
check_login("sha2_user", "sha2_pwd")

#@<> caching_sha2_password, without TLS
# FLUSH PRIVILEGES empties the server's cache, so this is a full
# authentication, the one that needs the RSA key, not the cached fast path.
session.run_sql("FLUSH PRIVILEGES")
check_login("sha2_user", "sha2_pwd", __no_tls)

#@<> caching_sha2_password, wrong password
check_wrong_password("sha2_user")

# -----------------------------------------------------------------------------
# The server's RSA public key from a file (server-public-key-path), so that it
# is not taken from a connection without TLS, where a man in the middle could
# replace it.

#@<> key files
import os
from urllib.parse import quote

def key_option(path):
    # a path goes into a URI percent-encoded
    return f"server-public-key-path={quote(path, safe='')}"

def key_file(name, pem):
    path = os.path.join(__tmp_dir, name)
    with open(path, "w") as f:
        f.write(pem)
    return path

def check_key_login(user, password, key_path):
    session.run_sql("FLUSH PRIVILEGES")
    check_login(user, password, f"?ssl-mode=DISABLED&{key_option(key_path)}")

server_key = key_file("server_public_key.pem", session.run_sql("SHOW STATUS LIKE 'Caching_sha2_password_rsa_public_key'").fetch_one()[1])
sha256_key = key_file("sha256_public_key.pem", session.run_sql("SHOW STATUS LIKE 'Rsa_public_key'").fetch_one()[1])

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa
other_key = key_file("other_public_key.pem", rsa.generate_private_key(public_exponent=65537, key_size=2048).public_key().public_bytes(serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo).decode())

#@<> the server's key from a file, without TLS
check_key_login("sha2_user", "sha2_pwd", server_key)
check_key_login("sha256_user", "sha256_pwd", sha256_key)

#@<> another key from a file is used, not replaced by the server's {__mariadb_build}
# Connector/C reads the file on every connection. libmysqlclient keeps the first
# key file it reads for the rest of the process (g_public_key in rsa_init()), so
# after the chunk above it never opens this one.
for user, password in [("sha2_user", "sha2_pwd"), ("sha256_user", "sha256_pwd")]:
    session.run_sql("FLUSH PRIVILEGES")
    EXPECT_THROWS(lambda: mysql.get_classic_session(f"{user}:{password}@{__host}:{__mysql_port}?ssl-mode=DISABLED&{key_option(other_key)}"), f"Access denied for user '{user}'")

#@<> a key file that cannot be read fails the connection {__mariadb_build}
# Connector/C would ask the server for the key instead, without an error.
missing = os.path.join(__tmp_dir, "no_such_key.pem")
EXPECT_THROWS(lambda: mysql.get_classic_session(f"sha2_user:sha2_pwd@{__host}:{__mysql_port}?ssl-mode=DISABLED&{key_option(missing)}"), f"Cannot read the server public key file '{missing}' (server-public-key-path)")

testutil.call_mysqlsh([f"sha2_user:sha2_pwd@{__host}:{__mysql_port}", "--ssl-mode=DISABLED", f"--server-public-key-path={missing}", "--sql", "-e", "SELECT 1"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS(f"Cannot read the server public key file '{missing}' (server-public-key-path)")
WIPE_OUTPUT()

#@<> get-server-public-key is accepted {__mariadb_build}
session.run_sql("FLUSH PRIVILEGES")
check_login("sha2_user", "sha2_pwd", "?ssl-mode=DISABLED&get-server-public-key=true")
EXPECT_STDOUT_NOT_CONTAINS("get-server-public-key")

session.run_sql("FLUSH PRIVILEGES")
testutil.call_mysqlsh([f"sha2_user:sha2_pwd@{__host}:{__mysql_port}", "--ssl-mode=DISABLED", "--get-server-public-key", "--sql", "-e", "SELECT concat('logged in as ', current_user())"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS("logged in as sha2_user@%")
WIPE_OUTPUT()

#@<> get-server-public-key=false cannot be honoured, and says so {__mariadb_build}
session.run_sql("FLUSH PRIVILEGES")
s = mysql.get_classic_session(f"sha2_user:sha2_pwd@{__host}:{__mysql_port}?ssl-mode=DISABLED&get-server-public-key=false")
s.close()
EXPECT_STDOUT_CONTAINS("get-server-public-key=false has no effect on this build: without a server-public-key-path, the server's public key is always requested from the server.")

#@<> cleanup
session.run_sql("DROP USER IF EXISTS sha256_user@'%', sha2_user@'%'")
for path in (server_key, sha256_key, other_key):
    os.remove(path)
session.close()
