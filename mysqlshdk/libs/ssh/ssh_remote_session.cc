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

#include "mysqlshdk/libs/ssh/ssh_remote_session.h"

#include <fcntl.h>
#include <sys/stat.h>

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#else
#include <arpa/inet.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <sys/socket.h>
#include <unistd.h>
#endif

#include <algorithm>
#include <cerrno>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <random>
#include <stdexcept>
#include <utility>

#ifndef _MSC_VER
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wconversion"
#endif
#include <libssh/libssh.h>
#include <libssh/sftp.h>
#ifndef _MSC_VER
#pragma GCC diagnostic pop
#endif

#include "mysqlshdk/libs/ssh/ssh_common.h"
#include "mysqlshdk/libs/ssh/ssh_session.h"
#include "mysqlshdk/libs/utils/error.h"
#include "mysqlshdk/libs/utils/logger.h"
#include "mysqlshdk/libs/utils/utils_file.h"
#include "mysqlshdk/libs/utils/utils_general.h"
#include "mysqlshdk/libs/utils/utils_path.h"
#include "mysqlshdk/libs/utils/utils_string.h"

#if LIBSSH_VERSION_INT < SSH_VERSION_INT(0, 11, 0)
#error "The remote SSH session needs libssh 0.11 or later (SFTP aio)."
#endif

namespace mysqlshdk {
namespace ssh {

namespace {

using Clock = std::chrono::steady_clock;
namespace fs = std::filesystem;

// How many SFTP read or write requests are in flight at once.
constexpr size_t k_sftp_requests_in_flight = 16;
// The largest SFTP request when the server does not say.
constexpr size_t k_sftp_default_chunk = 32 * 1024;
// The most standard input one pump writes, so a pump stays short.
constexpr size_t k_pump_write_budget = 1024 * 1024;
// How long a waiting thread sleeps on the socket, without any lock, before
// it looks again; also how quickly it notices a cancel.
constexpr int k_wait_slice_ms = 20;
// The bridge to a bastion stops reading a side once this much is pending.
constexpr size_t k_bridge_high_water = 256 * 1024;

int64_t now_ms() {
  return std::chrono::duration_cast<std::chrono::milliseconds>(
             Clock::now().time_since_epoch())
      .count();
}

double seconds_since(Clock::time_point t) {
  return std::chrono::duration<double>(Clock::now() - t).count();
}

bool contains_timeout(const std::string &message) {
  return message.find("imeout") != std::string::npos ||
         message.find("imed out") != std::string::npos;
}

// Gives the key's passphrase to libssh. A callback is required even with no
// passphrase: without one, OpenSSL asks on the terminal.
struct Passphrase_data {
  const std::string *passphrase = nullptr;
};

int passphrase_callback(const char * /*prompt*/, char *buf, size_t len,
                        int /*echo*/, int /*verify*/, void *userdata) {
  const auto data = static_cast<Passphrase_data *>(userdata);
  if (!data || !data->passphrase || len == 0) return -1;
  const auto &pass = *data->passphrase;
  if (pass.size() >= len) return -1;
  memcpy(buf, pass.data(), pass.size());
  buf[pass.size()] = '\0';
  return 0;
}

// The base64 part of an OpenSSH SHA256 fingerprint, for comparing.
std::string normalize_fingerprint(std::string fp) {
  fp = shcore::str_strip(fp);
  if (shcore::str_ibeginswith(fp, "SHA256:")) fp = fp.substr(7);
  while (!fp.empty() && fp.back() == '=') fp.pop_back();
  return fp;
}

std::string endpoint_of(const Remote_host_options &o) {
  if (o.host.find(':') != std::string::npos)
    return "[" + o.host + "]:" + std::to_string(o.port);
  return o.host + ":" + std::to_string(o.port);
}

std::string random_suffix() {
  static std::mutex mutex;
  static std::mt19937_64 rng{std::random_device{}()};
  std::lock_guard<std::mutex> lock(mutex);
  char buf[17];
  snprintf(buf, sizeof(buf), "%016llx",
           static_cast<unsigned long long>(rng()));
  return buf;
}

// ---------------------------------------------------------------------------
// Sockets

void close_socket(socket_t fd) {
  if (fd == SSH_INVALID_SOCKET) return;
#ifdef _WIN32
  ::closesocket(fd);
#else
  ::close(fd);
#endif
}

void shutdown_socket(int64_t fd) {
  if (fd < 0) return;
#ifdef _WIN32
  ::shutdown(static_cast<SOCKET>(fd), SD_BOTH);
#else
  ::shutdown(static_cast<int>(fd), SHUT_RDWR);
#endif
}

bool would_block() {
#ifdef _WIN32
  return WSAGetLastError() == WSAEWOULDBLOCK;
#else
  return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR;
#endif
}

void set_non_blocking(socket_t fd) {
#ifdef _WIN32
  u_long on = 1;
  ioctlsocket(fd, FIONBIO, &on);
#else
  fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK);
#endif
}

void set_no_delay(socket_t fd) {
  int on = 1;
  setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, reinterpret_cast<const char *>(&on),
             sizeof(on));
}

// Lets the kernel find a dead peer: probes after interval_s of silence, and
// unacknowledged data gives up after a few intervals.
void set_tcp_keepalive(socket_t fd, int interval_s) {
  if (fd == SSH_INVALID_SOCKET || interval_s <= 0) return;
  int on = 1;
  setsockopt(fd, SOL_SOCKET, SO_KEEPALIVE, reinterpret_cast<const char *>(&on),
             sizeof(on));
  [[maybe_unused]] int idle = interval_s;
  [[maybe_unused]] int probe = std::max(1, interval_s / 3);
  [[maybe_unused]] int count = 3;
#if defined(TCP_KEEPIDLE)
  setsockopt(fd, IPPROTO_TCP, TCP_KEEPIDLE,
             reinterpret_cast<const char *>(&idle), sizeof(idle));
#elif defined(TCP_KEEPALIVE)
  setsockopt(fd, IPPROTO_TCP, TCP_KEEPALIVE,
             reinterpret_cast<const char *>(&idle), sizeof(idle));
#endif
#if defined(TCP_KEEPINTVL)
  setsockopt(fd, IPPROTO_TCP, TCP_KEEPINTVL,
             reinterpret_cast<const char *>(&probe), sizeof(probe));
#endif
#if defined(TCP_KEEPCNT)
  setsockopt(fd, IPPROTO_TCP, TCP_KEEPCNT,
             reinterpret_cast<const char *>(&count), sizeof(count));
#endif
#if defined(TCP_USER_TIMEOUT)
  unsigned int user_timeout = static_cast<unsigned int>(interval_s) * 3000u;
  setsockopt(fd, IPPROTO_TCP, TCP_USER_TIMEOUT,
             reinterpret_cast<const char *>(&user_timeout),
             sizeof(user_timeout));
#endif
}

// Waits until one of the sockets is readable (or writable, where asked), or
// the time passes. Takes no lock.
void wait_sockets(const std::vector<std::pair<int64_t, bool>> &fds,
                  int timeout_ms) {
  std::vector<pollfd> polls;
  for (const auto &[fd, want_write] : fds) {
    if (fd < 0) continue;
    pollfd p{};
    p.fd = static_cast<socket_t>(fd);
    p.events = POLLIN | (want_write ? POLLOUT : 0);
    polls.push_back(p);
  }
  if (polls.empty()) {
    std::this_thread::sleep_for(std::chrono::milliseconds(timeout_ms));
    return;
  }
#ifdef _WIN32
  WSAPoll(polls.data(), static_cast<ULONG>(polls.size()), timeout_ms);
#else
  ::poll(polls.data(), static_cast<nfds_t>(polls.size()), timeout_ms);
#endif
}

// A connected pair of loopback TCP sockets, the same on every platform. The
// accepted end is checked to be the one we connected, so that no other local
// process can slip in.
std::pair<socket_t, socket_t> loopback_pair() {
  auto fail = [](const char *what) {
    throw std::runtime_error(std::string("Unable to set up the bastion "
                                         "bridge: ") +
                             what);
  };

  socket_t listener = ::socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (listener == SSH_INVALID_SOCKET) fail("socket");
  shcore::on_leave_scope close_listener([listener]() { close_socket(listener); });

  sockaddr_in addr{};
  addr.sin_family = AF_INET;
  addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  addr.sin_port = 0;
  if (::bind(listener, reinterpret_cast<sockaddr *>(&addr), sizeof(addr)) != 0)
    fail("bind");
  if (::listen(listener, 4) != 0) fail("listen");
  socklen_t len = sizeof(addr);
  if (::getsockname(listener, reinterpret_cast<sockaddr *>(&addr), &len) != 0)
    fail("getsockname");

  socket_t outer = ::socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (outer == SSH_INVALID_SOCKET) fail("socket");
  if (::connect(outer, reinterpret_cast<sockaddr *>(&addr), sizeof(addr)) !=
      0) {
    close_socket(outer);
    fail("connect");
  }
  sockaddr_in local{};
  len = sizeof(local);
  ::getsockname(outer, reinterpret_cast<sockaddr *>(&local), &len);

  for (int attempt = 0; attempt < 8; ++attempt) {
    wait_sockets({{static_cast<int64_t>(listener), false}}, 2000);
    sockaddr_in peer{};
    len = sizeof(peer);
    socket_t inner =
        ::accept(listener, reinterpret_cast<sockaddr *>(&peer), &len);
    if (inner == SSH_INVALID_SOCKET) break;
    if (peer.sin_port == local.sin_port &&
        peer.sin_addr.s_addr == htonl(INADDR_LOOPBACK)) {
      set_no_delay(inner);
      set_no_delay(outer);
      return {inner, outer};
    }
    close_socket(inner);  // someone else's
  }
  close_socket(outer);
  fail("accept");
}

// ---------------------------------------------------------------------------
// Host key and authentication, for the target and the bastion alike

std::string host_key_of(ssh_session session, const std::string &where) {
  ssh_key server_key = nullptr;
  if (ssh_get_server_publickey(session, &server_key) != SSH_OK)
    raise_ssh_error(SHERR_SSH_UNREACHABLE, "Unable to get the host key of " +
                                               where + ": " +
                                               ssh_get_error(session));
  shcore::on_leave_scope free_key([server_key]() { ssh_key_free(server_key); });

  unsigned char *hash = nullptr;
  size_t hash_len = 0;
  if (ssh_get_publickey_hash(server_key, SSH_PUBLICKEY_HASH_SHA256, &hash,
                             &hash_len) != SSH_OK)
    raise_ssh_error(SHERR_SSH_UNREACHABLE,
                    "Unable to hash the host key of " + where + ".");
  shcore::on_leave_scope free_hash([&hash]() { ssh_clean_pubkey_hash(&hash); });

  char *fp =
      ssh_get_fingerprint_hash(SSH_PUBLICKEY_HASH_SHA256, hash, hash_len);
  if (!fp)
    raise_ssh_error(SHERR_SSH_UNREACHABLE,
                    "Unable to format the host key of " + where + ".");
  std::string result = fp;
  ssh_string_free_char(fp);
  return result;
}

void check_host_key(const Remote_host_options &o, const std::string &actual,
                    const std::string &where) {
  if (!o.host_key.empty() &&
      normalize_fingerprint(o.host_key) != normalize_fingerprint(actual)) {
    log_warning("SSH remote: host key mismatch for %s: got %s", where.c_str(),
                actual.c_str());
    raise_ssh_error(
        SHERR_SSH_HOST_KEY_MISMATCH,
        "The host key of " + where + " has changed: expected " + o.host_key +
            ", the server has " + actual +
            ". If the host was rebuilt, store the new key; otherwise "
            "something may be intercepting the connection.");
  }
}

std::string who(const Remote_host_options &o) {
  return (o.user.empty() ? std::string("the local user") : o.user) + "@" +
         endpoint_of(o);
}

[[noreturn]] void auth_lost(ssh_session session, const std::string &where) {
  raise_ssh_error(SHERR_SSH_CONNECTION_LOST,
                  "The connection to " + where +
                      " was lost while logging in: " + ssh_get_error(session));
}

bool try_password(ssh_session session, const Remote_host_options &o,
                  int methods, std::string *tried) {
  if (!o.password) return false;
  if (!(methods & (SSH_AUTH_METHOD_PASSWORD | SSH_AUTH_METHOD_INTERACTIVE)))
    return false;

  std::optional<std::string> pass = o.password();
  if (!pass) return false;
  shcore::on_leave_scope clear([&pass]() { shcore::clear_buffer(*pass); });

  if (methods & SSH_AUTH_METHOD_PASSWORD) {
    *tried += (tried->empty() ? "" : ", ") + std::string("a password");
    int rc = ssh_userauth_password(session, nullptr, pass->c_str());
    if (rc == SSH_AUTH_SUCCESS) return true;
    if (rc == SSH_AUTH_ERROR && !ssh_is_connected(session))
      auth_lost(session, endpoint_of(o));
  }

  if (methods & SSH_AUTH_METHOD_INTERACTIVE) {
    if (tried->find("keyboard") == std::string::npos)
      *tried += (tried->empty() ? "" : ", ") +
                std::string("keyboard-interactive");
    int rc = ssh_userauth_kbdint(session, nullptr, nullptr);
    for (int rounds = 0; rc == SSH_AUTH_INFO && rounds < 10; ++rounds) {
      const int n = ssh_userauth_kbdint_getnprompts(session);
      for (int i = 0; i < n; ++i) {
        char echo = 0;
        ssh_userauth_kbdint_getprompt(session, static_cast<unsigned>(i), &echo);
        // Hidden prompts get the password; visible ones nothing.
        ssh_userauth_kbdint_setanswer(session, static_cast<unsigned>(i),
                                      echo ? "" : pass->c_str());
      }
      rc = ssh_userauth_kbdint(session, nullptr, nullptr);
    }
    if (rc == SSH_AUTH_SUCCESS) return true;
    if (rc == SSH_AUTH_ERROR && !ssh_is_connected(session))
      auth_lost(session, endpoint_of(o));
  }
  return false;
}

void authenticate(ssh_session session, const Remote_host_options &o) {
  const std::string where = endpoint_of(o);
  std::string tried;
  std::string detail;

  // Asks the server which methods it takes; rarely, lets us in.
  int rc = ssh_userauth_none(session, nullptr);
  if (rc == SSH_AUTH_SUCCESS) return;
  if (rc == SSH_AUTH_ERROR && !ssh_is_connected(session))
    auth_lost(session, where);
  const int methods = ssh_userauth_list(session, nullptr);

  if (!o.key_file.empty()) {
    tried = "the key " + o.key_file;
    ssh_key key = nullptr;
    Passphrase_data none;
    rc = ssh_pki_import_privkey_file(o.key_file.c_str(), nullptr,
                                     passphrase_callback, &none, &key);
    if (rc != SSH_OK) {
      std::optional<std::string> pass;
      if (o.passphrase) pass = o.passphrase();
      if (!pass)
        raise_ssh_error(SHERR_SSH_AUTH_FAILED,
                        "Unable to load the key " + o.key_file +
                            ": it is invalid or needs a passphrase, and none "
                            "was given (option 'passphrase', or the secret "
                            "store).");
      shcore::on_leave_scope clear([&pass]() { shcore::clear_buffer(*pass); });
      Passphrase_data with{&*pass};
      rc = ssh_pki_import_privkey_file(o.key_file.c_str(), nullptr,
                                       passphrase_callback, &with, &key);
      if (rc != SSH_OK)
        raise_ssh_error(SHERR_SSH_AUTH_FAILED,
                        "Unable to load the key " + o.key_file +
                            ": the passphrase is wrong or the key is invalid.");
    }
    shcore::on_leave_scope free_key([key]() { ssh_key_free(key); });

    if (methods & SSH_AUTH_METHOD_PUBLICKEY) {
      rc = ssh_userauth_publickey(session, nullptr, key);
      if (rc == SSH_AUTH_SUCCESS) return;
      if (rc == SSH_AUTH_ERROR && !ssh_is_connected(session))
        auth_lost(session, where);
    }
  } else {
#ifndef _WIN32
    const char *sock = getenv("SSH_AUTH_SOCK");
    const bool have_agent = sock && *sock;
#else
    const bool have_agent = true;
#endif
    if (have_agent && (methods & SSH_AUTH_METHOD_PUBLICKEY)) {
      tried = "the ssh-agent's keys";
      rc = ssh_userauth_agent(session, nullptr);
      if (rc == SSH_AUTH_SUCCESS) return;
      if (rc == SSH_AUTH_ERROR) {
        if (!ssh_is_connected(session)) auth_lost(session, where);
        detail = std::string(" (ssh-agent: ") + ssh_get_error(session) + ")";
      }
    } else if (!have_agent) {
      detail = " (no key file was given and SSH_AUTH_SOCK is not set)";
    }
  }

  if (try_password(session, o, methods, &tried)) return;

  raise_ssh_error(SHERR_SSH_AUTH_FAILED,
                  "Authentication as " + who(o) + " failed" +
                      (tried.empty() ? std::string(": no usable method")
                                     : ": the server refused " + tried) +
                      detail + ". Check the user name and that the key is "
                               "authorized on the host.");
}

void prepare_session(ssh_session session, const Remote_host_options &o,
                     int timeout_ms) {
  auto check = [session](int rc, const char *what) {
    if (rc != SSH_OK)
      throw std::invalid_argument(std::string("Invalid SSH ") + what + ": " +
                                  ssh_get_error(session));
  };
  int no = 0;
  // Only what the caller passes counts: no ~/.ssh/config.
  check(ssh_options_set(session, SSH_OPTIONS_PROCESS_CONFIG, &no), "option");
  check(ssh_options_set(session, SSH_OPTIONS_HOST, o.host.c_str()), "host");
  unsigned int port = static_cast<unsigned int>(o.port);
  check(ssh_options_set(session, SSH_OPTIONS_PORT, &port), "port");
  if (!o.user.empty())
    check(ssh_options_set(session, SSH_OPTIONS_USER, o.user.c_str()), "user");
  try {
    set_allowed_algorithms(session);
  } catch (const std::exception &e) {
    throw std::invalid_argument(e.what());
  }
  long sec = timeout_ms / 1000;
  long usec = (timeout_ms % 1000) * 1000L;
  ssh_options_set(session, SSH_OPTIONS_TIMEOUT, &sec);
  ssh_options_set(session, SSH_OPTIONS_TIMEOUT_USEC, &usec);
  ssh_set_blocking(session, 1);
}

void validate_host(const Remote_host_options &o, const char *what) {
  const std::string w = what;
  if (o.host.empty())
    throw std::invalid_argument("The " + w + " host must not be empty.");
  if (o.port <= 0 || o.port > 65535)
    throw std::invalid_argument("The " + w +
                                " port must be between 1 and 65535.");
  if (o.host_key.empty() && !o.accept_new_host_key)
    throw std::invalid_argument(
        "Either the expected host key or accepting a new host key is "
        "required for the " +
        w + " host.");
  if (!o.host_key.empty() && normalize_fingerprint(o.host_key).empty())
    throw std::invalid_argument("The expected host key of the " + w +
                                " host is empty.");
  if (!o.key_file.empty() && !shcore::is_file(o.key_file))
    throw std::invalid_argument("The key file " + o.key_file +
                                " does not exist.");
}

const char *const k_signals[] = {"ABRT", "ALRM", "FPE",  "HUP",  "ILL",
                                 "INT",  "KILL", "PIPE", "QUIT", "SEGV",
                                 "TERM", "USR1", "USR2"};

}  // namespace

void raise_ssh_error(int code, const std::string &message) {
  throw shcore::Error(message, code);
}

// ---------------------------------------------------------------------------
// The bridge to a bastion: a direct-tcpip channel on the bastion's session,
// carried to the target's session through a loopback socket pair.

struct Ssh_remote_session::Jump_context {
  std::shared_ptr<Ssh_remote_session> bastion;
  ssh_channel channel = nullptr;
  socket_t inner = SSH_INVALID_SOCKET;
  std::thread thread;
  std::atomic<bool> stop{false};

  ~Jump_context() {
    stop = true;
    if (thread.joinable()) thread.join();
    if (channel) {
      std::lock_guard<std::mutex> lock(bastion->m_mutex);
      if (bastion->m_session) {
        ssh_channel_close(channel);
        ssh_channel_free(channel);
      }
    }
    close_socket(inner);
    if (bastion) bastion->close();
  }

  void run() {
    set_non_blocking(inner);
    std::string to_channel;
    std::string to_socket;
    std::vector<char> buffer(64 * 1024);
    bool socket_eof = false;
    bool channel_done = false;

    while (!stop) {
      wait_sockets({{static_cast<int64_t>(inner), !to_socket.empty()},
                    {bastion->m_socket.load(), false}},
                   k_wait_slice_ms);

      // The target's side to us.
      if (!socket_eof && to_channel.size() < k_bridge_high_water) {
        for (;;) {
          auto n = ::recv(inner, buffer.data(), static_cast<int>(buffer.size()),
                          0);
          if (n > 0) {
            to_channel.append(buffer.data(), static_cast<size_t>(n));
            if (to_channel.size() >= k_bridge_high_water) break;
            continue;
          }
          if (n == 0 || !would_block()) socket_eof = true;
          break;
        }
      }

      {
        std::lock_guard<std::mutex> lock(bastion->m_mutex);
        ssh_session s = bastion->m_session;
        if (!s || !ssh_is_connected(s)) break;
        ssh_set_blocking(s, 0);

        while (!to_channel.empty()) {
          int w = ssh_channel_write(
              channel, to_channel.data(),
              static_cast<uint32_t>(std::min<size_t>(to_channel.size(),
                                                     64 * 1024)));
          if (w <= 0) break;
          to_channel.erase(0, static_cast<size_t>(w));
        }
        if (socket_eof && to_channel.empty() && ssh_channel_is_open(channel))
          ssh_channel_send_eof(channel);

        while (to_socket.size() < k_bridge_high_water) {
          int r = ssh_channel_read_nonblocking(
              channel, buffer.data(), static_cast<uint32_t>(buffer.size()), 0);
          if (r > 0) {
            to_socket.append(buffer.data(), static_cast<size_t>(r));
            continue;
          }
          if (r == SSH_EOF || r == SSH_ERROR || ssh_channel_is_closed(channel))
            channel_done = true;
          break;
        }
        ssh_set_blocking(s, 1);
        bastion->mark_activity();
      }

      // Us to the target's side.
      while (!to_socket.empty()) {
        auto n = ::send(inner, to_socket.data(),
                        static_cast<int>(to_socket.size()), 0);
        if (n > 0) {
          to_socket.erase(0, static_cast<size_t>(n));
          continue;
        }
        if (n < 0 && !would_block()) channel_done = true;
        break;
      }

      if (channel_done && to_socket.empty()) break;
    }
    // The target's session sees its connection end.
    shutdown_socket(static_cast<int64_t>(inner));
  }
};

// ---------------------------------------------------------------------------
// Session

Ssh_remote_session::Ssh_remote_session(Remote_session_options options)
    : m_options(std::move(options)) {}

std::shared_ptr<Ssh_remote_session> Ssh_remote_session::open(
    Remote_session_options options) {
  validate_host(options, "SSH");
  if (options.jump) validate_host(*options.jump, "bastion");
  if (options.connect_timeout_ms <= 0 || options.io_timeout_ms <= 0)
    throw std::invalid_argument("SSH timeouts must be greater than zero.");
  if (options.connect_attempts < 1)
    throw std::invalid_argument("The connect attempts must be at least 1.");

  init_libssh();
  std::shared_ptr<Ssh_remote_session> session(
      new Ssh_remote_session(std::move(options)));
  session->connect();
  return session;
}

Ssh_remote_session::~Ssh_remote_session() {
  try {
    close();
  } catch (const std::exception &e) {
    log_warning("SSH remote: error closing the session: %s", e.what());
  }
}

std::string Ssh_remote_session::endpoint() const {
  return endpoint_of(m_options);
}

void Ssh_remote_session::status(const std::string &state,
                                const std::string &detail) {
  if (m_options.on_status) m_options.on_status(state, detail);
}

void Ssh_remote_session::mark_activity() { m_last_activity = now_ms(); }

bool Ssh_remote_session::is_open() const {
  if (m_closing) return false;
  std::lock_guard<std::mutex> lock(m_mutex);
  return m_session && ssh_is_connected(m_session);
}

void Ssh_remote_session::check_open() const {
  if (m_closing || !m_session)
    raise_ssh_error(SHERR_SSH_SESSION_CLOSED,
                    "The SSH session to " + endpoint() + " has been closed.");
}

void Ssh_remote_session::close() {
  // Leaves nothing running behind: the commands still running are killed
  // first, while the session is still usable (not from the destructor,
  // where no command can be left).
  if (!m_closing) {
    if (auto self = weak_from_this().lock()) {
      bool open;
      {
        std::lock_guard<std::mutex> lock(m_mutex);
        open = m_session && ssh_is_connected(m_session);
      }
      if (open) kill_running_commands();
    }
  }
  m_closing = true;

  {
    std::lock_guard<std::mutex> k(m_keepalive_mutex);
    m_keepalive_stop = true;
  }
  m_keepalive_cv.notify_all();
  if (m_keepalive.joinable() &&
      m_keepalive.get_id() != std::this_thread::get_id())
    m_keepalive.join();

  {
    std::unique_lock<std::mutex> lock(m_mutex, std::try_to_lock);
    if (!lock.owns_lock()) {
      // Another thread is in a blocking call: break its wait on the socket.
      shutdown_socket(m_socket.load());
      lock.lock();
    }

    m_socket = -1;
    if (m_sftp) {
      sftp_free(m_sftp);
      m_sftp = nullptr;
    }
    if (m_session) {
      log_debug("SSH remote: closing the session to %s", endpoint().c_str());
      if (ssh_is_connected(m_session)) ssh_disconnect(m_session);
      // Frees every channel of the session, too.
      ssh_free(m_session);
      m_session = nullptr;
    }
  }

  // After the target, which runs over it.
  m_jump.reset();
}

void Ssh_remote_session::set_timeout(int timeout_ms) {
  long sec = timeout_ms / 1000;
  long usec = (timeout_ms % 1000) * 1000L;
  ssh_options_set(m_session, SSH_OPTIONS_TIMEOUT, &sec);
  ssh_options_set(m_session, SSH_OPTIONS_TIMEOUT_USEC, &usec);
}

void Ssh_remote_session::throw_session_error(const std::string &context) {
  const std::string error = m_session ? ssh_get_error(m_session) : "";
  if (m_closing)
    raise_ssh_error(SHERR_SSH_SESSION_CLOSED,
                    "The SSH session to " + endpoint() + " has been closed.");
  if (!m_session || !ssh_is_connected(m_session))
    raise_ssh_error(SHERR_SSH_CONNECTION_LOST,
                    "The SSH connection to " + endpoint() + " was lost (" +
                        context + "): " + error +
                        ". Check that the host is up and reachable.");
  if (contains_timeout(error))
    raise_ssh_error(SHERR_SSH_TIMEOUT, context + " on " + endpoint() +
                                           " timed out: " + error);
  raise_ssh_error(SHERR_SSH_CONNECTION_LOST,
                  context + " on " + endpoint() + " failed: " + error);
}

void Ssh_remote_session::connect() {
  const int attempts = m_options.connect_attempts;
  for (int attempt = 1;; ++attempt) {
    try {
      connect_once();
      break;
    } catch (const shcore::Error &e) {
      const bool retryable =
          e.code() == SHERR_SSH_UNREACHABLE || e.code() == SHERR_SSH_TIMEOUT;
      if (!retryable || attempt >= attempts) throw;
      status("retrying", std::string(e.what()) + " (attempt " +
                             std::to_string(attempt + 1) + " of " +
                             std::to_string(attempts) + " in " +
                             std::to_string(m_options.retry_delay_ms / 1000.0) +
                             " s)");
      std::this_thread::sleep_for(
          std::chrono::milliseconds(m_options.retry_delay_ms));
    }
  }

  mark_activity();
  if (m_options.keepalive_interval_ms > 0)
    m_keepalive = std::thread([this]() { keepalive_loop(); });
}

void Ssh_remote_session::connect_once() {
  const std::string where = endpoint();
  socket_t outer = SSH_INVALID_SOCKET;
  std::unique_ptr<Jump_context> jump;

  if (m_options.jump) {
    const std::string bastion_where = endpoint_of(*m_options.jump);
    Remote_session_options bo;
    static_cast<Remote_host_options &>(bo) = *m_options.jump;
    bo.connect_timeout_ms = m_options.connect_timeout_ms;
    bo.io_timeout_ms = m_options.io_timeout_ms;
    bo.keepalive_interval_ms = m_options.keepalive_interval_ms;
    bo.connect_attempts = 1;
    if (m_options.on_status) {
      bo.on_status = [this](const std::string &state,
                            const std::string &detail) {
        status("bastion_" + state, detail);
      };
    }

    jump = std::make_unique<Jump_context>();
    try {
      jump->bastion = open(std::move(bo));
    } catch (const shcore::Error &e) {
      throw shcore::Error("Bastion host " + bastion_where + ": " + e.what(),
                          e.code());
    }
    m_jump_host_key = jump->bastion->host_key();

    status("connecting", where + " through " + bastion_where);
    {
      std::lock_guard<std::mutex> lock(jump->bastion->m_mutex);
      ssh_session bs = jump->bastion->m_session;
      jump->channel = ssh_channel_new(bs);
      if (!jump->channel ||
          ssh_channel_open_forward(jump->channel, m_options.host.c_str(),
                                   m_options.port, "127.0.0.1", 0) != SSH_OK) {
        const std::string error = ssh_get_error(bs);
        if (jump->channel) ssh_channel_free(jump->channel);
        jump->channel = nullptr;
        raise_ssh_error(
            contains_timeout(error) ? SHERR_SSH_TIMEOUT : SHERR_SSH_UNREACHABLE,
            "The bastion " + bastion_where + " could not reach " + where +
                ": " + error);
      }
    }
    auto [inner, out] = loopback_pair();
    jump->inner = inner;
    outer = out;
    jump->thread = std::thread([ctx = jump.get()]() { ctx->run(); });
  } else {
    status("connecting", where);
  }

  m_session = ssh_new();
  if (!m_session) {
    close_socket(outer);
    throw std::runtime_error("Unable to create an SSH session.");
  }

  auto drop = [this]() {
    m_socket = -1;
    if (ssh_is_connected(m_session)) ssh_disconnect(m_session);
    ssh_free(m_session);
    m_session = nullptr;
  };

  try {
    prepare_session(m_session, m_options, m_options.connect_timeout_ms);
    if (outer != SSH_INVALID_SOCKET) {
      ssh_options_set(m_session, SSH_OPTIONS_FD, &outer);
      outer = SSH_INVALID_SOCKET;  // libssh owns it now
    }
  } catch (...) {
    close_socket(outer);
    drop();
    throw;
  }

  if (ssh_connect(m_session) != SSH_OK) {
    const std::string error = ssh_get_error(m_session);
    drop();
    log_info("SSH remote: unable to connect to %s: %s", where.c_str(),
             error.c_str());
    if (contains_timeout(error))
      raise_ssh_error(SHERR_SSH_TIMEOUT,
                      "Timed out connecting to " + where + ": " + error +
                          ". Check the address and that port " +
                          std::to_string(m_options.port) + " is open to you.");
    raise_ssh_error(SHERR_SSH_UNREACHABLE,
                    "Unable to connect to " + where + ": " + error +
                        ". Check the address and that sshd is running.");
  }

  if (!m_options.jump) {
    m_socket = static_cast<int64_t>(ssh_get_fd(m_session));
    set_tcp_keepalive(ssh_get_fd(m_session),
                      m_options.keepalive_interval_ms / 1000);
  } else {
    m_socket = static_cast<int64_t>(ssh_get_fd(m_session));
  }

  try {
    status("verifying_host_key", where);
    m_host_key = host_key_of(m_session, where);
    check_host_key(m_options, m_host_key, where);
    status("authenticating", who(m_options));
    authenticate(m_session, m_options);
  } catch (...) {
    drop();
    throw;
  }

  set_timeout(m_options.io_timeout_ms);
  m_jump = std::move(jump);
  status("connected", where);
  log_debug("SSH remote: connected to %s", where.c_str());
}

void Ssh_remote_session::keepalive_loop() {
  const auto interval = std::chrono::milliseconds(m_options.keepalive_interval_ms);
  for (;;) {
    {
      std::unique_lock<std::mutex> k(m_keepalive_mutex);
      if (m_keepalive_cv.wait_for(k, interval / 2,
                                  [this]() { return m_keepalive_stop; }))
        return;
    }
    if (now_ms() - m_last_activity < m_options.keepalive_interval_ms) continue;

    std::unique_lock<std::mutex> lock(m_mutex, std::try_to_lock);
    if (!lock.owns_lock()) continue;  // busy, so not idle
    if (!m_session || !ssh_is_connected(m_session)) return;
    ssh_send_ignore(m_session, "");
    mark_activity();
  }
}

std::string Ssh_remote_session::quote_argument(const std::string &arg) {
  if (!arg.empty() &&
      std::all_of(arg.begin(), arg.end(), [](unsigned char c) {
        return isalnum(c) || strchr("-_./=:,+@%", c) != nullptr;
      }))
    return arg;
  return "'" + shcore::str_replace(arg, "'", "'\\''") + "'";
}

std::string Ssh_remote_session::quote_argv(
    const std::vector<std::string> &argv) {
  if (argv.empty())
    throw std::invalid_argument("The command must not be empty.");
  std::string line;
  for (const auto &arg : argv) {
    if (!line.empty()) line += ' ';
    line += quote_argument(arg);
  }
  return line;
}

// ---------------------------------------------------------------------------
// Commands

std::shared_ptr<Ssh_remote_command> Ssh_remote_session::start(
    const std::string &command, Ssh_remote_command::Options options) {
  if (shcore::str_strip(command).empty())
    throw std::invalid_argument("The command must not be empty.");
  if (options.pty && (options.cols <= 0 || options.rows <= 0))
    throw std::invalid_argument("The terminal size must be positive.");

  // The command first reports its process id, which is also its process
  // group (sshd starts each command in a session of its own), so that
  // signals work on servers that refuse SSH signal requests. The line is
  // taken out of the output again.
  const std::string marker = "\x1e" "mysqlsh-pid-" + random_suffix() + ":";
  const std::string line = "printf '%s%s\\n' " + quote_argument(marker) +
                           " \"$$\" >&2; " + (options.exec ? "exec " : "") +
                           command;

  std::lock_guard<std::mutex> lock(m_mutex);
  check_open();
  mark_activity();

  ssh_channel channel = ssh_channel_new(m_session);
  if (!channel) throw_session_error("creating a channel");

  try {
    if (ssh_channel_open_session(channel) != SSH_OK)
      throw_session_error("opening a channel");
    if (options.pty) {
      // ECHO, then TTY_OP_END: typed answers are not sent back by default.
      const unsigned char modes[] = {53, 0, 0, 0,
                                     static_cast<unsigned char>(options.echo),
                                     0};
      if (ssh_channel_request_pty_size_modes(channel, options.term.c_str(),
                                             options.cols, options.rows, modes,
                                             sizeof(modes)) != SSH_OK)
        throw_session_error("requesting a terminal");
    }
    if (ssh_channel_request_exec(channel, line.c_str()) != SSH_OK)
      throw_session_error("starting the command");
  } catch (...) {
    if (m_session) ssh_channel_free(channel);
    throw;
  }

  log_debug("SSH remote: started a command on %s%s", endpoint().c_str(),
            options.pty ? " with a terminal" : "");
  std::shared_ptr<Ssh_remote_command> c(new Ssh_remote_command(
      shared_from_this(), channel, std::move(options), marker));
  {
    std::lock_guard<std::mutex> commands(m_commands_mutex);
    m_commands.erase(
        std::remove_if(m_commands.begin(), m_commands.end(),
                       [](const auto &w) { return w.expired(); }),
        m_commands.end());
    m_commands.push_back(c);
  }
  return c;
}

void Ssh_remote_session::kill_running_commands() {
  std::vector<std::shared_ptr<Ssh_remote_command>> running;
  {
    std::lock_guard<std::mutex> commands(m_commands_mutex);
    for (const auto &w : m_commands)
      if (auto c = w.lock()) running.push_back(std::move(c));
  }

  // A process id comes with a command's first output, which nobody may have
  // read yet.
  const auto until = Clock::now() + std::chrono::seconds(1);
  for (const auto &c : running) {
    while (Clock::now() < until) {
      {
        std::lock_guard<std::mutex> state(c->m_state_mutex);
        if (c->m_finished || c->m_status.pid || c->m_marker_done) break;
      }
      try {
        c->drive(k_wait_slice_ms);
      } catch (...) {
        break;
      }
    }
  }

  std::string groups;
  {
    for (const auto &c : running) {
      {
        std::lock_guard<std::mutex> state(c->m_state_mutex);
        if (!c->m_finished && c->m_status.pid)
          groups += " -" + std::to_string(*c->m_status.pid);
      }
    }
  }
  if (groups.empty()) return;
  log_debug("SSH remote: killing the commands still running on %s",
            endpoint().c_str());
  try {
    auto helper = start("kill -s KILL --" + groups + " 2>/dev/null; true", {});
    helper->wait(3000);
  } catch (const std::exception &e) {
    log_debug("SSH remote: unable to kill the running commands: %s", e.what());
  }
}

Ssh_remote_command::Ssh_remote_command(
    std::shared_ptr<Ssh_remote_session> owner, ssh_channel_struct *channel,
    Options options, std::string marker)
    : m_owner(std::move(owner)),
      m_channel(channel),
      m_options(std::move(options)),
      m_started(Clock::now()),
      m_last_output(m_started),
      m_marker(std::move(marker)) {}

void Ssh_remote_command::take_pid_line(std::string *data, bool stream_ended) {
  m_marker_buffer += *data;
  data->clear();

  const auto pos = m_marker_buffer.find(m_marker);
  if (pos != std::string::npos) {
    const auto nl = m_marker_buffer.find('\n', pos);
    if (nl == std::string::npos && !stream_ended &&
        m_marker_buffer.size() < 4096)
      return;  // the rest of the line is still to come
    if (nl != std::string::npos) {
      std::string digits = m_marker_buffer.substr(
          pos + m_marker.size(), nl - pos - m_marker.size());
      if (!digits.empty() && digits.back() == '\r') digits.pop_back();
      try {
        m_status.pid = shcore::lexical_cast<int64_t>(digits);
      } catch (...) {
      }
      m_marker_buffer.erase(pos, nl - pos + 1);
    }
  } else if (!stream_ended && m_marker_buffer.size() < 4096) {
    return;  // the login shell may have printed something first
  }
  m_marker_done = true;
  *data = std::move(m_marker_buffer);
  m_marker_buffer.clear();
}

Ssh_remote_command::~Ssh_remote_command() {
  bool running;
  {
    std::lock_guard<std::mutex> state(m_state_mutex);
    running = !m_finished && m_status.pid.has_value();
  }
  if (running && !m_owner->m_closing) {
    try {
      kill_group("KILL");
    } catch (...) {
    }
  }

  std::lock_guard<std::mutex> lock(m_owner->m_mutex);
  if (m_owner->m_session && m_channel) {
    if (!ssh_channel_is_closed(m_channel)) {
      if (!m_finished) ssh_channel_request_send_signal(m_channel, "KILL");
      ssh_channel_close(m_channel);
    }
    ssh_channel_free(m_channel);
  }
  std::lock_guard<std::mutex> state(m_state_mutex);
  shcore::clear_buffer(m_stdin);
}

void Ssh_remote_command::fail(int code, const std::string &message) {
  std::lock_guard<std::mutex> state(m_state_mutex);
  if (m_finished) return;
  m_finished = true;
  m_status.running = false;
  m_elapsed_at_end = seconds_since(m_started);
  m_error_code = code;
  m_error = message;
  shcore::clear_buffer(m_stdin);
  m_stdin.clear();
  m_changed.notify_all();
}

void Ssh_remote_command::pump(int wait_ms) {
  {
    std::lock_guard<std::mutex> state(m_state_mutex);
    if (m_finished) return;
  }

  auto &owner = *m_owner;
  ssh_session s = owner.m_session;
  if (owner.m_closing || !s) {
    fail(SHERR_SSH_SESSION_CLOSED,
         "The SSH session to " + owner.endpoint() + " was closed.");
    return;
  }

  auto lost = [&](const char *what) {
    fail(SHERR_SSH_CONNECTION_LOST,
         "The SSH connection to " + owner.endpoint() + " was lost " + what +
             ": " + ssh_get_error(s) +
             ". The command's outcome is unknown; check the host.");
  };

  ssh_set_blocking(s, 0);
  shcore::on_leave_scope restore([s]() { ssh_set_blocking(s, 1); });

  bool progress = false;

  // Standard input, as far as the channel's window lets it.
  {
    std::lock_guard<std::mutex> state(m_state_mutex);
    size_t budget = k_pump_write_budget;
    while (m_stdin_offset < m_stdin.size() && budget > 0) {
      if (ssh_channel_is_closed(m_channel) || ssh_channel_is_eof(m_channel)) {
        m_stdin_offset = m_stdin.size();  // the command did not read it all
        break;
      }
      const auto n = std::min({m_stdin.size() - m_stdin_offset,
                               size_t{64 * 1024}, budget});
      int rc = ssh_channel_write(m_channel, m_stdin.data() + m_stdin_offset,
                                 static_cast<uint32_t>(n));
      if (rc == SSH_ERROR) {
        if (!ssh_is_connected(s)) break;  // reported below
        m_stdin_offset = m_stdin.size();
        break;
      }
      if (rc == 0) break;  // the window is full
      m_stdin_offset += static_cast<size_t>(rc);
      budget -= static_cast<size_t>(rc);
      progress = true;
    }
    if (m_stdin_offset >= m_stdin.size() && !m_stdin.empty()) {
      shcore::clear_buffer(m_stdin);
      m_stdin.clear();
      m_stdin_offset = 0;
    }
    if (m_close_stdin && m_stdin.empty() && !m_eof_sent) {
      if (ssh_channel_is_open(m_channel) && !ssh_channel_is_closed(m_channel))
        ssh_channel_send_eof(m_channel);
      m_eof_sent = true;
      progress = true;
    }
  }
  if (!ssh_is_connected(s)) return lost("while sending input");

  // Seen before draining: whatever came before the EOF is then read below.
  const bool remote_eof = ssh_channel_is_eof(m_channel) != 0;

  std::vector<char> buffer(64 * 1024);
  std::vector<std::pair<bool, std::string>> chunks;
  for (int is_stderr = 0; is_stderr < 2; ++is_stderr) {
    for (int reads = 0; reads < 64; ++reads) {
      int n = ssh_channel_read_nonblocking(
          m_channel, buffer.data(), static_cast<uint32_t>(buffer.size()),
          is_stderr);
      if (n == SSH_ERROR) {
        if (!ssh_is_connected(s)) return lost("while reading output");
        break;
      }
      if (n <= 0) break;  // nothing now, or SSH_EOF
      chunks.emplace_back(is_stderr != 0,
                          std::string(buffer.data(), static_cast<size_t>(n)));
      progress = true;
    }
  }

  bool ended = false;
  std::optional<int> exit_code;
  std::string exit_signal;
  if (remote_eof || ssh_channel_is_closed(m_channel)) {
    uint32_t code = 0;
    char *sig = nullptr;
    int core_dumped = 0;
    int rc = ssh_channel_get_exit_state(m_channel, &code, &sig, &core_dumped);
    if (rc == SSH_OK) {
      ended = true;
      if (sig) {
        exit_signal = sig;
        ssh_string_free_char(sig);
      } else {
        exit_code = static_cast<int>(code);
      }
    } else if (ssh_channel_is_closed(m_channel)) {
      ended = true;  // closed with no exit status
    } else if (rc == SSH_ERROR && !ssh_is_connected(s)) {
      return lost("while waiting for the exit status");
    }
  }
  if (!ssh_is_connected(s)) return lost("while the command ran");

  if (!chunks.empty() || ended) {
    std::lock_guard<std::mutex> state(m_state_mutex);
    // The process id line comes on stderr, or on the terminal with a PTY.
    const bool marker_on_stderr = !m_options.pty;
    if (!m_marker_done) {
      for (auto &[is_err, data] : chunks)
        if (is_err == marker_on_stderr && !m_marker_done)
          take_pid_line(&data, false);
      if (ended && !m_marker_done) {
        std::string rest;
        take_pid_line(&rest, true);
        if (!rest.empty()) chunks.emplace_back(marker_on_stderr, std::move(rest));
      }
    }
    for (auto &[is_err, data] : chunks) {
      if (data.empty()) continue;
      const auto lines =
          static_cast<uint64_t>(std::count(data.begin(), data.end(), '\n'));
      if (is_err) {
        m_status.err_bytes += data.size();
        m_status.err_lines += lines;
      } else {
        m_status.out_bytes += data.size();
        m_status.out_lines += lines;
      }
      m_last_output = Clock::now();
      if (m_options.on_output) {
        m_undelivered.emplace_back(is_err, std::move(data));
      } else {
        (is_err ? m_unread.err : m_unread.out) += data;
      }
    }
    if (ended && !m_finished) {
      m_finished = true;
      m_status.running = false;
      m_status.exit_code = exit_code;
      m_status.exit_signal = exit_signal;
      m_elapsed_at_end = seconds_since(m_started);
      ssh_channel_close(m_channel);
    }
    m_changed.notify_all();
  }

  owner.mark_activity();

  if (!progress && wait_ms > 0) {
    // Short, as the session's lock is held: drive() waits without it.
    ssh_event event = ssh_event_new();
    if (event) {
      ssh_event_add_session(event, s);
      ssh_event_dopoll(event, wait_ms);
      ssh_event_remove_session(event, s);
      ssh_event_free(event);
    }
  }
}

void Ssh_remote_command::drive(int wait_ms) {
  {
    std::lock_guard<std::mutex> lock(m_owner->m_mutex);
    pump(0);
  }
  deliver();

  bool idle;
  {
    std::lock_guard<std::mutex> state(m_state_mutex);
    idle = !m_finished && m_unread.out.empty() && m_unread.err.empty();
  }
  if (idle && wait_ms > 0) {
    // Without any lock, so other commands and transfers on the session go
    // on. Data for this channel that another thread already took off the
    // socket is picked up after one slice at most.
    bool want_write;
    {
      std::lock_guard<std::mutex> state(m_state_mutex);
      want_write = m_stdin_offset < m_stdin.size();
    }
    wait_sockets({{m_owner->m_socket.load(), want_write}},
                 std::min(wait_ms, k_wait_slice_ms));
  }
}

void Ssh_remote_command::deliver() {
  if (!m_options.on_output) return;
  std::lock_guard<std::mutex> one_at_a_time(m_deliver_mutex);
  for (;;) {
    std::pair<bool, std::string> chunk;
    {
      std::lock_guard<std::mutex> state(m_state_mutex);
      if (m_undelivered.empty()) return;
      chunk = std::move(m_undelivered.front());
      m_undelivered.pop_front();
    }
    m_options.on_output(chunk.first, chunk.second);
  }
}

void Ssh_remote_command::throw_if_failed() {
  std::lock_guard<std::mutex> state(m_state_mutex);
  if (m_error_code) raise_ssh_error(m_error_code, m_error);
}

Ssh_remote_command::Status Ssh_remote_command::status_locked() const {
  Status s = m_status;
  s.elapsed = m_finished ? m_elapsed_at_end : seconds_since(m_started);
  s.last_output_at = seconds_since(m_last_output);
  return s;
}

void Ssh_remote_command::write(const std::string &data) {
  {
    std::lock_guard<std::mutex> state(m_state_mutex);
    if (m_finished) {
      if (m_error_code) raise_ssh_error(m_error_code, m_error);
      return;  // the command is gone; like writing to a closed pipe
    }
    if (m_close_stdin)
      throw std::logic_error("Standard input has already been closed.");
    m_stdin += data;
  }
  std::unique_lock<std::mutex> lock(m_owner->m_mutex, std::try_to_lock);
  if (lock.owns_lock()) pump(0);
}

void Ssh_remote_command::close_stdin() {
  {
    std::lock_guard<std::mutex> state(m_state_mutex);
    if (m_finished) return;
    m_close_stdin = true;
  }
  std::unique_lock<std::mutex> lock(m_owner->m_mutex, std::try_to_lock);
  if (lock.owns_lock()) pump(0);
}

Ssh_remote_command::Output Ssh_remote_command::read_new(int64_t timeout_ms) {
  const auto deadline =
      timeout_ms < 0 ? Clock::time_point::max()
                     : Clock::now() + std::chrono::milliseconds(timeout_ms);
  for (;;) {
    {
      std::lock_guard<std::mutex> state(m_state_mutex);
      const bool have = !m_unread.out.empty() || !m_unread.err.empty();
      if (have || m_finished) {
        if (!have && m_error_code) raise_ssh_error(m_error_code, m_error);
        Output out = std::move(m_unread);
        m_unread = {};
        out.eof = m_finished;
        return out;
      }
    }
    const auto now = Clock::now();
    if (now >= deadline) {
      drive(0);
      std::lock_guard<std::mutex> state(m_state_mutex);
      Output out = std::move(m_unread);
      m_unread = {};
      out.eof = m_finished;
      return out;
    }
    const auto left =
        std::chrono::duration_cast<std::chrono::milliseconds>(deadline - now)
            .count();
    drive(static_cast<int>(std::min<int64_t>(left, k_wait_slice_ms)));
  }
}

Ssh_remote_command::Status Ssh_remote_command::poll() {
  {
    std::unique_lock<std::mutex> lock(m_owner->m_mutex, std::try_to_lock);
    if (lock.owns_lock()) pump(0);
  }
  std::lock_guard<std::mutex> state(m_state_mutex);
  return status_locked();
}

std::optional<Ssh_remote_command::Status> Ssh_remote_command::wait(
    int64_t timeout_ms) {
  const auto deadline =
      timeout_ms < 0 ? Clock::time_point::max()
                     : Clock::now() + std::chrono::milliseconds(timeout_ms);
  for (;;) {
    deliver();
    {
      std::lock_guard<std::mutex> state(m_state_mutex);
      if (m_finished && m_undelivered.empty()) {
        if (m_error_code) raise_ssh_error(m_error_code, m_error);
        return status_locked();
      }
    }
    const auto now = Clock::now();
    if (now >= deadline) return std::nullopt;
    const auto left =
        std::chrono::duration_cast<std::chrono::milliseconds>(deadline - now)
            .count();
    drive(static_cast<int>(std::min<int64_t>(left, k_wait_slice_ms)));
  }
}

void Ssh_remote_command::kill_group(const std::string &sig) {
  std::optional<int64_t> pid;
  {
    std::lock_guard<std::mutex> state(m_state_mutex);
    pid = m_status.pid;
  }
  if (!pid || *pid <= 1) return;
  const std::string p = std::to_string(*pid);
  try {
    auto helper = m_owner->start("kill -s " + sig + " -- -" + p +
                                     " 2>/dev/null || kill -s " + sig + " " +
                                     p + " 2>/dev/null; true",
                                 {});
    helper->wait(5000);
  } catch (const std::exception &e) {
    log_debug("SSH remote: unable to send SIG%s: %s", sig.c_str(), e.what());
  }
}

void Ssh_remote_command::signal(const std::string &name) {
  std::string sig = shcore::str_upper(name);
  if (shcore::str_beginswith(sig, "SIG")) sig = sig.substr(3);
  if (std::find_if(std::begin(k_signals), std::end(k_signals),
                   [&sig](const char *s) { return sig == s; }) ==
      std::end(k_signals))
    throw std::invalid_argument("Unknown signal '" + name + "'.");

  {
    std::lock_guard<std::mutex> lock(m_owner->m_mutex);
    {
      std::lock_guard<std::mutex> state(m_state_mutex);
      if (m_finished) return;
    }
    m_owner->check_open();
    // Where the server takes SSH signal requests; many do not.
    ssh_channel_request_send_signal(m_channel, sig.c_str());
  }
  if (learn_pid()) kill_group(sig);
}

bool Ssh_remote_command::learn_pid() {
  // The process id comes with the first output, which nobody may have read
  // yet: read it, for up to a few seconds.
  const auto until = Clock::now() + std::chrono::seconds(3);
  for (;;) {
    {
      std::lock_guard<std::mutex> state(m_state_mutex);
      if (m_finished) return false;
      if (m_status.pid || m_marker_done) return true;
    }
    if (Clock::now() >= until) return true;
    try {
      drive(k_wait_slice_ms);
    } catch (...) {
      return false;
    }
  }
}

void Ssh_remote_command::cancel() {
  if (!learn_pid()) return;

  {
    std::lock_guard<std::mutex> lock(m_owner->m_mutex);
    {
      std::lock_guard<std::mutex> state(m_state_mutex);
      if (m_finished) return;
      m_finished = true;
      m_status.running = false;
      m_status.cancelled = true;
      m_elapsed_at_end = seconds_since(m_started);
      shcore::clear_buffer(m_stdin);
      m_stdin.clear();
      m_changed.notify_all();
    }
    if (m_owner->m_session && !ssh_channel_is_closed(m_channel))
      ssh_channel_request_send_signal(m_channel, "KILL");
  }

  kill_group("KILL");

  std::lock_guard<std::mutex> lock(m_owner->m_mutex);
  if (m_owner->m_session && !ssh_channel_is_closed(m_channel))
    ssh_channel_close(m_channel);
  log_debug("SSH remote: cancelled a command on %s",
            m_owner->endpoint().c_str());
}

// ---------------------------------------------------------------------------
// SFTP

sftp_session_struct *Ssh_remote_session::sftp() {
  if (m_sftp) return m_sftp;
  sftp_session s = sftp_new(m_session);
  if (!s) throw_session_error("starting SFTP");
  if (sftp_init(s) != SSH_OK) {
    int err = sftp_get_error(s);
    sftp_free(s);
    if (!ssh_is_connected(m_session)) throw_session_error("starting SFTP");
    raise_ssh_error(SHERR_SSH_SFTP_ERROR,
                    "Unable to start SFTP on " + endpoint() + " (SFTP error " +
                        std::to_string(err) + "): " + ssh_get_error(m_session) +
                        ". Check that the server has the sftp subsystem.");
  }
  m_sftp = s;
  return m_sftp;
}

void Ssh_remote_session::reset_sftp() {
  if (m_sftp) {
    sftp_free(m_sftp);
    m_sftp = nullptr;
  }
}

void Ssh_remote_session::throw_sftp_error(const std::string &context,
                                          const std::string &path) {
  const int err = m_sftp ? sftp_get_error(m_sftp) : SSH_FX_OK;
  const std::string where = context + " " + path + " on " + endpoint();

  switch (err) {
    case SSH_FX_NO_SUCH_FILE:
    case SSH_FX_NO_SUCH_PATH:
      raise_ssh_error(SHERR_SSH_FILE_NOT_FOUND,
                      where + ": no such file or directory.");
    case SSH_FX_PERMISSION_DENIED:
      raise_ssh_error(SHERR_SSH_PERMISSION_DENIED,
                      where + ": permission denied for " +
                          (m_options.user.empty() ? std::string("the user")
                                                  : m_options.user) +
                          ".");
    case SSH_FX_FILE_ALREADY_EXISTS:
      raise_ssh_error(SHERR_SSH_FILE_EXISTS, where + ": the file exists.");
    case SSH_FX_FAILURE:
    case SSH_FX_BAD_MESSAGE:
    case SSH_FX_OP_UNSUPPORTED:
      raise_ssh_error(SHERR_SSH_SFTP_ERROR,
                      where + " failed (SFTP error " + std::to_string(err) +
                          "): " + ssh_get_error(m_session));
    default:
      break;
  }

  // No status from the server: the transport failed, or a wait timed out.
  // Either way the SFTP channel may hold stray replies, so start over.
  const std::string error = m_session ? ssh_get_error(m_session) : "";
  reset_sftp();
  if (m_closing || !m_session || !ssh_is_connected(m_session))
    throw_session_error(context + " " + path);
  if (contains_timeout(error))
    raise_ssh_error(SHERR_SSH_TIMEOUT,
                    where + ": the server did not answer within " +
                        std::to_string(m_options.io_timeout_ms / 1000.0) +
                        " s: " + error);
  raise_ssh_error(SHERR_SSH_SFTP_ERROR, where + " failed (SFTP error " +
                                            std::to_string(err) + "): " +
                                            error);
}

bool Ssh_remote_session::exists_locked(const std::string &path) {
  sftp_attributes a = sftp_lstat(sftp(), path.c_str());
  if (!a) return false;
  sftp_attributes_free(a);
  return true;
}

std::string Ssh_remote_session::temp_name(const std::string &path) const {
  const auto slash = path.rfind('/');
  const std::string dir = slash == std::string::npos ? "" : path.substr(0, slash + 1);
  const std::string name =
      slash == std::string::npos ? path : path.substr(slash + 1);
  return dir + "." + name + ".part-" + random_suffix();
}

void Ssh_remote_session::link_or_rename_locked(const std::string &from,
                                               const std::string &to,
                                               bool overwrite) {
  auto s = sftp();
  if (overwrite) {
    // libssh uses posix-rename@openssh.com when the server has it, which
    // replaces the target atomically.
    if (sftp_rename(s, from.c_str(), to.c_str()) == SSH_OK) return;
    if (!sftp_extension_supported(s, "posix-rename@openssh.com", "1") &&
        exists_locked(to)) {
      if (sftp_unlink(s, to.c_str()) != SSH_OK)
        throw_sftp_error("Replacing", to);
      if (sftp_rename(s, from.c_str(), to.c_str()) == SSH_OK) return;
    }
    throw_sftp_error("Renaming", from + " to " + to);
  }

  // No overwrite: a hard link only appears where nothing is, then the old
  // name goes.
  if (sftp_extension_supported(s, "hardlink@openssh.com", "1")) {
    if (sftp_hardlink(s, from.c_str(), to.c_str()) != SSH_OK) {
      if (exists_locked(to))
        raise_ssh_error(SHERR_SSH_FILE_EXISTS, "Renaming " + from + " to " +
                                                   to + " on " + endpoint() +
                                                   ": the target exists.");
      throw_sftp_error("Renaming", from + " to " + to);
    }
    if (sftp_unlink(s, from.c_str()) != SSH_OK)
      throw_sftp_error("Removing the old name", from);
    return;
  }
  // Without hardlink there is no atomic way: check, then rename.
  if (exists_locked(to))
    raise_ssh_error(SHERR_SSH_FILE_EXISTS, "Renaming " + from + " to " + to +
                                               " on " + endpoint() +
                                               ": the target exists.");
  if (sftp_rename(s, from.c_str(), to.c_str()) != SSH_OK)
    throw_sftp_error("Renaming", from + " to " + to);
}

namespace {

size_t sftp_chunk(sftp_session s, bool write) {
  size_t chunk = k_sftp_default_chunk;
  if (sftp_limits_t limits = sftp_limits(s)) {
    const auto max = write ? limits->max_write_length : limits->max_read_length;
    if (max > 0) chunk = static_cast<size_t>(std::min<uint64_t>(max, 256 * 1024));
    sftp_limits_free(limits);
  }
  return chunk;
}

}  // namespace

void Ssh_remote_session::write_all_locked(sftp_file_struct *file,
                                          const std::string &data,
                                          const std::string &path) {
  const size_t chunk = sftp_chunk(m_sftp, true);
  size_t offset = 0;
  std::deque<sftp_aio> in_flight;
  shcore::on_leave_scope free_rest([&in_flight]() {
    for (auto &aio : in_flight) sftp_aio_free(aio);
  });

  while (offset < data.size() || !in_flight.empty()) {
    while (offset < data.size() &&
           in_flight.size() < k_sftp_requests_in_flight) {
      const size_t n = std::min(chunk, data.size() - offset);
      sftp_aio aio = nullptr;
      ssize_t rc = sftp_aio_begin_write(file, data.data() + offset, n, &aio);
      if (rc == SSH_ERROR) throw_sftp_error("Writing", path);
      offset += static_cast<size_t>(rc);
      in_flight.push_back(aio);
    }
    sftp_aio aio = in_flight.front();
    in_flight.pop_front();
    if (sftp_aio_wait_write(&aio) == SSH_ERROR) {
      if (aio) sftp_aio_free(aio);
      throw_sftp_error("Writing", path);
    }
  }
}

void Ssh_remote_session::write_file(const std::string &path,
                                    const std::string &data, uint32_t mode,
                                    bool exclusive, bool atomic) {
  if (path.empty()) throw std::invalid_argument("The path must not be empty.");
  if (mode > 07777)
    throw std::invalid_argument("The file mode must be between 0 and 0o7777.");

  std::lock_guard<std::mutex> lock(m_mutex);
  check_open();
  mark_activity();
  auto s = sftp();

  const std::string target = atomic ? temp_name(path) : path;
  const int flags =
      O_WRONLY | O_CREAT | (exclusive || atomic ? O_EXCL : O_TRUNC);
  sftp_file file = sftp_open(s, target.c_str(), flags, static_cast<mode_t>(mode));
  if (!file) {
    // SFTP version 3 servers (OpenSSH) report an existing file as a plain
    // failure: look whether it is there.
    if (exclusive && !atomic && sftp_get_error(s) == SSH_FX_FAILURE &&
        exists_locked(path))
      raise_ssh_error(SHERR_SSH_FILE_EXISTS, "Creating " + path + " on " +
                                                 endpoint() +
                                                 ": the file exists.");
    throw_sftp_error("Opening", target);
  }

  bool done = false;
  shcore::on_leave_scope cleanup([&]() {
    if (file) sftp_close(file);
    if (!done && atomic && m_sftp) sftp_unlink(m_sftp, target.c_str());
  });

  // The mode given on open is cut by the server's umask, and an existing
  // file keeps its own: set it before writing, so data never sits in a file
  // with a wider mode.
  if (sftp_chmod(s, target.c_str(), static_cast<mode_t>(mode)) != SSH_OK)
    throw_sftp_error("Setting the mode of", target);

  write_all_locked(file, data, target);

  const int rc = sftp_close(file);
  file = nullptr;
  if (rc != SSH_NO_ERROR) throw_sftp_error("Closing", target);

  if (atomic) link_or_rename_locked(target, path, !exclusive);
  done = true;
}

void Ssh_remote_session::update_file(const std::string &path,
                                     const std::string &data, bool truncate) {
  if (path.empty()) throw std::invalid_argument("The path must not be empty.");

  std::lock_guard<std::mutex> lock(m_mutex);
  check_open();
  mark_activity();
  auto s = sftp();

  // No O_CREAT: if the file is gone, this fails instead of making a new one.
  sftp_file file =
      sftp_open(s, path.c_str(), O_WRONLY | (truncate ? O_TRUNC : 0), 0);
  if (!file) throw_sftp_error("Opening", path);
  shcore::on_leave_scope close_file([&file]() {
    if (file) sftp_close(file);
  });

  write_all_locked(file, data, path);

  const int rc = sftp_close(file);
  file = nullptr;
  if (rc != SSH_NO_ERROR) throw_sftp_error("Closing", path);
}

std::string Ssh_remote_session::read_file(const std::string &path) {
  if (path.empty()) throw std::invalid_argument("The path must not be empty.");

  std::lock_guard<std::mutex> lock(m_mutex);
  check_open();
  mark_activity();
  auto s = sftp();

  sftp_file file = sftp_open(s, path.c_str(), O_RDONLY, 0);
  if (!file) throw_sftp_error("Opening", path);
  shcore::on_leave_scope close_file([file]() { sftp_close(file); });

  const size_t chunk = sftp_chunk(s, false);
  std::string data;
  std::vector<char> buffer(chunk);
  for (bool eof = false; !eof;) {
    // A batch of reads from where the data ends; a short read stops the
    // batch, and the next one starts from there.
    if (sftp_seek64(file, data.size()) != 0) throw_sftp_error("Reading", path);
    std::deque<sftp_aio> in_flight;
    shcore::on_leave_scope free_rest([&in_flight]() {
      for (auto &aio : in_flight) sftp_aio_free(aio);
    });
    for (size_t i = 0; i < k_sftp_requests_in_flight; ++i) {
      sftp_aio aio = nullptr;
      if (sftp_aio_begin_read(file, chunk, &aio) == SSH_ERROR)
        throw_sftp_error("Reading", path);
      in_flight.push_back(aio);
    }
    bool stop = false;
    while (!in_flight.empty()) {
      sftp_aio aio = in_flight.front();
      in_flight.pop_front();
      ssize_t got = sftp_aio_wait_read(&aio, buffer.data(), buffer.size());
      if (got == SSH_ERROR) {
        if (aio) sftp_aio_free(aio);
        throw_sftp_error("Reading", path);
      }
      if (stop) continue;
      if (got == 0) {
        eof = stop = true;
        continue;
      }
      data.append(buffer.data(), static_cast<size_t>(got));
      if (static_cast<size_t>(got) < chunk) stop = true;
    }
  }
  return data;
}

void Ssh_remote_session::rename(const std::string &from, const std::string &to,
                                bool overwrite) {
  if (from.empty() || to.empty())
    throw std::invalid_argument("The paths must not be empty.");

  std::lock_guard<std::mutex> lock(m_mutex);
  check_open();
  mark_activity();
  link_or_rename_locked(from, to, overwrite);
}

void Ssh_remote_session::link(const std::string &from, const std::string &to) {
  if (from.empty() || to.empty())
    throw std::invalid_argument("The paths must not be empty.");

  std::lock_guard<std::mutex> lock(m_mutex);
  check_open();
  mark_activity();
  auto s = sftp();
  if (!sftp_extension_supported(s, "hardlink@openssh.com", "1"))
    raise_ssh_error(SHERR_SSH_SFTP_ERROR,
                    "The SFTP server on " + endpoint() +
                        " does not support hard links (hardlink@openssh.com).");
  if (sftp_hardlink(s, from.c_str(), to.c_str()) != SSH_OK) {
    if (exists_locked(to))
      raise_ssh_error(SHERR_SSH_FILE_EXISTS, "Linking " + from + " to " + to +
                                                 " on " + endpoint() +
                                                 ": the target exists.");
    throw_sftp_error("Linking", from + " to " + to);
  }
}

std::optional<Remote_file_info> Ssh_remote_session::stat(
    const std::string &path) {
  if (path.empty()) throw std::invalid_argument("The path must not be empty.");

  std::lock_guard<std::mutex> lock(m_mutex);
  check_open();
  mark_activity();
  auto s = sftp();

  sftp_attributes a = sftp_stat(s, path.c_str());
  if (!a) {
    const int err = sftp_get_error(s);
    if (err == SSH_FX_NO_SUCH_FILE || err == SSH_FX_NO_SUCH_PATH)
      return std::nullopt;
    throw_sftp_error("Looking up", path);
  }
  shcore::on_leave_scope free_attrs([a]() { sftp_attributes_free(a); });

  Remote_file_info info;
  switch (a->type) {
    case SSH_FILEXFER_TYPE_REGULAR:
      info.type = Remote_file_info::Type::FILE;
      break;
    case SSH_FILEXFER_TYPE_DIRECTORY:
      info.type = Remote_file_info::Type::DIRECTORY;
      break;
    case SSH_FILEXFER_TYPE_SYMLINK:
      info.type = Remote_file_info::Type::SYMLINK;
      break;
    default:
      info.type = Remote_file_info::Type::OTHER;
  }
  info.size = a->size;
  info.mode = a->permissions & 07777;
  info.uid = a->uid;
  info.gid = a->gid;
  info.mtime = a->mtime64 ? a->mtime64 : a->mtime;
  return info;
}

void Ssh_remote_session::remove(const std::string &path) {
  if (path.empty()) throw std::invalid_argument("The path must not be empty.");

  std::lock_guard<std::mutex> lock(m_mutex);
  check_open();
  mark_activity();
  if (sftp_unlink(sftp(), path.c_str()) != SSH_OK)
    throw_sftp_error("Removing", path);
}

void Ssh_remote_session::make_directory(const std::string &path, uint32_t mode,
                                        bool parents) {
  if (path.empty()) throw std::invalid_argument("The path must not be empty.");
  if (mode > 07777)
    throw std::invalid_argument("The mode must be between 0 and 0o7777.");

  std::lock_guard<std::mutex> lock(m_mutex);
  check_open();
  mark_activity();
  auto s = sftp();

  auto is_dir = [&](const std::string &p) {
    sftp_attributes a = sftp_stat(s, p.c_str());
    if (!a) return false;
    const bool dir = a->type == SSH_FILEXFER_TYPE_DIRECTORY;
    sftp_attributes_free(a);
    return dir;
  };

  std::vector<std::string> paths;
  if (parents) {
    for (size_t pos = path.find('/', 1); pos != std::string::npos;
         pos = path.find('/', pos + 1))
      paths.push_back(path.substr(0, pos));
  }
  paths.push_back(path);

  for (size_t i = 0; i < paths.size(); ++i) {
    const auto &p = paths[i];
    if (p.empty() || p == "/") continue;
    const bool last = i + 1 == paths.size();
    if (parents && is_dir(p)) continue;
    if (sftp_mkdir(s, p.c_str(), static_cast<mode_t>(mode)) == SSH_OK) continue;
    if (sftp_get_error(s) == SSH_FX_FAILURE ||
        sftp_get_error(s) == SSH_FX_FILE_ALREADY_EXISTS) {
      if (parents && is_dir(p)) continue;  // made meanwhile
      if (exists_locked(p)) {
        if (parents || !last)
          raise_ssh_error(SHERR_SSH_FILE_EXISTS,
                          "Creating the directory " + path + " on " +
                              endpoint() + ": " + p +
                              " exists and is not a directory.");
        raise_ssh_error(SHERR_SSH_FILE_EXISTS, "Creating the directory " +
                                                   path + " on " + endpoint() +
                                                   ": it exists.");
      }
    }
    throw_sftp_error("Creating the directory", p);
  }
}

void Ssh_remote_session::chmod(const std::string &path, uint32_t mode) {
  if (path.empty()) throw std::invalid_argument("The path must not be empty.");
  if (mode > 07777)
    throw std::invalid_argument("The mode must be between 0 and 0o7777.");

  std::lock_guard<std::mutex> lock(m_mutex);
  check_open();
  mark_activity();
  if (sftp_chmod(sftp(), path.c_str(), static_cast<mode_t>(mode)) != SSH_OK)
    throw_sftp_error("Changing the mode of", path);
}

void Ssh_remote_session::chown(const std::string &path, uint32_t uid,
                               uint32_t gid) {
  if (path.empty()) throw std::invalid_argument("The path must not be empty.");

  std::lock_guard<std::mutex> lock(m_mutex);
  check_open();
  mark_activity();
  if (sftp_chown(sftp(), path.c_str(), static_cast<uid_t>(uid),
                 static_cast<gid_t>(gid)) != SSH_OK)
    throw_sftp_error("Changing the owner of", path);
}

// ---------------------------------------------------------------------------
// Transfers

std::shared_ptr<Ssh_remote_transfer> Ssh_remote_session::start_upload(
    const std::string &local_path, const std::string &remote_path,
    Ssh_remote_transfer::Options options) {
  if (local_path.empty() || remote_path.empty())
    throw std::invalid_argument("The paths must not be empty.");
  if (!shcore::is_file(local_path))
    throw std::invalid_argument("The local file " + local_path +
                                " does not exist.");
  if (options.mode > 07777)
    throw std::invalid_argument("The file mode must be between 0 and 0o7777.");
  {
    std::lock_guard<std::mutex> lock(m_mutex);
    check_open();
  }
  return std::shared_ptr<Ssh_remote_transfer>(new Ssh_remote_transfer(
      shared_from_this(), true, local_path, remote_path, std::move(options)));
}

std::shared_ptr<Ssh_remote_transfer> Ssh_remote_session::start_download(
    const std::string &remote_path, const std::string &local_path,
    Ssh_remote_transfer::Options options) {
  if (local_path.empty() || remote_path.empty())
    throw std::invalid_argument("The paths must not be empty.");
  if (options.mode > 07777)
    throw std::invalid_argument("The file mode must be between 0 and 0o7777.");
  {
    std::lock_guard<std::mutex> lock(m_mutex);
    check_open();
  }
  return std::shared_ptr<Ssh_remote_transfer>(new Ssh_remote_transfer(
      shared_from_this(), false, local_path, remote_path, std::move(options)));
}

Ssh_remote_transfer::Ssh_remote_transfer(
    std::shared_ptr<Ssh_remote_session> owner, bool upload,
    std::string local_path, std::string remote_path, Options options)
    : m_owner(std::move(owner)),
      m_upload(upload),
      m_local_path(std::move(local_path)),
      m_remote_path(std::move(remote_path)),
      m_options(std::move(options)),
      m_started(Clock::now()) {}

Ssh_remote_transfer::~Ssh_remote_transfer() {
  try {
    std::lock_guard<std::mutex> lock(m_owner->m_mutex);
    std::lock_guard<std::mutex> state(m_state_mutex);
    if (m_status.state == State::RUNNING) {
      m_status.state = State::CANCELLED;
      abort_locked();
    }
  } catch (const std::exception &e) {
    log_warning("SSH remote: error dropping a transfer: %s", e.what());
  }
}

Ssh_remote_transfer::Status Ssh_remote_transfer::poll() const {
  std::lock_guard<std::mutex> state(m_state_mutex);
  Status s = m_status;
  if (s.state == State::RUNNING) s.elapsed = seconds_since(m_started);
  return s;
}

void Ssh_remote_transfer::set_failed(int code, const std::string &message) {
  std::lock_guard<std::mutex> state(m_state_mutex);
  m_status.state = code == SHERR_SSH_CANCELLED ? State::CANCELLED
                                                : State::FAILED;
  m_status.elapsed = seconds_since(m_started);
  m_status.error_code = code;
  m_status.error = message;
}

void Ssh_remote_transfer::open_locked() {
  auto &owner = *m_owner;
  auto s = owner.sftp();

  if (m_upload) {
    m_local.open(m_local_path, std::ios::in | std::ios::binary);
    if (!m_local)
      throw std::invalid_argument("Unable to read the local file " +
                                  m_local_path + ".");
    {
      std::lock_guard<std::mutex> state(m_state_mutex);
      m_status.bytes_total = fs::file_size(m_local_path);
    }

    m_remote_target =
        m_options.atomic ? owner.temp_name(m_remote_path) : m_remote_path;
    const int flags = O_WRONLY | O_CREAT |
                      (m_options.exclusive || m_options.atomic ? O_EXCL
                                                               : O_TRUNC);
    m_file = sftp_open(s, m_remote_target.c_str(), flags,
                       static_cast<mode_t>(m_options.mode));
    if (!m_file) {
      if (m_options.exclusive && !m_options.atomic &&
          sftp_get_error(s) == SSH_FX_FAILURE &&
          owner.exists_locked(m_remote_path))
        raise_ssh_error(SHERR_SSH_FILE_EXISTS,
                        "Uploading to " + m_remote_path + " on " +
                            owner.endpoint() + ": the file exists.");
      owner.throw_sftp_error("Opening", m_remote_target);
    }
    if (sftp_chmod(s, m_remote_target.c_str(),
                   static_cast<mode_t>(m_options.mode)) != SSH_OK)
      owner.throw_sftp_error("Setting the mode of", m_remote_target);
  } else {
    m_file = sftp_open(s, m_remote_path.c_str(), O_RDONLY, 0);
    if (!m_file) owner.throw_sftp_error("Opening", m_remote_path);
    if (sftp_attributes a = sftp_fstat(m_file)) {
      std::lock_guard<std::mutex> state(m_state_mutex);
      m_status.bytes_total = a->size;
      sftp_attributes_free(a);
    }

    if (m_options.exclusive && fs::exists(m_local_path))
      raise_ssh_error(SHERR_SSH_FILE_EXISTS,
                      "Downloading to " + m_local_path +
                          ": the local file exists.");
    if (m_options.atomic) {
      const fs::path p(m_local_path);
      m_local_target =
          (p.parent_path() / ("." + p.filename().string() + ".part-" +
                              random_suffix()))
              .string();
    } else {
      m_local_target = m_local_path;
    }
    m_local.open(m_local_target,
                 std::ios::out | std::ios::binary | std::ios::trunc);
    if (!m_local)
      throw std::invalid_argument("Unable to write the local file " +
                                  m_local_target + ".");
#ifndef _WIN32
    ::chmod(m_local_target.c_str(), static_cast<mode_t>(m_options.mode));
#endif
  }
  m_opened = true;
}

bool Ssh_remote_transfer::step_locked() {
  auto &owner = *m_owner;
  auto s = owner.sftp();
  const size_t chunk = sftp_chunk(s, m_upload);
  std::deque<sftp_aio> in_flight;
  shcore::on_leave_scope free_rest([&in_flight]() {
    for (auto &aio : in_flight) sftp_aio_free(aio);
  });

  if (m_upload) {
    std::vector<char> buffer(chunk);
    bool local_eof = false;
    uint64_t sent = 0;
    for (size_t i = 0; i < k_sftp_requests_in_flight && !local_eof; ++i) {
      m_local.read(buffer.data(), static_cast<std::streamsize>(buffer.size()));
      const auto n = static_cast<size_t>(m_local.gcount());
      if (n < buffer.size()) {
        if (m_local.bad())
          throw std::runtime_error("Reading the local file " + m_local_path +
                                   " failed.");
        local_eof = true;
      }
      if (n == 0) break;
      sftp_aio aio = nullptr;
      if (sftp_aio_begin_write(m_file, buffer.data(), n, &aio) == SSH_ERROR)
        owner.throw_sftp_error("Writing", m_remote_target);
      in_flight.push_back(aio);
      sent += n;
    }
    while (!in_flight.empty()) {
      sftp_aio aio = in_flight.front();
      in_flight.pop_front();
      if (sftp_aio_wait_write(&aio) == SSH_ERROR) {
        if (aio) sftp_aio_free(aio);
        owner.throw_sftp_error("Writing", m_remote_target);
      }
    }
    m_offset += sent;
    std::lock_guard<std::mutex> state(m_state_mutex);
    m_status.bytes_done = m_offset;
    return local_eof;
  }

  std::vector<char> buffer(chunk);
  if (sftp_seek64(m_file, m_offset) != 0)
    owner.throw_sftp_error("Reading", m_remote_path);
  for (size_t i = 0; i < k_sftp_requests_in_flight; ++i) {
    sftp_aio aio = nullptr;
    if (sftp_aio_begin_read(m_file, chunk, &aio) == SSH_ERROR)
      owner.throw_sftp_error("Reading", m_remote_path);
    in_flight.push_back(aio);
  }
  bool stop = false;
  bool eof = false;
  while (!in_flight.empty()) {
    sftp_aio aio = in_flight.front();
    in_flight.pop_front();
    ssize_t got = sftp_aio_wait_read(&aio, buffer.data(), buffer.size());
    if (got == SSH_ERROR) {
      if (aio) sftp_aio_free(aio);
      owner.throw_sftp_error("Reading", m_remote_path);
    }
    if (stop) continue;  // asked past a short read: asked again next step
    if (got == 0) {
      eof = true;
      stop = true;
      continue;
    }
    m_local.write(buffer.data(), got);
    if (!m_local)
      throw std::runtime_error("Writing the local file " + m_local_target +
                               " failed.");
    m_offset += static_cast<uint64_t>(got);
    if (static_cast<size_t>(got) < chunk) stop = true;
  }
  std::lock_guard<std::mutex> state(m_state_mutex);
  m_status.bytes_done = m_offset;
  return eof;
}

void Ssh_remote_transfer::finish_locked() {
  auto &owner = *m_owner;
  if (m_upload) {
    m_local.close();
    const int rc = sftp_close(m_file);
    m_file = nullptr;
    if (rc != SSH_NO_ERROR) owner.throw_sftp_error("Closing", m_remote_target);
    if (m_options.atomic)
      owner.link_or_rename_locked(m_remote_target, m_remote_path,
                                  !m_options.exclusive);
    return;
  }

  sftp_close(m_file);
  m_file = nullptr;
  m_local.flush();
  const bool ok = static_cast<bool>(m_local);
  m_local.close();
  if (!ok)
    throw std::runtime_error("Writing the local file " + m_local_target +
                             " failed.");
  if (m_options.atomic) {
    std::error_code ec;
    if (m_options.exclusive) {
      fs::create_hard_link(m_local_target, m_local_path, ec);
      if (ec) {
        if (fs::exists(m_local_path))
          raise_ssh_error(SHERR_SSH_FILE_EXISTS,
                          "Downloading to " + m_local_path +
                              ": the local file exists.");
        throw std::runtime_error("Unable to move the download to " +
                                 m_local_path + ": " + ec.message());
      }
      fs::remove(m_local_target, ec);
    } else {
      fs::rename(m_local_target, m_local_path, ec);
      if (ec)
        throw std::runtime_error("Unable to move the download to " +
                                 m_local_path + ": " + ec.message());
    }
  }
}

void Ssh_remote_transfer::abort_locked() {
  // Leaves nothing half-written: what this transfer created goes.
  if (m_local.is_open()) m_local.close();
  std::string leftover;
  if (m_upload) {
    if (m_file && m_owner->m_session) sftp_close(m_file);
    m_file = nullptr;
    const bool created = m_options.atomic || m_options.exclusive;
    if (m_opened && created && m_owner->m_session && m_owner->m_sftp) {
      if (sftp_unlink(m_owner->m_sftp, m_remote_target.c_str()) != SSH_OK)
        leftover = m_remote_target + " on " + m_owner->endpoint();
    } else if (m_opened && !created) {
      leftover = m_remote_target + " on " + m_owner->endpoint() +
                 " (partly written; use atomic to avoid this)";
    } else if (m_opened) {
      leftover = m_remote_target + " on " + m_owner->endpoint();
    }
  } else {
    if (m_file && m_owner->m_session) sftp_close(m_file);
    m_file = nullptr;
    if (m_opened) {
      std::error_code ec;
      fs::remove(m_local_target, ec);
      if (ec) leftover = m_local_target;
    }
  }
  m_opened = false;
  if (!leftover.empty() && m_status.error.find(leftover) == std::string::npos)
    m_status.error += (m_status.error.empty() ? "" : " ") +
                      std::string("A partial file is left at ") + leftover +
                      ".";
}

std::optional<Ssh_remote_transfer::Status> Ssh_remote_transfer::wait(
    int64_t timeout_ms) {
  std::lock_guard<std::mutex> one_waiter(m_wait_mutex);
  const auto deadline =
      timeout_ms < 0 ? Clock::time_point::max()
                     : Clock::now() + std::chrono::milliseconds(timeout_ms);

  for (;;) {
    {
      std::lock_guard<std::mutex> state(m_state_mutex);
      if (m_status.state == State::DONE) return m_status;
      if (m_status.state == State::CANCELLED) return m_status;
      if (m_status.state == State::FAILED)
        raise_ssh_error(m_status.error_code, m_status.error);
    }
    if (Clock::now() >= deadline) return std::nullopt;

    bool all_through = false;
    {
      std::lock_guard<std::mutex> lock(m_owner->m_mutex);
      try {
        if (m_cancel)
          raise_ssh_error(SHERR_SSH_CANCELLED,
                          "The transfer of " + m_remote_path + " was cancelled.");
        m_owner->check_open();
        m_owner->mark_activity();
        if (!m_opened) open_locked();
        all_through = step_locked();
        if (all_through) {
          finish_locked();
          std::lock_guard<std::mutex> state(m_state_mutex);
          m_status.state = State::DONE;
          m_status.elapsed = seconds_since(m_started);
          m_opened = false;
        }
      } catch (const shcore::Error &e) {
        set_failed(e.code(), e.what());
        std::lock_guard<std::mutex> state(m_state_mutex);
        abort_locked();
      } catch (const std::exception &e) {
        set_failed(SHERR_SSH_SFTP_ERROR, e.what());
        std::lock_guard<std::mutex> state(m_state_mutex);
        abort_locked();
      }
    }

    if (m_options.on_progress) {
      const auto s = poll();
      m_options.on_progress(s.bytes_done, s.bytes_total);
    }
  }
}

void Ssh_remote_transfer::cancel() {
  m_cancel = true;
  // If no thread is moving it, clean up now; otherwise the waiting thread
  // does at its next step.
  std::unique_lock<std::mutex> waiter(m_wait_mutex, std::try_to_lock);
  if (!waiter.owns_lock()) return;
  std::lock_guard<std::mutex> lock(m_owner->m_mutex);
  std::lock_guard<std::mutex> state(m_state_mutex);
  if (m_status.state != State::RUNNING) return;
  m_status.state = State::CANCELLED;
  m_status.elapsed = seconds_since(m_started);
  m_status.error_code = SHERR_SSH_CANCELLED;
  m_status.error = "The transfer of " + m_remote_path + " was cancelled.";
  abort_locked();
}

}  // namespace ssh
}  // namespace mysqlshdk
