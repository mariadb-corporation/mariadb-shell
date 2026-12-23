/*
  Copyright (c) 2026, MariaDB plc.

  This program is free software; you can redistribute it and/or modify
  it under the terms of the GNU General Public License as published by
  the Free Software Foundation; version 2 of the License.

  This program is distributed in the hope that it will be useful,
  but WITHOUT ANY WARRANTY; without even the implied warranty of
  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
  GNU General Public License for more details.

  You should have received a copy of the GNU General Public License
  along with this program; if not, write to the Free Software
  Foundation, Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1335 USA
*/

#ifndef MYSQLSHDK_LIBS_SSH_SSH_ERRORS_H_
#define MYSQLSHDK_LIBS_SSH_SSH_ERRORS_H_

// Errors of the remote command and file access over SSH (Ssh_remote_session,
// mysqlsh.openSshSession()). Scripts tell them apart by their code.

#define SHERR_SSH_MIN 54600

// The host could not be reached: name resolution, TCP connect, or the SSH
// handshake failed.
#define SHERR_SSH_UNREACHABLE 54600
// Connecting, or waiting on the server, took longer than the timeout.
#define SHERR_SSH_TIMEOUT 54601
// The server refused the key or the agent's keys, or the key could not be
// loaded (wrong or missing passphrase).
#define SHERR_SSH_AUTH_FAILED 54602
// The server's host key is not the one expected.
#define SHERR_SSH_HOST_KEY_MISMATCH 54603
// The connection broke after it was established.
#define SHERR_SSH_CONNECTION_LOST 54604
// The command did not finish within its timeout.
#define SHERR_SSH_COMMAND_TIMEOUT 54605
// The session was closed, or is being closed by another thread.
#define SHERR_SSH_SESSION_CLOSED 54606
// An exclusive create found the file already there.
#define SHERR_SSH_FILE_EXISTS 54607
// The remote file or directory does not exist.
#define SHERR_SSH_FILE_NOT_FOUND 54608
// The server denied access to the remote file or directory.
#define SHERR_SSH_PERMISSION_DENIED 54609
// Any other SFTP failure.
#define SHERR_SSH_SFTP_ERROR 54610
// The operation was cancelled.
#define SHERR_SSH_CANCELLED 54611

#define SHERR_SSH_MAX 54699

#endif  // MYSQLSHDK_LIBS_SSH_SSH_ERRORS_H_
