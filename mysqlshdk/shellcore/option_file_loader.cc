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

#include "mysqlshdk/shellcore/option_file_loader.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <optional>
#include <stdexcept>
#include <string>
#include <string_view>
#include <utility>

#if defined(MARIADB_BUILD) && !defined(_WIN32)
#include <sys/stat.h>
#endif

#ifdef MARIADB_BUILD
// MariaDB's my_global.h pulls in my_dbug.h before my_bool is defined; include
// mysql.h first (it provides `typedef char my_bool;`).
#include <mysql.h>
#endif
#include <my_alloc.h>

#ifdef MARIADB_BUILD
#include <my_global.h>
#endif

#include <my_default.h>

#ifdef MARIADB_BUILD
#include "mysql-secret-store/login-path/login_file.h"
#include "mysqlshdk/libs/utils/utils_file.h"
#include "mysqlshdk/libs/utils/utils_string.h"
#endif

namespace mysqlsh {

namespace {

// Option files may spell option names with '_' for '-' (e.g. ssl_ca);
// normalizes the name part of "--name[=value]" in place.
void normalize_option_name(char *arg) {
  for (; *arg != '\0' && *arg != '='; ++arg) {
    if (*arg == '_') *arg = '-';
  }
}

#ifdef MARIADB_BUILD
// MariaDB's my_load_defaults() puts the option-file options right after
// argv[0] and reuses the original pointers for the command-line args it keeps,
// while the injected ones are freshly allocated: the first original pointer
// ends them.
int end_of_defaults(char **argv, int argc,
                    const std::unordered_set<char *> &original_args) {
  int i = 1;
  while (i < argc && !original_args.count(argv[i])) ++i;
  return i;
}

// The names (as "--name") of the given options, as normalize_option_name()
// spells them.
void add_option_names(const std::vector<std::string> &options,
                      std::unordered_set<std::string> *names) {
  for (auto option : options) {
    normalize_option_name(option.data());
    names->emplace(option.substr(0, option.find('=')));
  }
}
#else
// MySQL's my_load_defaults() ends the option-file options with a separator.
constexpr const char *k_defaults_args_separator = "----args-separator----";

int end_of_defaults(char **argv, int argc) {
  int i = 1;
  while (i < argc && strcmp(argv[i], k_defaults_args_separator) != 0) ++i;
  return i;
}
#endif

// The value of a connect-timeout option, "--[loose-]connect-timeout=<value>",
// as normalize_option_name() spells it.
std::optional<std::string_view> connect_timeout_value(std::string_view arg) {
  for (const std::string_view prefix :
       {"--connect-timeout=", "--loose-connect-timeout="}) {
    if (arg.substr(0, prefix.length()) == prefix)
      return arg.substr(prefix.length());
  }
  return std::nullopt;
}

}  // namespace

Option_file_loader::Option_file_loader(std::vector<const char *> groups,
                                       std::vector<const char *> shell_groups)
    : m_groups(std::move(groups)), m_shell_groups(std::move(shell_groups)) {}

Option_file_loader::~Option_file_loader() {
#ifdef MARIADB_BUILD
  // otherwise mysys' debug safemalloc reports the buffer as a leak at exit
  if (m_defaults_argv) free_defaults(m_defaults_argv);

  // the login file's options may hold a password
  for (auto &option : m_login_file_options) shcore::clear_buffer(option);
#endif
}

Option_file_loader::Bounds Option_file_loader::load(int *argc, char ***argv,
                                                    MEM_ROOT *alloc) {
#ifdef MARIADB_BUILD
  // MySQL's mysys takes --login-path= and --no-login-paths among the leading
  // options which control the option files (get_defaults_options()), MariaDB's
  // knows neither: they are removed, with MySQL's rules. They count only
  // within that leading run (--no-defaults first, then --defaults-file=,
  // --defaults-extra-file=, --defaults-group-suffix=, each once), and once: a
  // second one, or the other one, ends the run. Removing them matters for
  // my_load_defaults() too, which would stop at them and leave a later
  // --defaults-file= unconsumed.
  m_command_line.assign(*argv, *argv + *argc);
  {
    bool defaults_file = false;
    bool defaults_extra_file = false;
    bool defaults_group_suffix = false;
    auto &args = m_login_file_args;

    auto it = m_command_line.begin() + 1;
    if (it != m_command_line.end() && std::strcmp(*it, "--no-defaults") == 0)
      ++it;

    while (it != m_command_line.end()) {
      const std::string_view arg{*it};
      const bool login_file_arg_allowed =
          !args.login_path && !args.no_login_paths;

      if (!defaults_file && shcore::str_beginswith(arg, "--defaults-file=")) {
        defaults_file = true;
      } else if (!defaults_extra_file &&
                 shcore::str_beginswith(arg, "--defaults-extra-file=")) {
        defaults_extra_file = true;
      } else if (!defaults_group_suffix &&
                 shcore::str_beginswith(arg, "--defaults-group-suffix=")) {
        defaults_group_suffix = true;
      } else if (login_file_arg_allowed &&
                 shcore::str_beginswith(arg, "--no-login-paths")) {
        args.no_login_paths = true;
        it = m_command_line.erase(it);
        continue;
      } else if (constexpr std::string_view prefix = "--login-path=";
                 login_file_arg_allowed &&
                 shcore::str_beginswith(arg, prefix)) {
        args.login_path = arg.substr(prefix.length());
        it = m_command_line.erase(it);
        continue;
      } else {
        break;
      }

      ++it;
    }
  }
  *argc = static_cast<int>(m_command_line.size());
  m_command_line.push_back(nullptr);
  *argv = m_command_line.data();
#endif

  m_original_argv.assign(*argv, *argv + *argc);
  const char **groups = m_groups.data();

  // Normalizes the names of the options from the files, at argv[1 .. end-1].
  const auto normalize = [&](int end) {
    for (int i = 1; i < end; ++i) normalize_option_name((*argv)[i]);
  };

#ifdef MARIADB_BUILD
  // MariaDB's my_load_defaults() takes no MEM_ROOT and has no MySQL-style
  // "----args-separator----" mechanism (no my_getopt_use_args_separator). It
  // prepends the config-file options between argv[0] and the surviving
  // command-line args (see mysys/my_default.c), reusing the original arg
  // pointers verbatim for the args it keeps.
  (void)alloc;

  // Handle --print-defaults ourselves. MariaDB's my_load_defaults() would print
  // the resolved options on its own, but in clear text (exposing passwords) and
  // followed by a bogus "Could not read my.cnf files" error, because it returns
  // 4 for --print-defaults which the generic check below treats as a failure.
  // MySQL's mysys instead masks any --password* value and exit(0)s (see
  // mysys/my_default.cc). To match MySQL we strip --print-defaults from the
  // argv handed to my_load_defaults() (so it does not print the unmasked list),
  // build the option list normally, and print it here with the password masked.
  bool want_print_defaults = false;
  std::vector<char *> pd_args;
  pd_args.reserve(*argc + 1);
  for (int i = 0; i < *argc; ++i) {
    if (i > 0 && !want_print_defaults &&
        std::strcmp((*argv)[i], "--print-defaults") == 0) {
      want_print_defaults = true;  // drop it from the list below
      continue;
    }
    pd_args.push_back((*argv)[i]);
  }

  if (want_print_defaults) {
    pd_args.push_back(nullptr);
    char **pd_argv = pd_args.data();
    int pd_argc = static_cast<int>(pd_args.size()) - 1;
    if (my_load_defaults("my", groups, &pd_argc, &pd_argv, nullptr)) {
      throw std::runtime_error("Could not read my.cnf files");
    }
    char **const pd_defaults_argv = pd_argv;
    insert_login_file_options(
        &pd_argc, &pd_argv,
        end_of_defaults(pd_argv, pd_argc,
                        {m_original_argv.begin() + 1, m_original_argv.end()}));
    std::printf("%s would have been started with the following arguments:\n",
                pd_argv[0]);
    for (int i = 1; i < pd_argc; ++i) {
      // Mask like MySQL's mysys: any option whose name starts with --password.
      if (std::strncmp(pd_argv[i], "--password", 10) == 0)
        std::printf("%s ", "--password=*****");
      else
        std::printf("%s ", pd_argv[i]);
    }
    std::puts("");
    free_defaults(pd_defaults_argv);
    std::exit(0);  // mirrors MySQL's mysys --print-defaults behavior
  }

  // my_load_defaults() also *consumes* leading defaults-control options
  // (--no-defaults, --defaults-file, --defaults-extra-file,
  // --defaults-group-suffix) off the command line, so the growth of argc is
  // (#config opts inserted - #cmdline opts consumed) and can NOT be used to
  // locate the config/cmdline boundary; end_of_defaults() finds it by pointer
  // identity instead (see the memcpy in mysys/my_default.c).
  const std::unordered_set<char *> original_cmdline_args(
      m_original_argv.begin() + 1, m_original_argv.end());

  const int load_rc = my_load_defaults("my", groups, argc, argv, nullptr);

  // my_load_defaults() replaces *argv with a freshly allocated buffer only when
  // it succeeds (returns 0) or when --print-defaults was given (returns 4). On
  // its error returns (1 = an explicit --defaults-file was missing, 2 = fatal)
  // *argv is left pointing at the caller's original argv and must NOT be handed
  // to free_defaults(). Record the base for the two allocating cases FIRST --
  // before the throw below -- so the destructor's free_defaults() always
  // reclaims it. Otherwise the --print-defaults path (rc == 4), which also
  // takes the throw, would leak the buffer: mysys' safemalloc then reports the
  // bytes as lost and aborts at exit (SIGSEGV). MySQL builds don't hit this
  // because the buffer is owned by the caller-supplied MEM_ROOT instead.
  if (load_rc == 0 || load_rc == 4) m_defaults_argv = *argv;

  if (load_rc != 0) {
    throw std::runtime_error("Could not read my.cnf files");
  }

  // If no command-line argument survived (everything was a config/defaults
  // option) the boundary is the argv terminator at index *argc.
  const int files_end = end_of_defaults(*argv, *argc, original_cmdline_args);
  normalize(files_end);
  // the login file holds connection credentials only (mysql_config_editor
  // writes user, password, host, port and socket)
  connect_timeout_to_milliseconds(*argv, files_end);

  const int first_arg = insert_login_file_options(argc, argv, files_end);
  normalize(first_arg);

  // MariaDB has no separator slot, so the config options end exactly where the
  // first command-line arg begins.
  return {first_arg, first_arg};
#else
  my_getopt_use_args_separator = 1;
  if (my_load_defaults("my", groups, argc, argv, alloc, nullptr)) {
    throw std::runtime_error("Could not read my.cnf files");
  }

  const int sep = end_of_defaults(*argv, *argc);
  normalize(sep);
  connect_timeout_to_milliseconds(*argv, sep);

  // The separator occupies argv[sep]; the first real command-line arg follows.
  return {sep, sep + 1};
#endif
}

const std::vector<std::string> &Option_file_loader::shell_group_options() {
  if (m_shell_group_options) return *m_shell_group_options;

  // my_load_defaults() does not say which group an option came from, so this
  // reads the shell's groups again. Doing it after load() matters: load() has
  // handled --print-defaults.
  auto &options = m_shell_group_options.emplace();
  std::vector<char *> args(m_original_argv);
  args.push_back(nullptr);
  int argc = static_cast<int>(m_original_argv.size());
  char **argv = args.data();
  const char **groups = m_shell_groups.data();

  const auto add = [&](int end) {
    for (int i = 1; i < end; ++i) {
      normalize_option_name(argv[i]);
      options.emplace_back(argv[i]);
    }
  };

#ifdef MARIADB_BUILD
  if (my_load_defaults("my", groups, &argc, &argv, nullptr) == 0) {
    add(end_of_defaults(argv, argc, {m_original_argv.begin() + 1,
                                     m_original_argv.end()}));
    free_defaults(argv);
  }
#else
  MEM_ROOT alloc{};
  if (my_load_defaults("my", groups, &argc, &argv, &alloc, nullptr) == 0)
    add(end_of_defaults(argv, argc));
#endif

  return options;
}

const std::unordered_set<std::string> &
Option_file_loader::shell_group_option_names() {
  if (m_shell_group_option_names) return *m_shell_group_option_names;

  auto &names = m_shell_group_option_names.emplace();
  for (const auto &option : shell_group_options())
    names.emplace(option.substr(0, option.find('=')));

#ifdef MARIADB_BUILD
  names.insert(m_login_file_shell_group_option_names.begin(),
               m_login_file_shell_group_option_names.end());
#endif

  return names;
}

void Option_file_loader::connect_timeout_to_milliseconds(char **argv,
                                                         int end) {
  // The last one wins.
  int last = 0;
  for (int i = 1; i < end; ++i) {
    if (connect_timeout_value(argv[i])) last = i;
  }
  if (!last) return;

  const std::string_view option{argv[last]};
  const auto value = *connect_timeout_value(option);
  // an invalid value is left for the option's own check
  if (value.empty() || value.length() > 9 ||
      value.find_first_not_of("0123456789") != std::string_view::npos)
    return;

  // Which group set it is known only from its value: one the shell's groups
  // set too is taken for theirs, in milliseconds.
  for (const auto &shell_option : shell_group_options()) {
    if (connect_timeout_value(shell_option) == value) return;
  }

  m_connect_timeout_option =
      std::string{option.substr(0, option.length() - value.length())} +
      std::to_string(std::stoull(std::string{value}) * 1000);
  argv[last] = m_connect_timeout_option.data();
}

#ifdef MARIADB_BUILD
std::vector<std::string> Option_file_loader::read_login_file() {
  if (m_login_file_args.no_login_paths) return {};

  ::mysql::secret_store::login_path::Login_file login_file;
  std::string path;

  try {
    path = login_file.path();
  } catch (const std::exception &) {
    // no MYSQL_TEST_LOGIN_FILE, APPDATA or HOME: no login file
    return {};
  }

  if (!shcore::is_file(path)) return {};

#ifndef _WIN32
  // like check_file_permissions() in MySQL's mysys
  struct stat st;
  if (::stat(path.c_str(), &st) == 0 &&
      (st.st_mode & (S_IXUSR | S_IRWXG | S_IRWXO))) {
    std::cerr << "WARNING: The login file " << path
              << " is ignored: it should be readable and writable only by "
                 "its owner."
              << std::endl;
    return {};
  }
#endif

  // MySQL's my_load_defaults() reads the same groups there as in the option
  // files, and the --login-path one, each also with the group suffix, which
  // MariaDB's my_load_defaults() has set by now.
  const auto with_suffix = [](std::vector<std::string> groups) {
    if (my_defaults_group_suffix && *my_defaults_group_suffix) {
      const auto count = groups.size();
      for (size_t i = 0; i < count; ++i)
        groups.push_back(groups[i] + my_defaults_group_suffix);
    }
    return groups;
  };

  std::vector<std::string> groups(m_groups.begin(), m_groups.end() - 1);
  std::vector<std::string> shell_groups(m_shell_groups.begin(),
                                        m_shell_groups.end() - 1);
  if (m_login_file_args.login_path) {
    groups.push_back(*m_login_file_args.login_path);
    shell_groups.push_back(*m_login_file_args.login_path);
  }

  try {
    add_option_names(login_file.options(with_suffix(std::move(shell_groups))),
                     &m_login_file_shell_group_option_names);
    return login_file.options(with_suffix(std::move(groups)));
  } catch (const std::exception &e) {
    throw std::runtime_error(std::string(e.what()) +
                             " (--no-login-paths skips it)");
  }
}

int Option_file_loader::insert_login_file_options(int *argc, char ***argv,
                                                  int n) {
  m_login_file_options = read_login_file();
  if (m_login_file_options.empty()) return n;

  m_login_file_argv.assign(*argv, *argv + n);
  for (auto &option : m_login_file_options)
    m_login_file_argv.push_back(option.data());
  m_login_file_argv.insert(m_login_file_argv.end(), *argv + n, *argv + *argc);
  m_login_file_argv.push_back(nullptr);

  const auto inserted = static_cast<int>(m_login_file_options.size());
  *argc += inserted;
  *argv = m_login_file_argv.data();
  return n + inserted;
}
#endif

}  // namespace mysqlsh
