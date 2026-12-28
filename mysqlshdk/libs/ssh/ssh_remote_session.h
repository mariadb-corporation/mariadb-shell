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

#ifndef MYSQLSHDK_LIBS_SSH_SSH_REMOTE_SESSION_H_
#define MYSQLSHDK_LIBS_SSH_SSH_REMOTE_SESSION_H_

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <fstream>
#include <functional>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <vector>

#include "mysqlshdk/libs/ssh/ssh_errors.h"

// libssh types, so that this header does not pull libssh in
struct ssh_session_struct;
struct ssh_channel_struct;
struct sftp_session_struct;
struct sftp_file_struct;

namespace mysqlshdk {
namespace ssh {

/** Asked for a secret when it is needed; nothing when there is none. */
using Secret_provider = std::function<std::optional<std::string>()>;

/** How to reach and log in to one host. */
struct Remote_host_options {
  std::string host;
  int port = 22;
  // Empty: the local user name.
  std::string user;

  // The private key to log in with. Empty: the keys of the ssh-agent, if
  // SSH_AUTH_SOCK is set.
  std::string key_file;
  // Asked for the key's passphrase when the key cannot be loaded without one.
  Secret_provider passphrase;
  // Asked for a password when the key or agent did not get in; used for the
  // "password" method and for keyboard-interactive prompts.
  Secret_provider password;

  // The expected host key fingerprint, "SHA256:<base64>" as OpenSSH prints
  // it (the "SHA256:" prefix and trailing '=' are optional). When set, any
  // other key fails with SHERR_SSH_HOST_KEY_MISMATCH.
  std::string host_key;
  // With no host_key, accept whatever key the server has. One of the two is
  // required.
  bool accept_new_host_key = false;
};

/**
 * How to open an Ssh_remote_session. Nothing is read from ~/.ssh/config or
 * ~/.ssh/known_hosts, and nothing is ever prompted for on a terminal.
 */
struct Remote_session_options : Remote_host_options {
  // One bastion to connect through (ProxyJump), POSIX only.
  std::optional<Remote_host_options> jump;

  // Connect and handshake, in milliseconds.
  int connect_timeout_ms = 10000;
  // Any single wait on the server after connecting, in milliseconds.
  int io_timeout_ms = 60000;
  // Attempts at connecting when the host is unreachable or times out.
  int connect_attempts = 1;
  int retry_delay_ms = 2000;
  // Idle keepalive, in milliseconds; 0 for none.
  int keepalive_interval_ms = 30000;

  // Told what the connect is doing: "connecting", "retrying",
  // "verifying_host_key", "authenticating", "connected", with a detail.
  std::function<void(const std::string &state, const std::string &detail)>
      on_status;
};

class Ssh_remote_session;

/** Thrown out of the session's internals; carries an SHERR_SSH_* code. */
[[noreturn]] void raise_ssh_error(int code, const std::string &message);

/**
 * A command running on the host. Every method may be called from any
 * thread. Output moves only while some thread reads, waits or polls.
 */
class Ssh_remote_command final {
 public:
  struct Options {
    bool pty = false;
    std::string term = "xterm";
    int cols = 80;
    int rows = 24;
    bool echo = false;
    // The command line is one simple command, run with exec so that it
    // keeps the process id (a list of arguments). A command line with shell
    // syntax runs in the shell instead.
    bool exec = false;
    // Gets the output instead of read_new(); called by the thread that
    // reads or waits, with no lock held.
    std::function<void(bool is_stderr, const std::string &data)> on_output;
  };

  struct Status {
    bool running = true;
    bool cancelled = false;
    std::optional<int> exit_code;
    std::string exit_signal;
    uint64_t out_bytes = 0;
    uint64_t err_bytes = 0;
    uint64_t out_lines = 0;
    uint64_t err_lines = 0;
    double elapsed = 0;  // seconds
    // Seconds since the last byte of output (since the start if none yet).
    double last_output_at = 0;
    // The remote process id, which is also its process group; known once
    // the command has started.
    std::optional<int64_t> pid;
  };

  struct Output {
    std::string out;
    std::string err;
    bool eof = false;
  };

  Ssh_remote_command(const Ssh_remote_command &) = delete;
  Ssh_remote_command &operator=(const Ssh_remote_command &) = delete;
  ~Ssh_remote_command();

  /** Queues data for the command's standard input. Never logged. */
  void write(const std::string &data);

  /** Sends EOF on standard input once everything queued has been sent. */
  void close_stdin();

  /**
   * What arrived since the last call, waiting up to timeout_ms (0: not at
   * all, negative: until something arrives or the output ends).
   */
  Output read_new(int64_t timeout_ms);

  /** The status, without waiting; moves data along if the session is free. */
  Status poll();

  /**
   * Waits until the command ends (negative timeout_ms: no limit). Returns
   * the status if it ended, nothing on timeout. Raises if the connection
   * was lost.
   */
  std::optional<Status> wait(int64_t timeout_ms);

  /** Sends a signal, named without "SIG": "TERM", "KILL", "INT", ... */
  void signal(const std::string &name);

  /**
   * Kills the command's process group and closes the channel. Waiting
   * threads return at once.
   */
  void cancel();

 private:
  friend class Ssh_remote_session;
  Ssh_remote_command(std::shared_ptr<Ssh_remote_session> owner,
                     ssh_channel_struct *channel, Options options,
                     std::string marker);

  // With the session's lock held.
  void pump();
  void fail(int code, const std::string &message);
  // Without any lock held. With unread_wakes, output kept for read_new()
  // ends the wait.
  void drive(int wait_ms, bool unread_wakes = true);
  void deliver();
  void throw_if_failed();
  Status status_locked() const;
  // Takes the process id line out of the command's first output.
  void take_pid_line(std::string *data, bool stream_ended);
  // Sends the signal to the process group with kill(1), as many servers
  // refuse SSH signal requests; false if the process id is not known or the
  // kill could not be started.
  bool kill_group(const std::string &sig);
  // Reads output until the process id is known; false if the command ended.
  bool learn_pid();

  std::shared_ptr<Ssh_remote_session> m_owner;
  ssh_channel_struct *m_channel;
  Options m_options;
  // One of the session's own kill(1) commands.
  std::atomic<bool> m_helper{false};
  std::chrono::steady_clock::time_point m_started;

  mutable std::mutex m_state_mutex;  // guards what follows
  std::string m_stdin;
  size_t m_stdin_offset = 0;
  bool m_close_stdin = false;
  bool m_eof_sent = false;
  Output m_unread;
  std::deque<std::pair<bool, std::string>> m_undelivered;
  Status m_status;
  std::chrono::steady_clock::time_point m_last_output;
  const std::string m_marker;
  bool m_marker_done = false;
  std::string m_marker_buffer;
  bool m_finished = false;
  double m_elapsed_at_end = 0;
  int m_error_code = 0;
  std::string m_error;

  std::mutex m_deliver_mutex;
  std::condition_variable m_changed;
};

/**
 * A file copied between this machine and the host. Every method may be
 * called from any thread. Data moves only while some thread waits.
 */
class Ssh_remote_transfer final {
 public:
  struct Options {
    uint32_t mode = 0600;
    bool exclusive = false;
    bool atomic = true;
    std::function<void(uint64_t done, uint64_t total)> on_progress;
  };

  enum class State { RUNNING, DONE, FAILED, CANCELLED };

  struct Status {
    State state = State::RUNNING;
    uint64_t bytes_done = 0;
    uint64_t bytes_total = 0;
    double elapsed = 0;
    int error_code = 0;
    std::string error;
  };

  Ssh_remote_transfer(const Ssh_remote_transfer &) = delete;
  Ssh_remote_transfer &operator=(const Ssh_remote_transfer &) = delete;
  ~Ssh_remote_transfer();

  Status poll() const;

  /**
   * Moves the data until done (negative timeout_ms: no limit). Returns the
   * status when finished, nothing on timeout. Raises the error if it failed.
   */
  std::optional<Status> wait(int64_t timeout_ms);

  /** Stops it and removes what it wrote. */
  void cancel();

 private:
  friend class Ssh_remote_session;
  Ssh_remote_transfer(std::shared_ptr<Ssh_remote_session> owner, bool upload,
                      std::string local_path, std::string remote_path,
                      Options options);

  // With the session's lock held.
  void open_locked();
  bool step_locked();  // true when the data is all through
  void finish_locked();
  void abort_locked();
  void set_failed(int code, const std::string &message);

  std::shared_ptr<Ssh_remote_session> m_owner;
  const bool m_upload;
  const std::string m_local_path;
  const std::string m_remote_path;
  Options m_options;
  std::chrono::steady_clock::time_point m_started;

  // Used under the session's lock only.
  bool m_opened = false;
  sftp_file_struct *m_file = nullptr;
  // The SFTP the file was opened on.
  sftp_session_struct *m_sftp = nullptr;
  std::fstream m_local;
  std::string m_local_target;  // where the local data goes (download)
  std::string m_remote_target;  // where the remote data goes (upload)
  uint64_t m_offset = 0;

  std::atomic<bool> m_cancel{false};
  mutable std::mutex m_state_mutex;
  Status m_status;
  std::mutex m_wait_mutex;
};

struct Remote_file_info {
  enum class Type { FILE, DIRECTORY, SYMLINK, OTHER };
  Type type = Type::OTHER;
  uint64_t size = 0;
  uint32_t mode = 0;  // permission bits only, e.g. 0644
  uint32_t uid = 0;
  uint32_t gid = 0;
  uint64_t mtime = 0;  // seconds since the epoch
};

/**
 * An SSH connection for running commands and copying files, built on libssh
 * without any of the shell's console or tunnel machinery.
 *
 * Errors are shcore::Error with one of the SHERR_SSH_* codes; arguments that
 * are wrong are std::invalid_argument.
 *
 * Any thread may use a session, and several commands and transfers may run
 * on it at once: every call takes the session's lock for a short slice only.
 * close() may be called from any thread.
 *
 * Neither commands, their input, nor secrets are logged.
 */
class Ssh_remote_session final
    : public std::enable_shared_from_this<Ssh_remote_session> {
 public:
  /** Connects, checks the host key and logs in. */
  static std::shared_ptr<Ssh_remote_session> open(
      Remote_session_options options);

  Ssh_remote_session(const Ssh_remote_session &) = delete;
  Ssh_remote_session &operator=(const Ssh_remote_session &) = delete;
  ~Ssh_remote_session();

  /** The server's host key fingerprint, "SHA256:<base64>". */
  const std::string &host_key() const { return m_host_key; }
  /** The bastion's, when connected through one. */
  const std::string &jump_host_key() const { return m_jump_host_key; }

  const std::string &host() const { return m_options.host; }
  int port() const { return m_options.port; }
  const std::string &user() const { return m_options.user; }

  bool is_open() const;

  /** Closes the connection; safe to call more than once. */
  void close();

  /**
   * Starts a command line through the user's login shell. Commands and
   * their input are never logged.
   */
  std::shared_ptr<Ssh_remote_command> start(const std::string &command,
                                            Ssh_remote_command::Options options);

  std::shared_ptr<Ssh_remote_transfer> start_upload(
      const std::string &local_path, const std::string &remote_path,
      Ssh_remote_transfer::Options options);

  std::shared_ptr<Ssh_remote_transfer> start_download(
      const std::string &remote_path, const std::string &local_path,
      Ssh_remote_transfer::Options options);

  /** Writes a whole file; the mode is set before any data is written. */
  void write_file(const std::string &path, const std::string &data,
                  uint32_t mode, bool exclusive, bool atomic);

  /**
   * Writes into an existing file from its start, never creating it
   * (SHERR_SSH_FILE_NOT_FOUND if it is gone); without truncate, the rest of
   * a longer file stays.
   */
  void update_file(const std::string &path, const std::string &data,
                   bool truncate);

  std::string read_file(const std::string &path);

  /** A hard link; SHERR_SSH_FILE_EXISTS if the target exists. */
  void link(const std::string &from, const std::string &to);

  /**
   * With overwrite, replaces the target atomically where the server has
   * posix-rename; without it, fails with SHERR_SSH_FILE_EXISTS if the target
   * exists.
   */
  void rename(const std::string &from, const std::string &to, bool overwrite);

  /** Follows symbolic links. Nothing when the path does not exist. */
  std::optional<Remote_file_info> stat(const std::string &path);

  void remove(const std::string &path);

  void make_directory(const std::string &path, uint32_t mode, bool parents);

  void chmod(const std::string &path, uint32_t mode);

  void chown(const std::string &path, uint32_t uid, uint32_t gid);

  /** Quotes one argument for a POSIX shell. */
  static std::string quote_argument(const std::string &arg);

  /** Joins argv into a command line for a POSIX shell. */
  static std::string quote_argv(const std::vector<std::string> &argv);

 private:
  friend class Ssh_remote_command;
  friend class Ssh_remote_transfer;
  struct Jump_context;

  explicit Ssh_remote_session(Remote_session_options options);

  void connect();
  void connect_once();
  void status(const std::string &state, const std::string &detail = {});
  void check_open() const;
  void set_timeout(int timeout_ms);
  void keepalive_loop();
  sftp_session_struct *sftp();
  void reset_sftp();
  std::string endpoint() const;
  // The session's last error, for a message.
  std::string session_error() const;
  [[noreturn]] void throw_session_error(const std::string &context);
  // What the last SFTP call failed with. Taken before anything else is
  // asked of the server, as that replaces it.
  struct Sftp_failure {
    int code;
    std::string error;
    // The server answered the call; otherwise code and error are stale.
    bool answered;
    // The SFTP server ended (it was killed or crashed): the session itself
    // may be fine.
    bool server_ended;
    // The call was on an SFTP that has been replaced since: the current one
    // is not at fault.
    bool replaced;
  };
  // Of the session's SFTP, or of the one an open file belongs to.
  Sftp_failure sftp_failure(sftp_session_struct *of = nullptr);
  // Before an SFTP call, so that its failure can be told from an older one.
  void forget_sftp_answer();
  [[noreturn]] void throw_sftp_error(const std::string &context,
                                     const std::string &path);
  [[noreturn]] void throw_sftp_error(const std::string &context,
                                     const std::string &path,
                                     const Sftp_failure &failure);
  bool exists_locked(const std::string &path);
  void link_or_rename_locked(const std::string &from, const std::string &to,
                             bool overwrite);
  std::string temp_name(const std::string &path) const;
  void write_all_locked(sftp_file_struct *file, const std::string &data,
                        const std::string &path);
  void mark_activity();
  // Kills the process groups of the commands still running.
  void kill_running_commands();

  Remote_session_options m_options;
  ssh_session_struct *m_session = nullptr;
  sftp_session_struct *m_sftp = nullptr;
  // Given up after an error, freed on close: open files may still use them.
  std::vector<sftp_session_struct *> m_retired_sftp;
  // The session's error text while no SFTP call has failed with an answer.
  std::string m_no_answer;
  std::string m_host_key;
  std::string m_jump_host_key;
  std::unique_ptr<Jump_context> m_jump;
  // The socket, to shut it down from close() while another thread waits on
  // it; -1 when not connected.
  std::atomic<int64_t> m_socket{-1};
  std::atomic<bool> m_closing{false};
  mutable std::mutex m_mutex;
  std::mutex m_close_mutex;

  std::mutex m_commands_mutex;
  std::vector<std::weak_ptr<Ssh_remote_command>> m_commands;

  std::atomic<int64_t> m_last_activity{0};
  std::thread m_keepalive;
  std::mutex m_keepalive_mutex;
  std::condition_variable m_keepalive_cv;
  bool m_keepalive_stop = false;
};

}  // namespace ssh
}  // namespace mysqlshdk

#endif  // MYSQLSHDK_LIBS_SSH_SSH_REMOTE_SESSION_H_
