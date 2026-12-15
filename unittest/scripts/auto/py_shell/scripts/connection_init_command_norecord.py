# -----------------------------------------------------------------------------
# init-command: an SQL statement the client library runs after connecting, and
# again after a reconnection (MYSQL_INIT_COMMAND), as with the mariadb and mysql
# clients' --init-command. A connection option, so it works in URIs and
# dictionaries as well as on the command line and in option files.

from urllib.parse import quote

def init_value(s):
    return s.run_sql("SELECT @init_value").fetch_one()[0]

def init_uri(statement):
    return f"{__mysqluripwd}?init-command={quote(statement, safe='')}"

#@<> in a URI
s = shell.open_session(init_uri("SET @init_value = 42"))
EXPECT_EQ(42, init_value(s))
s.close()

#@<> in a connection dictionary
s = shell.open_session({"uri": __mysqluripwd, "init-command": "SET @init_value = 43"})
EXPECT_EQ(43, init_value(s))
s.close()

#@<> it survives a URI round trip
EXPECT_EQ("SET @init_value = 42", shell.parse_uri(init_uri("SET @init_value = 42"))["init-command"])

#@<> run again after a reconnection
shell.connect(init_uri("SET @init_value = 44"))
EXPECT_EQ(44, init_value(session))
session.run_sql("SET @init_value = 0")
shell.reconnect()
EXPECT_EQ(44, init_value(session))
session.close()

#@<> a statement that fails fails the connection
EXPECT_THROWS(lambda: shell.open_session(init_uri("SET @@no_such_variable = 1")), "no_such_variable")

#@<> on the command line
testutil.call_mysqlsh([__mysqluripwd, "--init-command=SET @init_value = 45", "--sql", "-e", "SELECT concat('init value: ', @init_value)"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS("init value: 45")
WIPE_OUTPUT()

#@<> in an option file
testutil.create_file("init_command.cnf", "[client]\ninit-command=SET @init_value = 46\n")
testutil.call_mysqlsh(["--defaults-file=init_command.cnf", __mysqluripwd, "--sql", "-e", "SELECT concat('init value: ', @init_value)"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
testutil.rmfile("init_command.cnf")
EXPECT_STDOUT_NOT_CONTAINS("unknown option")
EXPECT_STDOUT_NOT_CONTAINS("were ignored")
EXPECT_STDOUT_CONTAINS("init value: 46")
WIPE_OUTPUT()
