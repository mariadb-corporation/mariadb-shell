/*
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
 * along with this program; if not, write to the Free Software Foundation, Inc.,
 * 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA
 */

#include "mysqlshdk/libs/db/mysql/auth_plugins/dialog.h"

// Connector/C's plugin headers expect its internal ma_global.h first:
// - on Windows, for HANDLE (windows.h) and ssize_t, which it defines this way;
// - for ma_compress.h, which client_plugin.h includes but an install does not
//   ship and C++ cannot compile. Only its ma_compress_ctx type is used there,
//   by pointer, in the compression plugin declaration this file does not use.
#ifdef _WIN32
#include <windows.h>
#ifdef _MSC_VER
typedef SSIZE_T ssize_t;
#endif
#endif
#define __ma_compress_h__
typedef struct st_shell_ma_compress_ctx ma_compress_ctx;
#include <mysql/client_plugin.h>
#undef __ma_compress_h__
#include <mysql/plugin_auth.h>

#include <cstring>
#include <string>

#include "mysqlshdk/include/shellcore/console.h"
#include "mysqlshdk/libs/utils/logger.h"
#include "mysqlshdk/libs/utils/utils_string.h"

namespace mysqlshdk {
namespace db {
namespace mysql {
namespace dialog {

namespace {

// The dialog protocol, as MariaDB's PAM plugin speaks it: each server packet
// is a question whose first byte gives its type, (2 << 1) for a password
// (not echoed) and (1 << 1) for an ordinary one, with the lowest bit set on
// the last question; the client answers each with a NUL-terminated string.
// A first byte of 0 or 254 is a protocol packet instead (the server is done,
// or switches to another plugin).
constexpr unsigned char k_password_question = 2;
constexpr unsigned char k_last_question = 1;

bool ask(const std::string &question, bool password, std::string *answer) {
  const auto console = mysqlsh::current_console(true);
  if (!console) return false;

  const auto attribs = shcore::make_dict("auth", shcore::Value("dialog"));
  const auto result =
      password ? console->prompt_password(question, answer, nullptr, "", {},
                                          attribs)
               : console->prompt(question, answer, nullptr,
                                 shcore::prompt::Prompt_type::TEXT, "", {},
                                 "", attribs);
  return result == shcore::Prompt_result::Ok;
}

int authenticate(MYSQL_PLUGIN_VIO *vio, MYSQL *mysql) {
  unsigned char type = 0;
  bool first = true;

  do {
    unsigned char *packet = nullptr;
    const int length = vio->read_packet(vio, &packet);
    if (length < 0) return CR_ERROR;

    std::string reply;
    const char *answer = nullptr;

    if (length > 0) {
      type = packet[0];
      if (type == 0 || type == 254) return CR_OK_HANDSHAKE_COMPLETE;

      const bool password = (type >> 1) == k_password_question;

      // The first password question takes the password given, as Connector/C's
      // own dialog plugin does; every other question is asked.
      if (password && first && mysql->passwd && mysql->passwd[0]) {
        answer = mysql->passwd;
      } else {
        const auto question = shcore::str_rstrip(
            std::string(reinterpret_cast<const char *>(packet) + 1,
                        static_cast<size_t>(length) - 1),
            std::string(" \r\n\t\0", 5));
        if (!ask(question, password, &reply)) return CR_ERROR;
        answer = reply.c_str();
      }
    } else {
      // After mysql_change_user() the client speaks first.
      answer = mysql->passwd;
    }

    const bool failed =
        !answer || vio->write_packet(vio,
                                     reinterpret_cast<const unsigned char *>(
                                         answer),
                                     static_cast<int>(strlen(answer) + 1));
    shcore::clear_buffer(reply);
    if (failed) return CR_ERROR;

    first = false;
  } while ((type & k_last_question) == 0);

  return CR_OK;
}

st_mysql_client_plugin_AUTHENTICATION dialog_plugin = {
    MYSQL_CLIENT_AUTHENTICATION_PLUGIN,
    MYSQL_CLIENT_AUTHENTICATION_PLUGIN_INTERFACE_VERSION,
    "dialog",
    "MariaDB Shell",
    "Dialog client authentication through the shell console",
    {1, 0, 0},
    "GPL",
    nullptr,  // mysql_api
    nullptr,  // init
    nullptr,  // deinit
    nullptr,  // options
    authenticate,
    nullptr};  // hash_password_bin: dialog sends the password itself

}  // namespace

void register_plugin(MYSQL *conn) {
  const auto plugin = mysql_client_register_plugin(
      conn, reinterpret_cast<st_mysql_client_plugin *>(&dialog_plugin));

  if (!plugin) {
    log_warning("Could not register the dialog authentication plugin: %s",
                mysql_error(conn));
  } else if (plugin !=
             reinterpret_cast<st_mysql_client_plugin *>(&dialog_plugin)) {
    log_warning(
        "Connector/C's dialog authentication plugin was loaded first: PAM "
        "questions after the password are asked on the terminal");
  }
}

}  // namespace dialog
}  // namespace mysql
}  // namespace db
}  // namespace mysqlshdk
