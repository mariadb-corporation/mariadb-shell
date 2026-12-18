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

/*
 * Copyright (c) 2018, 2026 Oracle and/or its affiliates.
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

#include "shellcore/shell_init.h"

#include "shellcore/interrupt_handler.h"

#include <curl/curl.h>
#include <mysql.h>
#include <openssl/opensslv.h>
#include <stdlib.h>
#include <stdexcept>
#include <string>

#include "mysqlshdk/libs/ssh/ssh_manager.h"
#include "mysqlshdk/libs/utils/shell_naming.h"
#include "mysqlshdk/libs/utils/utils_file.h"
#include "mysqlshdk/libs/utils/utils_general.h"
#include "mysqlshdk/libs/utils/utils_path.h"

#ifdef MARIADB_BUILD
#include <cstdlib>
// my_init() initializes the server mysys library (libmysys) that the shell
// links for my_load_defaults()/my_stat()/charset functions. Its error state
// lives in thread-local storage that must be set up before first use;
// libmariadb's mysql_library_init() does not initialize the server mysys lib.
extern "C" char my_init(void);
extern "C" void my_end(int infoflag);
extern "C" const char *charsets_dir;

namespace {
bool g_mysys_ended = false;
// Tears down mysys exactly once. Registered via atexit() right after my_init()
// so that on every exit path (including early exits such as --version that
// bypass global_end()) it runs before mysys' own safemalloc atexit handler
// (sf_terminate), which would otherwise crash resolving the leak backtrace.
void mariadb_mysys_end() {
  if (!g_mysys_ended) {
    g_mysys_ended = true;
    my_end(0);
  }
}

/**
 * Points mysys at the shell's own charsets directory.
 *
 * mysys adds the definitions in <charsets_dir>/Index.xml to its compiled-in
 * character sets on the first lookup. The compiled-in default is SHAREDIR of
 * the MariaDB build the shell links, /usr/local/mysql/share/charsets, which
 * belongs to whatever is installed there: with MySQL's, mysys warned that
 * "Charset id '33' csname 'UTF8'" tries to replace utf8mb3. The shell ships
 * no such file, and every character set is compiled in (WITH_EXTRA_CHARSETS
 * =all), so mysys then uses its own definitions alone, as it does wherever
 * /usr/local/mysql doesn't exist. The mariadb client reads its own
 * installation's directory the same way.
 */
void set_mysys_charsets_dir() {
  static const std::string dir = [] {
    auto base = shcore::get_mysqlx_home_path();
    if (base.empty()) base = shcore::get_binary_folder();
    return shcore::path::join_path(base, "share",
                                   shcore::k_shell_install_dir_name,
                                   "charsets");
  }();
  charsets_dir = dir.c_str();
}
}  // namespace
#endif

namespace mysqlsh {

namespace {

void init_openssl_modules() {
#ifdef BUNDLE_OPENSSL_MODULES
  constexpr auto k_env_var = "OPENSSL_MODULES";

  // don't override path set by the user
  if (!::getenv(k_env_var)) {
    shcore::setenv(
        k_env_var,
        shcore::path::join_path(shcore::get_library_folder(), "ossl-modules"));
  }
#endif
}

void append_python_warning_filter(const char *filter) {
  constexpr auto k_env_var = "PYTHONWARNINGS";

  if (const auto current = ::getenv(k_env_var); current && *current) {
    shcore::setenv(k_env_var, std::string{current} + "," + filter);
  } else {
    shcore::setenv(k_env_var, filter);
  }
}

}  // namespace

void thread_init() { mysql_thread_init(); }

void thread_end() { mysql_thread_end(); }

void global_init() {
#ifdef MARIADB_BUILD
  // Must run before any libmysys call (e.g. my_load_defaults while parsing
  // command-line/my.cnf options).
  my_init();
  std::atexit(mariadb_mysys_end);
  set_mysys_charsets_dir();
#endif
  mysql_library_init(0, nullptr, nullptr);

  thread_init();

  srand(time(0));
  curl_global_init(CURL_GLOBAL_ALL);
  init_openssl_modules();

  append_python_warning_filter("ignore::FutureWarning:urllib3.poolmanager");

#if OPENSSL_VERSION_NUMBER < 0x30000000L /* 3.0.x */
  // disable Python's cryptography warning regarding OpenSSL < 3.0
  append_python_warning_filter(
      "ignore::UserWarning:cryptography.hazmat.backends.openssl.backend");
#endif
}

void global_end() {
  // Every thread which registered itself with mysys has to be gone before
  // my_end() below: it waits five seconds for them all and then reports
  // "Error in my_thread_global_end(): N threads didn't exit". The interrupt
  // helper thread is the one that lives this long - it is spawned through
  // spawn_scoped_thread(), so it holds a registration for as long as it runs -
  // and by now the shell it serves has already been destroyed.
  if (const auto interrupt = shcore::current_interrupt(true)) {
    interrupt->stop_background_thread();
  }

  // The same goes for the SSH tunnel threads. Python is destroyed after this,
  // so a session it still holds may release its tunnel later, which stopping
  // the threads (rather than destroying the manager) allows.
  if (const auto ssh_manager = mysqlshdk::ssh::current_ssh_manager(true)) {
    ssh_manager->stop_threads();
  }

  thread_end();
  mysql_library_end();
#ifdef MARIADB_BUILD
  // Pair the my_init() done in global_init(); releases libmysys global state.
  // (Idempotent; also registered via atexit for early-exit paths.)
  mariadb_mysys_end();
#endif
}

Mysql_thread::Mysql_thread() {
  if (mysql_thread_init()) {
    throw std::runtime_error(
        "Cannot allocate specific memory for the MySQL thread.");
  }
}

Mysql_thread::~Mysql_thread() { mysql_thread_end(); }

}  // namespace mysqlsh
