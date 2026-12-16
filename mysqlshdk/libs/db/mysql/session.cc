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

#include "mysqlshdk/libs/db/mysql/session.h"

#include <mysql_version.h>
#ifdef MARIADB_BUILD
// CR_* client error codes live in errmsg.h in libmariadb.
#include <errmsg.h>
#endif

#include <algorithm>
#include <array>
#include <cctype>
#include <cerrno>
#include <cstdio>
#include <mutex>
#include <regex>
#include <utility>
#include <vector>

#include "mysqlshdk/libs/db/mysql/auth_plugins/common.h"
#ifdef MARIADB_BUILD
#include "mysqlshdk/libs/db/mysql/auth_plugins/dialog.h"
#endif
#include "mysqlshdk/libs/db/mysql/auth_plugins/fido.h"
#include "mysqlshdk/libs/db/mysql/auth_plugins/mysql_event_handler_plugin.h"
#include "mysqlshdk/libs/utils/debug.h"
#include "mysqlshdk/libs/utils/fault_injection.h"
#include "mysqlshdk/libs/utils/log_sql.h"
#include "mysqlshdk/libs/utils/logger.h"
#ifndef MARIADB_BUILD
#include "mysqlshdk/libs/utils/option_tracker.h"
#endif
#include "mysqlshdk/libs/utils/profiling.h"
#include "mysqlshdk/libs/utils/shell_naming.h"
#include "mysqlshdk/libs/utils/utils_general.h"
#include "mysqlshdk/libs/utils/utils_string.h"

#ifdef _WIN32
typedef unsigned int uint;
#endif

#ifdef MARIADB_BUILD
// Connector/C's own verification callback, as ma_tls.h declares it. That
// header is not public (it includes ma_hash.h, which an install does not
// ship), so the prototype is repeated here; the symbol is reachable because
// the shell links Connector/C statically.
extern "C" int ma_pvio_tls_verify_server_cert(struct st_ma_pvio_tls *ctls,
                                              unsigned int flags);
#endif

namespace mysqlshdk {
namespace db {
namespace mysql {

namespace {
#ifdef MARIADB_BUILD
std::once_flag dialog_register_flag;
#else
std::once_flag trace_register_flag;
#endif
#ifndef MARIADB_BUILD
constexpr size_t K_MAX_QUERY_ATTRIBUTES = 32;
#endif

void log_rejected_local_infile_request(const char *filename) noexcept {
  constexpr size_t k_max_local_infile_request_log_length = 256;
  constexpr std::string_view k_null_local_infile_request = "<null>";

  char sanitized[k_max_local_infile_request_log_length + 1];
  bool truncated = false;
  size_t i = 0;

  if (filename) {
    for (; i < k_max_local_infile_request_log_length && filename[i] != '\0';
         ++i) {
      sanitized[i] = std::isprint(static_cast<unsigned char>(filename[i]))
                         ? filename[i]
                         : '?';
    }
    truncated = filename[i] != '\0';
  } else {
    std::memcpy(sanitized, k_null_local_infile_request.data(),
                k_null_local_infile_request.size());
    i = k_null_local_infile_request.size();
  }

  sanitized[i] = '\0';

  log_warning("Rejected unexpected LOCAL INFILE request for \"%s\"%s",
              sanitized, truncated ? " (truncated)" : "");
}

int reject_local_infile_init(void ** /* buffer */, const char *filename,
                             void * /* userdata */) noexcept {
  log_rejected_local_infile_request(filename);
  return 1;
}

int reject_local_infile_read(void * /* userdata */, char * /* buffer */,
                             unsigned int /* length */) noexcept {
  return -1;
}

void reject_local_infile_end(void * /* userdata */) noexcept {}

int reject_local_infile_error(void * /* userdata */, char * /* error_msg */,
                              unsigned int /* error_msg_len */) noexcept {
#ifdef MARIADB_BUILD
  // CR_LOAD_DATA_LOCAL_INFILE_REJECTED is MySQL-only; any nonzero code aborts.
  return CR_UNKNOWN_ERROR;
#else
  return CR_LOAD_DATA_LOCAL_INFILE_REJECTED;
#endif
}

#ifdef MARIADB_BUILD
// MySQL's CR_COMPRESSION_WRONGLY_CONFIGURED, which Connector/C lacks: what a
// MySQL client reports when compression is required and can't be negotiated.
constexpr unsigned int kCrCompressionWronglyConfigured = 2066;

// The handle mysql_real_connect() is connecting on this thread, for
// accept_any_server_cert(), which Connector/C calls from inside that call.
thread_local MYSQL *t_connecting = nullptr;

// TLS verification callback for ssl-mode PREFERRED and REQUIRED: TLS is
// mandatory (so Connector/C refuses a server without it instead of carrying
// on in plaintext) but any certificate is accepted, as in MySQL. Clearing
// tls_verify_status also turns off what MariaDB 11.4+ does with an unverified
// certificate: the post-login proof through the password hash, and the
// refusal of auth plugins that cannot give it. MARIADB_TLS is Connector/C's
// typedef of this struct; it is never dereferenced here.
int accept_any_server_cert(struct st_ma_pvio_tls * /* ctls */,
                           unsigned int /* flags */) {
  if (t_connecting) t_connecting->net.tls_verify_status = 0;
  return 0;
}

// TLS verification callback for ssl-mode VERIFY_CA: Connector/C's own check
// without MARIADB_TLS_VERIFY_HOST.
int verify_ca_only(struct st_ma_pvio_tls *ctls, unsigned int flags) {
  return ma_pvio_tls_verify_server_cert(ctls,
                                        flags & ~MARIADB_TLS_VERIFY_HOST);
}

// The authentication plugins that send the password unencrypted.
bool sends_password_unencrypted(std::string_view plugin) {
  return plugin == mysqlshdk::db::kAuthMethodClearPassword ||
         plugin == mysqlshdk::db::kAuthMethodDialog;
}

// The client authentication plugins the shell bundles, less those two.
// mysql_old_password stays out, as Connector/C has it by default.
constexpr std::array<std::string_view, 6> k_password_safe_auth_plugins = {
    "mysql_native_password", "client_ed25519",  "parsec",
    "caching_sha2_password", "sha256_password", "auth_gssapi_client"};

// The plugins that can prove a self-signed server certificate through the
// password hash (MariaDB 11.4+), the others cannot.
bool proves_certificate(std::string_view plugin) {
  return plugin == "mysql_native_password" || plugin == "client_ed25519" ||
         plugin == "parsec";
}
#endif
}  // namespace

const Session_impl::Local_infile_callbacks
    Session_impl::k_reject_local_infile_callbacks{
        reject_local_infile_init,
        reject_local_infile_read,
        reject_local_infile_end,
        reject_local_infile_error,
        nullptr,
    };

FI_DEFINE(mysql, [](const mysqlshdk::utils::FI::Args &args) {
  if (args.get_int("abort", 0)) {
    abort();
  }
  if (args.get_int("code", -1) < 0) {
    throw std::logic_error(args.get_string("msg"));
  }
  throw mysqlshdk::db::Error(args.get_string("msg").c_str(),
                             args.get_int("code"),
                             args.get_string("state", {""}).c_str());
});

#ifndef HAVE_X_PROTOCOL
// The X-protocol session normally defines the "mysqlx" fault-injection point,
// but it is not built for MariaDB. Shared code paths still reference
// FI_SUPPRESS(mysqlx), so provide a stub handler here (always linked with the
// classic session) to give the suppression a valid target.
FI_DEFINE(mysqlx, [](const mysqlshdk::utils::FI::Args &args) {
  if (args.get_int("abort", 0)) {
    abort();
  }
  if (args.get_int("code", -1) < 0) {
    throw std::logic_error(args.get_string("msg"));
  }
  throw mysqlshdk::db::Error(args.get_string("msg").c_str(),
                             args.get_int("code"),
                             args.get_string("state", {""}).c_str());
});
#endif
#ifndef MARIADB_BUILD
//-------------------------- Query Attribute Implementation --------------------
Classic_query_attribute::Classic_query_attribute() noexcept = default;

Classic_query_attribute::Classic_query_attribute(int64_t val) {
  value.i = val;
  type = MYSQL_TYPE_LONGLONG;
  data_ptr = &value.i;
  size = sizeof(int64_t);
  is_null = false;
}

Classic_query_attribute::Classic_query_attribute(uint64_t val) {
  value.ui = val;
  type = MYSQL_TYPE_LONGLONG;
  data_ptr = &value.ui;
  size = sizeof(uint64_t);
  flags = UNSIGNED_FLAG;
  is_null = false;
}

Classic_query_attribute::Classic_query_attribute(double val) {
  value.d = val;
  type = MYSQL_TYPE_DOUBLE;
  data_ptr = &value.d;
  size = sizeof(double);
  is_null = false;
}

Classic_query_attribute::Classic_query_attribute(const std::string &val) {
  value.s = new std::string(val);
  type = MYSQL_TYPE_STRING;
  data_ptr = value.s->data();
  size = val.size();
  is_null = false;
}

Classic_query_attribute::Classic_query_attribute(const MYSQL_TIME &val,
                                                 enum_field_types t) {
  value.t = val;
  type = t;
  data_ptr = &value.t;
  size = sizeof(MYSQL_TIME);
  is_null = false;
}

Classic_query_attribute::~Classic_query_attribute() {
  if (type == MYSQL_TYPE_STRING) {
    delete value.s;
  }
}

void Classic_query_attribute::update_data_ptr() {
  switch (type) {
    case MYSQL_TYPE_LONGLONG:
      if (flags & UNSIGNED_FLAG) {
        data_ptr = &value.ui;
      } else {
        data_ptr = &value.i;
      }
      break;
    case MYSQL_TYPE_DOUBLE:
      data_ptr = &value.d;
      break;
    case MYSQL_TYPE_STRING:
      data_ptr = value.s->data();
      break;
    default:
      if (type != MYSQL_TYPE_NULL) {
        data_ptr = &value.t;
      } else {
        data_ptr = nullptr;
      }
  }
}

Classic_query_attribute &Classic_query_attribute::operator=(
    const Classic_query_attribute &other) {
  if (type == MYSQL_TYPE_STRING) {
    delete value.s;
  }

  value = other.value;
  type = other.type;
  size = other.size;
  flags = other.flags;

  if (type == MYSQL_TYPE_STRING) {
    value.s = new std::string(*other.value.s);
  }

  update_data_ptr();

  return *this;
}

Classic_query_attribute &Classic_query_attribute::operator=(
    Classic_query_attribute &&other) noexcept {
  if (type == MYSQL_TYPE_STRING) {
    delete value.s;
    value.s = nullptr;
  }

  std::swap(value, other.value);
  std::swap(type, other.type);
  std::swap(size, other.size);
  std::swap(flags, other.flags);

  update_data_ptr();

  return *this;
}
#endif

//-------------------------- Session Implementation ----------------------------
void Session_impl::throw_on_connection_fail() {
  unsigned int code = mysql_errno(_mysql);

  auto exception =
      mysqlshdk::db::Error(mysql_error(_mysql), code, mysql_sqlstate(_mysql));
  DBUG_LOG("sql", mysql_thread_id(_mysql) << ": ERROR: " << exception.format());

  close();

  // When the connection is done through SSH tunnel and the tunnel fails to
  // open, this error is received from the server
  if (code == CR_SERVER_LOST &&
      _connection_options.get_ssh_options().has_data()) {
    throw mysqlshdk::db::Error(
        shcore::str_format("Error opening MySQL session through SSH tunnel: %s",
                           exception.what()),
        code);
  }
  throw exception;
}

Session_impl::Session_impl() = default;

void Session_impl::apply_local_infile_callbacks(
    const Local_infile_callbacks &callbacks) {
  if (!_mysql) return;

  _mysql->options.local_infile_init = callbacks.init;
  _mysql->options.local_infile_read = callbacks.read;
  _mysql->options.local_infile_end = callbacks.end;
  _mysql->options.local_infile_error = callbacks.error;
  _mysql->options.local_infile_userdata = callbacks.userdata;
}

void Session_impl::set_reject_local_infile_callbacks() {
  m_local_infile = k_reject_local_infile_callbacks;
  apply_local_infile_callbacks(m_local_infile);
}

void Session_impl::connect(
    const mysqlshdk::db::Connection_options &connection_options) {
  long flags = CLIENT_MULTI_RESULTS;

  if (connection_options.can_handle_expired_passwords() ||
      connection_options.is_interactive())
    flags |= CLIENT_CAN_HANDLE_EXPIRED_PASSWORDS;

  if (connection_options.is_interactive()) flags |= CLIENT_INTERACTIVE;

  _mysql = mysql_init(nullptr);

  // A tracer plugin needs to be enabled as soon as the first instance of MYSQL
  // is created in order to properly support pluggable authentication as it is
  // the tracer who can identify the authentication plugin is being used so
  // plugin options can be defined. Connector/C has no tracer; there the shell
  // replaces the dialog plugin (PAM), whose only way to ask a question is its
  // own, with one that asks through the shell console.
#ifdef MARIADB_BUILD
  std::call_once(dialog_register_flag, dialog::register_plugin, _mysql);
#else
  std::call_once(trace_register_flag, register_tracer_plugin, _mysql);
#endif

  _connection_options = connection_options;
  _connection_options.set_default_data();
  // Before the TLS setup, which depends on it.
  _connection_options.set_classic_scheme();
  // connect() calls itself for PREFERRED's plaintext retry; the warnings of
  // the first attempt stay.
  if (!m_tls_fallback) m_connection_warnings.clear();

#ifndef MARIADB_BUILD
  // Pluggable-authentication plugins (kerberos/oci/webauthn/openid/fido) and
  // the tracer plugin are not built for MariaDB.
  auth::register_connection_options_for_mysql(_mysql, _connection_options);
  auth::register_session_for_mysql(_mysql, this);
  shcore::on_leave_scope unregister_conn_options([this]() {
    auth::unregister_connection_options_for_mysql(_mysql);
    auth::unregister_session_for_mysql(_mysql);
  });
#endif

  auto used_ssl_mode = setup_ssl(_connection_options.get_ssl_options());
  if (_connection_options.has_transport_type()) {
    unsigned int proto = MYSQL_PROTOCOL_TCP;

    switch (_connection_options.get_transport_type()) {
      case mysqlshdk::db::Transport_type::Tcp:
        proto = MYSQL_PROTOCOL_TCP;
        break;

      case mysqlshdk::db::Transport_type::Socket:
        proto = MYSQL_PROTOCOL_SOCKET;
        break;

      case mysqlshdk::db::Transport_type::Pipe:
#ifndef _WIN32
        assert(0);
#endif
        // Enable pipe connection if required
        proto = MYSQL_PROTOCOL_PIPE;
        break;
    }
    mysql_options(_mysql, MYSQL_OPT_PROTOCOL, &proto);
  }

  // Connection attributes are only sent if they are not disabled
  if (_connection_options.is_connection_attributes_enabled()) {
    mysql_options(_mysql, MYSQL_OPT_CONNECT_ATTR_RESET, nullptr);
    mysql_options4(_mysql, MYSQL_OPT_CONNECT_ATTR_ADD, "program_name",
                   shcore::k_shell_option_group);

    for (const auto &att : _connection_options.get_connection_attributes()) {
      std::string attribute = att.first;
      std::string value;
      if (att.second.has_value()) {
        value = *att.second;
      }

      mysql_options4(_mysql, MYSQL_OPT_CONNECT_ATTR_ADD, attribute.c_str(),
                     value.c_str());
    }
  }

#ifndef MARIADB_BUILD
  if (bool get_pub_key =
          connection_options.is_enabled(mysqlshdk::db::kGetServerPublicKey)) {
    mysql_options(_mysql, MYSQL_OPT_GET_SERVER_PUBLIC_KEY, &get_pub_key);
  }
#endif

  if (connection_options.has(mysqlshdk::db::kServerPublicKeyPath)) {
    std::string server_public_key =
        connection_options.get(mysqlshdk::db::kServerPublicKeyPath);
#ifdef MARIADB_BUILD
    // Connector/C's sha256_password and caching_sha2_password plugins ask the
    // server for its key when they cannot read this file, without an error.
    // That would quietly undo what the file is for: a key the user trusts
    // rather than one sent over a connection without TLS, which a man in the
    // middle could replace to read the password. Open it the way they do
    // (fopen, relative to the working directory) and fail now instead.
    if (FILE *key_file = fopen(server_public_key.c_str(), "r")) {
      fclose(key_file);
    } else {
      throw std::runtime_error("Cannot read the server public key file '" +
                               server_public_key + "' (" +
                               mysqlshdk::db::kServerPublicKeyPath +
                               "): " + shcore::errno_to_string(errno));
    }
#endif
    mysql_options(_mysql, MYSQL_SERVER_PUBLIC_KEY, server_public_key.c_str());
  }

#ifdef MARIADB_BUILD
  setup_auth_plugins(used_ssl_mode);
#else
  if (connection_options.has(mysqlshdk::db::kAuthMethod)) {
    const auto &auth = connection_options.get(mysqlshdk::db::kAuthMethod);

    if (auth == kAuthMethodClearPassword) {
      if (!connection_options.has_socket() && !connection_options.has_pipe()) {
        auto final_ssl_mode =
            used_ssl_mode.value_or(mysqlshdk::db::Ssl_mode::Disabled);

        if (final_ssl_mode == mysqlshdk::db::Ssl_mode::Disabled) {
          throw std::runtime_error(
              "Clear password authentication is not supported over insecure "
              "channels.");
        } else if (final_ssl_mode == mysqlshdk::db::Ssl_mode::Preferred) {
          throw std::runtime_error(
              "Clear password authentication requires a secure channel, "
              "please "
              "use ssl-mode=REQUIRED to guarantee a secure channel.");
        }
      }
      uint value = 1;
      mysql_options(_mysql, MYSQL_ENABLE_CLEARTEXT_PLUGIN, &value);
    }

    mysql_options(_mysql, MYSQL_DEFAULT_AUTH, auth.c_str());
  }
#endif

  {  // Sets the connection timeout (comes in milliseconds, must be in
     // seconds)
    uint connect_timeout = mysqlshdk::db::default_connect_timeout();

    if (_connection_options.has_connect_timeout()) {
      connect_timeout = _connection_options.get_connect_timeout();
    }
    connect_timeout = std::ceil(connect_timeout / 1000.0);
    mysql_options(_mysql, MYSQL_OPT_CONNECT_TIMEOUT, &connect_timeout);
  }

  if (_connection_options.has_net_read_timeout()) {
    uint read_timeout = _connection_options.get_net_read_timeout();

    read_timeout = std::ceil(read_timeout / 1000.0);
    mysql_options(_mysql, MYSQL_OPT_READ_TIMEOUT, &read_timeout);
  }

  if (_connection_options.has_net_write_timeout()) {
    uint write_timeout = _connection_options.get_net_write_timeout();

    write_timeout = std::ceil(write_timeout / 1000.0);
    mysql_options(_mysql, MYSQL_OPT_WRITE_TIMEOUT, &write_timeout);
  }

#ifdef MARIADB_BUILD
  // Connector/C has one on/off compression option and picks the algorithm
  // itself: zstd when the server offers it (MySQL 8.0.18 and later) and the
  // zstd plugin loads, zlib otherwise. With no algorithm to choose, a level on
  // its own asks for compression too, unless compression is DISABLED.
  if (_connection_options.has_compression()
          ? _connection_options.get_compression() != kCompressionDisabled
          : _connection_options.has_compression_level())
    mysql_options(_mysql, MYSQL_OPT_COMPRESS, nullptr);

  if (_connection_options.has_compression_level()) {
    // The level the server compresses its zstd replies with. Connector/C sends
    // only 1-20 and replaces any other value with 3, so refuse the rest
    // rather than let them change the level silently.
    const auto level = _connection_options.get_compression_level();
    if (level < 1 || level > 20)
      throw std::invalid_argument(
          "Valid range for zstd compression level in classic protocol is "
          "1-20.");
    const auto zcl = static_cast<unsigned char>(level);
    mysql_options(_mysql, MYSQL_OPT_ZSTD_COMPRESSION_LEVEL, &zcl);
  }
#else
  if (_connection_options.has_compression()) {
    auto compress = _connection_options.get_compression();
    if (!compress.empty() && compress != kCompressionDisabled)
      mysql_options(_mysql, MYSQL_OPT_COMPRESS, nullptr);
  }

  if (_connection_options.has_compression_algorithms()) {
    mysql_options(_mysql, MYSQL_OPT_COMPRESSION_ALGORITHMS,
                  _connection_options.get_compression_algorithms().c_str());
  }

  if (_connection_options.has_compression_level()) {
    uint zcl = static_cast<uint>(_connection_options.get_compression_level());
    if (zcl < 1 || zcl > 22)
      throw std::invalid_argument(
          "Valid range for zstd compression level in classic protocol is "
          "1-22.");
    mysql_options(_mysql, MYSQL_OPT_ZSTD_COMPRESSION_LEVEL, &zcl);
  }
#endif

  if (connection_options.has(mysqlshdk::db::kLocalInfile)) {
    const int local_infile =
        connection_options.is_enabled(mysqlshdk::db::kLocalInfile);
    mysql_options(_mysql, MYSQL_OPT_LOCAL_INFILE, &local_infile);
  }

  // Run by the client library after connecting, and after a reconnection; an
  // error in it fails the connection.
  if (connection_options.has(mysqlshdk::db::kInitCommand)) {
    mysql_options(_mysql, MYSQL_INIT_COMMAND,
                  connection_options.get(mysqlshdk::db::kInitCommand).c_str());
  }

  // m_local_infile stores the callbacks explicitly configured on the Session.
  // reject_local_infile_requests() only affects the callbacks installed on
  // this MYSQL handle for the current connect() call, so reconnecting with
  // different Connection_options does not rewrite the session callback state.
  if (_connection_options.reject_local_infile_requests()) {
    apply_local_infile_callbacks(k_reject_local_infile_callbacks);
  } else {
    apply_local_infile_callbacks(m_local_infile);
  }

  // set max_allowed_packet and net_buffer_length
  // Note: Manual is wrong about docs for this, but my understanding is:
  // max_allowed_packet sets the maximum size of a full packet that can
  // be received from the server, such as a single row.
  // net_buffer_length is the size of the buffer used for reading results
  // packets from the server. Multiple buffer reads may be needed to
  // completely read a packet, so net_buffer_length can be smaller, but
  // max_allowed_packet must be as big as the biggest expected row to be
  // fetched.
  if (connection_options.has(mysqlshdk::db::kMaxAllowedPacket)) {
    const unsigned long max_allowed_packet =  // NOLINT(runtime/int)
        std::stoul(connection_options.get(kMaxAllowedPacket));
    mysql_options(_mysql, MYSQL_OPT_MAX_ALLOWED_PACKET, &max_allowed_packet);
  } else {
    unsigned long opt_max_allowed_packet = 32 * 1024L * 1024L;  // 32MB
    mysql_options(_mysql, MYSQL_OPT_MAX_ALLOWED_PACKET,
                  &opt_max_allowed_packet);
  }

  if (connection_options.has(mysqlshdk::db::kNetBufferLength)) {
    const unsigned long net_buffer_length =
        std::stoul(connection_options.get(kNetBufferLength));
    mysql_options(_mysql, MYSQL_OPT_NET_BUFFER_LENGTH, &net_buffer_length);
  } else {
    unsigned long opt_net_buffer_length = 2 * 1024L * 1024L;
    mysql_options(_mysql, MYSQL_OPT_NET_BUFFER_LENGTH, &opt_net_buffer_length);
  }

  auto mysql_plugin_dir = mysqlshdk::db::default_mysql_plugins_dir();
  if (connection_options.has(mysqlshdk::db::kMysqlPluginDir)) {
    mysql_plugin_dir = connection_options.get(mysqlshdk::db::kMysqlPluginDir);
  }

  if (!mysql_plugin_dir.empty()) {
    mysql_options(_mysql, MYSQL_PLUGIN_DIR, mysql_plugin_dir.c_str());
  }

  DBUG_LOG("sqlall", "CONNECT: " << _connection_options.uri_endpoint());

#ifndef MARIADB_BUILD
  // If this fails Mfa_passwords definition has to be changed
  static_assert(MAX_AUTH_FACTORS == 3);
  for (int factor = 1; factor <= 3; factor++) {
    if (_connection_options.has_mfa_password(factor - 1)) {
      DBUG_LOG("sqlconnectpwd",
               "MYSQL_OPT_USER_PASSWORD: "
                   << factor << ": "
                   << _connection_options.get_mfa_password(factor - 1));
      mysql_options4(_mysql, MYSQL_OPT_USER_PASSWORD, &factor,
                     _connection_options.get_mfa_password(factor - 1).c_str());
    }
  }
#endif

  const char *host = _connection_options.has_host() &&
                             !_connection_options.get_ssh_options().has_data()
                         ? _connection_options.get_host().c_str()
                         : nullptr;

#ifdef MARIADB_BUILD
  t_connecting = _mysql;
  shcore::on_leave_scope clear_connecting([]() { t_connecting = nullptr; });
#endif

  if (!mysql_real_connect(_mysql, host,
                          _connection_options.has_user()
                              ? _connection_options.get_user().c_str()
                              : NULL,
#ifdef MARIADB_BUILD
                          // libmariadb takes the primary password here rather
                          // than via MYSQL_OPT_USER_PASSWORD (factor 1).
                          _connection_options.has_password()
                              ? _connection_options.get_password().c_str()
                              : NULL,
#else
                          NULL,
#endif
                          _connection_options.has_schema()
                              ? _connection_options.get_schema().c_str()
                              : NULL,
                          _connection_options.get_target_port(),
                          _connection_options.has_socket() &&
                                  !_connection_options.get_socket().empty()
                              ? _connection_options.get_socket().c_str()
                              : NULL,
                          flags)) {
#ifdef MARIADB_BUILD
    // mysql:// with ssl-mode PREFERRED and a server that offers no TLS:
    // Connector/C refused to go on without it (see setup_ssl()) before sending
    // any credentials. Connect again with TLS off, so the authentication
    // plugins know the connection is plaintext.
    if (!m_tls_fallback && _connection_options.has_scheme() &&
        _connection_options.get_scheme() == mysqlshdk::db::kSchemeMySQL &&
        !_connection_options.get_ssl_options().has_pinned_certificate() &&
        used_ssl_mode.value_or(mysqlshdk::db::Ssl_mode::Preferred) ==
            mysqlshdk::db::Ssl_mode::Preferred &&
        mysql_errno(_mysql) == CR_SSL_CONNECTION_ERROR &&
        _mysql->server_capabilities != 0 &&
        !(_mysql->server_capabilities & CLIENT_SSL)) {
      log_info("%s offers no TLS; connecting again without it (ssl-mode=%s)",
               _connection_options.uri_endpoint().c_str(),
               mysqlshdk::db::kSslModePreferred);
      close();
      m_tls_fallback = true;
      shcore::on_leave_scope reset_fallback(
          [this]() { m_tls_fallback = false; });
      connect(connection_options);
      return;
    }

    // Connector/C's messages don't say why an authentication plugin was
    // refused (see setup_auth_plugins()).
    const auto code = mysql_errno(_mysql);
    std::string message = mysql_error(_mysql);
    std::optional<std::string> explained;

    if (m_auth_plugins_restricted && code == CR_PLUGIN_NOT_ALLOWED) {
      // "Authentication plugin '<name>' couldn't be found in ..."
      std::string plugin = message;
      if (const auto begin = message.find('\''),
          end = message.find('\'', begin + 1);
          begin != std::string::npos && end != std::string::npos) {
        plugin = message.substr(begin + 1, end - begin - 1);
      }
      explained =
          sends_password_unencrypted(plugin)
              ? shcore::str_format(
                    "The server asked for the '%s' authentication plugin, "
                    "which sends the password unencrypted. A mysql:// "
                    "connection allows it only when asked for: "
                    "--auth-method=%s with ssl-mode=REQUIRED or stricter, or "
                    "a socket%s.",
                    plugin.c_str(), plugin.c_str(),
                    plugin == mysqlshdk::db::kAuthMethodClearPassword
                        ? ", or --enable-cleartext-plugin"
                        : "")
              : shcore::str_format(
                    "The server asked for the '%s' authentication plugin, "
                    "which this connection does not allow.",
                    plugin.c_str());
    } else if (code == CR_SSL_CONNECTION_ERROR &&
               !(_connection_options.has_scheme() &&
                 _connection_options.get_scheme() ==
                     mysqlshdk::db::kSchemeMySQL) &&
               (_mysql->server_capabilities & CLIENT_MYSQL) &&
               !_connection_options.get_ssl_options()
                    .has_pinned_certificate() &&
               (m_certificate_proof ||
                !(_mysql->server_capabilities & CLIENT_SSL))) {
      // A MySQL server (MariaDB 10.2 and later clear CLIENT_MYSQL in their
      // greeting, which a failed connect leaves in place) on mariadb://, the
      // default: its certificate is self-signed and never proven through the
      // password hash, and it may offer no TLS at all. mysql:// is how MySQL
      // Shell connects to it.
      while (!message.empty() && message.back() == '.') message.pop_back();
      explained =
          message +
          (_mysql->server_capabilities & CLIENT_SSL
               ? ". The server is MySQL: a mariadb:// connection, the default, "
                 "verifies the server certificate, which a MySQL server's "
                 "self-signed certificate cannot pass. Connect with a "
                 "mysql:// URI, as MySQL Shell does, or, for a certificate "
                 "signed by a CA that names the server's host, give ssl-ca."
               : ". The server is MySQL: a mariadb:// connection, the default, "
                 "requires TLS, which this server does not offer. Connect "
                 "with a mysql:// URI, as MySQL Shell does, or use "
                 "ssl-mode=DISABLED.");
    } else if (m_certificate_proof && code == CR_SSL_CONNECTION_ERROR) {
      // The certificate is unverified and the login cannot prove it: a server
      // switch to such a plugin, or --auth-method naming one.
      const auto &co = _connection_options;
      const auto auth = co.has_value(mysqlshdk::db::kAuthMethod)
                            ? co.get(mysqlshdk::db::kAuthMethod)
                            : std::string{};
      if (message.find("Failed to verify the server certificate") !=
              std::string::npos ||
          (!auth.empty() && !proves_certificate(auth))) {
        while (!message.empty() && message.back() == '.') message.pop_back();
        explained =
            message +
            ". The login uses an authentication plugin that cannot prove the "
            "server's self-signed certificate through the password, such as "
            "dialog (PAM), mysql_clear_password, caching_sha2_password or "
            "auth_gssapi_client. Give ssl-ca to verify the certificate, "
            "connect through a socket, or use ssl-mode=REQUIRED to skip the "
            "check.";
      }
    }

    if (explained) {
      const std::string sqlstate = mysql_sqlstate(_mysql);
      close();
      throw mysqlshdk::db::Error(explained->c_str(), code, sqlstate.c_str());
    }
#endif
    throw_on_connection_fail();
  }

#ifdef MARIADB_BUILD
  // Connector/C turns compression off without an error when the server (or a
  // proxy in front of it) does not offer it; REQUIRED means it must be on.
  bool compressed = _mysql->net.compress;
  DBUG_EXECUTE_IF("connection_not_compressed", { compressed = false; });
  if (!compressed && _connection_options.has_compression() &&
      _connection_options.get_compression() == kCompressionRequired) {
    close();
    throw mysqlshdk::db::Error(
        "Compression is required, but the server does not support it",
        kCrCompressionWronglyConfigured, "HY000");
  }
#endif

  DBUG_LOG("sql", get_thread_id()
                      << ": CONNECTED: " << _connection_options.uri_endpoint());
  {
    auto log_sql_handler = shcore::current_log_sql();
    log_sql_handler->log_connect(_connection_options.uri_endpoint(),
                                 get_thread_id());
  }

  // When neither port or socket were specified on the connection data
  // it means it was able to use default connection data
  if (!_connection_options.has_port() && !_connection_options.has_socket()) {
    std::string connection_info(get_connection_info());

    // If connection is through TCP/IP it means the default port was used
    if (connection_info.find("via TCP/IP") != std::string::npos) {
      _connection_options.set_port(MYSQL_PORT);
    } else {
      // If connection was not through TCP/IP it means either the default
      // socket path or windows named pipe was used
#ifdef _WIN32
      _connection_options.set_pipe(mysql_unix_port);
#else
      _connection_options.set_socket(mysql_unix_port);
#endif
    }
  }

  m_thread_id = mysql_thread_id(_mysql);

#ifndef MARIADB_BUILD
  if (_connection_options.has_register_factor()) {
    fido::register_device(_mysql,
                          _connection_options.get_register_factor().c_str());
    _connection_options.remove(kRegisterFactor);
  }
#endif
}

#ifdef MARIADB_BUILD
void Session_impl::setup_auth_plugins(
    const std::optional<mysqlshdk::db::Ssl_mode> &used_ssl_mode) {
  using mysqlshdk::db::kAuthMethod;
  using mysqlshdk::db::kAuthMethodClearPassword;
  using mysqlshdk::db::Ssl_mode;

  const auto &co = _connection_options;
  m_auth_plugins_restricted = false;

  const auto auth =
      co.has_value(kAuthMethod) ? co.get(kAuthMethod) : std::string{};
  if (!auth.empty()) mysql_options(_mysql, MYSQL_DEFAULT_AUTH, auth.c_str());

  // A server can make the client switch to any authentication plugin, and
  // --auth-method only picks the one the client starts with. On mariadb://
  // Connector/C guards the plugins that send the password unencrypted, as in
  // the mariadb client: with the server certificate unverified, it refuses
  // those that cannot prove it through the password hash. mysql:// follows
  // MySQL Shell, which libmysqlclient protected: mysql_clear_password (and
  // dialog, which libmysqlclient does not ship) only when asked for, by
  // --auth-method with TLS (REQUIRED or stricter) or a socket, or by
  // enable-cleartext-plugin. Connector/C ignores MYSQL_ENABLE_CLEARTEXT_PLUGIN,
  // so the shell keeps them out with MARIADB_OPT_RESTRICTED_AUTH.
  if (!co.has_scheme() || co.get_scheme() != mysqlshdk::db::kSchemeMySQL) {
    return;
  }

  const bool cleartext_enabled =
      co.is_enabled(mysqlshdk::db::kEnableCleartextPlugin);

  if (sends_password_unencrypted(auth) &&
      !(auth == kAuthMethodClearPassword && cleartext_enabled)) {
    const bool local =
        co.has_transport_type() &&
        co.get_transport_type() != mysqlshdk::db::Transport_type::Tcp;
    const auto mode = used_ssl_mode.value_or(Ssl_mode::Preferred);
    if (!local && (mode == Ssl_mode::Disabled || mode == Ssl_mode::Preferred)) {
      throw std::runtime_error(shcore::str_format(
          "Authentication method '%s' sends the password unencrypted, so a "
          "mysql:// connection requires ssl-mode=REQUIRED or stricter for it, "
          "or a socket.",
          auth.c_str()));
    }
  }

  std::vector<std::string> allowed(k_password_safe_auth_plugins.begin(),
                                   k_password_safe_auth_plugins.end());
  if (cleartext_enabled) allowed.emplace_back(kAuthMethodClearPassword);
  if (!auth.empty() &&
      std::find(allowed.begin(), allowed.end(), auth) == allowed.end()) {
    allowed.push_back(auth);
  }
  // Connector/C matches a plugin name against this list with strstr(); a name
  // that is only part of one finds no plugin, and the connector's fallback
  // plugin sends nothing.
  mysql_optionsv(_mysql, MARIADB_OPT_RESTRICTED_AUTH,
                 shcore::str_join(allowed, ",").c_str());
  m_auth_plugins_restricted = true;
}
#endif

void Session_impl::add_connection_warning(const std::string &message) {
  log_warning("%s: %s", _connection_options.uri_endpoint().c_str(),
              message.c_str());
  m_connection_warnings.push_back(message);
}

#ifdef MARIADB_BUILD
namespace {
// Connector/C has a single cipher setting. With OpenSSL, it tries the string as
// TLS v1.3 cipher suites first (SSL_CTX_set_ciphersuites()) and, only if none
// of the names is one, as the cipher list of the older versions, so
// tls-ciphersuites goes through ssl-cipher. Refused here is what would not do
// what MySQL does with it: another TLS library, a name which OpenSSL would
// take as a TLS v1.2 cipher, an empty list (OpenSSL's way to turn TLS v1.3
// off, which Connector/C ignores), and ssl-cipher too, which needs the same
// setting.
std::string tls_ciphersuites_as_cipher(
    const mysqlshdk::db::Ssl_options &ssl_options) {
  using mysqlshdk::db::kSslCipher;
  using mysqlshdk::db::kSslTlsCiphersuites;

  if (ssl_options.has_cipher())
    throw std::invalid_argument(shcore::str_format(
        "The %s and %s options cannot be combined: this client sets the TLS "
        "v1.3 cipher suites and the older versions' ciphers through a single "
        "setting.",
        kSslCipher, kSslTlsCiphersuites));

  const char *library = nullptr;
  mariadb_get_infov(nullptr, MARIADB_TLS_LIBRARY, &library);
  if (!library || !shcore::str_ibeginswith(library, "OpenSSL"))
    throw std::invalid_argument(shcore::str_format(
        "The %s option requires a client library built with OpenSSL, this one "
        "uses %s.",
        kSslTlsCiphersuites, library ? library : "none"));

  const auto &value = ssl_options.get_tls_ciphersuites();
  const auto names = shcore::str_split(value, ":");
  if (value.empty() ||
      std::any_of(names.begin(), names.end(), [](const std::string &name) {
        return !shcore::str_beginswith(name, "TLS_");
      }))
    throw std::invalid_argument(shcore::str_format(
        "Invalid value '%s' for '%s': expected a colon-separated list of TLS "
        "v1.3 cipher suites, such as TLS_AES_256_GCM_SHA384.",
        value.c_str(), kSslTlsCiphersuites));

  return value;
}
}  // namespace
#endif

std::optional<mysqlshdk::db::Ssl_mode> Session_impl::setup_ssl(
    const mysqlshdk::db::Ssl_options &ssl_options) {
  int value;

  std::optional<mysqlshdk::db::Ssl_mode> ssl_mode;
  if (ssl_options.has_data()) {
    ssl_options.validate();

    if (!ssl_options.has_value(mysqlshdk::db::kSslMode)) {
      if (ssl_options.has_value(mysqlshdk::db::kSslCa) ||
          ssl_options.has_value(mysqlshdk::db::kSslCaPath)) {
        ssl_mode = mysqlshdk::db::Ssl_mode::VerifyCa;
      } else {
        ssl_mode = mysqlshdk::db::Ssl_mode::Preferred;
      }
    } else {
      ssl_mode = ssl_options.get_mode();
    }

    // On connect()'s plaintext retry for PREFERRED, none of the TLS options
    // is set: any of them makes Connector/C ask for TLS again.
    if (!m_tls_fallback) {
      if (ssl_options.has_ca())
        mysql_options(_mysql, MYSQL_OPT_SSL_CA, (ssl_options.get_ca().c_str()));

      if (ssl_options.has_capath())
        mysql_options(_mysql, MYSQL_OPT_SSL_CAPATH,
                      (ssl_options.get_capath().c_str()));

      if (ssl_options.has_crl())
        mysql_options(_mysql, MYSQL_OPT_SSL_CRL,
                      (ssl_options.get_crl().c_str()));

      if (ssl_options.has_crlpath())
        mysql_options(_mysql, MYSQL_OPT_SSL_CRLPATH,
                      (ssl_options.get_crlpath().c_str()));

      if (ssl_options.has_cipher())
        mysql_options(_mysql, MYSQL_OPT_SSL_CIPHER,
                      (ssl_options.get_cipher().c_str()));

      if (ssl_options.has_tls_version()) {
#ifdef MARIADB_BUILD
        std::vector<std::string> ignored;
        const auto tls_version =
            normalize_tls_version(ssl_options.get_tls_version(), &ignored);
        if (!ignored.empty())
          add_connection_warning(shcore::str_format(
              "tls-version: ignoring %s, which this client does not support.",
              shcore::str_join(ignored, ", ").c_str()));
#else
        const auto &tls_version = ssl_options.get_tls_version();
#endif
        mysql_options(_mysql, MYSQL_OPT_TLS_VERSION, tls_version.c_str());
      }

#ifdef MARIADB_BUILD
      if (ssl_options.has_fp())
        mysql_optionsv(_mysql, MARIADB_OPT_TLS_PEER_FP,
                       ssl_options.get_fp().c_str());

      if (ssl_options.has_fplist())
        mysql_optionsv(_mysql, MARIADB_OPT_TLS_PEER_FP_LIST,
                       ssl_options.get_fplist().c_str());
#endif

#ifdef MARIADB_BUILD
      if (ssl_options.has_tls_ciphersuites())
        mysql_options(_mysql, MYSQL_OPT_SSL_CIPHER,
                      tls_ciphersuites_as_cipher(ssl_options).c_str());
#else
      if (ssl_options.has_tls_ciphersuites())
        mysql_options(_mysql, MYSQL_OPT_TLS_CIPHERSUITES,
                      (ssl_options.get_tls_ciphersuites().c_str()));
#endif

#ifndef MARIADB_BUILD
      if (ssl_options.has_tls_kex())
        mysql_options(_mysql, MYSQL_OPT_TLS_KEX,
                      ssl_options.get_tls_kex().c_str());
#endif

      if (ssl_options.has_cert())
        mysql_options(_mysql, MYSQL_OPT_SSL_CERT,
                      (ssl_options.get_cert().c_str()));

      if (ssl_options.has_key())
        mysql_options(_mysql, MYSQL_OPT_SSL_KEY,
                      (ssl_options.get_key().c_str()));
    }

#ifndef MARIADB_BUILD
    value = static_cast<int>(*ssl_mode);
    mysql_options(_mysql, MYSQL_OPT_SSL_MODE, &value);
#endif
  }

#ifdef MARIADB_BUILD
  // libmariadb does not expose MYSQL_OPT_SSL_MODE, so the shell's ssl-mode is
  // mapped onto the levers the connector does provide:
  //   * MYSQL_OPT_SSL_ENFORCE            -- asks for TLS (options.use_ssl).
  //   * MYSQL_OPT_SSL_VERIFY_SERVER_CERT -- makes TLS mandatory: without it,
  //     a server that offers no TLS gets a plaintext connection, with
  //     use_ssl still set.
  //   * MARIADB_OPT_TLS_VERIFICATION_CALLBACK -- what verifying means.
  // TLS asked for must never be optional to the connector: on a plaintext
  // connection with use_ssl set, its caching_sha2_password client sends the
  // password in clear (is_connection_secure() tests use_ssl, not the
  // negotiated CLIENT_SSL).
  //
  // The scheme decides which client the shell behaves like. mysql:// is MySQL
  // Shell: PREFERRED (the default) and REQUIRED accept any certificate
  // (accept_any_server_cert), REQUIRED fails without TLS, and PREFERRED then
  // connects again with TLS off (m_tls_fallback, see connect()), where the
  // password goes through RSA. mariadb://, and a connection with no scheme,
  // is the mariadb client: TLS mandatory and verified by the connector, which
  // accepts a self-signed certificate (MariaDB 11.4+) when the login proves it
  // through the password hash. PREFERRED and REQUIRED are not modes of that
  // client: they fall back, with a warning, to the default and to TLS without
  // a certificate check (mariadb --disable-ssl-verify-server-cert).
  //
  // ssl-fp and ssl-fplist pin the certificate, on either scheme, as in the
  // mariadb client: Connector/C then requires TLS and its own callback checks
  // the fingerprint instead of the CA chain and the host name, so the shell
  // installs no callback of its own, retries nothing in plaintext and warns
  // about no mode.
  (void)value;
  {
    using mysqlshdk::db::Ssl_mode;
    const auto &co = _connection_options;
    const bool mysql_client =
        co.has_scheme() && co.get_scheme() == mysqlshdk::db::kSchemeMySQL;
    const auto mode = ssl_mode.value_or(Ssl_mode::Preferred);
    const bool pinned = ssl_options.has_pinned_certificate();

    m_certificate_proof = false;
    bool tls = true;
    bool verify = true;
    bool any_cert = false;

    if (m_tls_fallback || mode == Ssl_mode::Disabled) {
      tls = false;
      verify = false;
    } else if (pinned) {
      // Connector/C checks the fingerprint; nothing to add.
    } else if (mysql_client) {
      any_cert = mode == Ssl_mode::Preferred || mode == Ssl_mode::Required;
    } else {
      if (ssl_options.has_mode() && mode == Ssl_mode::Preferred) {
        add_connection_warning(shcore::str_format(
            "ssl-mode=%s is not a mode of the mariadb client: a mariadb:// "
            "connection requires TLS and verifies the server certificate. "
            "Use a mysql:// URI for MySQL's PREFERRED, or ssl-mode=%s for "
            "no TLS.",
            shcore::str_upper(mysqlshdk::db::kSslModePreferred).c_str(),
            shcore::str_upper(mysqlshdk::db::kSslModeDisabled).c_str()));
      } else if (ssl_options.has_mode() && mode == Ssl_mode::Required) {
        any_cert = true;
        add_connection_warning(shcore::str_format(
            "ssl-mode=%s is not a mode of the mariadb client: using TLS "
            "without verifying the server certificate instead, as mariadb "
            "--disable-ssl-verify-server-cert does. Leave ssl-mode out to "
            "verify the certificate.",
            shcore::str_upper(mysqlshdk::db::kSslModeRequired).c_str()));
      }

      // As the mariadb client: a login without a password cannot prove a
      // certificate the CA list does not vouch for, so over TCP it is not
      // verified, and there is no password to protect.
      if (!any_cert && mode != Ssl_mode::VerifyCa &&
          mode != Ssl_mode::VerifyIdentity &&
          (!co.has_password() || co.get_password().empty()) &&
          co.has_transport_type() &&
          co.get_transport_type() == mysqlshdk::db::Transport_type::Tcp) {
        verify = false;
        add_connection_warning(
            "The server certificate is not verified for a login without a "
            "password, which cannot prove a self-signed certificate. Give "
            "ssl-ca to verify it.");
      }
    }

    // Connector/C verifies, and accepts a self-signed certificate the login
    // proves through the password hash.
    m_certificate_proof = tls && verify && !any_cert && !mysql_client &&
                          !pinned &&
                          !co.has_value(mysqlshdk::db::kSslCa) &&
                          !co.has_value(mysqlshdk::db::kSslCaPath);

    // VERIFY_CA checks the chain, the validity period and the revocation
    // lists, but not the host name, as in MySQL: asked for on either scheme,
    // or, on mysql://, implied by ssl-ca without ssl-mode. On mariadb://
    // ssl-ca alone verifies as the mariadb client does, the host name
    // included. Only against a CA given with ssl-ca or ssl-capath: without
    // one, Connector/C trusts the system's CAs, and any certificate they
    // issued, for any host, would pass.
    const bool ca_only =
        !pinned && mode == Ssl_mode::VerifyCa &&
        (ssl_options.has_ca() || ssl_options.has_capath()) &&
        (mysql_client || ssl_options.has_mode());

    my_bool enforce = tls ? 1 : 0;
    my_bool verify_cert = verify ? 1 : 0;
    mysql_options(_mysql, MYSQL_OPT_SSL_ENFORCE, &enforce);
    mysql_options(_mysql, MYSQL_OPT_SSL_VERIFY_SERVER_CERT, &verify_cert);
    if (any_cert) {
      mysql_optionsv(_mysql, MARIADB_OPT_TLS_VERIFICATION_CALLBACK,
                     accept_any_server_cert);
    } else if (ca_only) {
      mysql_optionsv(_mysql, MARIADB_OPT_TLS_VERIFICATION_CALLBACK,
                     verify_ca_only);
    }
  }
#else
  const bool force_pqc = ssl_options.get_force_pqc();
  mysql_options(_mysql, MYSQL_OPT_FORCE_PQC, &force_pqc);

  const bool use_pqc_sign = ssl_options.get_use_pqc_sign();
  mysql_options(_mysql, MYSQL_OPT_USE_PQC_SIGN, &use_pqc_sign);
#endif

  return ssl_mode;
}

void Session_impl::close() {
  // This should be logged, for now commenting to
  // avoid having unneeded output on the script mode
  if (_prev_result) _prev_result.reset();

  if (_mysql) {
    DBUG_LOG("sql", get_thread_id() << ": DISCONNECT");
    mysql_close(_mysql);
    m_thread_id = 0;
    _mysql = nullptr;
  }
}

#ifndef MARIADB_BUILD
std::shared_ptr<IResult> Session_impl::query(
    const char *sql, size_t len, bool buffered,
    const std::vector<Query_attribute> &query_attributes) {
  return run_sql(sql, len, buffered, false, query_attributes);
}
#else
std::shared_ptr<IResult> Session_impl::query(const char *sql, size_t len,
                                             bool buffered) {
  return run_sql(sql, len, buffered, false);
}
#endif

std::shared_ptr<IResult> Session_impl::query_udf(std::string_view sql,
                                                 bool buffered) {
  return run_sql(sql.data(), sql.size(), buffered, true);
}

void Session_impl::execute(const char *sql, size_t len) {
  auto result = run_sql(sql, len, true, false);
}

std::shared_ptr<IResult> Session_impl::run_sql(
    const char *sql, size_t len, bool buffered, bool is_udf
#ifndef MARIADB_BUILD
    ,
    const std::vector<Query_attribute> &query_attributes
#endif
) {
#ifndef MARIADB_BUILD
  static uint64_t k_tracking_value = 1;
  static Classic_query_attribute k_tracking_attribute(k_tracking_value);
#endif

  if (_mysql == nullptr) throw std::runtime_error("Not connected");
  mysqlshdk::utils::Profile_timer timer;
  timer.stage_begin("run_sql");

  m_session_tracker_info.reset();

  if (_prev_result) {
    _prev_result.reset();
  } else {
    MYSQL_RES *unread_result = mysql_use_result(_mysql);
    mysql_free_result(unread_result);
  }

  // Discards any pending result
  while (mysql_next_result(_mysql) == 0) {
    MYSQL_RES *trailing_result = mysql_use_result(_mysql);
    mysql_free_result(trailing_result);
  }

  DBUG_EXECUTE_IF("sql_test_abort", {
    static int count = std::stoi(getenv("TEST_SQL_UNTIL_CRASH"));
    if (--count < 1) {
      fprintf(stderr, "%s SQL statements executed, will abort() now\n",
              getenv("TEST_SQL_UNTIL_CRASH"));
      abort();
    }
  });

  DBUG_EXECUTE_IF("sql_test_error", {
    static int filter_set = -1;
    static std::regex filter;
    if (filter_set < 0) {
      const char *pat = getenv("TEST_SQL_UNTIL_CRASH_IF");
      if (pat) {
        filter = std::regex(pat, std::regex_constants::icase |
                                     std::regex_constants::ECMAScript);
        filter_set = 1;
      } else {
        filter_set = 0;
      }
    }

    if (filter_set == 0 ||
        (filter_set > 0 && std::regex_match(sql, sql + len, filter))) {
      static int count = std::stoi(getenv("TEST_SQL_UNTIL_CRASH"));
      if (--count == 0) {
        fprintf(stderr, "%s SQL statements executed, will throw now\n",
                getenv("TEST_SQL_UNTIL_CRASH"));
        throw mysqlshdk::db::Error("Injected error when about to execute '" +
                                       std::string(sql, len) + "'",
                                   CR_UNKNOWN_ERROR);
      }
    }
  });

  auto log_sql_handler = shcore::current_log_sql();
  log_sql_handler->log(get_thread_id(), std::string_view{sql, len});

  DBUG_LOG("sqlall", get_thread_id() << ": QUERY: " << std::string(sql, len));

  FI_TRIGGER_TRAP(mysql, mysqlshdk::utils::FI::Trigger_options(
                             {{"sql", std::string(sql, len)},
                              {"uri", _connection_options.uri_endpoint()}}));

  auto process_error = [this](std::string_view sql_script) {
    auto err =
        Error(mysql_error(_mysql), mysql_errno(_mysql), mysql_sqlstate(_mysql));

    shcore::current_log_sql()->log(get_thread_id(), sql_script, err);

    if (DBUG_EVALUATE_IF("sqlall", 1, 0)) {
      DBUG_LOG("sql", get_thread_id() << ": ERROR: " << err.format());
    } else {
      DBUG_LOG("sql", get_thread_id() << ": ERROR: " << err.format()
                                      << "\n\twhile executing: "
                                      << std::string(sql_script));
    }

    return err;
  };

#ifndef MARIADB_BUILD
  // Attribute references need to be alive while the query is executed
  const char *attribute_names[K_MAX_QUERY_ATTRIBUTES];
  MYSQL_BIND attribute_values[K_MAX_QUERY_ATTRIBUTES];

  if (!query_attributes.empty() || !m_option_tracker_feature_id.empty()) {
    memset(attribute_values, 0, sizeof(attribute_values));

    size_t attribute_count = 0;

    // Only the first query attribute can be used to report option usage, so we
    // need to ensure the report options (if any) is sent first
    if (!m_option_tracker_feature_id.empty()) {
      attribute_names[attribute_count] = m_option_tracker_feature_id.data();
      const auto &value = &k_tracking_attribute;
      attribute_values[attribute_count].buffer_type = value->type;
      attribute_values[attribute_count].buffer = value->data_ptr;
      attribute_values[attribute_count].length = &value->size;
      attribute_values[attribute_count].is_null = &value->is_null;
      attribute_values[attribute_count].is_unsigned =
          (value->flags & UNSIGNED_FLAG) ? true : false;
      attribute_count++;
    }

    shcore::on_leave_scope reset_report_option(
        [this]() { m_option_tracker_feature_id.clear(); });

    for (const auto &att : query_attributes) {
      attribute_names[attribute_count] = att.name.data();
      const auto &value =
          dynamic_cast<Classic_query_attribute *>(att.value.get());

      attribute_values[attribute_count].buffer_type = value->type;
      attribute_values[attribute_count].buffer = value->data_ptr;
      attribute_values[attribute_count].length = &value->size;
      attribute_values[attribute_count].is_null = &value->is_null;
      attribute_values[attribute_count].is_unsigned =
          (value->flags & UNSIGNED_FLAG) ? true : false;
      attribute_count++;
    }

    mysql_bind_param(_mysql, attribute_count, attribute_values,
                     attribute_names);
  }
#endif  // !MARIADB_BUILD

  if (mysql_real_query(_mysql, sql, len) != 0) {
    throw process_error({sql, len});
  }

  // warning count can only be obtained after consuming the result data
  std::shared_ptr<Result> result(
      new Result(shared_from_this(), mysql_affected_rows(_mysql),
                 mysql_insert_id(_mysql), mysql_info(_mysql), buffered));

  check_session_track_system_variables();

  /*
  Because of the way UDFs are implemented in the server, they don't return
  errors the same way "regular" functions do. In short, they have two parts: an
  initialization part and a fecth data part, which means that we may only know
  if the UDF returned an error when we try and read the results returned.

  This also means that calling mysql_store_result (which executes both parts in
  sequence), is completly different than calling mysql_use_result (which only
  does the first part because the data must be read explicitly). Hence the code
  below:
   - if buffered (mysql_store_result) then the data was already read and so we
  only need to check for errors (like in a non UDF) if no result was returned
   - if not buffered (mysql_use_result), then we need to fetch the first row to
  check for errors (this row is read but kept in result to avoid being lost)
  */
  if (is_udf) {
    if (buffered && !result->has_resultset()) {
      throw process_error({sql, len});
    } else if (!buffered) {
      result->pre_fetch_row();  // this will throw in case of error
    }
  }

  timer.stage_end();
  result->set_execution_time(timer.total_seconds_elapsed());
  return std::static_pointer_cast<IResult>(result);
}

template <class T>
static void free_result(T *result) {
  mysql_free_result(result);
  result = NULL;
}

bool Session_impl::next_resultset() {
  if (_prev_result) _prev_result.reset();

  int rc = mysql_next_result(_mysql);

  if (rc > 0) {
    throw Error(mysql_error(_mysql), mysql_errno(_mysql),
                mysql_sqlstate(_mysql));
  }

  return rc == 0;
}

void Session_impl::prepare_fetch(Result *target) {
  MYSQL_RES *result;

  if (target->is_buffered())
    result = mysql_store_result(_mysql);
  else
    result = mysql_use_result(_mysql);

  if (result)
    _prev_result = std::shared_ptr<MYSQL_RES>(result, &free_result<MYSQL_RES>);

  if (_prev_result) {
    // We need to update the received result object with the information
    // for the next result set
    target->reset(_prev_result);
  } else {
    // Update the result object for stmts that don't return a result
    target->reset(nullptr);
  }
}

Session_impl::~Session_impl() { close(); }

std::vector<std::string> Session_impl::get_last_gtids() const {
  const char *data;
  size_t length;
  std::vector<std::string> gtids;

  if (mysql_session_track_get_first(_mysql, SESSION_TRACK_GTIDS, &data,
                                    &length) == 0) {
    gtids.emplace_back(data, length);

    while (mysql_session_track_get_next(_mysql, SESSION_TRACK_GTIDS, &data,
                                        &length) == 0) {
      gtids.emplace_back(std::string(data, length));
    }
  }

  return gtids;
}

namespace {
enum class Tracked_system_variable { UNINTERESTING, STATEMENT_ID, SQL_MODE };

Tracked_system_variable variable_by_name(const char *data, size_t length) {
  if (strncmp(data, "statement_id", length) == 0)
    return Tracked_system_variable::STATEMENT_ID;
  if (strncmp(data, "sql_mode", length) == 0)
    return Tracked_system_variable::SQL_MODE;
  return Tracked_system_variable::UNINTERESTING;
}
}  // namespace

void Session_impl::check_session_track_system_variables() const {
  // Must be called after results are fetched, statement_id only
  // comes in after that
  const char *data;
  size_t length;
  int found_variables = 0;

  if (mysql_session_track_get_first(_mysql, SESSION_TRACK_SYSTEM_VARIABLES,
                                    &data, &length) == 0) {
    Tracked_system_variable var = variable_by_name(data, length);

    while (mysql_session_track_get_next(_mysql, SESSION_TRACK_SYSTEM_VARIABLES,
                                        &data, &length) == 0) {
      if (var == Tracked_system_variable::STATEMENT_ID) {
        m_session_tracker_info.statement_id = std::string(data, length);
        found_variables++;
      } else if (var == Tracked_system_variable::SQL_MODE) {
        m_session_tracker_info.sql_mode = std::string(data, length);
        found_variables++;
      }
      if (found_variables == 2) break;
      if (mysql_session_track_get_next(_mysql, SESSION_TRACK_SYSTEM_VARIABLES,
                                       &data, &length) != 0)
        break;
      var = variable_by_name(data, length);
    }
  }
}

#ifndef MARIADB_BUILD
void Session_impl::set_option_tracker_feature_id(
    const std::string &feature_id) {
  m_option_tracker_feature_id =
      shcore::option_tracker::get_option_tracker_feature_id(feature_id);
}

void Session_impl::set_option_tracker_feature_id(
    shcore::option_tracker::Shell_feature feature_id) {
  m_option_tracker_feature_id =
      shcore::option_tracker::get_option_tracker_feature_id(feature_id);
}
#endif  // !MARIADB_BUILD

const std::optional<std::string> &Session_impl::get_last_statement_id() const {
  return m_session_tracker_info.statement_id;
}

const std::optional<std::string> &Session_impl::get_last_sql_mode() const {
  return m_session_tracker_info.sql_mode;
}

std::string Session::escape_string(std::string_view s) const {
  std::string res;
  res.resize(s.size() * 2 + 1);
#ifdef MARIADB_BUILD
  // libmariadb has no mysql_real_escape_string_quote();
  // mysql_real_escape_string escapes for the '\'' context and already honors
  // the server's NO_BACKSLASH_ESCAPES SQL mode.
  size_t l =
      mysql_real_escape_string(_impl->_mysql, &res[0], s.data(), s.size());
#else
  size_t l = mysql_real_escape_string_quote(_impl->_mysql, &res[0], s.data(),
                                            s.size(), '\'');
#endif
  res.resize(l);
  return res;
}

void Session_impl::setup_default_character_set() {
  // libmysqlclient 8.0 by default is using 'utf8mb4' character set for the new
  // connections, however when negotiating the connection details it sends the
  // collation name, not the character set name
  //
  // since we're linked against the 8.0 version of libmysqlclient, the collation
  // that corresponds to 'utf8mb4' is 'utf8mb4_0900_ai_ci', which is not known
  // to the 5.7 servers
  //
  // if server receives a collation it does not know, it falls back to the
  // compiled-in default, which in case of 5.7 server is 'latin1'
  if (get_server_version() < mysqlshdk::utils::Version(8, 0, 0)) {
    execute("SET NAMES 'utf8mb4';");
  }
}

MYSQL *Session_impl::release_connection() {
  return std::exchange(_mysql, nullptr);
}

void Session_impl::set_character_set(const std::string &charset_name) {
  if (!_mysql) throw std::runtime_error("Not connected");

  if (mysql_set_character_set(_mysql, charset_name.c_str())) {
    throw_on_connection_fail();
  }
}

std::function<std::shared_ptr<Session>()> g_session_factory;

std::function<std::shared_ptr<Session>()> Session::set_factory_function(
    std::function<std::shared_ptr<Session>()> factory) {
  auto old = g_session_factory;
  g_session_factory = factory;
  return old;
}

std::shared_ptr<Session> Session::create() {
  if (g_session_factory) return g_session_factory();
  return std::shared_ptr<Session>(new Session());
}

ServerVendor Session::get_server_vendor() { return _impl->get_server_vendor(); }

bool Session::check_in_transaction() {
  // An error reply carries no status flags; the OK reply of any statement
  // refreshes them. DO 0 touches no table, so it opens no transaction itself,
  // and unlike @@in_transaction (MariaDB only) it works on both vendors.
  if (get_last_error()) execute("DO 0");
  return in_transaction();
}

void Session::reject_local_infile() {
  _impl->set_reject_local_infile_callbacks();
}

std::string Session::track_system_variable(const std::string &variable) {
  if (get_server_version() < mysqlshdk::utils::Version(5, 7, 0))
    throw std::invalid_argument("Session tracker not supported by server");

  if (variable != "sql_mode")
    throw std::invalid_argument("Variable unsupported");

  const auto res = query("SELECT @@SESSION.session_track_system_variables");
  const auto row = res->fetch_one_or_throw();

  auto current_value = shcore::str_lower(row->get_string(0));

  if (shcore::has_session_track_system_variable(current_value, variable))
    return current_value;

  if (!current_value.empty()) current_value.append(",");
  current_value.append(variable);

  executef("SET SESSION session_track_system_variables = ?", current_value);

  return current_value;
}

bool Session::is_mysql_native_password() const {
  return _impl->m_is_mysql_native_password;
}

void Session::refresh_sql_mode_tracked() {
  if (_impl->m_session_tracker_info.sql_mode.has_value()) {
    set_sql_mode(*_impl->m_session_tracker_info.sql_mode);
  }
}

}  // namespace mysql
}  // namespace db
}  // namespace mysqlshdk
