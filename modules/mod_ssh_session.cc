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

#include "modules/mod_ssh_session.h"

#include <algorithm>
#include <cmath>
#include <map>
#include <optional>
#include <utility>
#include <vector>

#include "mysqlshdk/include/scripting/types/unpacker.h"
#include "mysqlshdk/include/shellcore/utils_help.h"
#include "mysqlshdk/libs/utils/logger.h"
#include "mysqlshdk/libs/utils/utils_general.h"
#include "mysqlshdk/libs/utils/utils_path.h"
#include "mysqlshdk/libs/utils/utils_string.h"
#include "mysqlshdk/shellcore/credential_manager.h"

namespace mysqlsh {

namespace {

using mysqlshdk::ssh::Remote_file_info;
using mysqlshdk::ssh::Remote_host_options;
using mysqlshdk::ssh::Remote_session_options;
using mysqlshdk::ssh::Secret_provider;
using mysqlshdk::ssh::Ssh_remote_command;
using mysqlshdk::ssh::Ssh_remote_session;
using mysqlshdk::ssh::Ssh_remote_transfer;

shcore::Argument_list args(std::initializer_list<shcore::Value> values) {
  shcore::Argument_list list;
  for (const auto &v : values) list.push_back(v);
  return list;
}

// Seconds as milliseconds that fit an int, which is what the session takes.
int64_t to_ms(double seconds, const char *option, bool allow_zero = false) {
  if (!std::isfinite(seconds) || seconds < 0 || (!allow_zero && seconds == 0))
    throw shcore::Exception::argument_error(
        std::string("Option '") + option +
        "' must be a positive number of seconds.");
  if (seconds > 86400.0 * 24)
    throw shcore::Exception::argument_error(
        std::string("Option '") + option + "' must be at most 24 days.");
  return static_cast<int64_t>(std::ceil(seconds * 1000.0));
}

int64_t timeout_ms(const std::optional<double> &timeout) {
  if (!timeout) return -1;
  if (!std::isfinite(*timeout) || *timeout < 0)
    throw shcore::Exception::argument_error(
        "The timeout must be a number of seconds, 0 or more, or None.");
  return static_cast<int64_t>(std::ceil(*timeout * 1000.0));
}

uint32_t to_mode(int64_t mode, const char *what) {
  if (mode < 0 || mode > 07777)
    throw shcore::Exception::argument_error(std::string(what) +
                                            " must be between 0 and 0o7777.");
  return static_cast<uint32_t>(mode);
}

// "host", "host:port", "[v6]:port" or a bare IPv6 address.
void split_host(const std::string &in, std::string *host,
                std::optional<int> *port) {
  auto parse_port = [&in](const std::string &p) {
    int value = 0;
    try {
      value = shcore::lexical_cast<int>(p);
    } catch (...) {
      value = 0;
    }
    if (value <= 0 || value > 65535)
      throw shcore::Exception::argument_error("Invalid port in host '" + in +
                                              "'.");
    return value;
  };

  if (!in.empty() && in.front() == '[') {
    const auto close = in.find(']');
    if (close == std::string::npos)
      throw shcore::Exception::argument_error("Invalid host '" + in + "'.");
    *host = in.substr(1, close - 1);
    if (close + 1 < in.size()) {
      if (in[close + 1] != ':')
        throw shcore::Exception::argument_error("Invalid host '" + in + "'.");
      *port = parse_port(in.substr(close + 2));
    }
    return;
  }

  const auto colon = in.find(':');
  if (colon != std::string::npos &&
      in.find(':', colon + 1) == std::string::npos) {
    *host = in.substr(0, colon);
    *port = parse_port(in.substr(colon + 1));
  } else {
    *host = in;  // no port, or an IPv6 address without brackets
  }
}

bool is_env_name(const std::string &name) {
  if (name.empty() ||
      !(isalpha(static_cast<unsigned char>(name[0])) || name[0] == '_'))
    return false;
  for (const char c : name)
    if (!(isalnum(static_cast<unsigned char>(c)) || c == '_')) return false;
  return true;
}

std::optional<std::string> from_secret_store(const std::string &url) {
  try {
    std::string secret;
    if (shcore::Credential_manager::get().get_credential(url, &secret))
      return secret;
  } catch (const std::exception &e) {
    log_debug("SSH remote: nothing from the secret store: %s", e.what());
  }
  return std::nullopt;
}

// A secret option: a string, or a function returning one (or None); then
// the secret store under the given URL.
Secret_provider secret_provider(const shcore::Value &value,
                                const std::optional<std::string> &url,
                                const char *option) {
  std::optional<std::string> fixed;
  shcore::Function_base_ref callback;

  if (value) {
    switch (value.get_type()) {
      case shcore::String:
      case shcore::Binary:
        fixed = value.get_string();
        break;
      case shcore::Function:
        callback = value.as_function();
        break;
      case shcore::Null:
        break;
      default:
        throw shcore::Exception::type_error(
            std::string("Option '") + option +
            "' must be a string or a function returning one.");
    }
  }
  if (!fixed && !callback && !url) return {};

  return [fixed = std::move(fixed), callback,
          url]() -> std::optional<std::string> {
    if (fixed) return fixed;
    if (callback) {
      auto v = callback->invoke(shcore::Argument_list());
      if (v.get_type() == shcore::String || v.get_type() == shcore::Binary)
        return v.get_string();
      if (v && v.get_type() != shcore::Null)
        throw shcore::Exception::type_error(
            "A secret callback must return a string or None.");
    }
    if (url) return from_secret_store(*url);
    return std::nullopt;
  };
}

// The secret-store entry the shell's SSH tunnels keep a key's passphrase in.
std::string key_file_secret_url(std::string key_file) {
  if (!key_file.empty() && key_file[0] == '/') key_file.erase(0, 1);
  return "file:/" + key_file;
}

const std::vector<std::string> k_host_keys = {
    "host",     "port",         "user",
    "keyFile",  "passphrase",   "passphraseSecretUrl",
    "password", "passwordSecretUrl", "hostKey",
    "acceptNewHostKey"};

// The options named in keys, or (without only) all the others.
shcore::Dictionary_t subset(const shcore::Dictionary_t &options,
                            const std::vector<std::string> &keys, bool only) {
  auto d = shcore::make_dict();
  for (const auto &[k, v] : *options) {
    const bool listed = std::find(keys.begin(), keys.end(), k) != keys.end();
    if (listed == only) d->emplace(k, v);
  }
  return d;
}

void unpack_host(const shcore::Dictionary_t &all, Remote_host_options *o,
                 const char *what, bool only_host) {
  const auto options = only_host ? subset(all, k_host_keys, true) : all;
  std::string host;
  std::optional<int> port;
  shcore::Value passphrase;
  std::optional<std::string> passphrase_url;
  shcore::Value password;
  std::optional<std::string> password_url;

  shcore::Option_unpacker unpacker(options);
  unpacker.required("host", &host)
      .optional("port", &port)
      .optional("user", &o->user)
      .optional("keyFile", &o->key_file)
      .optional("passphrase", &passphrase)
      .optional("passphraseSecretUrl", &passphrase_url)
      .optional("password", &password)
      .optional("passwordSecretUrl", &password_url)
      .optional("hostKey", &o->host_key)
      .optional("acceptNewHostKey", &o->accept_new_host_key);
  unpacker.end(std::string("in the ") + what + " options");

  std::optional<int> host_port;
  split_host(host, &o->host, &host_port);
  if (host_port && port && *host_port != *port)
    throw shcore::Exception::argument_error(
        "The " + std::string(what) + " host gives port " +
        std::to_string(*host_port) + " and option 'port' gives " +
        std::to_string(*port) + ".");
  o->port = port ? *port : (host_port ? *host_port : 22);

  if (o->host.empty())
    throw shcore::Exception::argument_error("Option 'host' must not be empty.");
  if (o->host_key.empty() && !o->accept_new_host_key)
    throw shcore::Exception::argument_error(
        std::string("Either option 'hostKey' or 'acceptNewHostKey': true is "
                    "required for the ") +
        what + " host.");
  if (o->key_file.empty() && (passphrase || passphrase_url))
    throw shcore::Exception::argument_error(
        "Options 'passphrase' and 'passphraseSecretUrl' need option "
        "'keyFile'.");
  if (!o->key_file.empty()) {
    o->key_file = shcore::path::expand_user(o->key_file);
    o->passphrase = secret_provider(
        passphrase,
        passphrase_url ? passphrase_url : key_file_secret_url(o->key_file),
        "passphrase");
  }
  o->password = secret_provider(password, password_url, "password");
}

std::string type_name(Remote_file_info::Type type) {
  switch (type) {
    case Remote_file_info::Type::FILE:
      return "file";
    case Remote_file_info::Type::DIRECTORY:
      return "directory";
    case Remote_file_info::Type::SYMLINK:
      return "symlink";
    case Remote_file_info::Type::OTHER:
      break;
  }
  return "other";
}

std::string state_name(Ssh_remote_transfer::State state) {
  switch (state) {
    case Ssh_remote_transfer::State::RUNNING:
      return "running";
    case Ssh_remote_transfer::State::DONE:
      return "done";
    case Ssh_remote_transfer::State::FAILED:
      return "failed";
    case Ssh_remote_transfer::State::CANCELLED:
      return "cancelled";
  }
  return "unknown";
}

shcore::Dictionary_t transfer_dict(const Ssh_remote_transfer::Status &s) {
  auto d = shcore::make_dict();
  d->emplace("state", state_name(s.state));
  d->emplace("bytesDone", s.bytes_done);
  d->emplace("bytesTotal", s.bytes_total);
  d->emplace("elapsed", s.elapsed);
  d->emplace("error", s.error.empty() ? shcore::Value::Null()
                                      : shcore::Value(s.error));
  d->emplace("errorCode", s.error_code ? shcore::Value(s.error_code)
                                       : shcore::Value::Null());
  return d;
}

Ssh_remote_transfer::Options transfer_options(
    const shcore::Dictionary_t &options, bool upload) {
  Ssh_remote_transfer::Options o;
  int64_t mode = 0600;
  shcore::Function_base_ref on_progress;
  if (options) {
    shcore::Option_unpacker(options)
        .optional("mode", &mode)
        .optional("exclusive", &o.exclusive)
        .optional("atomic", &o.atomic)
        .optional("onProgress", &on_progress)
        .end();
  }
  o.mode = to_mode(mode, "Option 'mode'");
  if (on_progress) {
    o.on_progress = [on_progress](uint64_t done, uint64_t total) {
      on_progress->invoke(args({shcore::Value(done), shcore::Value(total)}));
    };
  }
  (void)upload;
  return o;
}

// The command line for argv or a raw command, with env(1) for the
// environment.
std::string command_line(const shcore::Value &command,
                         const std::map<std::string, std::string> &env,
                         bool *is_argv) {
  std::vector<std::string> argv;
  std::string line;

  switch (command.get_type()) {
    case shcore::Array: {
      for (const auto &arg : *command.as_array()) {
        if (arg.get_type() != shcore::String &&
            arg.get_type() != shcore::Binary)
          throw shcore::Exception::argument_error(
              "Argument #1 must hold strings only.");
        argv.push_back(arg.get_string());
      }
      if (argv.empty())
        throw shcore::Exception::argument_error(
            "Argument #1 must not be empty.");
      break;
    }
    case shcore::String:
      line = command.get_string();
      if (shcore::str_strip(line).empty())
        throw shcore::Exception::argument_error(
            "Argument #1 must not be empty.");
      break;
    default:
      throw shcore::Exception::argument_error(
          "Argument #1 must be a list of arguments or a command line.");
  }

  std::string prefix;
  if (!env.empty()) {
    prefix = "env";
    for (const auto &[name, value] : env) {
      if (!is_env_name(name))
        throw shcore::Exception::argument_error(
            "Invalid environment variable name '" + name + "'.");
      prefix += " " + Ssh_remote_session::quote_argument(name + "=" + value);
    }
    prefix += " ";
  }

  *is_argv = !argv.empty();
  if (!argv.empty()) return prefix + Ssh_remote_session::quote_argv(argv);
  if (!prefix.empty())
    return prefix + "sh -c " + Ssh_remote_session::quote_argument(line);
  return line;
}

// Options of start() and run(); unknown ones are left for the caller.
Ssh_remote_command::Options command_options(
    const shcore::Dictionary_t &options, std::map<std::string, std::string> *env,
    shcore::Option_unpacker *unpacker) {
  Ssh_remote_command::Options o;
  shcore::Value pty;
  shcore::Function_base_ref on_output;

  if (options) {
    unpacker->set_options(options);
    unpacker->optional("env", env)
        .optional("pty", &pty)
        .optional("onOutput", &on_output);
  }

  if (pty) {
    if (pty.get_type() == shcore::Bool) {
      o.pty = pty.as_bool();
    } else if (pty.get_type() == shcore::Map) {
      o.pty = true;
      int64_t cols = 80;
      int64_t rows = 24;
      shcore::Option_unpacker(pty.as_map())
          .optional("term", &o.term)
          .optional("cols", &cols)
          .optional("rows", &rows)
          .optional("echo", &o.echo)
          .end("in option 'pty'");
      if (cols <= 0 || cols > 10000 || rows <= 0 || rows > 10000)
        throw shcore::Exception::argument_error(
            "The terminal size in option 'pty' must be positive.");
      o.cols = static_cast<int>(cols);
      o.rows = static_cast<int>(rows);
    } else if (pty.get_type() != shcore::Null) {
      throw shcore::Exception::type_error(
          "Option 'pty' must be a bool or a dictionary.");
    }
  }

  if (on_output) {
    o.on_output = [on_output](bool is_stderr, const std::string &data) {
      on_output->invoke(args({shcore::Value(is_stderr ? "stderr" : "stdout"),
                              shcore::Value(data, true)}));
    };
  }
  return o;
}

}  // namespace

// ===========================================================================
// SshCommand

REGISTER_HELP_CLASS(SshCommand, mysqlsh);
REGISTER_HELP(SSHCOMMAND_BRIEF, "A command running on a host over SSH.");
REGISTER_HELP(SSHCOMMAND_DETAIL,
              "Created by SshSession.<<<start>>>(). Every method may be "
              "called from any thread. Output moves only while some thread "
              "reads, waits or polls: until then the SSH window holds the "
              "remote side back.");

SshCommand::SshCommand(std::shared_ptr<Ssh_remote_command> c)
    : m_command(std::move(c)) {
  expose("write", &SshCommand::write, "data");
  expose("closeStdin", &SshCommand::close_stdin);
  expose("readNew", &SshCommand::read_new, "?timeout");
  expose("poll", &SshCommand::poll);
  expose("wait", &SshCommand::wait, "?timeout");
  expose("signal", &SshCommand::signal, "name");
  expose("cancel", &SshCommand::cancel);
}

shcore::Dictionary_t SshCommand::status_dict(
    const Ssh_remote_command::Status &s) const {
  auto d = shcore::make_dict();
  d->emplace("running", s.running);
  d->emplace("exitCode", s.exit_code ? shcore::Value(*s.exit_code)
                                     : shcore::Value::Null());
  d->emplace("exitSignal", s.exit_signal.empty()
                               ? shcore::Value::Null()
                               : shcore::Value(s.exit_signal));
  d->emplace("cancelled", s.cancelled);
  d->emplace("stdoutBytes", s.out_bytes);
  d->emplace("stderrBytes", s.err_bytes);
  d->emplace("stdoutLines", s.out_lines);
  d->emplace("stderrLines", s.err_lines);
  d->emplace("elapsed", s.elapsed);
  d->emplace("lastOutputAt", s.last_output_at);
  d->emplace("pid", s.pid ? shcore::Value(*s.pid) : shcore::Value::Null());
  return d;
}

REGISTER_HELP_FUNCTION(write, SshCommand);
REGISTER_HELP_FUNCTION_TEXT(SSHCOMMAND_WRITE, R"*(
Queues data for the command's standard input.

@param data Bytes or string.

The data is sent as the command reads it, while some thread reads, waits or
polls. It is never logged. Writing after the command ended does nothing.
)*");
void SshCommand::write(const std::string &data) {
  std::string copy = data;
  shcore::on_leave_scope clear([&copy]() { shcore::clear_buffer(copy); });
  m_command->write(copy);
}

REGISTER_HELP_FUNCTION(closeStdin, SshCommand);
REGISTER_HELP_FUNCTION_TEXT(SSHCOMMAND_CLOSESTDIN, R"*(
Sends EOF on standard input once the queued data has been sent.
)*");
void SshCommand::close_stdin() { m_command->close_stdin(); }

REGISTER_HELP_FUNCTION(readNew, SshCommand);
REGISTER_HELP_FUNCTION_TEXT(SSHCOMMAND_READNEW, R"*(
Returns the output that arrived since the last call.

@param timeout Optional seconds to wait for something to arrive; default 0,
None waits until something arrives or the output ends.

@returns A dictionary with stdout and stderr (bytes) and eof (true once the
command ended and everything was returned).

Chunks may split lines and UTF-8 characters. With the onOutput option of
start(), the output goes to the callback instead and this returns nothing.
)*");
shcore::Dictionary_t SshCommand::read_new(const shcore::Value &timeout) {
  // Left out: do not wait; None: wait until something comes.
  int64_t ms = 0;
  if (timeout.get_type() == shcore::Null) {
    ms = -1;
  } else if (timeout) {
    ms = timeout_ms(timeout.as_double());
  }
  const auto out = m_command->read_new(ms);
  auto d = shcore::make_dict();
  d->emplace("stdout", shcore::Value(out.out, true));
  d->emplace("stderr", shcore::Value(out.err, true));
  d->emplace("eof", out.eof);
  return d;
}

REGISTER_HELP_FUNCTION(poll, SshCommand);
REGISTER_HELP_FUNCTION_TEXT(SSHCOMMAND_POLL, R"*(
Returns the command's status without waiting.

@returns A dictionary with <b>running</b>, <b>exitCode</b>,
<b>exitSignal</b>, <b>cancelled</b>, <b>stdoutBytes</b>, <b>stderrBytes</b>,
<b>stdoutLines</b>, <b>stderrLines</b>, <b>elapsed</b> (seconds since the
start), <b>lastOutputAt</b> (seconds since the last byte of output) and
<b>pid</b> (the remote process id, also its process group).
)*");
shcore::Dictionary_t SshCommand::poll() {
  return status_dict(m_command->poll());
}

REGISTER_HELP_FUNCTION(wait, SshCommand);
REGISTER_HELP_FUNCTION_TEXT(SSHCOMMAND_WAIT, R"*(
Waits for the command to end, delivering output to onOutput meanwhile.

@param timeout Optional seconds to wait; default None, no limit.

@returns The poll() dictionary once the command ended, None on timeout.

A non-zero exit is a result, not an error. A dropped connection raises error
54604. After cancel(), it returns with <b>cancelled</b> true.
)*");
shcore::Value SshCommand::wait(const std::optional<double> &timeout) {
  auto s = m_command->wait(timeout_ms(timeout));
  if (!s) return shcore::Value::Null();
  return shcore::Value(status_dict(*s));
}

REGISTER_HELP_FUNCTION(signal, SshCommand);
REGISTER_HELP_FUNCTION_TEXT(SSHCOMMAND_SIGNAL, R"*(
Sends a signal to the command's process group.

@param name The signal's name, such as "TERM", "INT", "HUP" or "KILL".

The signal is sent once, with kill(1) on the command's process group, which
holds whatever the command started and works where the server refuses SSH
signal requests. Only when the command's process id is not known does it go
as an SSH signal request.
)*");
void SshCommand::signal(const std::string &name) { m_command->signal(name); }

REGISTER_HELP_FUNCTION(cancel, SshCommand);
REGISTER_HELP_FUNCTION_TEXT(SSHCOMMAND_CANCEL, R"*(
Kills the command's process group and closes its channel.

A thread waiting on the command returns within a fraction of a second, with
<b>cancelled</b> true. Releasing a command object that is still running kills it
the same way, and so does closing its session.
)*");
void SshCommand::cancel() { m_command->cancel(); }

// ===========================================================================
// SshTransfer

REGISTER_HELP_CLASS(SshTransfer, mysqlsh);
REGISTER_HELP(SSHTRANSFER_BRIEF, "A file copied to or from a host over SFTP.");
REGISTER_HELP(SSHTRANSFER_DETAIL,
              "Created by SshSession.<<<startUpload>>>() and "
              "<<<startDownload>>>(). The data moves while a thread is in "
              "<<<wait>>>(); poll() and cancel() may be called from any "
              "other thread.");

SshTransfer::SshTransfer(std::shared_ptr<Ssh_remote_transfer> t)
    : m_transfer(std::move(t)) {
  expose("poll", &SshTransfer::poll);
  expose("wait", &SshTransfer::wait, "?timeout");
  expose("cancel", &SshTransfer::cancel);
}

REGISTER_HELP_FUNCTION(poll, SshTransfer);
REGISTER_HELP_FUNCTION_TEXT(SSHTRANSFER_POLL, R"*(
Returns the transfer's status without waiting.

@returns A dictionary with <b>state</b> (<b>"running"</b>, <b>"done"</b>,
<b>"failed"</b> or <b>"cancelled"</b>), <b>bytesDone</b>, <b>bytesTotal</b>,
<b>elapsed</b>, <b>error</b> and <b>errorCode</b>.
)*");
shcore::Dictionary_t SshTransfer::poll() {
  return transfer_dict(m_transfer->poll());
}

REGISTER_HELP_FUNCTION(wait, SshTransfer);
REGISTER_HELP_FUNCTION_TEXT(SSHTRANSFER_WAIT, R"*(
Moves the data until the transfer is done.

@param timeout Optional seconds to wait; default None, no limit.

@returns The poll() dictionary once it finished, None on timeout.

A failed transfer raises its error. A canceled one returns with
<b>state</b> <b>"cancelled"</b>.
)*");
shcore::Value SshTransfer::wait(const std::optional<double> &timeout) {
  auto s = m_transfer->wait(timeout_ms(timeout));
  if (!s) return shcore::Value::Null();
  return shcore::Value(transfer_dict(*s));
}

REGISTER_HELP_FUNCTION(cancel, SshTransfer);
REGISTER_HELP_FUNCTION_TEXT(SSHTRANSFER_CANCEL, R"*(
Stops the transfer and removes what it wrote.
)*");
void SshTransfer::cancel() { m_transfer->cancel(); }

// ===========================================================================
// SshSession

REGISTER_HELP_CLASS(SshSession, mysqlsh);
REGISTER_HELP(SSHSESSION_BRIEF,
              "An SSH connection for running commands and copying files.");
REGISTER_HELP(SSHSESSION_DETAIL,
              "Created by <<<openSshSession>>>(). It stays connected until "
              "<<<close>>>() is called or the object is released.");
REGISTER_HELP(SSHSESSION_DETAIL1,
              "Any thread may use it, and several commands and transfers may "
              "run on it at once.");
REGISTER_HELP(SSHSESSION_DETAIL2,
              "Failures raise errors with these codes: 54600 unreachable, "
              "54601 timeout, 54602 authentication failed, 54603 host key "
              "mismatch, 54604 connection lost, 54605 command timeout, 54606 "
              "session closed, 54607 file exists, 54608 file not found, 54609 "
              "permission denied, 54610 other SFTP error, 54611 canceled.");

SshSession::SshSession(std::shared_ptr<Ssh_remote_session> session)
    : m_session(std::move(session)) {
  add_property("host");
  add_property("port");
  add_property("user");
  add_property("hostKey");
  add_property("jumpHostKey");

  expose("start", &SshSession::start, "command", "?options");
  expose("run", &SshSession::run, "command", "?options");
  expose("writeFile", &SshSession::write_file, "path", "data", "?options");
  expose("readFile", &SshSession::read_file, "path");
  expose("startUpload", &SshSession::start_upload, "localPath", "remotePath",
         "?options");
  expose("startDownload", &SshSession::start_download, "remotePath",
         "localPath", "?options");
  expose("uploadFile", &SshSession::upload_file, "localPath", "remotePath",
         "?options");
  expose("downloadFile", &SshSession::download_file, "remotePath",
         "localPath", "?options");
  expose("rename", &SshSession::rename, "from", "to", "?options");
  expose("link", &SshSession::link, "from", "to");
  expose("stat", &SshSession::stat, "path");
  expose("exists", &SshSession::exists, "path");
  expose("remove", &SshSession::remove, "path");
  expose("makeDirectory", &SshSession::make_directory, "path", "?options");
  expose("chmod", &SshSession::chmod, "path", "mode");
  expose("chown", &SshSession::chown, "path", "uid", "gid");
  expose("isOpen", &SshSession::is_open);
  expose("close", &SshSession::close);
}

std::shared_ptr<SshSession> SshSession::open(
    const shcore::Dictionary_t &options) {
  if (!options)
    throw shcore::Exception::argument_error("The options are required.");

  Remote_session_options o;
  unpack_host(options, &o, "SSH", true);

  shcore::Dictionary_t jump;
  double connect_timeout = 10;
  double io_timeout = 60;
  int64_t connect_attempts = 1;
  double retry_delay = 2;
  double keepalive = 30;
  shcore::Function_base_ref on_status;

  shcore::Option_unpacker unpacker(subset(options, k_host_keys, false));
  unpacker.optional("jump", &jump)
      .optional("connectTimeout", &connect_timeout)
      .optional("ioTimeout", &io_timeout)
      .optional("connectAttempts", &connect_attempts)
      .optional("retryDelay", &retry_delay)
      .optional("keepaliveInterval", &keepalive)
      .optional("onStatus", &on_status);
  unpacker.end();

  if (jump) {
    Remote_host_options j;
    unpack_host(jump, &j, "bastion", false);
    o.jump = std::move(j);
  }

  o.connect_timeout_ms = static_cast<int>(to_ms(connect_timeout, "connectTimeout"));
  o.io_timeout_ms = static_cast<int>(to_ms(io_timeout, "ioTimeout"));
  o.retry_delay_ms = static_cast<int>(to_ms(retry_delay, "retryDelay", true));
  o.keepalive_interval_ms =
      static_cast<int>(to_ms(keepalive, "keepaliveInterval", true));
  if (connect_attempts < 1 || connect_attempts > 100)
    throw shcore::Exception::argument_error(
        "Option 'connectAttempts' must be between 1 and 100.");
  o.connect_attempts = static_cast<int>(connect_attempts);
  if (on_status) {
    o.on_status = [on_status](const std::string &state,
                              const std::string &detail) {
      on_status->invoke(args({shcore::Value(state), shcore::Value(detail)}));
    };
  }

  return std::shared_ptr<SshSession>(
      new SshSession(Ssh_remote_session::open(std::move(o))));
}

shcore::Value SshSession::get_member(const std::string &prop) const {
  if (prop == "host") return shcore::Value(m_session->host());
  if (prop == "port") return shcore::Value(m_session->port());
  if (prop == "user")
    return m_session->user().empty() ? shcore::Value::Null()
                                     : shcore::Value(m_session->user());
  if (prop == "hostKey") return shcore::Value(m_session->host_key());
  if (prop == "jumpHostKey")
    return m_session->jump_host_key().empty()
               ? shcore::Value::Null()
               : shcore::Value(m_session->jump_host_key());
  return Cpp_object_bridge::get_member(prop);
}

// clang-format off
REGISTER_HELP_PROPERTY(host, SshSession);
REGISTER_HELP(SSHSESSION_HOST_BRIEF, "The host connected to.");
REGISTER_HELP_PROPERTY(port, SshSession);
REGISTER_HELP(SSHSESSION_PORT_BRIEF, "The port connected to.");
REGISTER_HELP_PROPERTY(user, SshSession);
REGISTER_HELP(SSHSESSION_USER_BRIEF,
              "The user logged in as, or null for the local user name.");
REGISTER_HELP_PROPERTY(hostKey, SshSession);
REGISTER_HELP(SSHSESSION_HOSTKEY_BRIEF,
              "The server's host key fingerprint, \"SHA256:<base64>\" as "
              "OpenSSH prints it.");
REGISTER_HELP_PROPERTY(jumpHostKey, SshSession);
REGISTER_HELP(SSHSESSION_JUMPHOSTKEY_BRIEF,
              "The bastion's host key fingerprint, or null without one.");
// clang-format on

REGISTER_HELP_FUNCTION(start, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_START, R"*(
Starts a command on the host.

@param command A list of arguments, or a command line.
@param options Optional dictionary with options for the command.

@returns An SshCommand.

A list of arguments is quoted for the remote shell, so that each argument
arrives unchanged, without shell expansion. A command line is run as the
server runs any SSH command, through the user's login shell, and is written
for that shell. The process-id report put in front of every command and the
kill(1) of signal() and cancel() run through sh(1), so they work with any
login shell, csh and fish included.

Commands need a POSIX host, such as Linux, macOS or BSD. On a Windows host
they do not run: with its default shell, cmd.exe, they end with exit code 1
and an error from cmd.exe on stderr.

The options are:

@li <b>env</b>: dictionary - environment variables, set with env(1) on the
remote command line. Their values appear in the remote process list: never
put secrets there; pass them on stdin or in a file with mode 0o600.
@li <b>pty</b>: bool or dictionary - run on a terminal, for programs that
only prompt on one. stdout and stderr are then merged into stdout. A
dictionary gives term ("xterm"), cols (80), rows (24) and echo (false: what
is written to stdin is not echoed back).
@li <b>onOutput</b>: function(stream, data) - gets each chunk of output as
it arrives, stream being "stdout" or "stderr" and data bytes. Chunks may
split lines and UTF-8 characters. It is called by the thread in wait() or
readNew(), never with a lock held, so it may call write() on the command.
Without it, output is kept until readNew() takes it.
)*");
std::shared_ptr<SshCommand> SshSession::start(
    const shcore::Value &command, const shcore::Dictionary_t &options) {
  std::map<std::string, std::string> env;
  shcore::Option_unpacker unpacker;
  auto o = command_options(options, &env, &unpacker);
  if (options) unpacker.end();
  const auto line = command_line(command, env, &o.exec);
  return std::make_shared<SshCommand>(m_session->start(line, std::move(o)));
}

REGISTER_HELP_FUNCTION(run, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_RUN, R"*(
Runs a command on the host to its end.

@param command A list of arguments, or a command line.
@param options Optional dictionary with options for the command.

@returns A dictionary with exitCode, exitSignal, stdout and stderr (bytes).

Takes the options of start(), and:

@li <b>stdin</b>: bytes or string - written to standard input, which is
then closed.
@li <b>timeout</b>: float - seconds the command may run; then it is killed
and error 54605 is raised. Default: no limit. A command that is just quiet
is never ended otherwise.

With onOutput, stdout and stderr in the result are empty. A non-zero exit is
a result, not an error. Like start(), it needs a POSIX host.
)*");
shcore::Dictionary_t SshSession::run(const shcore::Value &command,
                                     const shcore::Dictionary_t &options) {
  std::map<std::string, std::string> env;
  shcore::Option_unpacker unpacker;
  auto o = command_options(options, &env, &unpacker);
  std::string input;
  std::optional<double> timeout;
  if (options) {
    unpacker.optional("stdin", &input).optional("timeout", &timeout).end();
  }
  shcore::on_leave_scope clear([&input]() { shcore::clear_buffer(input); });
  int64_t limit = -1;
  if (timeout) limit = to_ms(*timeout, "timeout");

  const auto line = command_line(command, env, &o.exec);
  auto c = m_session->start(line, std::move(o));
  shcore::on_leave_scope kill_on_error([&c]() {
    if (c->poll().running) c->cancel();
  });

  if (!input.empty()) c->write(input);
  c->close_stdin();

  auto status = c->wait(limit);
  if (!status) {
    c->cancel();
    throw shcore::Error(
        "The command on " + m_session->host() + " did not finish within " +
            shcore::str_format("%.1f", *timeout) + " seconds and was killed.",
        SHERR_SSH_COMMAND_TIMEOUT);
  }

  const auto out = c->read_new(0);
  auto result = shcore::make_dict();
  result->emplace("exitCode", status->exit_code
                                  ? shcore::Value(*status->exit_code)
                                  : shcore::Value(-1));
  result->emplace("exitSignal", status->exit_signal.empty()
                                    ? shcore::Value::Null()
                                    : shcore::Value(status->exit_signal));
  result->emplace("stdout", shcore::Value(out.out, true));
  result->emplace("stderr", shcore::Value(out.err, true));
  return result;
}

REGISTER_HELP_FUNCTION(writeFile, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_WRITEFILE, R"*(
Writes a whole file on the host over SFTP.

@param path The remote path.
@param data Bytes or string, the file's content.
@param options Optional dictionary with options for the file.

The options are:

@li <b>mode</b>: integer - the permission bits, set before anything is
written. Default: 0o600.
@li <b>exclusive</b>: bool - create the file only if there is none
(O_CREAT|O_EXCL); otherwise error 54607 and the file is left alone.
@li <b>atomic</b>: bool - write to a temporary name in the same directory
and rename it into place, so the file is never seen partly written.
@li <b>mustExist</b>: bool - write into the existing file, never creating
it: error 54608 if it is gone. The mode is left alone.
@li <b>truncate</b>: bool - with mustExist, cut the file to the new data.
Default: true; false writes from offset 0 and leaves the rest.
)*");
void SshSession::write_file(const std::string &path, const std::string &data,
                            const shcore::Dictionary_t &options) {
  int64_t mode = 0600;
  bool exclusive = false;
  bool atomic = false;
  bool must_exist = false;
  std::optional<bool> truncate;
  if (options) {
    shcore::Option_unpacker(options)
        .optional("mode", &mode)
        .optional("exclusive", &exclusive)
        .optional("atomic", &atomic)
        .optional("mustExist", &must_exist)
        .optional("truncate", &truncate)
        .end();
  }
  if (must_exist) {
    if (exclusive || atomic)
      throw shcore::Exception::argument_error(
          "Option 'mustExist' cannot be combined with 'exclusive' or "
          "'atomic'.");
    m_session->update_file(path, data, truncate.value_or(true));
    return;
  }
  if (truncate.has_value() && !*truncate)
    throw shcore::Exception::argument_error(
        "Option 'truncate': false needs option 'mustExist': true.");
  m_session->write_file(path, data, to_mode(mode, "Option 'mode'"), exclusive,
                        atomic);
}

REGISTER_HELP_FUNCTION(readFile, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_READFILE, R"*(
Reads a whole file on the host over SFTP.

@param path The remote path.

@returns The file's content as bytes.
)*");
shcore::Value SshSession::read_file(const std::string &path) {
  return shcore::Value(m_session->read_file(path), true);
}

REGISTER_HELP_FUNCTION(startUpload, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_STARTUPLOAD, R"*(
Starts copying a local file to the host over SFTP.

@param localPath The local file.
@param remotePath Where it goes on the host.
@param options Optional dictionary with options for the copy.

@returns An SshTransfer; the data moves while a thread is in its wait().

The file is streamed with constant memory. The options are:

@li <b>mode</b>: integer - the permission bits. Default: 0o600.
@li <b>atomic</b>: bool - write to a temporary name in the same directory
and rename it into place on success; on error or cancel the temporary file
is removed. Default: true.
@li <b>exclusive</b>: bool - fail with error 54607 if the target exists.
With atomic, the target appears through a hard link, so only if absent.
@li <b>onProgress</b>: function(done, total) - called by the waiting thread
as the data moves. It may call cancel() on the transfer.
)*");
std::shared_ptr<SshTransfer> SshSession::start_upload(
    const std::string &local_path, const std::string &remote_path,
    const shcore::Dictionary_t &options) {
  return std::make_shared<SshTransfer>(m_session->start_upload(
      shcore::path::expand_user(local_path), remote_path,
      transfer_options(options, true)));
}

REGISTER_HELP_FUNCTION(startDownload, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_STARTDOWNLOAD, R"*(
Starts copying a file from the host to a local file over SFTP.

@param remotePath The file on the host.
@param localPath Where it goes locally.
@param options Optional dictionary with options for the copy.

@returns An SshTransfer; the data moves while a thread is in its wait().

Takes the options of startUpload(); mode is the local file's (not on
Windows).
)*");
std::shared_ptr<SshTransfer> SshSession::start_download(
    const std::string &remote_path, const std::string &local_path,
    const shcore::Dictionary_t &options) {
  return std::make_shared<SshTransfer>(m_session->start_download(
      remote_path, shcore::path::expand_user(local_path),
      transfer_options(options, false)));
}

REGISTER_HELP_FUNCTION(uploadFile, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_UPLOADFILE, R"*(
Copies a local file to the host and waits for it.

@param localPath The local file.
@param remotePath Where it goes on the host.
@param options Optional dictionary with the options of startUpload().

@returns The transfer's final poll() dictionary.
)*");
shcore::Value SshSession::upload_file(const std::string &local_path,
                                      const std::string &remote_path,
                                      const shcore::Dictionary_t &options) {
  return start_upload(local_path, remote_path, options)->wait({});
}

REGISTER_HELP_FUNCTION(downloadFile, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_DOWNLOADFILE, R"*(
Copies a file from the host to a local file and waits for it.

@param remotePath The file on the host.
@param localPath Where it goes locally.
@param options Optional dictionary with the options of startDownload().

@returns The transfer's final poll() dictionary.
)*");
shcore::Value SshSession::download_file(const std::string &remote_path,
                                        const std::string &local_path,
                                        const shcore::Dictionary_t &options) {
  return start_download(remote_path, local_path, options)->wait({});
}

REGISTER_HELP_FUNCTION(rename, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_RENAME, R"*(
Renames a file on the host over SFTP.

@param from The current remote path.
@param to The new remote path.
@param options Optional dictionary with options for the rename.

The options are:

@li <b>overwrite</b>: bool - replace an existing target, atomically where
the server offers posix-rename (OpenSSH does). Default: true. With false,
an existing target fails with error 54607; this is atomic where the server
offers hard links (OpenSSH does).
)*");
void SshSession::rename(const std::string &from, const std::string &to,
                        const shcore::Dictionary_t &options) {
  bool overwrite = true;
  if (options)
    shcore::Option_unpacker(options).optional("overwrite", &overwrite).end();
  m_session->rename(from, to, overwrite);
}

REGISTER_HELP_FUNCTION(link, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_LINK, R"*(
Makes a hard link on the host over SFTP.

@param from The existing remote path.
@param to The new name; error 54607 if it exists.
)*");
void SshSession::link(const std::string &from, const std::string &to) {
  m_session->link(from, to);
}

REGISTER_HELP_FUNCTION(stat, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_STAT, R"*(
Looks up a path on the host, following symbolic links.

@param path The remote path.

@returns A dictionary with type ("file", "directory", "symlink" or "other"),
size, mode (the permission bits), uid, gid and mtime (seconds since the
epoch); null if the path does not exist.
)*");
shcore::Value SshSession::stat(const std::string &path) {
  auto info = m_session->stat(path);
  if (!info) return shcore::Value::Null();

  auto result = shcore::make_dict();
  result->emplace("type", type_name(info->type));
  result->emplace("size", info->size);
  result->emplace("mode", info->mode);
  result->emplace("uid", info->uid);
  result->emplace("gid", info->gid);
  result->emplace("mtime", info->mtime);
  return shcore::Value(result);
}

REGISTER_HELP_FUNCTION(exists, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_EXISTS, R"*(
Tells whether a path exists on the host.

@param path The remote path.
)*");
bool SshSession::exists(const std::string &path) {
  return m_session->stat(path).has_value();
}

REGISTER_HELP_FUNCTION(remove, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_REMOVE, R"*(
Removes a file on the host.

@param path The remote path.
)*");
void SshSession::remove(const std::string &path) { m_session->remove(path); }

REGISTER_HELP_FUNCTION(makeDirectory, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_MAKEDIRECTORY, R"*(
Creates a directory on the host.

@param path The remote path.
@param options Optional dictionary with options for the directory.

The options are:

@li <b>mode</b>: integer - the permission bits, cut by the server's umask.
Default: 0o755.
@li <b>parents</b>: bool - create missing parents too, and do not fail if
the directory exists, as mkdir -p. Default: false, an existing path fails
with error 54607.
)*");
void SshSession::make_directory(const std::string &path,
                                const shcore::Dictionary_t &options) {
  int64_t mode = 0755;
  bool parents = false;
  if (options) {
    shcore::Option_unpacker(options)
        .optional("mode", &mode)
        .optional("parents", &parents)
        .end();
  }
  m_session->make_directory(path, to_mode(mode, "Option 'mode'"), parents);
}

REGISTER_HELP_FUNCTION(chmod, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_CHMOD, R"*(
Changes the permission bits of a path on the host.

@param path The remote path.
@param mode The permission bits, such as 0o640.
)*");
void SshSession::chmod(const std::string &path, int64_t mode) {
  m_session->chmod(path, to_mode(mode, "The mode"));
}

REGISTER_HELP_FUNCTION(chown, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_CHOWN, R"*(
Changes the owner of a path on the host, where the server allows it.

@param path The remote path.
@param uid The numeric user id.
@param gid The numeric group id.
)*");
void SshSession::chown(const std::string &path, int64_t uid, int64_t gid) {
  if (uid < 0 || gid < 0 || uid > 0xFFFFFFFFLL || gid > 0xFFFFFFFFLL)
    throw shcore::Exception::argument_error("Invalid uid or gid.");
  m_session->chown(path, static_cast<uint32_t>(uid), static_cast<uint32_t>(gid));
}

REGISTER_HELP_FUNCTION(isOpen, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_ISOPEN, R"*(
Tells whether the session is connected.
)*");
bool SshSession::is_open() const { return m_session->is_open(); }

REGISTER_HELP_FUNCTION(close, SshSession);
REGISTER_HELP_FUNCTION_TEXT(SSHSESSION_CLOSE, R"*(
Closes the session and every command and transfer on it.

Calls running in other threads fail with error 54606 or 54604. Closing a
closed session does nothing.
)*");
void SshSession::close() { m_session->close(); }

}  // namespace mysqlsh
