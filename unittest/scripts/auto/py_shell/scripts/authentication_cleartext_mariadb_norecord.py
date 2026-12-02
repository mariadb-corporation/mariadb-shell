#@ {__server_is_maria_db}
# -----------------------------------------------------------------------------
# The authentication plugins that send the password unencrypted,
# mysql_clear_password and dialog (PAM). The server picks the plugin; a client
# only starts with --auth-method's. So a client must refuse them where someone
# else could read the password, also when the server switches to them.
#
# mariadb:// (and no scheme) follows the mariadb client: Connector/C verifies
# the server certificate, and with a self-signed one it refuses the plugins
# that cannot prove it through the password hash, these two included. The
# shell only explains the refusal. Over a socket, 127.0.0.1, ssl-mode=DISABLED
# (like mariadb --skip-ssl) and ssl-mode=REQUIRED (no certificate check) they
# are allowed, as in that client.
#
# mysql:// follows MySQL Shell, which libmysqlclient protected: they are
# allowed only when asked for, by --auth-method with ssl-mode=REQUIRED or
# stricter (or a socket), or by enable-cleartext-plugin (mysql_clear_password).
#
# The server sides are test plugins of a full server install
# (cleartext_plugin_server in auth_test_plugin, three_attempts in
# dialog_examples), of maturity "unknown", so the sandboxes are deployed with
# --plugin-maturity=unknown; without them every chunk is skipped.

# -----------------------------------------------------------------------------
# helpers

def load_server_plugin(name):
    row = session.run_sql("SELECT plugin_status, plugin_library FROM information_schema.all_plugins WHERE plugin_name = ?", [name]).fetch_one()
    if not row:
        return False
    if row[0] != "ACTIVE":
        session.run_sql(f"INSTALL SONAME '{row[1]}'")
    return True

def options(scheme, user, password, port, extra={}, host="localhost"):
    o = {"scheme": scheme, "user": user, "password": password, "host": host, "port": port}
    o.update(extra)
    return o

# shell.open_session(), as its default ssl-mode is PREFERRED on mysql://, where
# mysql.get_classic_session() has MySQL Shell's REQUIRED.
def check_login(opts):
    s = shell.open_session(opts)
    EXPECT_EQ(f"{opts['user']}@%", s.run_sql("SELECT current_user()").fetch_one()[0], str(opts))
    s.close()

def check_refused(opts, message):
    EXPECT_THROWS(lambda: shell.open_session(opts), message)

def setup_server(uri):
    shell.connect(uri)
    have_clear = load_server_plugin("cleartext_plugin_server")
    have_dialog = load_server_plugin("three_attempts")
    session.run_sql("CREATE USER native_user@'%' IDENTIFIED BY 'native_pwd'")
    if have_clear:
        session.run_sql("CREATE USER clear_user@'%' IDENTIFIED VIA cleartext_plugin_server USING 'clear_pwd'")
    if have_dialog:
        session.run_sql("CREATE USER dialog_user@'%' IDENTIFIED VIA three_attempts USING 'dialog_pwd'")
    socket = session.run_sql("SELECT @@socket").fetch_one()[0]
    session.close()
    return have_clear and have_dialog, socket

k_cannot_prove = "The login uses an authentication plugin that cannot prove the server's self-signed certificate through the password"
def k_not_asked_for(plugin):
    return f"The server asked for the '{plugin}' authentication plugin, which sends the password unencrypted. A mysql:// connection allows it only when asked for"
def k_requires_tls(plugin):
    return f"Authentication method '{plugin}' sends the password unencrypted, so a mysql:// connection requires ssl-mode=REQUIRED or stricter for it, or a socket."

# -----------------------------------------------------------------------------
# setup

#@<> setup: a server with TLS and one without
testutil.deploy_sandbox(__mysql_sandbox_port1, "root", {"plugin-maturity": "unknown"})
testutil.deploy_sandbox(__mysql_sandbox_port2, "root", {"plugin-maturity": "unknown", "ssl": 0})

__have_plugins, __socket1 = setup_server(f"mysql://root:root@localhost:{__mysql_sandbox_port1}")
_, __socket2 = setup_server(f"mysql://root:root@localhost:{__mysql_sandbox_port2}?ssl-mode=DISABLED")

# -----------------------------------------------------------------------------
# mariadb://: the mariadb client

#@<> mariadb://, self-signed certificate: a server switch to them is refused, with the reason {__have_plugins}
for scheme in ["mariadb", None]:
    o = options(scheme, "clear_user", "clear_pwd", __mysql_sandbox_port1)
    if scheme is None: del o["scheme"]
    check_refused(o, "Failed to verify the server certificate. " + k_cannot_prove)
check_refused(options("mariadb", "dialog_user", "dialog_pwd", __mysql_sandbox_port1), k_cannot_prove)

#@<> mariadb://, self-signed certificate: --auth-method naming them is refused, with the reason {__have_plugins}
check_refused(options("mariadb", "clear_user", "clear_pwd", __mysql_sandbox_port1, {"auth-method": "mysql_clear_password"}), k_cannot_prove)
check_refused(options("mariadb", "dialog_user", "dialog_pwd", __mysql_sandbox_port1, {"auth-method": "dialog"}), k_cannot_prove)

#@<> mariadb://, a plugin that proves the certificate is not affected
check_login(options("mariadb", "native_user", "native_pwd", __mysql_sandbox_port1))

#@<> mariadb://: allowed over a socket, 127.0.0.1, ssl-mode REQUIRED and DISABLED {__have_plugins}
for user, pwd in [("clear_user", "clear_pwd"), ("dialog_user", "dialog_pwd")]:
    check_login({"scheme": "mariadb", "user": user, "password": pwd, "socket": __socket1})
    check_login(options("mariadb", user, pwd, __mysql_sandbox_port1, host="127.0.0.1"))
    check_login(options("mariadb", user, pwd, __mysql_sandbox_port1, {"ssl-mode": "REQUIRED"}))
    check_login(options("mariadb", user, pwd, __mysql_sandbox_port1, {"ssl-mode": "DISABLED"}))
    check_login(options("mariadb", user, pwd, __mysql_sandbox_port2, {"ssl-mode": "DISABLED"}))
WIPE_OUTPUT()

# -----------------------------------------------------------------------------
# mysql://: MySQL Shell

#@<> mysql://: a server switch to them is refused unless asked for {__have_plugins}
check_refused(options("mysql", "clear_user", "clear_pwd", __mysql_sandbox_port1), k_not_asked_for("mysql_clear_password") + ": --auth-method=mysql_clear_password with ssl-mode=REQUIRED or stricter, or a socket, or --enable-cleartext-plugin.")
check_refused(options("mysql", "dialog_user", "dialog_pwd", __mysql_sandbox_port1), k_not_asked_for("dialog") + ": --auth-method=dialog with ssl-mode=REQUIRED or stricter, or a socket.")
check_refused(options("mysql", "clear_user", "clear_pwd", __mysql_sandbox_port2), k_not_asked_for("mysql_clear_password"))
# also over a socket, as with libmysqlclient
check_refused({"scheme": "mysql", "user": "clear_user", "password": "clear_pwd", "socket": __socket1}, k_not_asked_for("mysql_clear_password"))

#@<> mysql://: --auth-method with ssl-mode REQUIRED or stricter, or a socket, allows them {__have_plugins}
check_login(options("mysql", "clear_user", "clear_pwd", __mysql_sandbox_port1, {"auth-method": "mysql_clear_password", "ssl-mode": "REQUIRED"}))
check_login(options("mysql", "dialog_user", "dialog_pwd", __mysql_sandbox_port1, {"auth-method": "dialog", "ssl-mode": "REQUIRED"}))
check_login({"scheme": "mysql", "user": "clear_user", "password": "clear_pwd", "socket": __socket2, "auth-method": "mysql_clear_password"})
check_login({"scheme": "mysql", "user": "dialog_user", "password": "dialog_pwd", "socket": __socket2, "auth-method": "dialog"})

#@<> mysql://: --auth-method without a secure connection is refused before connecting {__have_plugins}
for mode in [None, "PREFERRED", "DISABLED"]:
    extra = {"auth-method": "mysql_clear_password"}
    if mode: extra["ssl-mode"] = mode
    check_refused(options("mysql", "clear_user", "clear_pwd", __mysql_sandbox_port1, extra), k_requires_tls("mysql_clear_password"))
check_refused(options("mysql", "dialog_user", "dialog_pwd", __mysql_sandbox_port2, {"auth-method": "dialog", "ssl-mode": "DISABLED"}), k_requires_tls("dialog"))

#@<> mysql://: enable-cleartext-plugin allows mysql_clear_password, also without TLS {__have_plugins}
check_login(options("mysql", "clear_user", "clear_pwd", __mysql_sandbox_port1, {"enable-cleartext-plugin": "true"}))
check_login(options("mysql", "clear_user", "clear_pwd", __mysql_sandbox_port2, {"enable-cleartext-plugin": "1"}))
check_login(options("mysql", "clear_user", "clear_pwd", __mysql_sandbox_port2, {"enable-cleartext-plugin": "true", "auth-method": "mysql_clear_password", "ssl-mode": "DISABLED"}))
check_refused(options("mysql", "dialog_user", "dialog_pwd", __mysql_sandbox_port1, {"enable-cleartext-plugin": "true"}), k_not_asked_for("dialog"))

#@<> mysql://: the other plugins are not affected
check_login(options("mysql", "native_user", "native_pwd", __mysql_sandbox_port1))
check_login(options("mysql", "native_user", "native_pwd", __mysql_sandbox_port2))

#@<> enable-cleartext-plugin is a boolean
check_refused(options("mysql", "native_user", "native_pwd", __mysql_sandbox_port1, {"enable-cleartext-plugin": "maybe"}), "enable-cleartext-plugin")

#@<> the command line: --enable-cleartext-plugin {__have_plugins}
testutil.call_mysqlsh([f"mysql://clear_user:clear_pwd@localhost:{__mysql_sandbox_port1}", "--sql", "-e", "SELECT concat('logged in as ', current_user())"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS(k_not_asked_for("mysql_clear_password"))
WIPE_OUTPUT()
testutil.call_mysqlsh([f"mysql://clear_user:clear_pwd@localhost:{__mysql_sandbox_port1}", "--enable-cleartext-plugin", "--sql", "-e", "SELECT concat('logged in as ', current_user())"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS("logged in as clear_user@%")
WIPE_OUTPUT()

#@<> cleanup
testutil.destroy_sandbox(__mysql_sandbox_port1)
testutil.destroy_sandbox(__mysql_sandbox_port2)
