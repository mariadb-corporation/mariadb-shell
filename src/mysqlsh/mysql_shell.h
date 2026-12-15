/*
 * Copyright (c) 2017, 2025, Oracle and/or its affiliates.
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

#ifndef _MYSQL_SHELL_
#define _MYSQL_SHELL_

#include <functional>
#include <map>
#include <memory>
#include <string>
#include <vector>

#include "modules/adminapi/mod_dba.h"
#include "modules/adminapi/mod_dba_cluster_set.h"
#ifdef HAVE_JS
#include "modules/mod_os.h"
#include "modules/mod_sys.h"
#endif
#include "mysqlshdk/include/scripting/plugin_definition.h"
#include "mysqlshdk/libs/db/connection_options.h"
#include "mysqlshdk/libs/ssh/ssh_manager.h"
#include "shellcore/base_shell.h"
#include "shellcore/shell_core.h"
#include "shellcore/shell_options.h"
#include "src/mysqlsh/mrs/rest_sql_handler.h"

namespace mysqlsh {
class Shell;  // from modules
class Util;
class Os;

class Mysql_shell : public mysqlsh::Base_shell {
 public:
  Mysql_shell(const std::shared_ptr<Shell_options> &cmdline_options,
              shcore::Interpreter_delegate *custom_delegate);
  ~Mysql_shell() override;

  virtual std::shared_ptr<mysqlsh::ShellBaseSession> connect(
      const mysqlshdk::db::Connection_options &args,
      bool shell_global_session = true,
      std::function<void(std::shared_ptr<mysqlshdk::db::ISession>)> extra_init =
          nullptr,
      bool enable_stored_passwords = true);

#ifdef HAVE_ADMIN_API
  bool redirect_session_if_needed(
      bool secondary, const Connection_options &opts = Connection_options());
#endif

  bool cmd_print_shell_help(const std::vector<std::string> &args);
  bool cmd_start_multiline(const std::vector<std::string> &args);
  bool cmd_connect(const std::vector<std::string> &args);
  bool cmd_reconnect(const std::vector<std::string> &args);
  virtual bool cmd_disconnect(const std::vector<std::string> &args);
  bool cmd_quit(const std::vector<std::string> &args);
  bool cmd_warnings(const std::vector<std::string> &args);
  bool cmd_nowarnings(const std::vector<std::string> &args);
  bool cmd_status(const std::vector<std::string> &args);
  bool cmd_use(const std::vector<std::string> &args);
  bool cmd_rehash(const std::vector<std::string> &args);
  bool cmd_option(const std::vector<std::string> &args);
  virtual bool cmd_process_file(const std::vector<std::string> &params);
  bool cmd_show(const std::vector<std::string> &args);
  bool cmd_watch(const std::vector<std::string> &args);

  void process_line(const std::string &line) override;
  bool reconnect_if_needed(bool force = false);

  static bool sql_safe_for_logging(const std::string &sql);

  shcore::Shell_command_handler *command_handler() const {
    return shell_context()->command_handler();
  }

  // A plugin or startup script, with the language of its file. A non-empty
  // error is a problem found discovering the plugin, such as an invalid
  // manifest; such a plugin is reported instead of loaded.
  struct Plugin_file {
    shcore::IShell_core::Mode mode;
    shcore::Plugin_definition plugin;
    std::string error;
  };
  using File_list = std::vector<Plugin_file>;

  /**
   * Loads the startup scripts, in the order given.
   */
  void load_startup_files(const File_list &file_list);

  /**
   * Loads the plugins in passes, so that a plugin extending an object that
   * another plugin creates loads after that plugin. Plugins whose required
   * objects never appear are reported as errors.
   */
  void load_plugins(const File_list &plugins);

  // Registers what command line integration exposes under the given root.
  void register_cli_providers(shcore::cli::Provider *root);

  /**
   * Checks whether the object with the given fully qualified name (e.g.
   * "util.debug") exists in the global object tree.
   */
  bool has_global_object(const std::string &name) const;

  /**
   * Gets all the startup files for the supported scripting languages at:
   *
   * - ${MARIADB_SHELL_USER_CONFIG_HOME}/init.d
   */
  void get_startup_scripts(File_list *list);
  /**
   * Gets the plugin initialization files  for the supported languages.
   *
   * Iterates through known plugin directories and loads plugins based on their
   * init file extension. Checks following directories:
   *
   * - <INSTALL_ROOT>/share/plugins
   * - ${MARIADB_SHELL_USER_CONFIG_HOME}/plugins
   */
  void get_plugins(File_list *list);
  bool get_plugins(File_list *list, const std::string &dir,
                   bool allow_recursive);
  void finish_init() override;

  void init_extra_globals();

  std::shared_ptr<mysqlsh::Shell> get_shell() const { return _global_shell; }

  /**
   * If the line is a shell command written with a / prefix (e.g. /status) and
   * slash_command_allowed(), returns it with the \ prefix the command handlers
   * expect, otherwise returns the line unchanged. Leading whitespace is
   * skipped, as it is before a \command.
   *
   * Only a known command counts: anything else starting with / (SQL comments,
   * JS regular expressions, a lone / used as a statement delimiter) is left as
   * input for the active language.
   */
  std::string slash_command_as_backslash(const std::string &line) const;

  /**
   * Whether a line entered now can be a shell command with a / prefix: the
   * prefix is enabled and the line starts a new statement.
   */
  bool slash_command_allowed() const {
    return options().slash_commands && _input_buffer.empty();
  }

 protected:
  static void set_sql_safe_for_logging(const std::string &patterns);

  /**
   * Called by a shell command whose arguments hold a secret: the history keeps
   * the command name as typed followed by these arguments, instead of the line.
   */
  void set_history_arguments(const std::string &arguments) {
    m_history_arguments = arguments;
  }

  /**
   * Called for a shell command line that may hold a secret no command removed:
   * the history keeps the line only until the next one runs, as it does with
   * a filtered SQL statement.
   */
  void keep_out_of_history() { m_keep_out_of_history = true; }

  void set_active_session(std::shared_ptr<mysqlsh::ShellBaseSession> session);

  virtual bool do_shell_command(const std::string &command);

  void refresh_completion(bool force = false);
  void add_devapi_completions();

  void print_connection_message(mysqlsh::SessionType type,
                                const std::string &uri,
                                const std::string &sessionid);

  void process_sql_result(const std::shared_ptr<mysqlshdk::db::IResult> &result,
                          const shcore::Sql_result_info &info) override;

  Scoped_console m_console_handler;
  std::shared_ptr<mysqlsh::Shell> _global_shell;
#ifdef HAVE_JS
  std::shared_ptr<mysqlsh::Sys> _global_js_sys;
  std::shared_ptr<mysqlsh::Os> m_global_js_os;
#endif
#ifdef HAVE_ADMIN_API
  std::shared_ptr<mysqlsh::dba::Dba> _global_dba;
#endif
  std::shared_ptr<mysqlsh::Util> _global_util;
  std::shared_ptr<mysqlsh::mrs::Rest_sql_handler> m_rest_sql_handler;

#ifdef HAVE_ADMIN_API
  std::shared_ptr<mysqlsh::dba::Cluster> m_default_cluster;
  std::shared_ptr<mysqlsh::dba::ClusterSet> m_default_clusterset;
  std::shared_ptr<mysqlsh::dba::ReplicaSet> m_default_replicaset;
#endif
  std::shared_ptr<mysqlshdk::ssh::Ssh_manager> m_ssh_manager;

  /// Last schema set by the user via \use command.
  std::string _last_active_schema;

  // what the shell command that is running asked the history to keep
  std::string m_history_arguments;
  bool m_keep_out_of_history = false;

 private:
#ifdef HAVE_ADMIN_API
  std::shared_ptr<mysqlsh::dba::Cluster> create_default_cluster_object(
      bool for_help = false);
  std::shared_ptr<mysqlsh::dba::ClusterSet> create_default_clusterset_object(
      bool for_help = false);
  std::shared_ptr<mysqlsh::dba::ReplicaSet> create_default_replicaset_object(
      bool for_help = false);
#endif

  virtual void toggle_print() {}

#ifdef FRIEND_TEST
  FRIEND_TEST(Cmdline_shell, check_password_history_linenoise);
  FRIEND_TEST(Cmdline_shell, check_history_overflow_del);
  FRIEND_TEST(Cmdline_shell, check_history_source);
  FRIEND_TEST(Cmdline_shell, history_autosave_int);
  FRIEND_TEST(Cmdline_shell, check_help_shows_history);
  FRIEND_TEST(Interactive_dba_create_cluster, read_only_no_prompts);
#endif
};
}  // namespace mysqlsh
#endif
