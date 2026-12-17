/*
 * Copyright (c) 2017, 2026, Oracle and/or its affiliates.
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

#include "mysqlshdk/libs/db/connection_options.h"

#include <mysql.h>

#include <map>

#include "mysqlshdk/include/shellcore/shell_options.h"
#include "mysqlshdk/libs/db/uri_encoder.h"
#include "mysqlshdk/libs/db/uri_parser.h"
#include "mysqlshdk/libs/db/utils_connection.h"
#include "mysqlshdk/libs/utils/utils_general.h"
#include "mysqlshdk/libs/utils/utils_string.h"

using mysqlshdk::db::uri::Uri_encoder;
using mysqlshdk::utils::nullable_options::Set_mode;

namespace mysqlshdk {
namespace db {

namespace {
const std::set<std::string> uri_extra_options = {
    kAuthMethod,
    kServerPublicKeyPath,
#ifdef MARIADB_BUILD
    kEnableCleartextPlugin,
#endif
    kConnectTimeout,
    kNetReadTimeout,
    kNetWriteTimeout,
    kCompression,
    kLocalInfile,
    kInitCommand,
    kNetBufferLength,
    kMaxAllowedPacket,
    kMysqlPluginDir,
    kClientInteractive,
    kCanHandleExpiredPasswords,
    kGetServerPublicKey,
#ifndef MARIADB_BUILD
    kCompressionAlgorithms,
#ifdef _WIN32
    kKerberosClientAuthMode,
#endif
    kOciConfigFile,
    kOciAuthenticationClientConfigProfile,
    kOpenIdConnectAuthenticationClientTokenFile,
    kWebauthnClientPreservePrivacy,
    kWebauthnClientDeviceIndex,
#endif
};

#ifdef MARIADB_BUILD
// The client authentication plugins MySQL Shell bundles and MariaDB Connector/C
// does not have: naming one could only fail once connected, as "plugin could
// not be loaded".
void throw_if_mysql_only_auth_method(const std::string &method) {
  for (const char *mysql_only : {kAuthMethodKerberos, kAuthMethodLdapSasl,
                                 kAuthMethodOci, kAuthMethodOpenIdConnect}) {
    if (method == mysql_only) {
      throw std::invalid_argument(shcore::str_format(
          "The authentication method '%s' is a MySQL client plugin, which "
          "MariaDB Shell does not include.%s",
          method.c_str(),
          method == kAuthMethodKerberos
              ? " For Kerberos with MariaDB Server, use auth_gssapi_client."
              : ""));
    }
  }
}
#endif

int lexical_cast_timeout(const std::string &name, const std::string &value) {
  try {
    auto result = shcore::lexical_cast<int>(value);
    if (result < 0) throw std::exception();
    return result;
  } catch (...) {
    Connection_options::throw_invalid_timeout(name.c_str(), value);
  }
  throw std::runtime_error("lexical_cast_timeout invalid operation.");
}

bool lexical_cast_bool(const std::string &name, const std::string &value) {
  const auto lower_case_value = shcore::str_lower(value);
  if (lower_case_value == "true" || lower_case_value == "1") return true;
  if (lower_case_value == "false" || lower_case_value == "0") return false;

  throw std::invalid_argument(
      shcore::str_format("Invalid value '%s' for '%s'. Allowed "
                         "values: true, false, 1, 0.",
                         value.c_str(), name.c_str()));
}

}  // namespace

std::string to_string(Transport_type type) {
  switch (type) {
    case Transport_type::Tcp:
      return "TCP/IP";
    case Transport_type::Socket:
      return "Unix socket";
    case Transport_type::Pipe:
      return "Pipe";
  }
  return "Unknown";
}

Connection_options::Connection_options()
    : Connection_options(Comparison_mode::CASE_INSENSITIVE) {}

Connection_options::Connection_options(Comparison_mode mode)
    : IConnection("connection", mode),
      m_ssl_options(m_mode),
      m_ssh_options(m_mode),
      m_extra_options(m_mode),
      m_enable_connection_attributes(true),
      m_connection_attributes(m_mode) {
  for (auto o : {kSocket, kPipe})
    m_options.set(o, nullptr, Set_mode::CREATE_AND_UPDATE);
}

Connection_options::Connection_options(const std::string &uri,
                                       Comparison_mode mode)
    : Connection_options(mode) {
  try {
    uri::Uri_parser parser(mysqlshdk::db::uri::Type::DevApi);
    *this = parser.parse(uri, m_options.get_mode());

    // Here and not in set_default_data: the tunnel is created by the session
    // factories (connect_session and friends) BEFORE they connect, and
    // set_default_data does not run until the connect itself. Deriving the
    // endpoint any later would leave the SSH options empty at the moment
    // something asks whether there is a tunnel to open.
    apply_ssh_scheme_extension();
  } catch (const std::invalid_argument &error) {
    std::string msg = "Invalid URI: ";
    msg.append(error.what());
    throw std::invalid_argument(msg);
  }
}

void Connection_options::override_with(const Connection_options &options) {
  m_options.override_from(options.m_options, true);
  m_extra_options.override_from(options.m_extra_options, true);
  m_ssl_options.override_from(options.m_ssl_options, true);
  m_connection_attributes.override_from(options.m_connection_attributes, true);
  m_enable_connection_attributes = options.m_enable_connection_attributes;

  if (options.has_compression_level()) {
    clear_compression_level();
    set_compression_level(options.get_compression_level());
  }

  if (options.has_port()) {
    set_port(options.get_port());
  } else {
    // "default" port should also override old value
    clear_port();
  }

  m_default_transport_type = options.m_default_transport_type;
  m_transport_type = options.m_transport_type;
  m_reject_local_infile_requests = options.m_reject_local_infile_requests;

  // The tunnel of a `+ssh` URI, or its absence: dropping it here would turn a
  // tunnelled connection into a direct one to the database host.
  m_scheme_extension = options.m_scheme_extension;
  m_ssh_options = options.m_ssh_options;
  m_ssh_host_given = options.m_ssh_host_given;
#ifndef MARIADB_BUILD
  if (options.has_webauthn_client_preserve_privacy()) {
    m_webauthn_client_preserve_privacy =
        options.m_webauthn_client_preserve_privacy;
  }
  if (options.has_webauth_device_index()) {
    m_webauth_device_index = options.m_webauth_device_index;
  }
  if (options.has_register_factor()) {
    m_register_factor = options.m_register_factor;
  }
#endif

  for (int f = 0; f < k_max_auth_factors; f++) {
    const auto requirement = options.password_requirement(f);
    if (requirement != Password_requirement::kUnspecified) {
      set_needs_password(f, requirement == Password_requirement::kRequired);
    }
    if (options.has_mfa_password(f))
      set_mfa_password(f, options.get_mfa_password(f));
  }
}

void Connection_options::set_login_options_from(
    const Connection_options &options) {
  clear_user();
  if (options.has_user()) {
    set_user(options.get_user());
  }
  for (int f = 0; f < k_max_auth_factors; f++) {
    clear_mfa_password(f);
    if (options.has_mfa_password(f))
      set_mfa_password(f, options.get_mfa_password(f));
  }

  m_ssl_options.clear_ca();
  m_ssl_options.clear_capath();
  m_ssl_options.clear_cert();
  m_ssl_options.clear_cipher();
  m_ssl_options.clear_key();
  m_ssl_options.clear_crl();
  m_ssl_options.clear_crlpath();
  m_ssl_options.clear_tls_version();
#ifdef MARIADB_BUILD
  m_ssl_options.clear_fp();
  m_ssl_options.clear_fplist();
#endif
  m_ssl_options.clear_tls_ciphersuites();
#ifndef MARIADB_BUILD
  m_ssl_options.clear_tls_kex();
  m_ssl_options.clear_force_pqc();
  m_ssl_options.clear_use_pqc_sign();
#endif
  const Ssl_options &ssl = options.get_ssl_options();
  if (ssl.has_ca()) m_ssl_options.set_ca(ssl.get_ca());
  if (ssl.has_capath()) m_ssl_options.set_capath(ssl.get_capath());
  if (ssl.has_cert()) m_ssl_options.set_cert(ssl.get_cert());
  if (ssl.has_cipher()) m_ssl_options.set_cipher(ssl.get_cipher());
  if (ssl.has_key()) m_ssl_options.set_key(ssl.get_key());
  if (ssl.has_crl()) m_ssl_options.set_crl(ssl.get_crl());
  if (ssl.has_crlpath()) m_ssl_options.set_crlpath(ssl.get_crlpath());
  if (ssl.has_tls_version())
    m_ssl_options.set_tls_version(ssl.get_tls_version());
#ifdef MARIADB_BUILD
  if (ssl.has_fp()) m_ssl_options.set_fp(ssl.get_fp());
  if (ssl.has_fplist()) m_ssl_options.set_fplist(ssl.get_fplist());
#endif
  if (ssl.has_tls_ciphersuites())
    m_ssl_options.set_tls_ciphersuites(ssl.get_tls_ciphersuites());
#ifndef MARIADB_BUILD
  if (ssl.has_tls_kex()) m_ssl_options.set_tls_kex(ssl.get_tls_kex());
  if (ssl.has_force_pqc()) m_ssl_options.set_force_pqc(ssl.get_force_pqc());
  if (ssl.has_use_pqc_sign())
    m_ssl_options.set_use_pqc_sign(ssl.get_use_pqc_sign());
#endif

#ifndef MARIADB_BUILD
  if (options.is_auth_method(kAuthMethodOpenIdConnect)) {
    if (has(kAuthMethod)) {
      remove(kAuthMethod);
    }
    set(kAuthMethod, kAuthMethodOpenIdConnect);
    if (options.has(kOpenIdConnectAuthenticationClientTokenFile)) {
      if (has(kOpenIdConnectAuthenticationClientTokenFile)) {
        remove(kOpenIdConnectAuthenticationClientTokenFile);
      }
      set(kOpenIdConnectAuthenticationClientTokenFile,
          options.get(kOpenIdConnectAuthenticationClientTokenFile));
    }
  }
#endif
}

void Connection_options::set_ssl_options(const Ssl_options &options) {
  m_ssl_options = options;
}

void Connection_options::set_password(const std::string &password) {
  IConnection::set_password(password);
}

void Connection_options::set_mfa_password(int factor,
                                          const std::string &password) {
  switch (factor) {
    case 0:
      set_password(password);
      break;
    case 1:
      m_mfa_password_2 = password;
      break;
    case 2:
      m_mfa_password_3 = password;
      break;
    default:
      assert(!"invalid factor #");
      break;
  }
}

void Connection_options::set_needs_password(int factor, bool flag) {
  assert(factor >= 0 && factor < k_max_auth_factors);

  m_needs_password[factor] = flag;
}

const std::string &Connection_options::get_password() const {
  return get_value(kPassword);
}

const std::string &Connection_options::get_mfa_password(int factor) const {
  assert(has_mfa_password(factor));

  switch (factor) {
    case 0:
      return get_password();
    case 1:
      return *m_mfa_password_2;
    case 2:
      return *m_mfa_password_3;
    default:
      assert(0);
      throw std::logic_error("invalid factor #");
  }
}

bool Connection_options::has_mfa_password(int factor) const {
  switch (factor) {
    case 0:
      return has_password();
    case 1:
      return m_mfa_password_2.has_value();
    case 2:
      return m_mfa_password_3.has_value();
    default:
      assert(0);
      throw std::logic_error("invalid factor #");
  }
}

Password_requirement Connection_options::password_requirement(
    int factor) const {
  assert(factor >= 0 && factor < k_max_auth_factors);

  if (!m_needs_password[factor].has_value()) {
    return Password_requirement::kUnspecified;
  }

  return *m_needs_password[factor] ? Password_requirement::kRequired
                                   : Password_requirement::kNotRequired;
}

bool Connection_options::should_prompt_password(int factor) const {
  return (!has_mfa_password(factor) &&
          password_requirement(factor) == Password_requirement::kRequired) ||
         // prompt for password1 by default
         (factor == 0 &&
          password_requirement(0) == Password_requirement::kUnspecified &&
          !has_password());
}

void Connection_options::clear_password() { IConnection::clear_password(); }

void Connection_options::clear_mfa_password(int factor) {
  if (!has_mfa_password(factor)) return;

  switch (factor) {
    case 0:
      clear_password();
      break;
    case 1:
      shcore::clear_buffer(*m_mfa_password_2);
      m_mfa_password_2.reset();
      break;
    case 2:
      shcore::clear_buffer(*m_mfa_password_3);
      m_mfa_password_3.reset();
      break;
    default:
      assert(!"invalid factor #");
      break;
  }
}

void Connection_options::clear_needs_password(int factor) {
  assert(factor >= 0 && factor < k_max_auth_factors);

  m_needs_password[factor].reset();
}

void Connection_options::set_scheme(const std::string &scheme) {
  const auto plus = scheme.find('+');

  if (plus == std::string::npos) {
    IConnection::set_scheme(scheme);
    return;
  }

  // The base has to be valid before the extension is judged, so that
  // `nonsense+ssh` complains about the scheme rather than the extension.
  IConnection::set_scheme(scheme.substr(0, plus));
  set_scheme_extension(scheme.substr(plus + 1));
}

void Connection_options::set_classic_scheme() {
  if (has_scheme() &&
      (get_scheme() == kSchemeMariaDb || get_scheme() == kSchemeMySQL)) {
    return;
  }
#ifdef MARIADB_BUILD
  // MARIADB_SHELL_DEFAULT_SCHEME=mysql makes it mysql:// instead. Not
  // documented for users, who should give the scheme: it is how the test suite
  // runs its tests, which write URIs without one, against a MySQL server.
  const char *default_scheme =
      shcore::getenv_shell("MARIADB_SHELL_DEFAULT_SCHEME");
  set_scheme(default_scheme && std::string_view{default_scheme} == kSchemeMySQL
                 ? kSchemeMySQL
                 : kSchemeMariaDb);
#else
  set_scheme(kSchemeMySQL);
#endif
}

void Connection_options::set_scheme_extension(const std::string &extension) {
  if (extension != kSchemeExtensionSsh) {
    throw std::invalid_argument("Scheme extension [" + extension +
                                "] is not supported");
  }

  if (has_scheme() && get_scheme() == kSchemeMySQLx) {
    // The X protocol has no tunnelling path here, and silently ignoring the
    // extension would be the worst of the options.
    throw std::invalid_argument(
        "Scheme extension [" + extension + "] is not supported with the " +
        kSchemeMySQLx + " protocol");
  }

  m_scheme_extension = extension;
}

void Connection_options::apply_ssh_scheme_extension() {
  if (!has_scheme_extension_ssh()) return;

  // `mariadb+ssh://dba@host` with nothing else should SSH as whoever is
  // running the shell. It would otherwise default to getlogin(), which names
  // the login session rather than this process - see
  // Ssh_connection_options::set_default_user_from_euid.
  m_ssh_options.set_default_user_from_euid(true);

  // The authority of a `+ssh` URI is the DATABASE, always. What changes is how
  // it is reached:
  //
  //  * `ssh-host` given - the database is somewhere else on the far side, so
  //    the tunnel forwards to the authority host as the SSH SERVER resolves
  //    it. This is the bastion case.
  //
  //  * `ssh-host` left out - the database is ON the machine being reached over
  //    SSH, so the SSH endpoint IS the authority host and the forward target
  //    is loopback there. Forwarding to the authority host by name would be
  //    wrong: a server bound to 127.0.0.1, which is the whole reason for
  //    tunnelling, does not answer on its public interface.
  //
  // m_ssh_host_given rather than m_ssh_options.has_host(), because the first
  // branch fills that host in - without the flag a second call would take
  // itself for the bastion case and forward to the wrong place.
  if (!m_ssh_host_given && has_host()) {
    m_ssh_options.clear_host();
    m_ssh_options.set_host(get_host());
  }

  m_ssh_options.clear_remote_host();
  m_ssh_options.set_remote_host(m_ssh_host_given ? get_host() : "127.0.0.1");

  if (m_port.has_value()) {
    m_ssh_options.clear_remote_port();
    m_ssh_options.set_remote_port(*m_port);
  } else if (!m_ssh_options.has_remote_port()) {
    m_ssh_options.set_remote_port(k_default_mysql_port);
  }
}

/**
 * Routes one of the `ssh-*` URI options into the SSH connection options.
 *
 * Kept apart from Connection_options::set so that the guard below - the
 * options are only meaningful on a `+ssh` URI - lives in one place.
 */
void Connection_options::set_ssh_uri_option(const std::string &name,
                                            const std::string &value) {
  if (!has_scheme_extension_ssh()) {
    throw std::invalid_argument(
        "The connection option '" + name +
        "' requires an SSH tunnel. Use the '+ssh' scheme extension, as in "
        "'" + kSchemeMariaDb + "+" + kSchemeExtensionSsh + "://'.");
  }

  if (compare(name, kSshHost) == 0) {
    m_ssh_options.clear_host();
    m_ssh_options.set_host(value);
    m_ssh_host_given = true;
  } else if (compare(name, kSshUser) == 0) {
    m_ssh_options.clear_user();
    m_ssh_options.set_user(value);
  } else if (compare(name, kSshPort) == 0) {
    int port = 0;
    try {
      port = shcore::lexical_cast<int>(value);
    } catch (...) {
      throw std::invalid_argument("The value of '" + std::string(kSshPort) +
                                  "' must be an integer.");
    }
    if (port <= 0 || port > 65535) {
      throw std::invalid_argument(
          "The value of '" + std::string(kSshPort) +
          "' must be a port number between 1 and 65535.");
    }
    m_ssh_options.clear_port();
    m_ssh_options.set_port(port);
  } else if (compare(name, kSshConfigFile) == 0) {
    m_ssh_options.set_config_file(value);
  } else {
    m_ssh_options.set_key_file(value);
  }
}

void Connection_options::set_ssh_options(
    mysqlshdk::ssh::Ssh_connection_options &&options) {
  // A tunnel handed over whole names its own endpoint - this is the
  // dictionary form, where the SSH host is the jump host and the database is
  // wherever the authority says. That is the bastion shape, so the host has
  // to be written back out; see query_attributes.
  m_ssh_host_given = options.has_host();
  m_ssh_options = std::move(options);

  if (!m_ssh_options.has_data()) {
    return;
  }

  // set the remote host & port if already available

  if (has_host()) {
    m_ssh_options.set_remote_host(get_host());
  }

  int mysql_port = 0;

  if (m_port.has_value()) {
    mysql_port = *m_port;
  } else if (has_scheme()) {
    if (get_scheme() == kSchemeMariaDb || get_scheme() == kSchemeMySQL) {
      mysql_port = k_default_mysql_port;
    } else if (get_scheme() == kSchemeMySQLx) {
      mysql_port = k_default_mysql_x_port;
    }
  }

  if (mysql_port) {
    m_ssh_options.clear_remote_port();
    m_ssh_options.set_remote_port(mysql_port);
  }
}

bool Connection_options::has_data() const {
  return IConnection::has_data() || has_mfa_password(1) ||
         has_mfa_password(2) || has_port() || has_value(kSocket) ||
         m_ssh_options.has_data() || m_ssl_options.has_data();
}

void Connection_options::_set_fixed(const std::string &key,
                                    const std::string &val) {
  m_options.set(key, val, Set_mode::CREATE_AND_UPDATE);
}

void Connection_options::set_pipe(const std::string &pipe) {
  if (m_options.has_value(kScheme) && get_value(kScheme) != "mysql") {
    throw std::invalid_argument{"Pipe can only be used with Classic session"};
  }

  m_options.set(kSocket, pipe, Set_mode::CREATE_AND_UPDATE);
  m_options.set(kPipe, pipe, Set_mode::CREATE_AND_UPDATE);
  m_default_transport_type = Transport_type::Pipe;
}

#ifndef MARIADB_BUILD
void Connection_options::check_compression_conflicts() {
  if (has_compression_algorithms() &&
      get_compression_algorithms() == "uncompressed" && has_compression() &&
      get_compression() == kCompressionRequired)
    throw std::invalid_argument(
        "Conflicting connection options: compression=REQUIRED, "
        "compression-algorithms=uncompressed.");
}

#endif
void Connection_options::set_compression(const std::string &compression) {
  if (has_compression())
    throw std::invalid_argument(std::string("Redefinition of '") +
                                kCompression + "' option");

  auto c = shcore::str_upper(shcore::str_strip(compression));
  if (c == "1" || c == "TRUE" || c == kCompressionRequired)
    m_extra_options.set(mysqlshdk::db::kCompression, kCompressionRequired);
  else if (c == "0" || c == "FALSE" || c == kCompressionDisabled)
    m_extra_options.set(mysqlshdk::db::kCompression, kCompressionDisabled);
  else if (c == kCompressionPreferred)
    m_extra_options.set(mysqlshdk::db::kCompression, kCompressionPreferred);
  else
    throw std::invalid_argument(
        "Invalid value '" + compression + "' for '" + kCompression +
        "'. Allowed values: '" + kCompressionRequired + "', '" +
        kCompressionPreferred + "', '" + kCompressionDisabled +
        "', 'True', 'False', '1', and '0'.");

#ifndef MARIADB_BUILD
  check_compression_conflicts();
#endif
}

#ifndef MARIADB_BUILD
void Connection_options::set_compression_algorithms(
    const std::string &compression_algorithms) {
  auto ca = shcore::str_lower(compression_algorithms);
  m_extra_options.set(kCompressionAlgorithms, ca);
  check_compression_conflicts();
}
#endif

void Connection_options::set_socket(const std::string &socket) {
  m_options.set(kSocket, socket, Set_mode::CREATE_AND_UPDATE);
  m_default_transport_type = Transport_type::Socket;
}

void Connection_options::set_host(const std::string &host) {
  m_options.set(kHost, host, Set_mode::CREATE_AND_UPDATE);

#ifdef _WIN32
  if (host == ".") {
    // host is set to ".", libmysql will force a pipe connection, we do the same
    m_transport_type = Transport_type::Pipe;
  } else {
    m_transport_type = Transport_type::Tcp;
  }
#else
  if (host == "localhost") {
    // transport type depends on other options
    m_transport_type.reset();
  } else {
    // non-localhost forces TCP
    m_transport_type = Transport_type::Tcp;
  }
#endif  // _WIN32

  if (m_ssh_options.has_data()) {
    m_ssh_options.clear_remote_host();
    m_ssh_options.set_remote_host(host);
  }
}

void Connection_options::set_port(int port) {
  m_port = port;
  m_default_transport_type = Transport_type::Tcp;

  if (m_ssh_options.has_data()) {
    m_ssh_options.clear_remote_port();
    m_ssh_options.set_remote_port(port);
  }
}

bool Connection_options::is_extra_option(const std::string &option) {
  return std::find_if(uri_extra_options.begin(), uri_extra_options.end(),
                      [this, &option](
                          const decltype(uri_extra_options)::value_type &item) {
                        return m_options.compare(option, item) == 0;
                      }) != uri_extra_options.end();
}

void Connection_options::set(const std::string &name,
                             const std::string &value) {
  using namespace std::string_literals;
  if (compare(name, db::kScheme) == 0) {
    set_scheme(value);
  } else if (compare(name, db::kUser) == 0) {
    set_user(value);
  } else if (compare(name, db::kPassword) == 0) {
    set_password(value);
  } else if (compare(name, db::kHost) == 0) {
    set_host(value);
  } else if (compare(name, db::kPath) == 0) {
    set_path(value);
  } else if (compare(name, db::kSocket) == 0) {
    set_socket(value);
  } else if (compare(name, db::kPipe) == 0) {
    set_pipe(value);
  } else if (compare(name, db::kSchema) == 0) {
    set_schema(value);
  } else if (m_ssl_options.has(name)) {
    m_ssl_options.set(name, value);
  } else if (name == kCompression) {
    set_compression(value);
#ifndef MARIADB_BUILD
  } else if (name == kCompressionAlgorithms) {
    set_compression_algorithms(value);
#endif
  } else if (compare(name, db::kConnectTimeout) == 0) {
    set_connect_timeout(lexical_cast_timeout(db::kConnectTimeout, value));
  } else if (compare(name, db::kNetReadTimeout) == 0) {
    set_net_read_timeout(lexical_cast_timeout(db::kNetReadTimeout, value));
  } else if (compare(name, db::kNetWriteTimeout) == 0) {
    set_net_write_timeout(lexical_cast_timeout(db::kNetWriteTimeout, value));
  }
#ifndef MARIADB_BUILD
  else if (compare(name, kWebauthnClientPreservePrivacy) == 0) {
    set_webauthn_client_preserve_privacy(lexical_cast_bool(name, value));
  } else if (compare(name, kWebauthnClientDeviceIndex) == 0) {
    try {
      set_webauth_device_index(shcore::lexical_cast<int>(value));
    } catch (...) {
      throw std::invalid_argument(
          "The value of '"s + kWebauthnClientDeviceIndex +
          "' must be an integer equal to or greater than 0."s);
    }
  } else if (compare(name, kRegisterFactor) == 0) {
    set_register_factor(value);
  }
#ifdef _WIN32
  else if (name == kKerberosClientAuthMode) {
    set_kerberos_auth_mode(value);
  }
#endif
#endif  // MARIADB_BUILD
  else if (ssh_uri_query_attributes.count(shcore::str_lower(name)) > 0) {
    set_ssh_uri_option(shcore::str_lower(name), value);
  } else if (ssh_uri_connection_attributes.count(shcore::str_lower(name)) >
             0) {
    // A real SSH option, but one a URI may not carry - the two passwords, and
    // the nested `ssh` URI which the dictionary form uses instead.
    throw std::invalid_argument("The connection option '" + name +
                                "' cannot be set in a URI.");
  } else if (is_extra_option(name)) {
    if (compare(name, kGetServerPublicKey) == 0 ||
#ifdef MARIADB_BUILD
        compare(name, kEnableCleartextPlugin) == 0 ||
#endif
        compare(name, kClientInteractive) == 0 ||
        compare(name, kCanHandleExpiredPasswords) == 0 ||
        compare(name, kLocalInfile) == 0) {
      lexical_cast_bool(name, value);
    }
#ifdef MARIADB_BUILD
    if (compare(name, kAuthMethod) == 0) throw_if_mysql_only_auth_method(value);
    // With libmysqlclient, false means "never ask the server for its key".
    // Connector/C has no such setting and asks whenever it has no key file, so
    // say that rather than let the option look honoured.
    if (compare(name, kGetServerPublicKey) == 0 &&
        !lexical_cast_bool(name, value))
      m_warnings.push_back(
          "get-server-public-key=false has no effect on this build: without "
          "a server-public-key-path, the server's public key is always "
          "requested from the server.");
#else
    if (name == kOpenIdConnectAuthenticationClientTokenFile &&
        !has_value(kAuthMethod)) {
      set(kAuthMethod, kAuthMethodOpenIdConnect);
    }
#endif
    m_extra_options.set(name, value, Set_mode::CREATE);
  } else if (name == kConnectionAttributes) {
    // When connection-attributes has assigned a single value, it must
    // be a boolean. We do NOT do anything with it: in DevAPI standard
    // it should avoid ANY connection attribute to be sent, however
    // on the shell this behavior is not present, see WL12446 NOTES on FR10
    // for more details
    if (!value.empty()) {
      try {
        if (!lexical_cast_bool(name, value)) {
          m_enable_connection_attributes = false;
        }
      } catch (const std::invalid_argument &) {
        throw std::invalid_argument(
            "The value of 'connection-attributes' must be either a boolean "
            "or a list of key-value pairs.");
      }
    }
  }
  else if (name == kCompressionLevel) {
    try {
      set_compression_level(shcore::lexical_cast<int>(value));
    } catch (...) {
      throw std::invalid_argument("The value of '"s + kCompressionLevel +
                                  "' must be an integer."s);
    }
  }
  else {
    throw std::invalid_argument("Invalid connection option '" + name + "'.");
  }
}

void Connection_options::set(const std::string &name, int value) {
  if (name == db::kPort) {
    set_port(value);
  } else if (name == db::kCompressionLevel) {
    set_compression_level(value);
  } else if (name == kConnectTimeout) {
    if (value < 0)
      throw_invalid_timeout(kConnectTimeout, std::to_string(value));
    set_connect_timeout(value);
  } else if (name == kNetReadTimeout) {
    if (value < 0)
      throw_invalid_timeout(kNetReadTimeout, std::to_string(value));
    set_net_read_timeout(value);
  } else if (name == kNetWriteTimeout) {
    if (value < 0)
      throw_invalid_timeout(kNetWriteTimeout, std::to_string(value));
    set_net_write_timeout(value);
  } else {
    throw std::invalid_argument("Invalid connection option '" + name + "'.");
  }
}

void Connection_options::set_unchecked(const std::string &name,
                                       const char *value) {
  if (name == kConnectTimeout) {
    set_connect_timeout(shcore::lexical_cast<int>(value));
  } else if (name == kNetReadTimeout) {
    set_net_read_timeout(shcore::lexical_cast<int>(value));
  } else if (name == kNetWriteTimeout) {
    set_net_write_timeout(shcore::lexical_cast<int>(value));
  } else {
    m_extra_options.set(name, value);
  }
}

void Connection_options::set(const std::string &name,
                             const std::vector<std::string> &values) {
  if (name == kConnectionAttributes) {
    set_connection_attributes(values);
  } else if (shcore::str_caseeq(name, kSslTlsVersions)) {
    m_ssl_options.set_tls_version(
        shcore::str_join(values.begin(), values.end(), ","));
  } else if (shcore::str_caseeq(name, kSslTlsCiphersuites)) {
    m_ssl_options.set_tls_ciphersuites(
        shcore::str_join(values.begin(), values.end(), ":"));
  } else if (m_options.has(name) || m_ssl_options.has(name) ||
             is_extra_option(name)) {
    // All the connection parameters accept only 1 value
    throw std::invalid_argument("The connection option '" + name +
                                "' requires exactly one value.");
  } else {
    throw std::invalid_argument("Invalid connection option '" + name + "'.");
  }
}

bool Connection_options::has(const std::string &name) const {
  if (name == db::kConnectTimeout) return has_connect_timeout();
  if (name == db::kNetReadTimeout) return has_net_read_timeout();
  if (name == db::kNetWriteTimeout) return has_net_write_timeout();
  if (name == db::kCompressionLevel) return has_compression_level();
#ifndef MARIADB_BUILD
  if (name == db::kWebauthnClientDeviceIndex) return has_webauth_device_index();
  if (name == db::kWebauthnClientPreservePrivacy)
    return has_webauthn_client_preserve_privacy();
  if (name == db::kRegisterFactor) return has_register_factor();
#endif

  return m_options.has(name) || m_ssl_options.has(name) ||
         m_extra_options.has(name) || m_options.compare(name, kPort) == 0;
}

bool Connection_options::has_value(const std::string &name) const {
  if (m_options.compare(name, kSocket) == 0)
    return uses_local_transport() && has_socket();
  else if (m_options.compare(name, kPipe) == 0)
    return uses_local_transport() && has_pipe();
  else if (m_options.compare(name, kConnectTimeout) == 0)
    return has_connect_timeout();
  else if (m_options.compare(name, kNetReadTimeout) == 0)
    return has_net_read_timeout();
  else if (m_options.compare(name, kNetWriteTimeout) == 0)
    return has_net_write_timeout();
#ifndef MARIADB_BUILD
  else if (m_options.compare(name, kWebauthnClientPreservePrivacy) == 0)
    return has_webauthn_client_preserve_privacy();
  else if (m_options.compare(name, kRegisterFactor) == 0)
    return has_register_factor();
#endif
  else if (m_options.has(name))
    return m_options.has_value(name);
  else if (m_ssl_options.has(name))
    return m_ssl_options.has_value(name);
  else if (m_options.compare(name, kPort) == 0)
    return m_port.has_value();
  else if (m_extra_options.has(name))
    return m_extra_options.has_value(name);

  return false;
}

std::vector<std::pair<std::string, std::optional<std::string>>>
Connection_options::query_attributes() const {
  std::vector<std::pair<std::string, std::optional<std::string>>> attributes;

  // From SSL options, only the options with value are considered
  for (const auto &ssl_option : m_ssl_options) {
    if (ssl_option.second.has_value()) {
      attributes.push_back(ssl_option);
    }
  }

  // From the extra options, only the predefined list of attributes is
  // considered, with or without value
  for (const auto &option : m_extra_options) {
    if (uri_connection_attributes.find(option.first) !=
            uri_connection_attributes.end() ||
        uri_extra_options.find(option.first) != uri_extra_options.end()) {
      attributes.push_back(option);
    }
  }

#ifndef MARIADB_BUILD
  if (has_webauthn_client_preserve_privacy()) {
    attributes.push_back(
        {kWebauthnClientPreservePrivacy,
         get_webauthn_client_preserve_privacy() ? "true" : "false"});
  }

  if (has_webauth_device_index()) {
    attributes.push_back({kWebauthnClientDeviceIndex,
                          std::to_string(get_webauth_device_index())});
  }

  if (has_register_factor()) {
    attributes.push_back({kRegisterFactor, get_register_factor()});
  }
#endif

  if (has_connect_timeout()) {
    attributes.push_back(
        {kConnectTimeout, std::to_string(get_connect_timeout())});
  }
  if (has_net_read_timeout()) {
    attributes.push_back(
        {kNetReadTimeout, std::to_string(get_net_read_timeout())});
  }
  if (has_net_write_timeout()) {
    attributes.push_back(
        {kNetWriteTimeout, std::to_string(get_net_write_timeout())});
  }
  if (has_compression_level()) {
    attributes.push_back(
        {kCompressionLevel, std::to_string(get_compression_level())});
  }

  // The SSH options a `+ssh` URI carries. Without this the extension would
  // survive a round trip but its settings would not, which is the trap the
  // old behaviour set: `ssh` was accepted in a dictionary and then silently
  // dropped by as_uri(). Only ever the ones a URI may carry - the two
  // passwords are not among them, see ssh_uri_query_attributes.
  if (has_scheme_extension_ssh()) {
    // Written out only when it was NAMED. Defaulted, it is the authority host
    // already, and emitting it would turn the "database on the SSH machine"
    // form into the bastion form on a round trip - a different forwarding
    // target. Keyed on the flag rather than on a comparison with the
    // authority, so that naming an ssh-host that happens to equal it survives.
    if (m_ssh_host_given && m_ssh_options.has_host()) {
      attributes.push_back({kSshHost, m_ssh_options.get_host()});
    }
    if (m_ssh_options.has_user()) {
      attributes.push_back({kSshUser, m_ssh_options.get_user()});
    }
    if (m_ssh_options.has_port()) {
      attributes.push_back({kSshPort, std::to_string(m_ssh_options.get_port())});
    }
    if (m_ssh_options.has_config_file()) {
      attributes.push_back({kSshConfigFile, m_ssh_options.get_config_file()});
    }
    if (m_ssh_options.has_key_file()) {
      attributes.push_back({kSshIdentityFile, m_ssh_options.get_key_file()});
    }
  }

  return attributes;
}

bool Connection_options::has_ssh_options() const {
  return m_ssh_options.has_data();
}

int Connection_options::get_port() const {
  if (!m_port.has_value()) {
    throw std::invalid_argument(
        shcore::str_format("The connection option '%s' has no value.", kPort));
  }

  return *m_port;
}

/**
 * This function is used to determine the port to be used to create the MySQL
 * connection, i.e if through SSH tunnels returns the tunnel local port,
 * otherwise the configured port in the connection data.
 */
int Connection_options::get_target_port() const {
  int port = 0;
  if (m_ssh_options.has_data()) {
    port = m_ssh_options.get_local_port();
  } else if (has_port()) {
    port = get_port();
  }
  return port;
}

void Connection_options::set_transport_type(Transport_type type) {
  m_transport_type = type;
}

Transport_type Connection_options::get_transport_type() const {
  if (!m_transport_type.has_value())
    throw std::invalid_argument("Transport Type is undefined.");

  return *m_transport_type;
}

int64_t Connection_options::get_compression_level() const {
  if (!m_compress_level.has_value())
    throw std::invalid_argument("Compression level is undefined.");
  return *m_compress_level;
}

const std::string &Connection_options::get(const std::string &name) const {
  if (m_ssl_options.has(name)) return m_ssl_options.get_value(name);
  if (m_extra_options.has(name)) return m_extra_options.get_value(name);
  if (m_options.compare(name, kSocket) == 0) return get_socket();
  if (m_options.compare(name, kPipe) == 0) return get_pipe();
#ifndef MARIADB_BUILD
  if (m_options.compare(name, kWebauthnClientPreservePrivacy) == 0) {
    static const std::string k_true{"true"};
    static const std::string k_false{"false"};
    return get_webauthn_client_preserve_privacy() ? k_true : k_false;
  }
#endif

  return get_value(name);
}

int Connection_options::get_numeric(const std::string &name) const {
  if (name == db::kPort) return get_port();
  if (name == db::kConnectTimeout) return get_connect_timeout();
  if (name == db::kNetReadTimeout) return get_net_read_timeout();
  if (name == db::kNetWriteTimeout) return get_net_write_timeout();
  if (name == db::kCompressionLevel) return get_compression_level();
#ifndef MARIADB_BUILD
  if (name == db::kWebauthnClientDeviceIndex) return get_webauth_device_index();
#endif

  throw std::invalid_argument(
      shcore::str_format("Invalid URI property: %s", name.c_str()));
}

void Connection_options::clear_transport_type() { m_transport_type.reset(); }

void Connection_options::clear_host() { clear_value(kHost); }

void Connection_options::clear_port() { m_port.reset(); }

void Connection_options::clear_socket() { clear_value(kSocket); }

void Connection_options::clear_pipe() {
  clear_value(kSocket);
  clear_value(kPipe);
}

void Connection_options::remove(const std::string &name) {
#ifndef MARIADB_BUILD
  if (m_options.compare(name, kWebauthnClientDeviceIndex) == 0) {
    m_webauth_device_index.reset();
    return;
  }
  if (m_options.compare(name, kWebauthnClientPreservePrivacy) == 0) {
    m_webauthn_client_preserve_privacy.reset();
    return;
  }
  if (m_options.compare(name, kRegisterFactor) == 0) {
    m_register_factor.reset();
    return;
  }
#endif

  // Can't delete fixed values
  if (m_options.has(name))
    throw std::invalid_argument(
        "Unable to delete Connection option, use "
        "clear instead!!");

  if (m_ssl_options.has(name))
    throw std::invalid_argument(
        "Unable to delete SSL Connection option, use "
        "clear instead!!");

  m_extra_options.remove(name);
}

bool Connection_options::operator==(const Connection_options &other) const {
  return m_options == other.m_options && m_ssl_options == other.m_ssl_options &&
         m_extra_options == other.m_extra_options &&
         m_enable_connection_attributes ==
             other.m_enable_connection_attributes &&
         m_connection_attributes == other.m_connection_attributes &&
         m_port == other.m_port && m_transport_type == other.m_transport_type &&
#ifndef MARIADB_BUILD
         m_webauth_device_index == other.m_webauth_device_index &&
         m_webauthn_client_preserve_privacy ==
             other.m_webauthn_client_preserve_privacy &&
         m_register_factor == other.m_register_factor &&
#endif
         m_reject_local_infile_requests == other.m_reject_local_infile_requests;
}

bool Connection_options::operator!=(const Connection_options &other) const {
  return !(*this == other);
}

mysqlsh::SessionType Connection_options::get_session_type() const {
  if (!has_scheme()) return mysqlsh::SessionType::Auto;

  const auto &scheme = get_scheme();
#ifdef HAVE_X_PROTOCOL
  if (scheme == kSchemeMySQLx) return mysqlsh::SessionType::X;
#endif
  // `mysql` is a synonym of `mariadb`: both name the classic client-server
  // protocol, so a URI written for either shell means the same thing.
  if (scheme == kSchemeMariaDb || scheme == kSchemeMySQL)
    return mysqlsh::SessionType::Classic;

  throw std::invalid_argument("Unknown MariaDB URI type " + scheme);
}

void Connection_options::set_default_data() {
  // Default values
#ifdef MARIADB_BUILD
  if (!has_user()) {
    set_user(shcore::get_system_user());
  }
#else
  if (!has_user() && !is_auth_method(mysqlshdk::db::kAuthMethodKerberos)) {
    // The system user is not used with kerberos to trigger the client lib
    // functionality of using cashed TGT
    set_user(shcore::get_system_user());
  }
#endif

  const auto local_transport = uses_local_transport();

  if (!has_host() && !local_transport) {
    set_host("localhost");
  }

  if (!has_transport_type()) {
    m_transport_type = local_transport ? k_default_local_transport_type
                                       : mysqlshdk::db::Transport_type::Tcp;
  }

#ifdef _WIN32
  if (mysqlshdk::db::Transport_type::Pipe == m_transport_type) {
    if (!has_pipe()) {
#ifdef MARIADB_BUILD
      // MariaDB's Connector/C only initializes the mysql_unix_port global
      // during connect (it is NULL beforehand), and that global is not linked
      // into every target that pulls db.lib (e.g. the secret-store link test),
      // causing an unresolved external. Use the compile-time default pipe name.
      set_pipe(MARIADB_NAMEDPIPE);
#else
      set_pipe(mysql_unix_port);
#endif
    }

    if (!has_scheme()) {
      set_scheme(kSchemeMariaDb);
    }
  }
#endif  // _WIN32

  if (m_ssh_options.has_data()) {
    m_ssh_options.set_default_data();
  }
}

void Connection_options::throw_invalid_timeout(const char *name,
                                               const std::string &value) {
  throw std::invalid_argument(
      shcore::str_format("Invalid value '%s' for '%s'. The "
                         "timeout value must be a positive integer "
                         "(including 0).",
                         value.c_str(), name));
}

bool Connection_options::is_auth_method(const std::string &method_id) const {
  bool ret_val = false;

  if (has_value(mysqlshdk::db::kAuthMethod)) {
    auto auth_method = get(mysqlshdk::db::kAuthMethod);
#ifndef MARIADB_BUILD
    if (method_id == mysqlshdk::db::kAuthMethodKerberos) {
      ret_val = auth_method == mysqlshdk::db::kAuthMethodKerberos ||
                auth_method == mysqlshdk::db::kAuthMethodLdapSasl;
    } else {
      ret_val = auth_method == method_id;
    }
#else
    ret_val = auth_method == method_id;
#endif
  }

  return ret_val;
}

#ifndef MARIADB_BUILD
bool Connection_options::has_oci_config_file() const {
  return has_value(mysqlshdk::db::kOciConfigFile);
}

void Connection_options::set_oci_config_file(const std::string &path) {
  set(mysqlshdk::db::kOciConfigFile, path);
}

std::string Connection_options::get_oci_config_file() const {
  return m_extra_options.get_value(mysqlshdk::db::kOciConfigFile);
}

bool Connection_options::has_oci_client_config_profile() const {
  return has_value(mysqlshdk::db::kOciAuthenticationClientConfigProfile);
}

void Connection_options::set_oci_client_config_profile(
    const std::string &path) {
  set(mysqlshdk::db::kOciAuthenticationClientConfigProfile, path);
}

std::string Connection_options::get_oci_client_config_profile() const {
  return m_extra_options.get_value(
      mysqlshdk::db::kOciAuthenticationClientConfigProfile);
}

#ifdef _WIN32
bool Connection_options::has_kerberos_auth_mode() const {
  return has_value(mysqlshdk::db::kKerberosClientAuthMode);
}

void Connection_options::set_kerberos_auth_mode(const std::string &mode) {
  std::string uppermode = shcore::str_upper(mode);
  if (uppermode != mysqlshdk::db::kKerberosAuthModeSSPI &&
      uppermode != mysqlshdk::db::kKerberosAuthModeGSSAPI) {
    throw std::invalid_argument(shcore::str_format(
        "Invalid value: %s. Allowed values: SSPI, GSSAPI.", mode.c_str()));
  }

  m_extra_options.set(mysqlshdk::db::kKerberosClientAuthMode, uppermode,
                      Set_mode::CREATE_AND_UPDATE);
}

std::string Connection_options::get_kerberos_auth_mode() const {
  if (has_kerberos_auth_mode()) {
    auto result =
        m_extra_options.get_value(mysqlshdk::db::kKerberosClientAuthMode);
    if (result == mysqlshdk::db::kKerberosAuthModeSSPI ||
        result == mysqlshdk::db::kKerberosAuthModeGSSAPI)
      return result;
  }
  return mysqlshdk::db::kKerberosAuthModeSSPI;
}
#endif  // _WIN32
#endif  // MARIADB_BUILD

bool Connection_options::has_connect_timeout() const {
  return m_connect_timeout.has_value();
}

void Connection_options::set_connect_timeout(int value) {
  m_connect_timeout = value;
}

int Connection_options::get_connect_timeout() const {
  return m_connect_timeout.value();
}

void Connection_options::clear_connect_timeout() { m_connect_timeout.reset(); }

bool Connection_options::has_net_read_timeout() const {
  return m_net_read_timeout.has_value();
}

void Connection_options::set_net_read_timeout(int value) {
  m_net_read_timeout = value;
}

int Connection_options::get_net_read_timeout() const {
  return m_net_read_timeout.value();
}

void Connection_options::clear_net_read_timeout() {
  m_net_read_timeout.reset();
}

bool Connection_options::has_net_write_timeout() const {
  return m_net_write_timeout.has_value();
}

void Connection_options::set_net_write_timeout(int value) {
  m_net_write_timeout = value;
}

int Connection_options::get_net_write_timeout() const {
  return m_net_write_timeout.value();
}

void Connection_options::clear_net_write_timeout() {
  m_net_write_timeout.reset();
}

bool Connection_options::is_enabled(const std::string &option) const {
  if (has(option)) {
    auto value = shcore::str_upper(m_extra_options.get_value(option));
    return value == "1" || value == "TRUE";
  }

  return false;
}

bool Connection_options::can_handle_expired_passwords() const {
  return is_enabled(kCanHandleExpiredPasswords);
}

void Connection_options::set_interactive(bool value) {
  m_interactive = value;
  if (!m_interactive && has(kClientInteractive)) {
    remove(kClientInteractive);
  }
}

bool Connection_options::is_interactive() const {
  return m_interactive || is_enabled(kClientInteractive);
}

#ifndef MARIADB_BUILD
bool Connection_options::has_webauth_device_index() const {
  return m_webauth_device_index.has_value();
}

void Connection_options::set_webauth_device_index(int index) {
  if (index < 0) {
    throw std::invalid_argument(std::string("The value of '") +
                                kWebauthnClientDeviceIndex +
                                "' must be an integer equal to or greater "
                                "than 0.");
  }
  m_webauth_device_index = index;
}

int Connection_options::get_webauth_device_index() const {
  assert(has_webauth_device_index());
  return *m_webauth_device_index;
}

bool Connection_options::has_webauthn_client_preserve_privacy() const {
  return m_webauthn_client_preserve_privacy.has_value();
}

void Connection_options::set_webauthn_client_preserve_privacy(bool value) {
  m_webauthn_client_preserve_privacy = value;
}

bool Connection_options::get_webauthn_client_preserve_privacy() const {
  assert(has_webauthn_client_preserve_privacy());
  return *m_webauthn_client_preserve_privacy;
}

bool Connection_options::has_register_factor() const {
  return m_register_factor.has_value();
}

void Connection_options::set_register_factor(const std::string &factor) {
  m_register_factor = factor;
}

const std::string &Connection_options::get_register_factor() const {
  assert(has_register_factor());
  return *m_register_factor;
}
#endif

void Connection_options::set_connection_attribute(const std::string &attribute,
                                                  const std::string &value) {
  std::string error;

  if (attribute.empty()) {
    error =
        "Invalid attribute on 'connection-attributes', empty name is not "
        "allowed.";
  } else if (attribute[0] == '_') {
    error = "Key names in 'connection-attributes' cannot start with '_'";
  } else if (m_connection_attributes.has(attribute)) {
    error =
        "Duplicate key '" + attribute + "' used in 'connection-attributes'.";
  }

  if (error.empty())
    m_connection_attributes.set(attribute, value);
  else
    throw std::invalid_argument(error);
}

void Connection_options::set_connection_attributes(
    const std::vector<std::string> &attributes) {
  // Enables the connection attributes
  m_enable_connection_attributes = true;

  for (const auto &pair : attributes) {
    if (!pair.empty()) {
      auto tokens = shcore::split_string(pair, "=");
      size_t len = tokens.size();

      std::string attribute, value;
      switch (len) {
        case 2:
          attribute = tokens[0];
          value = tokens[1];
          break;
        case 1:
          attribute = tokens[0];
          break;
        default:
          throw std::invalid_argument(
              "The value of 'connection-attributes' must be "
              "either a boolean or a list of key=value pairs.");
      }
      set_connection_attribute(attribute, value);
    }
  }
}

bool Connection_options::uses_local_transport() const {
  if (m_transport_type.has_value())
    return *m_transport_type != Transport_type::Tcp;

  if (m_default_transport_type.has_value()) {
    return *m_default_transport_type != Transport_type::Tcp;
  }

#ifdef _WIN32
  // Windows always uses TCP by default
  return false;
#else
  if (!has_scheme() || get_scheme() == kSchemeMySQLx) {
    // xproto connections connect via TCP by default
    return false;
  } else {
    // classic connections connect via socket by default
    return true;
  }
#endif
}

int64_t default_connect_timeout() {
  // some tests execute SQL before options are available, in that case use the
  // default value
  const auto options = mysqlsh::current_shell_options(true);
  const auto &storage =
      options ? options->get() : mysqlsh::Shell_options::Storage();
  return storage.connect_timeout * 1000;
}

std::string default_mysql_plugins_dir() {
  // some tests execute SQL before options are available, in that case use the
  // default value

  if (const auto options = mysqlsh::current_shell_options(true)) {
    return options->get().mysql_plugin_dir;
  }

  return "";
}

}  // namespace db
}  // namespace mysqlshdk
