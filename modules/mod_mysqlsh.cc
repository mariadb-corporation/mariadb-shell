/*
 * Copyright (c) 2020, 2025, Oracle and/or its affiliates.
 * Copyright (c) 2026, MariaDB plc.
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License, version 2.0,
 * as published by the Free Software Foundation.
 *
 * This program is designed to work with certain software (including
 * but not limited to OpenSSL) that is licensed under separate terms,
 * as designated in a particular file or component or in included license
 * documentation.  The authors of MySQL hereby grant you an additional
 * permission to link the program and your derivative works with the
 * separately licensed software that they have either included with
 * the program or referenced in the documentation.
 *
 * This program is distributed in the hope that it will be useful,  but
 * WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See
 * the GNU General Public License, version 2.0, for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA
 */
#include "modules/mod_mysqlsh.h"
#include "modules/mod_utils.h"
#include "mysqlshdk/include/shellcore/base_session.h"
#include "mysqlshdk/include/shellcore/utils_help.h"

namespace mysqlsh {

REGISTER_HELP_MODULE(mysqlsh, shellapi);
REGISTER_HELP(MYSQLSH_BRIEF,
              "Functions for scripts and plugins: SSH sessions to other hosts, "
              "and setup for threads.");
REGISTER_HELP(MYSQLSH_DETAIL,
              "This module is not a global object: import it first, with "
              "import mysqlsh in Python.");
REGISTER_HELP(MYSQLSH_DETAIL1,
              "<<<openSshSession>>>() opens an SSH session that runs commands "
              "on a host and copies files to and from it over SFTP.");
REGISTER_HELP(MYSQLSH_DETAIL2,
              "<<<threadInit>>>() and <<<threadEnd>>>() go around the work of "
              "a thread that a script starts, if that thread opens database "
              "sessions.");

REGISTER_MODULE(Mysqlsh, mysqlsh) {
#ifdef HAVE_ADMIN_API
  // connectDba returns a Dba (AdminAPI) object, not available for MariaDB.
  expose("connectDba", &Mysqlsh::connect_dba, "connectionData");
#endif
  expose("threadInit", &Mysqlsh::thread_init);
  expose("threadEnd", &Mysqlsh::thread_end);
  expose("openSshSession", &Mysqlsh::open_ssh_session, "options");
}

// We need to hide this from doxygen to avoid warnings
#if !defined(DOXYGEN_JS) && !defined(DOXYGEN_PY)
shcore::Value Mysqlsh::get_member(const std::string &) const { return {}; }
#endif

#ifdef HAVE_ADMIN_API
REGISTER_HELP_FUNCTION(connectDba, mysqlsh);
REGISTER_HELP_FUNCTION_TEXT(MYSQLSH_CONNECTDBA, R"*(
Creates a new Dba object for the given target server.

@param connectionData Connection data for the target MySQL server.

@returns A new instance of the Dba object.
)*");

/**
 * $(MYSQLSH_CONNECTDBA_BRIEF)
 *
 * $(MYSQLSH_CONNECTDBA)
 */
#if DOXYGEN_JS
Dba Mysqlsh::connectDba(ConnectionData connectionData) {}
#elif DOXYGEN_PY
Dba Mysqlsh::connect_dba(ConnectionData connectionData) {}
#else
std::shared_ptr<dba::Dba> Mysqlsh::connect_dba(
    const mysqlshdk::db::Connection_options &connection_options) {
  auto session = establish_session(connection_options, false);

  return std::make_shared<dba::Dba>(ShellBaseSession::wrap_session(session));
}
#endif
#endif  // HAVE_ADMIN_API

REGISTER_HELP_FUNCTION(threadInit, mysqlsh);
REGISTER_HELP_FUNCTION_TEXT(MYSQLSH_THREADINIT, R"*(
Prepares the current thread for opening database sessions.

A thread that a script starts calls <<<threadInit>>>() before it opens a
database session, and <<<threadEnd>>>() when it is done with them.
)*");

/**
 * $(MYSQLSH_THREADINIT_BRIEF)
 *
 * $(MYSQLSH_THREADINIT)
 */
#if DOXYGEN_JS
Undefined Mysqlsh::threadInit() {}
#elif DOXYGEN_PY
None Mysqlsh::thread_init() {}
#else
void Mysqlsh::thread_init() { mysqlsh::thread_init(); }
#endif

REGISTER_HELP_FUNCTION(threadEnd, mysqlsh);
REGISTER_HELP_FUNCTION_TEXT(MYSQLSH_THREADEND, R"*(
Cleans up what <<<threadInit>>>() set up for the current thread.

A thread that a script starts calls <<<threadInit>>>() before it opens a
database session, and <<<threadEnd>>>() when it is done with them.
)*");

/**
 * $(MYSQLSH_THREADEND_BRIEF)
 *
 * $(MYSQLSH_THREADEND)
 */
#if DOXYGEN_JS
Undefined Mysqlsh::threadEnd() {}
#elif DOXYGEN_PY
None Mysqlsh::thread_end() {}
#else
void Mysqlsh::thread_end() { mysqlsh::thread_end(); }
#endif

REGISTER_HELP_FUNCTION(openSshSession, mysqlsh);
REGISTER_HELP_FUNCTION_TEXT(MYSQLSH_OPENSSHSESSION, R"*(
Opens an SSH session for running commands and copying files on a host.

@param options Dictionary with the host and how to log in.

@returns An SshSession.

Nothing is read from ~/.ssh/config or ~/.ssh/known_hosts, and nothing is
ever prompted for on the terminal: secrets come from the options, from
functions given in them, or from the secret store. Secrets are never logged.

The session's commands, run() and start(), need a POSIX host, such as
Linux, macOS or BSD: on a Windows host they do not run.

The options are:

@li <b>host</b>: string (required) - "host", "host:port" or "[v6]:port".
@li <b>port</b>: integer - default 22.
@li <b>user</b>: string - default: the local user name.
@li <b>keyFile</b>: string - the private key. Without it, the keys of the
ssh-agent are used (if SSH_AUTH_SOCK is set). On Windows that needs an agent
listening on the Unix socket SSH_AUTH_SOCK names: the OpenSSH agent that
comes with Windows is not reached.
@li <b>passphrase</b>: string or function() returning a string or None -
the key's passphrase, asked for only if the key needs one.
@li <b>passphraseSecretUrl</b>: string - where the secret store keeps the
passphrase. Default: "file:/<keyFile>", where the shell's SSH tunnels keep
it.
@li <b>password</b>: string or function() returning a string or None - for
password and keyboard-interactive logins, tried after the key or agent.
@li <b>passwordSecretUrl</b>: string - where the secret store keeps the
password.
@li <b>hostKey</b>: string - the expected host key, "SHA256:<base64>" as
OpenSSH prints it; any other key fails with error 54603.
@li <b>acceptNewHostKey</b>: bool - with no hostKey, accept the server's
key; read it from the session's hostKey to store it. One of hostKey and
acceptNewHostKey is required.
@li <b>jump</b>: dictionary - one bastion to connect through, with the
options host, port, user, keyFile, passphrase, passphraseSecretUrl,
password, passwordSecretUrl, hostKey and acceptNewHostKey. Its errors
carry the same codes, with messages naming the bastion.
@li <b>connectTimeout</b>: float - seconds for connecting and the
handshake. Default: 10. A host with several addresses (IPv6 and IPv4) has
them tried in turn, each with an equal share of the time left.
@li <b>ioTimeout</b>: float - seconds for any single protocol round trip
(opening a channel, logging in, an SFTP request); a transfer that makes no
progress for this long fails with error 54601. It never ends a command that
is just quiet. Default: 60.
@li <b>connectAttempts</b>: integer - attempts when the host is unreachable
or times out. Default: 1.
@li <b>retryDelay</b>: float - seconds between attempts. Default: 2.
@li <b>keepaliveInterval</b>: float - seconds of quiet before a keepalive is
sent; with TCP keepalive, a dead peer then shows as error 54604. 0 turns
it off. Default: 30.
@li <b>onStatus</b>: function(state, detail) - told what the connect is
doing: "connecting", "retrying", "verifying_host_key", "authenticating",
"connected"; for the bastion the same, prefixed "bastion_".

Errors carry these codes: 54600 unreachable, 54601 timeout, 54602
authentication failed, 54603 host key mismatch, 54604 connection lost, 54605
command timeout, 54606 session closed, 54607 file exists, 54608 file not
found, 54609 permission denied, 54610 other SFTP error, 54611 cancelled.
)*");

/**
 * $(MYSQLSH_OPENSSHSESSION_BRIEF)
 *
 * $(MYSQLSH_OPENSSHSESSION)
 */
#if DOXYGEN_JS
SshSession Mysqlsh::openSshSession(Dictionary options) {}
#elif DOXYGEN_PY
SshSession Mysqlsh::open_ssh_session(dict options) {}
#else
std::shared_ptr<SshSession> Mysqlsh::open_ssh_session(
    const shcore::Dictionary_t &options) {
  return SshSession::open(options);
}
#endif

}  // namespace mysqlsh
