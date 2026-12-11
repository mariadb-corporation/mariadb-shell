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

#include "modules/mod_utils.h"

#include <algorithm>
#include <array>
#include <mutex>
#include <set>
#include <string>
#include <utility>

#include "mysqlshdk/include/scripting/obj_date.h"
#include "mysqlshdk/include/scripting/types.h"
#include "mysqlshdk/include/shellcore/base_shell.h"
#include "mysqlshdk/include/shellcore/console.h"
#include "mysqlshdk/include/shellcore/interrupt_handler.h"
#include "mysqlshdk/include/shellcore/shell_options.h"
#include "mysqlshdk/libs/db/mysql/session.h"
#ifdef MARIADB_BUILD
#include <errmsg.h>  // CR_* client error codes
#elif defined(HAVE_X_PROTOCOL)
#include "mysqlshdk/libs/db/mysqlx/session.h"
#endif
#include "mysqlshdk/libs/utils/atomic_flag.h"
#include "mysqlshdk/libs/utils/fault_injection.h"
#include "mysqlshdk/libs/utils/utils_general.h"
#include "mysqlshdk/libs/utils/utils_path.h"
#include "mysqlshdk/libs/utils/utils_string.h"
#include "mysqlshdk/shellcore/credential_manager.h"

namespace mysqlsh {

void validate_mfa_connection_options(
    const Connection_options &connection_options) {
  if (connection_options.has_scheme() &&
      connection_options.get_scheme() == "mysqlx" &&
      (connection_options.has_mfa_password(1) ||
       connection_options.has_mfa_password(2) ||
#ifndef MARIADB_BUILD
       connection_options.has_register_factor() ||
       connection_options.has_webauth_device_index() ||
       connection_options.has_webauthn_client_preserve_privacy() ||
#endif
       connection_options.password_requirement(1) ==
           mysqlshdk::db::Password_requirement::kRequired ||
       connection_options.password_requirement(2) ==
           mysqlshdk::db::Password_requirement::kRequired)) {
    throw shcore::Exception::argument_error(
        "Multi-factor authentication is only compatible with MySQL protocol");
  }
}

namespace {

/**
 * Retrieves the connection data from a String
 *
 * @param String containing the connection data
 *
 * @return a Connection_options object with the connection data
 */
Connection_options get_connection_options(const std::string &instance_def) {
  if (instance_def.empty()) throw std::invalid_argument("Invalid URI: empty.");

  auto ret_val = Connection_options(instance_def);
  for (const auto &warning : ret_val.get_warnings())
    mysqlsh::current_console()->print_warning(warning);
  ret_val.clear_warnings();

  return ret_val;
}

void check_timeout_option(const char *timeout_option,
                          const shcore::Argument_map &connection_map,
                          const shcore::Value::Map_type::value_type &option,
                          Connection_options &ret_val) {
  if (connection_map.at(option.first).get_type() != shcore::Integer) {
    mysqlshdk::db::Connection_options::throw_invalid_timeout(
        timeout_option, connection_map.at(option.first).descr());
  } else {
    ret_val.set(option.first, connection_map.at(option.first).descr());
  }
}

/**
 * Retrieves the connection data from a Dictionary
 *
 * @param dictionary containing the connection data
 *
 * @return a Connection_options object with the connection data
 */
Connection_options get_connection_options(
    const shcore::Dictionary_t &instance_def) {
  if (instance_def == nullptr || instance_def->size() == 0) {
    throw std::invalid_argument(
        "Invalid connection options, no options provided.");
  }

  shcore::Argument_map connection_map(*instance_def);

  std::set<std::string> mandatory;
  // host defaults to localhost, so it's not mandatory
  // if (!connection_map.has_key(mysqlshdk::db::kSocket)) {
  //   mandatory.insert(mysqlshdk::db::kHost);
  // }

  Connection_options ret_val;
  const auto case_sensitive =
      ret_val.get_mode() ==
      mysqlshdk::utils::nullable_options::Comparison_mode::CASE_SENSITIVE;

  connection_map.ensure_keys(mandatory, mysqlshdk::db::connection_attributes(),
                             "connection options", case_sensitive);

  bool suppress_password_prompt = false;
#ifndef MARIADB_BUILD
  const shcore::Value::Map_type::value_type *password1_option = nullptr;
#endif

  // First we load uri if possible, so we can override it later with explicit
  // options.
  for (auto &option : *instance_def) {
    if (ret_val.compare(option.first, mysqlshdk::db::kUri) == 0) {
      ret_val = Connection_options(connection_map.string_at(option.first));
      break;
    }
  }

  for (auto &option : *instance_def) {
    // SSH URI options are all lower-case
    if (mysqlshdk::db::ssh_uri_connection_attributes.find(
            case_sensitive ? option.first : shcore::str_lower(option.first)) !=
        mysqlshdk::db::ssh_uri_connection_attributes.end()) {
      continue;  // those will be handled in different place
    } else if (ret_val.compare(option.first, mysqlshdk::db::kUri) == 0) {
      continue;  // those were already handled
    } else if (ret_val.compare(option.first, mysqlshdk::db::kNoPassword) == 0) {
      suppress_password_prompt = connection_map.bool_at(option.first);
#ifndef MARIADB_BUILD
    } else if (ret_val.compare(option.first, mysqlshdk::db::kPassword1) == 0) {
      // Apply password1 after all other options, including password.
      password1_option = &option;
    } else if (ret_val.compare(option.first, mysqlshdk::db::kPassword2) == 0) {
      if (option.second.get_type() == shcore::Null) {
        ret_val.clear_mfa_password(1);
        ret_val.set_needs_password(1, true);
      } else {
        ret_val.set_mfa_password(1, connection_map.string_at(option.first));
      }
    } else if (ret_val.compare(option.first, mysqlshdk::db::kPassword3) == 0) {
      if (option.second.get_type() == shcore::Null) {
        ret_val.clear_mfa_password(2);
        ret_val.set_needs_password(2, true);
      } else {
        ret_val.set_mfa_password(2, connection_map.string_at(option.first));
      }
#endif
    } else if (ret_val.compare(option.first, mysqlshdk::db::kPassword) == 0 &&
               option.second.get_type() == shcore::Null) {
      ret_val.clear_password();
      ret_val.set_needs_password(0, true);
    } else if (ret_val.compare(option.first, mysqlshdk::db::kHost) == 0) {
      const auto &host = connection_map.string_at(option.first);

      if (host.empty()) {
        throw std::invalid_argument("Host value cannot be an empty string.");
      }

      ret_val.set(option.first, host);
    } else if (ret_val.compare(option.first, mysqlshdk::db::kPort) == 0) {
      ret_val.set_port(connection_map.int_at(option.first));
    } else if (ret_val.compare(option.first, mysqlshdk::db::kSocket) == 0) {
      const auto &sock = connection_map.string_at(option.first);
#ifdef _WIN32
      ret_val.set_pipe(sock);
#else   // !_WIN32
      ret_val.set_socket(sock);
#endif  // !_WIN32
#ifndef MARIADB_BUILD
    } else if (ret_val.compare(option.first,
                               mysqlshdk::db::kCompressionLevel) == 0) {
      ret_val.set_compression_level(connection_map.int_at(option.first));
#endif
    } else if (ret_val.compare(option.first, mysqlshdk::db::kConnectTimeout) ==
               0) {
      check_timeout_option(mysqlshdk::db::kConnectTimeout, connection_map,
                           option, ret_val);
    } else if (ret_val.compare(option.first, mysqlshdk::db::kNetReadTimeout) ==
               0) {
      check_timeout_option(mysqlshdk::db::kNetReadTimeout, connection_map,
                           option, ret_val);
    } else if (ret_val.compare(option.first, mysqlshdk::db::kNetWriteTimeout) ==
               0) {
      check_timeout_option(mysqlshdk::db::kNetWriteTimeout, connection_map,
                           option, ret_val);
    } else if (ret_val.compare(option.first,
                               mysqlshdk::db::kConnectionAttributes) == 0) {
      if (option.second.get_type() == shcore::Map) {
        // Supports connection-attributes: {key:val, key:val, ...}
        auto map = option.second.as_map();
        for (const auto &entry : *map) {
          ret_val.set_connection_attribute(entry.first, entry.second.descr());
        }
      } else if (option.second.get_type() == shcore::Array) {
        // Supports connection-attributes: ["key=val", "key=val", ...]
        auto array = option.second.as_array();
        std::vector<std::string> values;
        for (const auto &entry : *array) {
          values.push_back(entry.descr());
        }
        ret_val.set_connection_attributes(values);
      } else {
        // Supports connection-attributes=false|true|1|0
        ret_val.set(mysqlshdk::db::kConnectionAttributes,
                    option.second.descr());
      }
#ifndef MARIADB_BUILD
    } else if (ret_val.compare(option.first, mysqlshdk::db::kRegisterFactor) ==
               0) {
      if (option.second.get_type() != shcore::String &&
          option.second.get_type() != shcore::Integer) {
        throw shcore::Exception::type_error(
            "The 'register-factor' connection option must be a string or an "
            "integer.");
      }
      ret_val.set_register_factor(option.second.descr());
    } else if (ret_val.compare(option.first,
                               mysqlshdk::db::kWebauthnClientDeviceIndex) ==
               0) {
      ret_val.set_webauth_device_index(connection_map.int_at(option.first));
    } else if (ret_val.compare(option.first,
                               mysqlshdk::db::kWebauthnClientPreservePrivacy) ==
               0) {
      ret_val.set_webauthn_client_preserve_privacy(
          connection_map.bool_at(option.first));
#endif
    } else if (ret_val.compare(option.first,
                               mysqlshdk::db::kClientInteractive) == 0 ||
               ret_val.compare(option.first,
                               mysqlshdk::db::kCanHandleExpiredPasswords) ==
                   0) {
      ret_val.set(option.first, option.second.descr());
#ifndef MARIADB_BUILD
    } else if (ret_val.compare(option.first, mysqlshdk::db::kSslForcePqc) ==
               0) {
      if (option.second.get_type() != shcore::Bool) {
        throw shcore::Exception::type_error("Argument '" + option.first +
                                            "' is expected to be a bool");
      }

      ret_val.get_ssl_options().set_force_pqc(option.second.as_bool());
    } else if (ret_val.compare(option.first, mysqlshdk::db::kSslUsePqcSign) ==
               0) {
      if (option.second.get_type() != shcore::Bool) {
        throw shcore::Exception::type_error("Argument '" + option.first +
                                            "' is expected to be a bool");
      }

      ret_val.get_ssl_options().set_use_pqc_sign(option.second.as_bool());
#endif
    } else {
      ret_val.set(option.first, connection_map.string_at(option.first));
    }
  }

#ifndef MARIADB_BUILD
  if (password1_option != nullptr) {
    if (password1_option->second.get_type() == shcore::Null) {
      ret_val.clear_password();
      ret_val.set_needs_password(0, true);
    } else {
      ret_val.set_password(connection_map.string_at(password1_option->first));
    }
  }
#endif

  if (suppress_password_prompt) {
    ret_val.set_needs_password(0, false);
    ret_val.set_password("");
  }

  validate_mfa_connection_options(ret_val);

  // The ssh has to be set as the last step cause we need the host and port to
  // be set, otherwise we can't use the tunneling.
  ret_val.set_ssh_options(get_ssh_options(instance_def));

  // Last, with the scheme, the authority and the SSH options all in: this is
  // what turns `mariadb+ssh` plus a host into an actual tunnel endpoint.
  ret_val.apply_ssh_scheme_extension();

  for (const auto &warning : ret_val.get_warnings())
    mysqlsh::current_console()->print_warning(warning);
  ret_val.clear_warnings();

  return ret_val;
}

}  // namespace

Connection_options get_connection_options(const shcore::Value &v) {
  auto type = v.get_type();

  if (shcore::String == type) return get_connection_options(v.get_string());

  if (shcore::Map == type) return get_connection_options(v.as_map());

  throw shcore::Exception::type_error(
      "Invalid connection options, expected either a URI or a Connection "
      "Options Dictionary");
}

mysqlshdk::ssh::Ssh_connection_options get_ssh_options(
    const shcore::Dictionary_t &instance_def) {
  if (instance_def == nullptr || instance_def->size() == 0) {
    throw std::invalid_argument("Invalid SSH options, no options provided.");
  }

  shcore::Argument_map connection_map(*instance_def);
  mysqlshdk::ssh::Ssh_connection_options ssh_config;

  // first we need to find the SSH URI, so it doesn't get overwritten by the
  // second loop
  for (const auto &option : *instance_def) {
    if (ssh_config.compare(option.first, mysqlshdk::db::kSsh) == 0) {
      ssh_config = mysqlshdk::ssh::Ssh_connection_options(
          connection_map.string_at(option.first));
    }
  }

  for (const auto &option : *instance_def) {
    if (ssh_config.compare(option.first, mysqlshdk::db::kSshHost) == 0) {
      ssh_config.clear_host();
      ssh_config.set_host(connection_map.string_at(option.first));
    } else if (ssh_config.compare(option.first, mysqlshdk::db::kSshUser) ==
               0) {
      ssh_config.clear_user();
      ssh_config.set_user(connection_map.string_at(option.first));
    } else if (ssh_config.compare(option.first, mysqlshdk::db::kSshPort) ==
               0) {
      ssh_config.clear_port();
      ssh_config.set_port(connection_map.int_at(option.first));
    } else if (ssh_config.compare(option.first,
                                  mysqlshdk::db::kSshConfigFile) == 0) {
      ssh_config.set_config_file(connection_map.string_at(option.first));
    } else if (ssh_config.compare(option.first,
                                  mysqlshdk::db::kSshIdentityFile) == 0) {
      ssh_config.set_key_file(connection_map.string_at(option.first));
    } else if (ssh_config.compare(option.first,
                                  mysqlshdk::db::kSshIdentityFilePassword) ==
               0) {
      ssh_config.set_key_file_password(connection_map.string_at(option.first));
    } else if (ssh_config.compare(option.first, mysqlshdk::db::kSshPassword) ==
               0) {
      ssh_config.set_password(connection_map.string_at(option.first));
    }
  }

  return ssh_config;
}

void set_password_from_string(Connection_options *options,
                              const char *password) {
  if (options && password) {
    options->set_password(password);
  }
}

shcore::Value::Map_type_ref get_connection_map(
    const mysqlshdk::db::Connection_options &connection_options) {
  shcore::Value::Map_type_ref map(new shcore::Value::Map_type());

  if (connection_options.has_scheme()) {
    // With the `+ssh`, or a tunnelled connection turned into a map and back
    // would come out direct: nothing else in the map says that it tunnels
    // when the SSH host was defaulted from the authority.
    const auto extension = connection_options.get_scheme_extension();
    (*map)[mysqlshdk::db::kScheme] = shcore::Value(
        extension.empty() ? connection_options.get_scheme()
                          : connection_options.get_scheme() + "+" + extension);
  }

  if (connection_options.has_user())
    (*map)[mysqlshdk::db::kUser] = shcore::Value(connection_options.get_user());

  if (connection_options.has_password())
    (*map)[mysqlshdk::db::kPassword] =
        shcore::Value(connection_options.get_password());
  else if (connection_options.password_requirement(0) ==
           mysqlshdk::db::Password_requirement::kRequired)
    (*map)[mysqlshdk::db::kPassword] = shcore::Value::Null();

#ifndef MARIADB_BUILD
  if (connection_options.has_mfa_password(1))
    (*map)[mysqlshdk::db::kPassword2] =
        shcore::Value(connection_options.get_mfa_password(1));
  else if (connection_options.password_requirement(1) ==
           mysqlshdk::db::Password_requirement::kRequired)
    (*map)[mysqlshdk::db::kPassword2] = shcore::Value::Null();

  if (connection_options.has_mfa_password(2))
    (*map)[mysqlshdk::db::kPassword3] =
        shcore::Value(connection_options.get_mfa_password(2));
  else if (connection_options.password_requirement(2) ==
           mysqlshdk::db::Password_requirement::kRequired)
    (*map)[mysqlshdk::db::kPassword3] = shcore::Value::Null();
#endif

  if (connection_options.has_host())
    (*map)[mysqlshdk::db::kHost] = shcore::Value(connection_options.get_host());

  if (connection_options.has_port())
    (*map)[mysqlshdk::db::kPort] = shcore::Value(connection_options.get_port());

  if (connection_options.has_schema())
    (*map)[mysqlshdk::db::kSchema] =
        shcore::Value(connection_options.get_schema());

  if (connection_options.has_socket())
    (*map)[mysqlshdk::db::kSocket] =
        shcore::Value(connection_options.get_socket());

  // Yes: on socket, is not a typo
  if (connection_options.has_pipe())
    (*map)[mysqlshdk::db::kSocket] =
        shcore::Value(connection_options.get_pipe());

  // The SSH endpoint, so that a tunnelled connection survives a trip through
  // a dictionary. get_connection_options reads these back (via
  // get_ssh_options), and without them the other direction quietly returned a
  // connection with no tunnel - which is how shell.unparse_uri(
  // shell.parse_uri(...)) used to turn a tunnelled URI into a direct one.
  //
  // The two SSH passwords are not here for the same reason they are not
  // allowed in a URI: this map is printed, logged and used as an identity.
  const auto &ssh = connection_options.get_ssh_options();
  if (ssh.has_data()) {
    // Only when it was named: defaulted, it is the authority host already,
    // and writing it out would turn "the database on the machine I am
    // reaching over SSH" into "the database somewhere behind a bastion" -
    // which forwards to a different address.
    if (ssh.has_host() && connection_options.ssh_host_was_given())
      (*map)[mysqlshdk::db::kSshHost] = shcore::Value(ssh.get_host());

    if (ssh.has_user())
      (*map)[mysqlshdk::db::kSshUser] = shcore::Value(ssh.get_user());

    if (ssh.has_port())
      (*map)[mysqlshdk::db::kSshPort] = shcore::Value(ssh.get_port());

    if (ssh.has_config_file())
      (*map)[mysqlshdk::db::kSshConfigFile] =
          shcore::Value(ssh.get_config_file());

    if (ssh.has_key_file())
      (*map)[mysqlshdk::db::kSshIdentityFile] =
          shcore::Value(ssh.get_key_file());
  }

  auto ssl = connection_options.get_ssl_options();
  if (ssl.has_data()) {
    if (ssl.has_ca())
      (*map)[mysqlshdk::db::kSslCa] = shcore::Value(ssl.get_ca());

    if (ssl.has_capath())
      (*map)[mysqlshdk::db::kSslCaPath] = shcore::Value(ssl.get_capath());

    if (ssl.has_cert())
      (*map)[mysqlshdk::db::kSslCert] = shcore::Value(ssl.get_cert());

    if (ssl.has_cipher())
      (*map)[mysqlshdk::db::kSslCipher] = shcore::Value(ssl.get_cipher());

    if (ssl.has_crl())
      (*map)[mysqlshdk::db::kSslCrl] = shcore::Value(ssl.get_crl());

    if (ssl.has_crlpath())
      (*map)[mysqlshdk::db::kSslCrlPath] = shcore::Value(ssl.get_crlpath());

    if (ssl.has_key())
      (*map)[mysqlshdk::db::kSslKey] = shcore::Value(ssl.get_key());

    if (ssl.has_mode())
      (*map)[mysqlshdk::db::kSslMode] =
          shcore::Value(ssl.get_value(mysqlshdk::db::kSslMode));

    if (ssl.has_tls_version())
      (*map)[mysqlshdk::db::kSslTlsVersion] =
          shcore::Value(ssl.get_tls_version());

#ifdef MARIADB_BUILD
    if (ssl.has_fp()) (*map)[mysqlshdk::db::kSslFp] = shcore::Value(ssl.get_fp());

    if (ssl.has_fplist())
      (*map)[mysqlshdk::db::kSslFpList] = shcore::Value(ssl.get_fplist());
#endif

#ifndef MARIADB_BUILD
    if (ssl.has_tls_ciphersuites())
      (*map)[mysqlshdk::db::kSslTlsCiphersuites] =
          shcore::Value(ssl.get_tls_ciphersuites());

    if (ssl.has_tls_kex())
      (*map)[mysqlshdk::db::kSslTlsKex] = shcore::Value(ssl.get_tls_kex());

    if (ssl.has_force_pqc())
      (*map)[mysqlshdk::db::kSslForcePqc] = shcore::Value(ssl.get_force_pqc());

    if (ssl.has_use_pqc_sign())
      (*map)[mysqlshdk::db::kSslUsePqcSign] =
          shcore::Value(ssl.get_use_pqc_sign());
#endif
  }

  for (auto &option : connection_options.get_extra_options()) {
    if (!option.second.has_value())
      (*map)[option.first] = shcore::Value();
    else {
      (*map)[option.first] = shcore::Value(*option.second);
    }
  }

#ifndef MARIADB_BUILD
  if (connection_options.has_webauthn_client_preserve_privacy()) {
    (*map)[mysqlshdk::db::kWebauthnClientPreservePrivacy] = shcore::Value(
        connection_options.get_webauthn_client_preserve_privacy());
  }
  if (connection_options.has_webauth_device_index()) {
    (*map)[mysqlshdk::db::kWebauthnClientDeviceIndex] =
        shcore::Value(connection_options.get_webauth_device_index());
  }
  if (connection_options.has_register_factor()) {
    (*map)[mysqlshdk::db::kRegisterFactor] =
        shcore::Value(connection_options.get_register_factor());
  }
#endif

  if (connection_options.has_connect_timeout()) {
    (*map)[mysqlshdk::db::kConnectTimeout] =
        shcore::Value(connection_options.get_connect_timeout());
  }
  if (connection_options.has_net_read_timeout()) {
    (*map)[mysqlshdk::db::kNetReadTimeout] =
        shcore::Value(connection_options.get_net_read_timeout());
  }
  if (connection_options.has_net_write_timeout()) {
    (*map)[mysqlshdk::db::kNetWriteTimeout] =
        shcore::Value(connection_options.get_net_write_timeout());
  }
#ifndef MARIADB_BUILD
  if (connection_options.has_compression_level()) {
    (*map)[mysqlshdk::db::kCompressionLevel] =
        shcore::Value(connection_options.get_compression_level());
  }
#endif

  if (connection_options.is_connection_attributes_enabled()) {
    auto conn_atts = connection_options.get_connection_attributes();

    if (conn_atts.size()) {
      auto attributes = shcore::make_dict();
      for (auto &option : conn_atts) {
        (*attributes)[option.first] = shcore::Value(*option.second);
      }
      (*map)[mysqlshdk::db::kConnectionAttributes] = shcore::Value(attributes);
    }
  } else {
    (*map)[mysqlshdk::db::kConnectionAttributes] = shcore::Value::False();
  }

  return map;
}

namespace {

// Shows what a classic connection did differently from what its options asked
// for (see mysqlshdk::db::mysql::Session::get_connection_warnings()), once per
// server and warning: the workers of a dump or a load open the same connection
// many times.
void show_connection_warnings(const mysqlshdk::db::mysql::Session &session) {
  static std::mutex mutex;
  static std::set<std::string> shown;

  // The session has logged them already; there is no console yet when a
  // process connects during startup.
  const auto console = current_console(true);
  if (!console) return;

  const auto endpoint = session.get_connection_options().uri_endpoint();

  for (const auto &warning : session.get_connection_warnings()) {
    {
      std::lock_guard lock(mutex);
      if (!shown.insert(endpoint + '\n' + warning).second) continue;
    }
    console->print_warning(warning);
  }
}

#ifdef HAVE_X_PROTOCOL
std::shared_ptr<mysqlshdk::db::mysqlx::Session> create_x_session() {
  auto xsession = mysqlshdk::db::mysqlx::Session::create();

  if (current_shell_options()->get().trace_protocol)
    xsession->enable_protocol_trace(true);

  return xsession;
}
#endif

std::shared_ptr<mysqlshdk::db::ISession> create_and_connect(
    const Connection_options &connection_options) {
  std::shared_ptr<mysqlshdk::db::ISession> session;
  std::shared_ptr<mysqlshdk::db::mysql::Session> classic;
  std::optional<mysqlshdk::db::Error> orig_exception;

  Connection_options copy = connection_options;

  SessionType type = copy.get_session_type();

  // Automatic protocol detection is ON
  // Attempts Classic Protocol first, then X
  if (type == mysqlsh::SessionType::Auto) {
    try {
      type = mysqlsh::SessionType::Classic;
      classic = mysqlshdk::db::mysql::Session::create();
      copy.set_classic_scheme();
      connect_classic_session(classic, copy);

      return classic;
    } catch (const mysqlshdk::db::Error &e) {
#ifdef HAVE_X_PROTOCOL
      // Unknown message received from server indicates an attempt to create
      // a classic Protocol session through the MySQL protocol
      int code = e.code();
      if (code == CR_VERSION_ERROR ||  // Protocol mismatch; server version =
                                       // 11, client version = 10
          (code == CR_SERVER_LOST &&   // (server 5.7) waiting for initial
                                       // communication packet
           strstr(e.what(), "waiting for initial"))) {
        type = mysqlsh::SessionType::X;
        copy.set_scheme("mysqlx");
        classic.reset();

        orig_exception = e;
      } else {
        throw;
      }
#else
      // No X protocol fallback in the MariaDB build.
      throw;
#endif
    }
  }

#ifdef HAVE_X_PROTOCOL
  if (type == mysqlsh::SessionType::X) {
    validate_mfa_connection_options(copy);
  }
#endif

  switch (type) {
#ifdef HAVE_X_PROTOCOL
    case mysqlsh::SessionType::X:
      session = create_x_session();
      break;
#endif
    case mysqlsh::SessionType::Classic:
      session = classic = mysqlshdk::db::mysql::Session::create();
      break;
    default:
      throw shcore::Exception::argument_error(
          "Invalid session type specified for MySQL connection.");
      break;
  }

  try {
    if (classic) {
      connect_classic_session(classic, copy);
    } else {
      session->connect(copy);
    }
  } catch (const mysqlshdk::db::Error &e) {
    if (!orig_exception ||
        (e.code() != CR_CONNECTION_ERROR && e.code() != CR_SERVER_GONE_ERROR)) {
      throw;
    } else {
      // If an error was cached for the initial connection attempt AND the
      // error is connection related, then rethrow it
      throw *orig_exception;
    }
  }

  return session;
}

}  // namespace

void connect_classic_session(
    const std::shared_ptr<mysqlshdk::db::mysql::Session> &session,
    const Connection_options &options) {
  shcore::on_leave_scope show_warnings(
      [&session]() { show_connection_warnings(*session); });
  session->connect(options);
}

namespace {

std::shared_ptr<mysqlshdk::db::ISession> create_session(
    const Connection_options &connection_options
#ifndef MARIADB_BUILD
    ,
    Shell_feature feature_id = Shell_feature::NONE
#endif
) {
  // allow SIGINT to interrupt the connect()
  shcore::atomic_flag cancelled;
  shcore::Interrupt_handler intr([&cancelled]() {
    cancelled.test_and_set();
    return true;
  });

  log_info("Connecting to the server at: %s",
           connection_options.as_uri().c_str());

  auto session = create_and_connect(connection_options);

  if (cancelled.test()) throw shcore::cancelled("Cancelled");

#ifndef MARIADB_BUILD
  session->set_option_tracker_feature_id(feature_id);
#endif

  return session;
}

mysqlshdk::db::Auth_factor_mask password_prompt(Connection_options *options) {
  mysqlshdk::db::Auth_factor_mask prompted{};
  const std::string uri =
      options->as_uri(mysqlshdk::db::uri::formats::user_transport());
  for (int factor = 0; factor < mysqlshdk::db::k_max_auth_factors; factor++) {
    if (!options->should_prompt_password(factor)) continue;
    const std::string prompt = "Please provide the password" +
                               (factor == 0 ? "" : std::to_string(factor + 1)) +
                               " for '" + uri + "': ";
    std::string answer;
    const auto result = current_console()->prompt_password(prompt, &answer);

    if (result == shcore::Prompt_result::Ok) {
      options->set_mfa_password(factor, answer);
      prompted[factor] = true;
    } else {
      throw shcore::cancelled("Cancelled");
    }
  }

  return prompted;
}

void prepare_password_retry(Connection_options *options) {
  // Access denied does not identify which authentication factor failed. Do not
  // reuse any supplied password that can be prompted again. Values explicitly
  // disabled for password1 by --no-password remain authoritative.
  for (int factor = 0; factor < mysqlshdk::db::k_max_auth_factors; ++factor) {
    if (!options->has_mfa_password(factor) ||
        (factor == 0 &&
         options->password_requirement(factor) ==
             mysqlshdk::db::Password_requirement::kNotRequired)) {
      continue;
    }

    options->clear_mfa_password(factor);
    options->set_needs_password(factor, true);
  }
}

bool can_prompt_password(const Connection_options &options) {
#ifdef MARIADB_BUILD
  // The MySQL-only plugins that need no password are refused when set
  // (Connection_options), MariaDB's Kerberos plugin needs none either
  if (!options.has_user() ||
      options.is_auth_method(mysqlshdk::db::kAuthMethodGssapi)) {
    return false;
  }
#else
  if (!options.has_user() ||
      options.is_auth_method(mysqlshdk::db::kAuthMethodKerberos) ||
      options.is_auth_method(mysqlshdk::db::kAuthMethodOci) ||
      options.is_auth_method(mysqlshdk::db::kAuthMethodOpenIdConnect)) {
    return false;
  }
#endif

  for (int factor = 0; factor < mysqlshdk::db::k_max_auth_factors; ++factor) {
    if (options.should_prompt_password(factor)) return true;
  }

  return false;
}

}  // namespace

/**
 * Password Retrieval Logic
 *
 * When attempting to create a connection the connection data will be taken from
 * the following sources in order of precedence:
 *
 * 1) Options File
 * 2) Login Path
 * 3) Command line options
 * 4) Stored Password
 * 5) Interactive Password Prompt
 *
 * Connection Option Resolution
 * ============================
 * Fron 1 to 3 the last connection option found overrides earlier occurrences.
 *
 * In 3, the right-most option overrides any previous definition.
 *
 * 4 and 5 are specific to passwords and are used only if the password is not
 * defined by any of the previous means.
 *
 *
 * Disabling Elements
 * ==================
 * Usage of options file is disabled through --no-defaults
 * Usage of Login Path is disabled through --no-login-paths
 * Usage of Stored Passwords is disabled through -p
 */

std::shared_ptr<mysqlshdk::db::ISession> establish_session(
    const Connection_options &options, bool prompt_for_password,
    bool prompt_in_loop, bool enable_stored_passwords
#ifndef MARIADB_BUILD
    ,
    Shell_feature feature_id
#endif
) {
  FI_SUPPRESS(mysql);
  FI_SUPPRESS(mysqlx);

  try {
    Connection_options copy = options;

    copy.set_default_data();

    mysqlshdk::ssh::Ssh_tunnel tunnel;

    if (auto &ssh = copy.get_ssh_options(); ssh.has_data()) {
      tunnel = mysqlshdk::ssh::current_ssh_manager()->create_tunnel(&ssh);
    }

    mysqlshdk::db::Auth_factor_mask requested_passwords{};
    for (int factor = 0; factor < mysqlshdk::db::k_max_auth_factors; ++factor) {
      requested_passwords[factor] = copy.should_prompt_password(factor);
    }

    const auto credential_url =
        shcore::Credential_manager::normalize_credential_url(copy);
    shcore::Credential_manager::Mfa_passwords credential_passwords{};
    for (int factor = 0; factor < mysqlshdk::db::k_max_auth_factors; ++factor) {
      if (copy.has_mfa_password(factor)) {
        credential_passwords[factor] = copy.get_mfa_password(factor);
      }
    }

    mysqlshdk::db::Auth_factor_mask cached_passwords{};
    if (copy.has_user() && enable_stored_passwords) {
      cached_passwords = shcore::Credential_manager::get().get_mfa_passwords(
          credential_url, requested_passwords, &credential_passwords);
      for (int factor = 0; factor < mysqlshdk::db::k_max_auth_factors;
           ++factor) {
        if (cached_passwords[factor]) {
          copy.set_mfa_password(factor, *credential_passwords[factor]);
        }
      }
      bool all_requested_passwords_available = true;
      for (int factor = 0; factor < mysqlshdk::db::k_max_auth_factors;
           ++factor) {
        if (requested_passwords[factor] && !copy.has_mfa_password(factor)) {
          all_requested_passwords_available = false;
          break;
        }
      }

      if (all_requested_passwords_available &&
          std::any_of(cached_passwords.begin(), cached_passwords.end(),
                      [](bool cached) { return cached; })) {
        try {
#ifndef MARIADB_BUILD
          return create_session(copy, feature_id);
#else
          return create_session(copy);
#endif
        } catch (const mysqlshdk::db::Error &e) {
          if (e.code() != ER_ACCESS_DENIED_ERROR) {
            throw;
          } else {
            shcore::Credential_manager::get().remove_mfa_passwords(
                credential_url, cached_passwords);
            prepare_password_retry(&copy);
            cached_passwords.fill(false);
            log_info(
                "Connection to \"%s\" could not be established using the "
                "stored password: %s. Invalid password has been erased.",
                copy.as_uri(mysqlshdk::db::uri::formats::user_transport())
                    .c_str(),
                e.format().c_str());
          }
        }
      }
    }

    if (prompt_for_password) {
      do {
        bool prompted_for_password = false;
        mysqlshdk::db::Auth_factor_mask prompted_passwords{};

        // TODO(alfredo) - kerberos/oci should disable password prompt in
        // shell_options
        if (can_prompt_password(copy)) {
          prompted_passwords = password_prompt(&copy);
          prompted_for_password = true;
        }

        try {
#ifndef MARIADB_BUILD
          auto session = create_session(copy, feature_id);
#else
          auto session = create_session(copy);
#endif

          if (prompted_for_password &&
              (!mysqlsh::current_shell_options()->get().passwords_from_stdin ||
               mysqlsh::current_shell_options()->get().gui_mode)) {
            shcore::Credential_manager::Mfa_passwords prompted_values{};
            for (int factor = 0; factor < mysqlshdk::db::k_max_auth_factors;
                 ++factor) {
              if (prompted_passwords[factor] && copy.has_mfa_password(factor)) {
                prompted_values[factor] = copy.get_mfa_password(factor);
              }
            }
            shcore::Credential_manager::get().save_mfa_passwords(
                credential_url, prompted_values, prompted_passwords);
          }

          return session;
        } catch (const mysqlshdk::db::Error &e) {
          if (e.code() == ER_ACCESS_DENIED_ERROR) {
            shcore::Credential_manager::get().remove_mfa_passwords(
                credential_url, cached_passwords);
          }

          if (!prompt_in_loop || e.code() != ER_ACCESS_DENIED_ERROR) {
            throw;
          } else {
            prepare_password_retry(&copy);
            cached_passwords.fill(false);

            if (!can_prompt_password(copy)) throw;

            current_console()->print_error(e.format());
          }
        }
      } while (prompt_in_loop);
    }

    try {
#ifndef MARIADB_BUILD
      return create_session(copy, feature_id);
#else
      return create_session(copy);
#endif
    } catch (const mysqlshdk::db::Error &e) {
      if (e.code() == ER_ACCESS_DENIED_ERROR) {
        shcore::Credential_manager::get().remove_mfa_passwords(
            credential_url, cached_passwords);
      }
      throw;
    }
  } catch (const mysqlshdk::db::Error &e) {
    throw shcore::Exception::mysql_error_with_code_and_state(e.what(), e.code(),
                                                             e.sqlstate());
  }
}

std::shared_ptr<mysqlshdk::db::ISession> establish_mysql_session(
    const Connection_options &options, bool prompt_for_password,
    bool prompt_in_loop) {
  Connection_options copy = options;

  copy.set_classic_scheme();

  return establish_session(copy, prompt_for_password, prompt_in_loop);
}

Connection_options get_classic_connection_options(
    const std::shared_ptr<mysqlshdk::db::ISession> &session) {
  // copy the connection options
  auto co = session->get_connection_options();
  if (co.is_interactive()) {
    co.set_interactive(false);
  }
  // switch from X protocol to classic
  if (SessionType::Classic != co.get_session_type()) {
    co.set_classic_scheme();

    if (co.has_port()) {
      const auto result = session->query("SELECT @@GLOBAL.port");
      const auto row = result->fetch_one();

      if (!row) {
        throw std::logic_error(
            "Unable to determine the server port from the given shell "
            "connection");
      }

      co.set_port(row->get_int(0));

      // if we're here, we clear up local port to make sure that SSH manager
      // finds the correct SSH tunnel or makes a new one
      co.get_ssh_options().clear_local_port();
    } else {
      // if we're here then socket was used
      const auto result =
          session->query("SELECT @@GLOBAL.socket, @@GLOBAL.datadir");
      const auto row = result->fetch_one();

      if (!row) {
        throw std::logic_error(
            "Unable to determine the server socket from the given shell "
            "connection");
      }

      const auto socket = row->get_string(0);

      co.set_socket(shcore::path::is_absolute(socket)
                        ? socket
                        : shcore::path::join_path(row->get_string(1), socket));
    }
  }

  return co;
}

std::vector<shcore::Value> get_row_values(const mysqlshdk::db::IRow &row) {
  using mysqlshdk::db::Type;
  using shcore::Date;
  using shcore::Value;
  std::vector<Value> value_array;

  for (uint32_t i = 0, c = row.num_fields(); i < c; i++) {
    Value v;

    if (row.is_null(i)) {
      v = Value::Null();
    } else {
      switch (row.get_type(i)) {
        case Type::Null:
          v = Value::Null();
          break;

        case Type::String:
          v = Value(row.get_string(i));
          break;

        case Type::Integer:
          v = Value(row.get_int(i));
          break;

        case Type::UInteger:
          v = Value(row.get_uint(i));
          break;

        case Type::Float:
          v = Value(row.get_float(i));
          break;

        case Type::Double:
          v = Value(row.get_double(i));
          break;

        case Type::Decimal:
          v = Value(row.get_as_string(i));
          break;

        case Type::Date:
        case Type::DateTime:
          v = Value::wrap(
              std::make_shared<Date>(Date::unrepr(row.get_string(i))));
          break;

        case Type::Time:
          v = Value::wrap(
              std::make_shared<Date>(Date::unrepr(row.get_string(i))));
          break;

        case Type::Bit:
          v = Value(std::get<0>(row.get_bit(i)));
          break;

        case Type::Bytes:
        case Type::Vector:
        case Type::Geometry:
          v = Value(row.get_string(i), true);
          break;

        case Type::Json:
        case Type::Enum:
        case Type::Set:
          v = Value(row.get_string(i));
          break;
      }
    }

    value_array.emplace_back(std::move(v));
  }

  return value_array;
}

}  // namespace mysqlsh

// We need to hide these from doxygen to avoid warnings
#if !defined DOXYGEN_JS && !defined DOXYGEN_PY
namespace shcore {
namespace detail {

mysqlshdk::db::Connection_options Type_info<
    mysqlshdk::db::Connection_options>::to_native(const shcore::Value &in) {
  return mysqlsh::get_connection_options(in);
}

}  // namespace detail
}  // namespace shcore
#endif
