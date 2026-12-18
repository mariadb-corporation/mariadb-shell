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

#include <string>

#include "mysqlshdk/libs/utils/shell_naming.h"
#include "mysqlshdk/libs/utils/utils_file.h"
#include "mysqlshdk/libs/utils/utils_path.h"
#include "mysqlshdk/libs/utils/utils_string.h"
#include "unittest/gtest_clean.h"

#ifdef MARIADB_BUILD

extern "C" char *get_charsets_dir(char *buf);

namespace testing {

TEST(Shell_init, mysys_reads_the_shells_own_charsets_dir) {
  // global_init() points mysys at the shell's installation, not at SHAREDIR
  // of the MariaDB build it links (/usr/local/mysql/share), where another
  // program's Index.xml would be read: MySQL's names id 33 "UTF8" and made
  // mysys warn about replacing utf8mb3.
  char buffer[1024];
  // it returns the end of what it wrote to the buffer
  get_charsets_dir(buffer);
  const std::string dir = buffer;

  auto base = shcore::get_mysqlx_home_path();
  if (base.empty()) base = shcore::get_binary_folder();
  const auto expected = shcore::path::join_path(
      base, "share", shcore::k_shell_install_dir_name, "charsets");

  EXPECT_TRUE(shcore::str_beginswith(dir, expected)) << dir;
  EXPECT_FALSE(shcore::str_beginswith(dir, "/usr/local/mysql")) << dir;
}

}  // namespace testing

#endif  // MARIADB_BUILD
