#@ {__server_is_maria_db}
# -----------------------------------------------------------------------------
# The connections the shell opens on the user's behalf keep the scheme of the
# user's own, and with it its TLS behavior (see ssl_mode_mariadb_norecord.py):
# mariadb://, and no scheme, verify the server certificate like the mariadb
# client, mysql:// behaves like MySQL Shell. The workers of a dump, a load and
# a copy, and a reconnect, connect again from the user's connection options.
#
# The upstream tests reach sandboxes through mysql:// URIs (__sandbox_uri1),
# so this test is where those connections run with the mariadb:// default.
# The logins go to "localhost", where Connector/C verifies the certificate;
# root logs in through mysql_native_password, which proves the sandbox's
# self-signed one through the password hash.

import os

# -----------------------------------------------------------------------------
# helpers

def uri(scheme, port, user="root", password="root"):
    prefix = f"{scheme}://" if scheme else ""
    return f"{prefix}{user}:{password}@localhost:{port}"

def connect_line(scheme, port, user="root"):
    return f"Connecting to the server at: {scheme}://{user}@localhost:{port}"

def table_count(port):
    s = shell.open_session(uri("mariadb", port))
    count = s.run_sql("SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = 'scheme_test'").fetch_one()[0]
    s.close()
    return count

def drop_test_schema(port):
    s = shell.open_session(uri("mariadb", port))
    s.run_sql("DROP SCHEMA IF EXISTS scheme_test")
    s.close()

def dump_dir(name):
    path = os.path.join(__tmp_dir, f"scheme_{name}")
    if os.path.exists(path):
        testutil.rmdir(path, True)
    return path

k_threads = 4
k_passwordless_warning = "The server certificate is not verified for a login without a password"

# -----------------------------------------------------------------------------
# setup

#@<> setup
testutil.deploy_sandbox(__mysql_sandbox_port1, "root")
testutil.deploy_sandbox(__mysql_sandbox_port2, "root")

shell.connect(uri("mariadb", __mysql_sandbox_port1))
session.run_sql("CREATE SCHEMA scheme_test")
for t in range(k_threads):
    session.run_sql(f"CREATE TABLE scheme_test.t{t} (id INT PRIMARY KEY, v VARCHAR(20))")
    session.run_sql(f"INSERT INTO scheme_test.t{t} VALUES " + ",".join(f"({i}, 'row {i}')" for i in range(200)))
session.run_sql("CREATE USER nopw_user@'%'")
session.run_sql("GRANT ALL ON *.* TO nopw_user@'%'")

shell.connect(uri("mariadb", __mysql_sandbox_port2))
session.run_sql("SET GLOBAL local_infile = 1")

# -----------------------------------------------------------------------------
# mariadb://

#@<> dump: the workers connect with mariadb://
shell.connect(uri("mariadb", __mysql_sandbox_port1))
WIPE_SHELL_LOG()
EXPECT_NO_THROWS(lambda: util.dump_schemas(["scheme_test"], dump_dir("dump"), {"threads": k_threads, "showProgress": False}), "dump")
EXPECT_SHELL_LOG_CONTAINS(connect_line("mariadb", __mysql_sandbox_port1))
EXPECT_SHELL_LOG_NOT_CONTAINS(connect_line("mysql", __mysql_sandbox_port1))

#@<> load: the workers connect with mariadb://
shell.connect(uri("mariadb", __mysql_sandbox_port2))
WIPE_SHELL_LOG()
EXPECT_NO_THROWS(lambda: util.load_dump(os.path.join(__tmp_dir, "scheme_dump"), {"threads": k_threads, "showProgress": False}), "load")
EXPECT_EQ(k_threads, table_count(__mysql_sandbox_port2))
EXPECT_SHELL_LOG_CONTAINS(connect_line("mariadb", __mysql_sandbox_port2))
EXPECT_SHELL_LOG_NOT_CONTAINS(connect_line("mysql", __mysql_sandbox_port2))

#@<> copy: source and target workers connect with mariadb://
drop_test_schema(__mysql_sandbox_port2)
shell.connect(uri("mariadb", __mysql_sandbox_port1))
WIPE_SHELL_LOG()
EXPECT_NO_THROWS(lambda: util.copy_schemas(["scheme_test"], uri("mariadb", __mysql_sandbox_port2), {"threads": k_threads, "showProgress": False}), "copy")
EXPECT_EQ(k_threads, table_count(__mysql_sandbox_port2))
EXPECT_SHELL_LOG_CONTAINS(connect_line("mariadb", __mysql_sandbox_port1))
EXPECT_SHELL_LOG_CONTAINS(connect_line("mariadb", __mysql_sandbox_port2))
EXPECT_SHELL_LOG_NOT_CONTAINS("Connecting to the server at: mysql://")

#@<> no scheme: the session and the dump workers get mariadb://
shell.connect(uri("", __mysql_sandbox_port1))
EXPECT_EQ("mariadb", shell.parse_uri(session.uri)["scheme"])
WIPE_SHELL_LOG()
EXPECT_NO_THROWS(lambda: util.dump_schemas(["scheme_test"], dump_dir("noscheme"), {"threads": k_threads, "showProgress": False}), "dump")
EXPECT_SHELL_LOG_CONTAINS(connect_line("mariadb", __mysql_sandbox_port1))
EXPECT_SHELL_LOG_NOT_CONTAINS(connect_line("mysql", __mysql_sandbox_port1))

#@<> mysql.get_session() and mysql.get_classic_session() keep mariadb://
for get in [mysql.get_session, mysql.get_classic_session]:
    s = get(uri("mariadb", __mysql_sandbox_port1))
    EXPECT_EQ("mariadb", shell.parse_uri(s.uri)["scheme"], get)
    s.close()

#@<> shell.reconnect() keeps mariadb://
shell.connect(uri("mariadb", __mysql_sandbox_port1))
shell.reconnect()
EXPECT_EQ("mariadb", shell.parse_uri(session.uri)["scheme"])
EXPECT_NE("", session.run_sql("SHOW SESSION STATUS LIKE 'Ssl_cipher'").fetch_one()[1])

#@<> the reconnect after a lost connection keeps mariadb://
testutil.call_mysqlsh([uri("mariadb", __mysql_sandbox_port1), "--py", "--interactive=full"], """session.run_sql('select 1')
try:
  session.run_sql('kill ?', [session.run_sql('select connection_id()').fetch_one()[0]])
except Exception as err:
  pass

session.run_sql('select 1')
session.run_sql('select 1')
""", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS(f"Attempting to reconnect to 'mariadb://root@localhost:{__mysql_sandbox_port1}'")
EXPECT_STDOUT_CONTAINS("The global session was successfully reconnected.")
WIPE_OUTPUT()

#@<> a login without a password: the warning is shown once, not by every worker
shell.connect(uri("mariadb", __mysql_sandbox_port1, "nopw_user", ""))
EXPECT_OUTPUT_CONTAINS(k_passwordless_warning)
WIPE_OUTPUT()
EXPECT_NO_THROWS(lambda: util.dump_schemas(["scheme_test"], dump_dir("nopw"), {"threads": k_threads, "showProgress": False}), "dump")
EXPECT_OUTPUT_NOT_CONTAINS(k_passwordless_warning)
EXPECT_SHELL_LOG_CONTAINS(connect_line("mariadb", __mysql_sandbox_port1, "nopw_user"))

# -----------------------------------------------------------------------------
# mysql://

#@<> mysql://: the dump workers connect with mysql://
shell.connect(uri("mysql", __mysql_sandbox_port1))
WIPE_SHELL_LOG()
EXPECT_NO_THROWS(lambda: util.dump_schemas(["scheme_test"], dump_dir("mysql"), {"threads": k_threads, "showProgress": False}), "dump")
EXPECT_SHELL_LOG_CONTAINS(connect_line("mysql", __mysql_sandbox_port1))
EXPECT_SHELL_LOG_NOT_CONTAINS(connect_line("mariadb", __mysql_sandbox_port1))

#@<> mysql://: shell.reconnect() keeps mysql://
shell.reconnect()
EXPECT_EQ("mysql", shell.parse_uri(session.uri)["scheme"])

#@<> cleanup
session.close()
testutil.destroy_sandbox(__mysql_sandbox_port1)
testutil.destroy_sandbox(__mysql_sandbox_port2)
