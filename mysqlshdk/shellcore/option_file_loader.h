/*
 * Copyright (c) 2026, MariaDB plc.
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; version 2 of the License.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1335 USA
 */

#ifndef MYSQLSHDK_SHELLCORE_OPTION_FILE_LOADER_H_
#define MYSQLSHDK_SHELLCORE_OPTION_FILE_LOADER_H_

#include <optional>
#include <string>
#include <unordered_set>
#include <vector>

#include "mysqlshdk/include/shellcore/shell_options.h"

namespace mysqlsh {

/**
 * Reads the option files for Shell_options: puts the options they set in the
 * given groups in front of the command line, as my_load_defaults() does, and
 * tells which of them the shell's own groups set.
 *
 * It hides how the client libraries differ there. MySQL's my_load_defaults()
 * allocates on a MEM_ROOT and ends the options with a separator. MariaDB's
 * allocates a buffer of its own, has no separator, and prints --print-defaults
 * without masking the password, so this does that itself. MariaDB's also does
 * not read the login file (.mylogin.cnf), nor take --login-path and
 * --no-login-paths, so this does that too, with MySQL's rules.
 */
class Option_file_loader {
 public:
  /// Where load() put the options.
  struct Bounds {
    /// One past the last option from the files. The slot is expendable: a
    /// separator on MySQL, the first command-line argument on MariaDB, or the
    /// argv terminator.
    int defaults_end;
    /// The first command-line argument.
    int first_arg;
  };

  /**
   * @param groups the groups to read, ending with nullptr
   * @param shell_groups the shell's own groups among them, ending with nullptr
   */
  Option_file_loader(std::vector<const char *> groups,
                     std::vector<const char *> shell_groups);

  Option_file_loader(const Option_file_loader &) = delete;
  Option_file_loader(Option_file_loader &&) = delete;
  Option_file_loader &operator=(const Option_file_loader &) = delete;
  Option_file_loader &operator=(Option_file_loader &&) = delete;

  ~Option_file_loader();

  /**
   * Puts the options the files set into argv, after argv[0] and in front of
   * the command line, their names spelled with '-' for '_' (ssl_ca is
   * ssl-ca): the option files' ones, then the login file's. Prints them and
   * exits for --print-defaults.
   *
   * A connect-timeout from a client group is in seconds, as for the mysql and
   * mariadb clients, and is given to the shell in milliseconds.
   *
   * On MySQL, argv is allocated on alloc; on MariaDB, it is valid while this
   * object lives.
   *
   * @throws std::runtime_error if the files cannot be read
   */
  Bounds load(int *argc, char ***argv, MEM_ROOT *alloc);

  /**
   * The names ("--name" or "--loose-name") of the options the shell's groups
   * set, and in the login file the --login-path group too. Reads the option
   * files again the first time, so call it only when needed.
   */
  const std::unordered_set<std::string> &shell_group_option_names();

 private:
  std::vector<const char *> m_groups;
  std::vector<const char *> m_shell_groups;

  // The command line as received, so that reading the files again picks the
  // same ones (--no-defaults, --defaults-file, ...).
  std::vector<char *> m_original_argv;

  // The options the shell's groups set in the option files, read again from
  // them the first time, as "--name[=value]".
  const std::vector<std::string> &shell_group_options();

  // Turns the seconds of a connect-timeout that a client group sets into the
  // shell's milliseconds, among the option files' options at argv[1 .. end-1].
  void connect_timeout_to_milliseconds(char **argv, int end);

  std::optional<std::vector<std::string>> m_shell_group_options;
  std::optional<std::unordered_set<std::string>> m_shell_group_option_names;

  // The connect-timeout option that replaces a client group's one in argv.
  std::string m_connect_timeout_option;

#ifdef MARIADB_BUILD
  // What the command line says about the login file.
  struct Login_file_args {
    std::optional<std::string> login_path;
    bool no_login_paths = false;
  };

  // The options the login file sets, which my_load_defaults() reads in the
  // MySQL build. Adds the names of those the shell's groups and the
  // --login-path one set to m_login_file_shell_group_option_names.
  std::vector<std::string> read_login_file();

  // Puts the login file's options into argv right after the option files'
  // ones, the first n. Returns the new end of the defaults.
  int insert_login_file_options(int *argc, char ***argv, int n);

  // argv buffer allocated by my_load_defaults(); released with free_defaults().
  char **m_defaults_argv = nullptr;

  // The command line without --login-path and --no-login-paths, which
  // MariaDB's my_load_defaults() does not know.
  std::vector<char *> m_command_line;
  Login_file_args m_login_file_args;

  // The options the login file sets, and argv with them.
  std::vector<std::string> m_login_file_options;
  std::vector<char *> m_login_file_argv;
  std::unordered_set<std::string> m_login_file_shell_group_option_names;
#endif
};

}  // namespace mysqlsh

#endif  // MYSQLSHDK_SHELLCORE_OPTION_FILE_LOADER_H_
