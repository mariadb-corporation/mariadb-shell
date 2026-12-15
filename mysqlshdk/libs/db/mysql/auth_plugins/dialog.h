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

#ifndef MYSQLSHDK_LIBS_DB_MYSQL_AUTH_PLUGINS_DIALOG_H_
#define MYSQLSHDK_LIBS_DB_MYSQL_AUTH_PLUGINS_DIALOG_H_

#include <mysql.h>

namespace mysqlshdk {
namespace db {
namespace mysql {
namespace dialog {

/**
 * Registers the shell's own "dialog" client authentication plugin (PAM), in
 * place of the one Connector/C would load from its plugin directory. Must run
 * before any connection loads that one: Connector/C keeps one plugin per name
 * for the whole process.
 */
void register_plugin(MYSQL *conn);

}  // namespace dialog
}  // namespace mysql
}  // namespace db
}  // namespace mysqlshdk

#endif  // MYSQLSHDK_LIBS_DB_MYSQL_AUTH_PLUGINS_DIALOG_H_
