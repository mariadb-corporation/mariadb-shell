/* Copyright (c) 2017, 2025, Oracle and/or its affiliates.
   Copyright (c) 2026, MariaDB plc.

 This program is free software; you can redistribute it and/or modify
 it under the terms of the GNU General Public License, version 2.0,
 as published by the Free Software Foundation.

 This program is designed to work with certain software (including
 but not limited to OpenSSL) that is licensed under separate terms,
 as designated in a particular file or component or in included license
 documentation.  The authors of MySQL hereby grant you an additional
 permission to link the program and your derivative works with the
 separately licensed software that they have either included with
 the program or referenced in the documentation.

 This program is distributed in the hope that it will be useful,  but
 WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See
 the GNU General Public License, version 2.0, for more details.

 You should have received a copy of the GNU General Public License
 along with this program; if not, write to the Free Software Foundation, Inc.,
 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA */

#include <string>
#include "mysqlshdk/libs/db/mysql/session.h"
#include "mysqlshdk/libs/utils/utils_file.h"
#include "mysqlshdk/libs/utils/utils_general.h"
#include "mysqlshdk/libs/utils/utils_path.h"
#include "unittest/test_utils/command_line_test.h"

#ifndef MAX_PATH
const int MAX_PATH = 4096;
#endif

extern mysqlshdk::utils::Version g_target_server_version;

namespace tests {

TEST_F(Command_line_test, bug24912358) {
// Tests with X Protocol Session
#ifdef HAVE_X_PROTOCOL
  {
    std::string uri = "--uri=" + _uri;
    execute({_mysqlsh, uri.c_str(), "--sql", "-e", "select -127 << 1.1", NULL});
    MY_EXPECT_MULTILINE_OUTPUT(
        "select -127 << 1.1",
        multiline({"-127 << 1.1", "18446744073709551362"}), _output);
  }

  {
    std::string uri = "--uri=" + _uri;
    execute(
        {_mysqlsh, uri.c_str(), "--sql", "-e", "select -127 << -1.1", NULL});
    MY_EXPECT_MULTILINE_OUTPUT("select -127 << 1.1",
                               multiline({"-127 << -1.1", "0"}), _output);
  }
#endif

  // Tests with Classic Session
  {
    std::string uri = "--uri=" + _mysql_uri;
    execute({_mysqlsh, uri.c_str(), "--sql", "-e", "select -127 << 1.1", NULL});
    MY_EXPECT_MULTILINE_OUTPUT(
        "select -127 << 1.1",
        multiline({"-127 << 1.1", "18446744073709551362"}), _output);
  }

  {
    std::string uri = "--uri=" + _mysql_uri;
    execute(
        {_mysqlsh, uri.c_str(), "--sql", "-e", "select -127 << -1.1", NULL});
    MY_EXPECT_MULTILINE_OUTPUT("select -127 << 1.1",
                               multiline({"-127 << -1.1", "0"}), _output);
  }
}

TEST_F(Command_line_test, bug24905066) {
  // Tests URI formatting using classic protocol
  {
#ifdef _WIN32
    execute({_mysqlsh, "--mysql", "-i", "--uri",
             "root:@\\\\.\\(d:\\path\\to\\whatever\\socket.sock)", NULL});

    MY_EXPECT_CMD_OUTPUT_CONTAINS(
        "Creating a Classic session to "
        "'root@\\\\.\\d%3A%5Cpath%5Cto%5Cwhatever%5Csocket.sock'");
#else   // !_WIN32
    execute({_mysqlsh, "--mysql", "-i", "--uri",
             "root:@(/path/to/whatever/socket.sock)", NULL});

    MY_EXPECT_CMD_OUTPUT_CONTAINS(
        "Creating a Classic session to "
        "'root@/path%2Fto%2Fwhatever%2Fsocket.sock'");
#endif  // !_WIN32
  }

#ifdef HAVE_X_PROTOCOL
#ifndef _WIN32
  // Tests URI formatting using X protocol
  {
    execute({_mysqlsh, "--mysqlx", "-i", "--uri",
             "root:@(/path/to/whatever/socket.sock)", "-e", "1", NULL});

    MY_EXPECT_CMD_OUTPUT_CONTAINS(
        "Creating an X protocol session to "
        "'root@/path%2Fto%2Fwhatever%2Fsocket.sock'");
  }
#endif  // !_WIN32
#endif  // HAVE_X_PROTOCOL

  // Tests the connection fails if invalid schema is provided on classic session
  {
    std::string uri = _mysql_uri + "/some_unexisting_schema";

    execute({_mysqlsh, "--mysql", "-i", "--uri", uri.c_str(), NULL});

    MY_EXPECT_CMD_OUTPUT_CONTAINS(
        "MySQL Error 1049 (42000): Unknown database "
        "'some_unexisting_schema'");
  }

#ifdef HAVE_X_PROTOCOL
  // Tests the connection fails if invalid schema is provided on x session
  {
    std::string uri = _uri + "/some_unexisting_schema";

    execute(
        {_mysqlsh, "--mysqlx", "-i", "--uri", uri.c_str(), "-e", "1", NULL});

    MY_EXPECT_CMD_OUTPUT_CONTAINS("Unknown database 'some_unexisting_schema'");
  }
#endif  // HAVE_X_PROTOCOL
}

TEST_F(Command_line_test, bug24967838) {
  // Check if processor is available
  ASSERT_NE(system(NULL), 0);

  // Tests that if error happens when executing script, return code should be
  // different then 0
  {
    char cmd[MAX_PATH];
    std::snprintf(cmd, MAX_PATH,
#ifdef _WIN32
                  "echo no error | %s --uri=%s --sql --database=mysql "
                  "2> nul",
#else
                  "echo \"no error\" | %s --uri=%s --sql --database=mysql "
                  "2> /dev/null",
#endif
                  _mysqlsh, _mysql_uri.c_str());

    EXPECT_NE(system(cmd), 0);
  }

  // Test that 0 (130 on Windows) is returned of successful run of the command
  {
    char cmd[MAX_PATH];
    std::snprintf(cmd, MAX_PATH,
#ifdef _WIN32
                  "echo DROP TABLE IF EXISTS test; | %s --uri=%s "
#else
                  "echo \"DROP TABLE IF EXISTS test;\" | %s --uri=%s "
#endif
                  "--sql --database=mysql",
                  _mysqlsh, _mysql_uri.c_str());

    EXPECT_EQ(system(cmd), 0);
  }
}

TEST_F(Command_line_test, Bug25974014) {
  // Check if processor is available
  ASSERT_NE(system(NULL), 0);

  char buf[MAX_PATH];
  char cmd[MAX_PATH];
  std::string out;
  FILE *fp;

#ifdef HAVE_X_PROTOCOL
  // X session
  std::snprintf(cmd, MAX_PATH,
#ifdef _WIN32
                "echo kill CONNECTION_ID(); use mysql; | %s --uri=%s --sql "
                "--interactive 2> nul",
#else
                "echo \"kill CONNECTION_ID(); use mysql;\" | %s --uri=%s "
                "--sql --interactive 2> /dev/null",
#endif
                _mysqlsh, _uri.c_str());

#ifdef _WIN32
  fp = _popen(cmd, "r");
#else
  fp = popen(cmd, "r");
#endif
  ASSERT_NE(nullptr, fp);
  while (fgets(buf, sizeof(buf) - 1, fp) != NULL) {
    out.append(buf);
  }
  EXPECT_NE(std::string::npos, out.find("Attempting to reconnect"));
#endif  // HAVE_X_PROTOCOL

  // Classic session
  out.clear();
  std::snprintf(
      cmd, MAX_PATH,
// The statement is sent twice because with MariaDB would raise an unexpected
// error on the first one without even attempting the execution.
#ifdef _WIN32
      "echo kill CONNECTION_ID(); use mysql; use mysql; | %s --uri=%s --sql "
      "--interactive 2> nul",
#else
      "echo \"kill CONNECTION_ID(); use mysql; use mysql;\" | %s "
      "--uri=%s "
      "--sql --interactive 2> /dev/null",
#endif
      _mysqlsh, _mysql_uri.c_str());

#ifdef _WIN32
  fp = _popen(cmd, "r");
#else
  fp = popen(cmd, "r");
#endif
  ASSERT_NE(nullptr, fp);
  while (fgets(buf, sizeof(buf) - 1, fp) != NULL) {
    out.append(buf);
  }
  EXPECT_NE(std::string::npos, out.find("Attempting to reconnect"));
}

#ifdef HAVE_X_PROTOCOL
TEST_F(Command_line_test, Bug25105307) {
  execute({_mysqlsh, _uri.c_str(), "--sql", "-e",
           "kill CONNECTION_ID(); use mysql;", NULL});

  MY_EXPECT_CMD_OUTPUT_CONTAINS("interrupted");
  MY_EXPECT_CMD_OUTPUT_NOT_CONTAINS("Attempting to reconnect");
}
#endif  // HAVE_X_PROTOCOL

TEST_F(Command_line_test, retain_schema_after_reconnect) {
  // Check if processor is available
  ASSERT_NE(system(NULL), 0);

  char cmd[MAX_PATH];
  std::snprintf(cmd, MAX_PATH,

// The statement is sent twice because with MariaDB would raise an unexpected
// error on the first one without even attempting the execution.
#ifdef _WIN32
                "echo kill CONNECTION_ID(); show tables; show tables;| %s "
                "--uri=%s/mysql --sql "
                "--interactive 2> nul",
#else
                "echo \"use mysql;\nkill CONNECTION_ID(); show tables; show "
                "tables;\" | %s --uri=%s "
                "--sql --interactive 2> /dev/null",
#endif
                _mysqlsh, _mysql_uri.c_str());

#ifdef _WIN32
  FILE *fp = _popen(cmd, "r");
#else
  FILE *fp = popen(cmd, "r");
#endif
  ASSERT_NE(nullptr, fp);
  char buf[MAX_PATH];
  /* Read the output a line at a time - output it. */
  std::string out;
  while (fgets(buf, sizeof(buf) - 1, fp) != NULL) {
    out.append(buf);
  }
  EXPECT_NE(std::string::npos, out.find("Attempting to reconnect"));
  EXPECT_NE(std::string::npos, out.find("/mysql'.."));
}

TEST_F(Command_line_test, duplicate_not_connected_error) {
  // executing multiple statements while not connected should print
  // Not Connected just once, not once for each statement
  execute({_mysqlsh, "--sql", "-e", "select 1; select 2; select 3;", NULL});

  EXPECT_EQ("Not connected.\n", _output);
}

TEST_F(Command_line_test, bug25653170) {
  // Executing scripts with incomplete SQL silently fails
  int rc = execute(
      {_mysqlsh, _mysql_uri.c_str(), "--sql", "-e", "select 1 /*", NULL});
  EXPECT_EQ(1, rc);
  auto error = shcore::str_format(
      "You have an error in your SQL syntax; check the "
      "manual that corresponds to your %s server version for the right syntax "
      "to use near '/*' at line 1",
      _server_vendor == mysqlshdk::db::ServerVendor::MySQL ? "MySQL"
                                                           : "MariaDB");
  MY_EXPECT_CMD_OUTPUT_CONTAINS(error.c_str());
}

#ifdef HAVE_JS
TEST_F(Command_line_test, bug28814112_js) {
  // SEG-FAULT WHEN CALLING SHELL.SETCURRENTSCHEMA() WITHOUT AN ACTIVE SHELL
  // SESSION
  int rc = execute(
      {_mysqlsh, "--js", "-e", "shell.setCurrentSchema('mysql')", NULL});
  EXPECT_EQ(1, rc);
  MY_EXPECT_CMD_OUTPUT_CONTAINS(
      "An open session is required to perform this "
      "operation. "
      "(RuntimeError)");
}
#else
TEST_F(Command_line_test, bug28814112_py) {
  // SEG-FAULT WHEN CALLING SHELL.SETCURRENTSCHEMA() WITHOUT AN ACTIVE SHELL
  // SESSION
  int rc = execute({_mysqlsh, "-e", "shell.set_current_schema('mysql')", NULL});
  EXPECT_EQ(1, rc);
  // Python reports the missing session as "Not connected." on every build; the
  // JS variant above gets the "An open session is required..." message
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Not connected.");
}
#endif

TEST_F(Command_line_test, batch_ansi_quotes) {
  // Check if processor is available
  ASSERT_NE(system(NULL), 0);
  char cmd[MAX_PATH];
  std::snprintf(
      cmd, MAX_PATH,
#ifdef _WIN32
      R"(echo set sql_mode = 'ANSI_QUOTES'; select "\"";select version();#";)"
#else
      R"(echo "set sql_mode = 'ANSI_QUOTES'; select \"\\\"\";select version();#\"")"
#endif
      " | %s --uri=%s --sql 2>&1",
      _mysqlsh, _mysql_uri.c_str());

#ifdef _WIN32
  FILE *fp = _popen(cmd, "r");
#else
  FILE *fp = popen(cmd, "r");
#endif
  ASSERT_NE(nullptr, fp);
  char buf[MAX_PATH];
  /* Read the output a line at a time - output it. */
  std::string out;
  while (fgets(buf, sizeof(buf) - 1, fp) != NULL) {
    out.append(buf);
  }
  EXPECT_NE(std::string::npos,
            out.find(R"(Unknown column '\";select version();#')"));
}

TEST_F(Command_line_test, user_before_uri) {
  // Bug#35020175 -u/--user And --password Options Are Ignored When Specified
  // Before Uri
  mysqlshdk::db::Connection_options options;
  options.set_host(_host);
  options.set_port(std::stoi(_mysql_port));
  options.set_user(_user);
  options.set_password(_pwd);

  auto session = mysqlshdk::db::mysql::Session::create();
  session->connect(options);
  session->execute("drop user if exists testuser1@'%'");
  session->execute("drop user if exists testuser2@'%'");
  session->execute("create user testuser1@'%' identified by 'pass1'");
  session->execute("create user testuser2@'%' identified by 'pass2'");

  // -uuser mysql://localhost should become user@localhost
  // mysql://localhost -uuser should become user@localhost
  // -uuser mysql://localhost -utestuser2 should become testuser2@localhost
  // -uuser mysql://testuser2@localhost should become testuser2@localhost
  // mysql://user@localhost -utestuser2 should become testuser2@localhost

  {
    std::string uri = shcore::str_format("mysql://testuser1:pass1@localhost:%s",
                                         _mysql_port.c_str());
    execute({_mysqlsh, uri.c_str(), "--sql", "-e",
             "select concat('test1=', current_user())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS("test1=testuser1@%");
  }
  {
    std::string uri = shcore::str_format("mysql://testuser1@localhost:%s",
                                         _mysql_port.c_str());
    execute({_mysqlsh, uri.c_str(), "-ppass1", "--sql", "-e",
             "select concat('test2=', current_user())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS("test2=testuser1@%");
  }
  {
    std::string uri =
        shcore::str_format("mysql://localhost:%s", _mysql_port.c_str());
    execute({_mysqlsh, "-utestuser1", "-ppass1", uri.c_str(), "--sql", "-e",
             "select concat('test3=', current_user())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS("test3=testuser1@%");
  }
  {
    std::string uri =
        shcore::str_format("mysql://localhost:%s", _mysql_port.c_str());
    execute({_mysqlsh, "-utestuser1", uri.c_str(), "-ppass1", "--sql", "-e",
             "select concat('test4=', current_user())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS("test4=testuser1@%");
  }
  {
    std::string uri =
        shcore::str_format("mysql://localhost:%s", _mysql_port.c_str());
    execute({_mysqlsh, uri.c_str(), "-ppass1", "-utestuser1", "--sql", "-e",
             "select concat('test5=', current_user())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS("test5=testuser1@%");
  }
  {
    std::string uri =
        shcore::str_format("mysql://localhost:%s", _mysql_port.c_str());
    execute({_mysqlsh, "-ppass1", uri.c_str(), "-utestuser1", "--sql", "-e",
             "select concat('test6=', current_user())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS("test6=testuser1@%");
  }
  {
    std::string uri =
        shcore::str_format("mysql://localhost:%s", _mysql_port.c_str());
    execute({_mysqlsh, "-utestuser1", "-ppass1", uri.c_str(), "-utestuser2",
             "-ppass2", "--sql", "-e",
             "select concat('test7=', current_user())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS("test7=testuser2@%");
  }
  {
    std::string uri = shcore::str_format("mysql://testuser2:pass2@localhost:%s",
                                         _mysql_port.c_str());
    execute({_mysqlsh, "-utestuser1", "-ppass1", uri.c_str(), "--sql", "-e",
             "select concat('test8=', current_user())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS("test8=testuser2@%");
  }
  {
    std::string uri = shcore::str_format("mysql://testuser1@localhost:%s",
                                         _mysql_port.c_str());
    execute({_mysqlsh, uri.c_str(), "-utestuser2", "-ppass2", "--sql", "-e",
             "select concat('test9=', current_user())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS("test9=testuser2@%");
  }

  session->execute("drop user testuser1@'%'");
  session->execute("drop user testuser2@'%'");
}

#ifdef HAVE_JS
TEST_F(Command_line_test, socket_and_port) {
  // Bug#35023480	shell cannot connect if both port and socket file/named
  // path specified

  mysqlshdk::db::Connection_options options;
  options.set_host(_host);
  options.set_port(std::stoi(_mysql_port));
  options.set_user(_user);
  options.set_password(_pwd);

  auto session = mysqlshdk::db::mysql::Session::create();
  session->connect(options);
  session->execute("drop user if exists testuser1@'%'");
  session->execute("create user testuser1@'%' identified by 'pass1'");

  std::string port_ = "-P" + _mysql_port;
  const char *port = port_.c_str();

  std::string socket_ = "-S" + _mysql_socket;
  const char *socket = socket_.c_str();

  const char *user = "-utestuser1";
  const char *pwd = "-ppass1";

#ifdef _WIN32
#define CONNECT_TO_SOCKET_MESSAGE "Named pipe: "
#define CONNECT_TO_DOT_HOST_MESSAGE CONNECT_TO_SOCKET_MESSAGE
#else
#define CONNECT_TO_SOCKET_MESSAGE "Localhost via UNIX socket"
#define CONNECT_TO_DOT_HOST_MESSAGE \
  "MySQL Error 2005 (HY000): Unknown MySQL server host '.'"
#endif

#ifdef _WIN32
  // just a plain successful connect to make caching_sha2_password work
  {
    execute({_mysqlsh, user, pwd, port, "--js", "-e", "print(shell.status())",
             NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS("localhost via TCP/IP");
  }
#endif

  {
    execute({_mysqlsh, user, pwd, "-h.", port, "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS(CONNECT_TO_DOT_HOST_MESSAGE);
  }
  {
    execute({_mysqlsh, user, pwd, socket, "-h.", "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS(CONNECT_TO_DOT_HOST_MESSAGE);
  }
  {
    execute({_mysqlsh, user, pwd, port, "-h.", "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS(CONNECT_TO_DOT_HOST_MESSAGE);
  }
  {
    execute({_mysqlsh, user, pwd, socket, port, "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS("localhost via TCP/IP");
  }
  {
    execute({_mysqlsh, user, pwd, port, socket, "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS(CONNECT_TO_SOCKET_MESSAGE);
  }
  {
    execute({_mysqlsh, user, pwd, "-h.", socket, port, "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS(CONNECT_TO_DOT_HOST_MESSAGE);
  }
  {
    execute({_mysqlsh, user, pwd, socket, "-h.", port, "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS(CONNECT_TO_DOT_HOST_MESSAGE);
  }
  {
    execute({_mysqlsh, user, pwd, socket, port, "-h.", "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS(CONNECT_TO_DOT_HOST_MESSAGE);
  }
  {
    execute({_mysqlsh, user, pwd, "-h.", port, socket, "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS(CONNECT_TO_DOT_HOST_MESSAGE);
  }
  {
    execute({_mysqlsh, user, pwd, port, "-h.", socket, "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS(CONNECT_TO_DOT_HOST_MESSAGE);
  }
  {
    execute({_mysqlsh, user, pwd, port, socket, "-h.", "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS(CONNECT_TO_DOT_HOST_MESSAGE);
  }
  {
    execute({_mysqlsh, user, pwd, "-hlocalhost", socket, port, "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS("localhost via TCP/IP");
  }
  {
    execute({_mysqlsh, user, pwd, socket, "-hlocalhost", port, "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS("localhost via TCP/IP");
  }
  {
    execute({_mysqlsh, user, pwd, socket, port, "-hlocalhost", "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS("localhost via TCP/IP");
  }
#ifndef _WIN32
  // using -hlocalhost and -S connects to a socket only in case of non-Windows
  {
    execute({_mysqlsh, user, pwd, "-hlocalhost", port, socket, "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS(CONNECT_TO_SOCKET_MESSAGE);
  }
  {
    execute({_mysqlsh, user, pwd, port, "-hlocalhost", socket, "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS(CONNECT_TO_SOCKET_MESSAGE);
  }
  {
    execute({_mysqlsh, user, pwd, port, socket, "-hlocalhost", "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_CONTAINS(CONNECT_TO_SOCKET_MESSAGE);
  }
#endif

#undef CONNECT_TO_SOCKET_MESSAGE
#undef CONNECT_TO_DOT_HOST_MESSAGE
#undef CONNECT_TO_DEFAULT_PIPE_MESSAGE

  session->execute("drop user testuser1@'%'");
}

TEST_F(Command_line_test, empty_socket) {
  // mysqlsh -uroot -S   was producing:
  // ERROR: Failed to retrieve the password: Invalid URL: Invalid address
  {
    execute({_mysqlsh, "-uroot", "-S", "--nw", "--js", "-e",
             "print(shell.status())", NULL});
    MY_EXPECT_CMD_OUTPUT_NOT_CONTAINS("ERROR");
  }
}

TEST_F(Command_line_test, default_is_xproto_via_tcp) {
  mysqlshdk::db::Connection_options options;
  options.set_host(_host);
  options.set_port(std::stoi(_mysql_port));
  options.set_user(_user);
  options.set_password(_pwd);

  auto session = mysqlshdk::db::mysql::Session::create();
  session->connect(options);
  session->execute("drop user if exists testuser1@'%'");
  session->execute("create user testuser1@'%' identified by 'pass1'");

  // connection to localhost with all defaults is xprotocol through TCP/IP
  {
    execute({_mysqlsh, "-utestuser1", "-ppass1", "--js", "-e",
             "print(shell.status())", NULL},
            nullptr, nullptr,
            {"MYSQL_TCP_PORT=", "MYSQL_UNIX_PORT=", "MYSQLX_UNIX_PORT=",
             "MYSQLX_SOCKET="});
    // either succeeds connecting to xport or fails because server is in a
    // different port
    MY_EXPECT_CMD_OUTPUT_CONTAINS_ONE_OF("localhost via TCP/IP",
                                         "Can't connect to MySQL server on");
    MY_EXPECT_CMD_OUTPUT_CONTAINS_ONE_OF("X protocol",
                                         "Can't connect to MySQL server on");
  }
  {
    execute({_mysqlsh, "-utestuser1", "-hlocalhost", "-ppass1", "--js", "-e",
             "print(shell.status())", NULL},
            nullptr, nullptr,
            {"MYSQL_TCP_PORT=", "MYSQL_UNIX_PORT=", "MYSQLX_UNIX_PORT=",
             "MYSQLX_SOCKET="});
    MY_EXPECT_CMD_OUTPUT_CONTAINS_ONE_OF("localhost via TCP/IP",
                                         "Can't connect to MySQL server on");
    MY_EXPECT_CMD_OUTPUT_CONTAINS_ONE_OF("X protocol",
                                         "Can't connect to MySQL server on");
  }

#ifndef _WIN32
  // -S forces socket connections - test should either succeed and connect via
  // socket or fail because of socket not found
  {
    execute({_mysqlsh, "-utestuser1", "-ppass1", "-S", "--js", "-e",
             "print(shell.status())", NULL},
            nullptr, nullptr,
            {"MYSQL_TCP_PORT=", "MYSQL_UNIX_PORT=", "MYSQLX_UNIX_PORT=",
             "MYSQLX_SOCKET="});
    MY_EXPECT_CMD_OUTPUT_CONTAINS_ONE_OF(
        "UNIX socket", "Can't connect to local MySQL server through socket");
    MY_EXPECT_CMD_OUTPUT_CONTAINS_ONE_OF(
        "X protocol", "Can't connect to local MySQL server through socket");
  }
  {
    execute({_mysqlsh, "-utestuser1", "-hlocalhost", "-ppass1", "-S", "--js",
             "-e", "print(shell.status())", NULL},
            nullptr, nullptr,
            {"MYSQL_TCP_PORT=", "MYSQL_UNIX_PORT=", "MYSQLX_SOCKET="});
    MY_EXPECT_CMD_OUTPUT_CONTAINS_ONE_OF(
        "UNIX socket", "Can't connect to local MySQL server through socket");
    MY_EXPECT_CMD_OUTPUT_CONTAINS_ONE_OF(
        "X protocol", "Can't connect to local MySQL server through socket");
  }
#endif
  session->execute("drop user if exists testuser1@'%'");
}
#endif  // HAVE_JS

TEST_F(Command_line_test, bug35751281_tcp_override_socket) {
  // socket, then TCP host => TCP
  execute({_mysqlsh, "-S/tmp/broken", "-uroot", "-h127.0.0.1", "-pbla",
           "--verbose", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Connecting to the server at: root@");
  MY_EXPECT_CMD_OUTPUT_NOT_CONTAINS("broken");

  // socket, then TCP host, then localhost => socket
  execute({_mysqlsh, "-S/tmp/broken", "-uroot", "-h127.0.0.1",
#ifdef _WIN32
           "-h.",
#else
           "-hlocalhost",
#endif
           "-pbla", "--verbose", nullptr});
#ifdef _WIN32
  {
    // A named pipe URI shows its scheme: mariadb:// unless the harness runs
    // against a MySQL server (MARIADB_SHELL_DEFAULT_SCHEME in test_main.cc).
#ifdef MARIADB_BUILD
    const char *scheme = getenv("MARIADB_SHELL_DEFAULT_SCHEME");
    const std::string expected =
        scheme && std::string_view{scheme} == "mysql" ? "mysql" : "mariadb";
#else
    const std::string expected = "mysql";
#endif
    MY_EXPECT_CMD_OUTPUT_CONTAINS("Connecting to the server at: " + expected +
                                  "://root@");
  }
#else
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Connecting to the server at: root@");
#endif
  MY_EXPECT_CMD_OUTPUT_CONTAINS("broken");

  // TCP host, then socket => TCP
  execute({_mysqlsh, "-uroot", "-h127.0.0.1", "-S/tmp/broken", "-pbla",
           "--verbose", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Connecting to the server at: root@127.0.0.1");
  MY_EXPECT_CMD_OUTPUT_NOT_CONTAINS("broken");

  std::string port = "-P" + _mysql_port;

  // socket, then TCP port => TCP
  execute({_mysqlsh, "-S/tmp/broken", "-uroot", port.c_str(), "-pbla",
           "--verbose", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Connecting to the server at: root@localhost:");
  MY_EXPECT_CMD_OUTPUT_NOT_CONTAINS("broken");
  MY_EXPECT_CMD_OUTPUT_CONTAINS(_mysql_port);

  // socket, then TCP port, then localhost => TCP
  execute({_mysqlsh, "-S/tmp/broken", "-uroot", port.c_str(), "-hlocalhost",
           "-pbla", "--verbose", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Connecting to the server at: root@");
  MY_EXPECT_CMD_OUTPUT_NOT_CONTAINS("broken");
  MY_EXPECT_CMD_OUTPUT_CONTAINS(_mysql_port);

  // socket, then TCP port, then localhost, then TCP address => TCP
  execute({_mysqlsh, "-S/tmp/broken", "-uroot", port.c_str(), "-hlocalhost",
           "-h127.0.0.1", "-pbla", "--verbose", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Connecting to the server at: root@");
  MY_EXPECT_CMD_OUTPUT_NOT_CONTAINS("broken");
  MY_EXPECT_CMD_OUTPUT_CONTAINS(_mysql_port);
}

TEST_F(Command_line_test, bug35751281_tcp_override_socket_uri) {
#ifdef _WIN32
#define SOCKET_HOST "."
#define SOCKET_MSG "amed pipe"
#else
#define SOCKET_HOST "localhost"
#define SOCKET_MSG "Localhost via UNIX socket"
#endif

  // The Shell does not honor MYSQL_PWD, so when the account has a password it
  // must be given on the command line. It must NOT be handed over through
  // execute()'s password argument: that argument makes execute() attach a
  // pseudo terminal to the child and block until a password prompt shows up,
  // and since the password is supplied up front the Shell never prompts, so the
  // test would hang there (on macOS read_from_terminal() waits with no
  // timeout). --no-password is kept for password-less accounts, both to
  // preserve the original behavior and to avoid the "password on the command
  // line" warning on every call.
  const char *env_password = getenv("MYSQL_PWD");
  const std::string password_arg =
      env_password && *env_password
          ? std::string("--password=").append(env_password)
          : std::string("--no-password");
  const char *password = password_arg.c_str();

#ifdef HAVE_X_PROTOCOL
  // only run if server listening for mysqlx connections on default port
  // (can't override with an environment var)
  if (_port == "33060") {
    // root@localhost -> TCP (mysqlx)
    execute({_mysqlsh, "root@localhost", "--interactive", password, "-e", "\\s",
             nullptr});
    MY_EXPECT_CMD_OUTPUT_CONTAINS("X protocol");
    MY_EXPECT_CMD_OUTPUT_CONTAINS("localhost via TCP/IP");

    // root@127.0.0.1 -> TCP (mysqlx)
    execute({_mysqlsh, "root@127.0.0.1", "--interactive", password, "-e", "\\s",
             nullptr});
    MY_EXPECT_CMD_OUTPUT_CONTAINS("X protocol");
    MY_EXPECT_CMD_OUTPUT_CONTAINS("127.0.0.1 via TCP/IP");
  }
#endif

  // root@localhost:3306 -> TCP
  execute({_mysqlsh, ("root@localhost:" + _mysql_port).c_str(), "--interactive",
           password, "-e", "\\s", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Classic ");
  MY_EXPECT_CMD_OUTPUT_CONTAINS("localhost via TCP/IP");

  // root@127.0.0.1:3306 -> TCP
  execute({_mysqlsh, ("root@127.0.0.1:" + _mysql_port).c_str(), "--interactive",
           password, "-e", "\\s", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Classic ");
  MY_EXPECT_CMD_OUTPUT_CONTAINS("127.0.0.1 via TCP/IP");

  // --mysql root@localhost -> socket
  execute({_mysqlsh, "--mysql", "root@" SOCKET_HOST, "--interactive", password,
           "-e", "\\s", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Classic ");
  MY_EXPECT_CMD_OUTPUT_CONTAINS(SOCKET_MSG);

  // --mysql root@127.0.0.1 -> TCP
  execute({_mysqlsh, "--mysql", "root@127.0.0.1", "--interactive", password,
           "-e", "\\s", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Classic ");
  MY_EXPECT_CMD_OUTPUT_CONTAINS("127.0.0.1 via TCP/IP");

  // --mysql root@localhost:3306 -> TCP
  execute({_mysqlsh, "--mysql", ("root@localhost:" + _mysql_port).c_str(),
           "--interactive", password, "-e", "\\s", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Classic ");
  MY_EXPECT_CMD_OUTPUT_CONTAINS("localhost via TCP/IP");

  // --mysql root@127.0.0.1:3306 -> TCP
  execute({_mysqlsh, "--mysql", ("root@127.0.0.1:" + _mysql_port).c_str(),
           "--interactive", password, "-e", "\\s", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Classic ");
  MY_EXPECT_CMD_OUTPUT_CONTAINS("127.0.0.1 via TCP/IP");

  // root@localhost --mysql -> socket
  execute({_mysqlsh, "root@" SOCKET_HOST, "--mysql", "--interactive", password,
           "-e", "\\s", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Classic ");
  MY_EXPECT_CMD_OUTPUT_CONTAINS(SOCKET_MSG);

  // root@127.0.0.1 --mysql -> TCP
  execute({_mysqlsh, "root@127.0.0.1", "--mysql", "--interactive", password,
           "-e", "\\s", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Classic ");
  MY_EXPECT_CMD_OUTPUT_CONTAINS("127.0.0.1 via TCP/IP");

  // root@localhost:3306 --mysql -> TCP
  execute({_mysqlsh, ("root@localhost:" + _mysql_port).c_str(), "--mysql",
           "--interactive", password, "-e", "\\s", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Classic ");
  MY_EXPECT_CMD_OUTPUT_CONTAINS("localhost via TCP/IP");

  // root@127.0.0.1:3306 --mysql -> TCP
  execute({_mysqlsh, ("root@127.0.0.1:" + _mysql_port).c_str(), "--mysql",
           "--interactive", password, "-e", "\\s", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Classic ");
  MY_EXPECT_CMD_OUTPUT_CONTAINS("127.0.0.1 via TCP/IP");

  // mysql://root@localhost -> socket
  execute({_mysqlsh, "mysql://root@" SOCKET_HOST, "--interactive", password,
           "-e", "\\s", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Classic ");
  MY_EXPECT_CMD_OUTPUT_CONTAINS(SOCKET_MSG);

  // mysql://root@127.0.0.1 -> TCP
  execute({_mysqlsh, "mysql://root@127.0.0.1", "--interactive", password, "-e",
           "\\s", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Classic ");
  MY_EXPECT_CMD_OUTPUT_CONTAINS("127.0.0.1 via TCP/IP");

  // mysql://root@localhost:3306 -> TCP
  execute({_mysqlsh, ("mysql://root@localhost:" + _mysql_port).c_str(),
           "--interactive", password, "-e", "\\s", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Classic ");
  MY_EXPECT_CMD_OUTPUT_CONTAINS("localhost via TCP/IP");

  // mysql://root@127.0.0.1:3306 -> TCP
  execute({_mysqlsh, ("mysql://root@127.0.0.1:" + _mysql_port).c_str(),
           "--interactive", password, "-e", "\\s", nullptr});
  MY_EXPECT_CMD_OUTPUT_CONTAINS("Classic ");
  MY_EXPECT_CMD_OUTPUT_CONTAINS("127.0.0.1 via TCP/IP");
}

TEST_F(Command_line_test, sys_exit_ends_the_shell_with_its_code) {
  // the shell ends through its own cleanup, not inside the printing of a
  // Python error, which left the interrupt thread to my_end()
  int rc = execute(
      {_mysqlsh, "--py", "-e", "import sys; print('before'); sys.exit(3)",
       NULL});
  EXPECT_EQ(3, rc);
  MY_EXPECT_CMD_OUTPUT_CONTAINS("before");
  MY_EXPECT_CMD_OUTPUT_NOT_CONTAINS("threads didn't exit");

  // anything but an int is written, and is 1
  rc = execute(
      {_mysqlsh, "--py", "-e", "import sys; sys.exit('bye now')", NULL});
  EXPECT_EQ(1, rc);
  MY_EXPECT_CMD_OUTPUT_CONTAINS("bye now");

  rc = execute({_mysqlsh, "--py", "-e", "exit()", NULL});
  EXPECT_EQ(0, rc);

  const auto dir =
      shcore::path::join_path(shcore::get_user_config_path(), "sys_exit");
  shcore::create_directory(dir);
  shcore::Scoped_callback cleanup([&dir]() { shcore::remove_directory(dir); });

  // a startup script's sys.exit() ends the shell before what the command
  // line asks for
  shcore::create_file(shcore::path::join_path(dir, "mariadb-shellrc.py"),
                      "import sys\nsys.exit(8)\n");
  rc = execute({_mysqlsh, "--py", "-e", "print('not run')", NULL}, nullptr,
               nullptr, {"MARIADB_SHELL_USER_CONFIG_HOME=" + dir});
  EXPECT_EQ(8, rc);
  MY_EXPECT_CMD_OUTPUT_NOT_CONTAINS("not run");
}

TEST_F(Command_line_test, background_tasks_are_waited_for_at_exit) {
  // a script ends with one of the shell's own background tasks still running:
  // the shell waits for it, writing its messages, and ends once it did
  int rc = execute(
      {_mysqlsh, "--py", "-e",
       "from mysqlsh import task_manager as tm; "
       "tm.create('sandbox', 'deploy', 'Deploy 3311').start(lambda t: "
       "(t.message('step one'), t.sleep(0.2), t.message('step two')))",
       NULL});

  EXPECT_EQ(0, rc);
  MY_EXPECT_CMD_OUTPUT_CONTAINS(
      "Waiting for 1 background task(s) to end: Deploy 3311.");
  MY_EXPECT_CMD_OUTPUT_CONTAINS("step one");
  MY_EXPECT_CMD_OUTPUT_CONTAINS("step two");

  // a sys.exit() ends the script the same way, and the shell with its code
  rc = execute(
      {_mysqlsh, "--py", "-e",
       "import sys; from mysqlsh import task_manager as tm; "
       "tm.create('sandbox', 'deploy', 'Deploy 3312').start(lambda t: "
       "(t.sleep(0.2), t.message('step two'))); sys.exit(3)",
       NULL});

  EXPECT_EQ(3, rc);
  MY_EXPECT_CMD_OUTPUT_CONTAINS(
      "Waiting for 1 background task(s) to end: Deploy 3312.");
  MY_EXPECT_CMD_OUTPUT_CONTAINS("step two");

  // -i only changes how a script's lines are processed: it is still a
  // script, and is waited for
  rc = execute(
      {_mysqlsh, "--py", "-i", "-e",
       "from mysqlsh import task_manager as tm; "
       "tm.create('sandbox', 'deploy', 'Deploy 3313').start(lambda t: "
       "(t.sleep(0.2), t.message('step three')))",
       NULL});

  EXPECT_EQ(0, rc);
  MY_EXPECT_CMD_OUTPUT_CONTAINS(
      "Waiting for 1 background task(s) to end: Deploy 3313.");
  MY_EXPECT_CMD_OUTPUT_CONTAINS("step three");
  MY_EXPECT_CMD_OUTPUT_NOT_CONTAINS("still running stop with the shell");
}

}  // namespace tests
