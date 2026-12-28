/* Copyright (c) 2017, 2026, Oracle and/or its affiliates.
   Copyright (c) 2026, MariaDB plc.

 This program is free software; you can redistribute it and/or modify
 it under the terms of the GNU General Public License, version 2.0,
 as published by the Free Software Foundation.

 This program is designed to work with certain software (including
 but not limited to OpenSSL) that is licensed under separate terms,
 as designated in a particular file or component or in included license
 documentation.  The authors of MySQL hereby grant you an additional
 permission to link the program and your derivative works with the
 separately licensed software that they have either included with
 the program or referenced in the documentation.

 This program is distributed in the hope that it will be useful,  but
 WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See
 the GNU General Public License, version 2.0, for more details.

 You should have received a copy of the GNU General Public License
 along with this program; if not, write to the Free Software Foundation, Inc.,
 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA */

#include <algorithm>
#include <functional>
#include "mysqlshdk/libs/db/connection_options.h"
#include "mysqlshdk/libs/utils/utils_general.h"
#include "mysqlshdk/libs/utils/utils_string.h"
#include "unittest/gtest_clean.h"

#ifndef _WIN32
#include <pwd.h>
#include <unistd.h>
#endif

#define MY_EXPECT_THROW(e, m, c)         \
  EXPECT_THROW(                          \
      {                                  \
        try {                            \
          c;                             \
        } catch (const e &error) {       \
          EXPECT_STREQ(m, error.what()); \
          throw;                         \
        }                                \
      },                                 \
      e)

using mysqlshdk::db::Connection_options;
using mysqlshdk::db::Transport_type;
using mysqlshdk::db::uri_connection_attributes;
using mysqlshdk::utils::nullable_options::Comparison_mode;
namespace testing {

namespace {

/**
 * The account this process runs as, looked up independently of
 * shcore::get_system_user(), which is what the tests below check.
 */
std::string effective_user() {
#ifdef _WIN32
  return shcore::get_system_user();
#else
  if (geteuid() == 0) return "root";
  const auto pw = getpwuid(geteuid());
  return pw ? pw->pw_name : "";
#endif
}

void EXPECT_TRANSPORT_TYPE(const mysqlshdk::db::Connection_options &d) {
  SCOPED_TRACE(d.as_uri(mysqlshdk::db::uri::formats::full()));

  ASSERT_TRUE(d.has_transport_type());

#ifdef _WIN32
  // on Windows, pipe is only used when host is not set, or is set to '.'
  EXPECT_EQ(Transport_type::Tcp, d.get_transport_type());
#else
  EXPECT_EQ(mysqlshdk::db::k_default_local_transport_type,
            d.get_transport_type());
#endif
}

}  // namespace

TEST(Connection_options, default_initialization) {
  Connection_options options;

  ASSERT_FALSE(options.has_scheme());
  ASSERT_FALSE(options.has_user());
  ASSERT_FALSE(options.has_password());
  ASSERT_FALSE(options.has_host());
  ASSERT_FALSE(options.has_port());
  ASSERT_FALSE(options.has_schema());
  ASSERT_FALSE(options.has_socket());
  ASSERT_FALSE(options.has_pipe());
  ASSERT_FALSE(options.has_transport_type());
  ASSERT_FALSE(options.get_ssl_options().has_data());
  ASSERT_FALSE(options.has_compression());
#ifndef MARIADB_BUILD
  ASSERT_FALSE(options.has_compression_algorithms());
#endif
  ASSERT_FALSE(options.has_compression_level());

  // has verifies the existence of the option
  EXPECT_TRUE(options.has(mysqlshdk::db::kScheme));
  EXPECT_TRUE(options.has(mysqlshdk::db::kUser));
  EXPECT_TRUE(options.has(mysqlshdk::db::kPassword));
  EXPECT_TRUE(options.has(mysqlshdk::db::kHost));
  EXPECT_TRUE(options.has(mysqlshdk::db::kPort));
  EXPECT_TRUE(options.has(mysqlshdk::db::kSchema));
  EXPECT_TRUE(options.has(mysqlshdk::db::kSocket));
  EXPECT_TRUE(options.has(mysqlshdk::db::kSocket));

  // has_value verifies the existence of a value for the option
  EXPECT_FALSE(options.has_value(mysqlshdk::db::kSchema));
  EXPECT_FALSE(options.has_value(mysqlshdk::db::kUser));
  EXPECT_FALSE(options.has_value(mysqlshdk::db::kPassword));
  EXPECT_FALSE(options.has_value(mysqlshdk::db::kHost));
  EXPECT_FALSE(options.has_value(mysqlshdk::db::kPort));
  EXPECT_FALSE(options.has_value(mysqlshdk::db::kSchema));
  EXPECT_FALSE(options.has_value(mysqlshdk::db::kSocket));
}

#ifndef MARIADB_BUILD
TEST(Connection_options, webauthn_client_preserve_privacy) {
  Connection_options options;

  options.set_webauthn_client_preserve_privacy(true);
  EXPECT_TRUE(options.has(mysqlshdk::db::kWebauthnClientPreservePrivacy));
  EXPECT_TRUE(options.has_value(mysqlshdk::db::kWebauthnClientPreservePrivacy));
  EXPECT_EQ("true", options.get(mysqlshdk::db::kWebauthnClientPreservePrivacy));

  options.set_webauthn_client_preserve_privacy(false);
  EXPECT_EQ("false",
            options.get(mysqlshdk::db::kWebauthnClientPreservePrivacy));
}
#endif

#ifndef MARIADB_BUILD
TEST(Connection_options, override_webauthn_device_index) {
  Connection_options options;
  options.set_webauth_device_index(1);

  options.override_with(Connection_options("mysql://user@host"));
  ASSERT_TRUE(options.has_webauth_device_index());
  EXPECT_EQ(1, options.get_webauth_device_index());

  options.override_with(Connection_options(
      "mysql://user@host?plugin-authentication-webauthn-device=2"));
  EXPECT_EQ(2, options.get_webauth_device_index());
}
#endif

#ifndef MARIADB_BUILD
TEST(Connection_options, register_factor_uri) {
  constexpr auto uri = "mysql://user@host?register-factor=2";
  const Connection_options options(uri);

  ASSERT_TRUE(options.has_register_factor());
  EXPECT_EQ("2", options.get_register_factor());
  EXPECT_EQ(uri, options.as_uri(mysqlshdk::db::uri::formats::full()));
}
#endif

TEST(Connection_options, scheme_functions) {
  Connection_options options;
  std::string msg;

  EXPECT_NO_THROW(options.set_scheme("mysql"));
  options.set_scheme("mariadb");
  EXPECT_TRUE(options.has_scheme());
  EXPECT_STREQ("mariadb", options.get_scheme().c_str());
  EXPECT_NO_THROW(options.clear_scheme());
  EXPECT_FALSE(options.has_scheme());
  msg = "The connection option '";
  msg.append(mysqlshdk::db::kScheme).append("' has no value.");
  MY_EXPECT_THROW(std::invalid_argument, msg.c_str(), options.get_scheme());
}

TEST(Connection_options, user_functions) {
  Connection_options options;
  std::string msg;

  EXPECT_NO_THROW(options.set_user("value"));
  options.set_user("value1");
  EXPECT_TRUE(options.has_user());
  EXPECT_STREQ("value1", options.get_user().c_str());
  EXPECT_NO_THROW(options.clear_user());
  EXPECT_FALSE(options.has_user());
  msg = "The connection option '";
  msg.append(mysqlshdk::db::kUser).append("' has no value.");
  MY_EXPECT_THROW(std::invalid_argument, msg.c_str(), options.get_user());
}

TEST(Connection_options, password_functions) {
  Connection_options options;
  std::string msg;

  EXPECT_NO_THROW(options.set_password("value"));
  options.set_password("value1");
  EXPECT_TRUE(options.has_password());
  EXPECT_STREQ("value1", options.get_password().c_str());
  EXPECT_NO_THROW(options.clear_password());
  EXPECT_FALSE(options.has_password());
  msg = "The connection option '";
  msg.append(mysqlshdk::db::kPassword).append("' has no value.");
  MY_EXPECT_THROW(std::invalid_argument, msg.c_str(), options.get_password());
}

TEST(Connection_options, host_functions) {
  Connection_options options;
  std::string msg;

  EXPECT_NO_THROW(options.set_host("value"));
  options.set_host("value1");
  EXPECT_TRUE(options.has_host());
  EXPECT_STREQ("value1", options.get_host().c_str());
  EXPECT_NO_THROW(options.clear_host());
  EXPECT_FALSE(options.has_host());
  msg = "The connection option '";
  msg.append(mysqlshdk::db::kHost).append("' has no value.");
  MY_EXPECT_THROW(std::invalid_argument, msg.c_str(), options.get_host());
}

TEST(Connection_options, port_functions) {
  Connection_options options;
  std::string msg;

  EXPECT_NO_THROW(options.set_port(3306));
  options.set_port(3307);
  EXPECT_TRUE(options.has_port());
  EXPECT_EQ(3307, options.get_port());
  EXPECT_NO_THROW(options.clear_port());
  EXPECT_FALSE(options.has_port());
  msg = "The connection option '";
  msg.append(mysqlshdk::db::kPort).append("' has no value.");
  MY_EXPECT_THROW(std::invalid_argument, msg.c_str(), options.get_port());
}

TEST(Connection_options, schema_functions) {
  Connection_options options;
  std::string msg;

  EXPECT_NO_THROW(options.set_schema("value"));
  options.set_schema("value1");
  EXPECT_TRUE(options.has_schema());
  EXPECT_STREQ("value1", options.get_schema().c_str());
  EXPECT_NO_THROW(options.clear_schema());
  EXPECT_FALSE(options.has_schema());
  msg = "The connection option '";
  msg.append(mysqlshdk::db::kSchema).append("' has no value.");
  MY_EXPECT_THROW(std::invalid_argument, msg.c_str(), options.get_schema());
}

TEST(Connection_options, socket_functions) {
  Connection_options options;
  std::string msg;

  EXPECT_NO_THROW(options.set_socket("value"));
  options.set_socket("value1");
  EXPECT_TRUE(options.has_socket());
  EXPECT_STREQ("value1", options.get_socket().c_str());
  EXPECT_NO_THROW(options.clear_socket());
  EXPECT_FALSE(options.has_socket());
  msg = "The connection option '";
  msg.append(mysqlshdk::db::kSocket).append("' has no value.");
  MY_EXPECT_THROW(std::invalid_argument, msg.c_str(), options.get_socket());
}

TEST(Connection_options, pipe_functions) {
  Connection_options options;
  std::string msg;

  EXPECT_NO_THROW(options.set_pipe("value"));
  options.set_pipe("value1");
  EXPECT_TRUE(options.has_pipe());
  EXPECT_STREQ("value1", options.get_pipe().c_str());
  EXPECT_NO_THROW(options.clear_pipe());
  EXPECT_FALSE(options.has_pipe());
  msg = "The connection option '";
  msg.append(mysqlshdk::db::kPipe).append("' has no value.");
  MY_EXPECT_THROW(std::invalid_argument, msg.c_str(), options.get_pipe());
}

TEST(Connection_options, uri_constructor) {
  const std::string hosts[][2] = {{"localhost", "localhost"},
                                  {"[::1]", "::1"},
                                  {"[fe80::850a:5a7c:6ab7:aec4%25enp0s3]",
                                   "fe80::850a:5a7c:6ab7:aec4%enp0s3"}};

  for (const auto &test : hosts) {
    std::string uri = "mariadb://user:password@" + test[0] +
                      ":3300/"
                      "myschema?ssl-mode=REQUIRED";

    SCOPED_TRACE(uri);

    mysqlshdk::db::Connection_options data(uri);

    ASSERT_TRUE(data.has_scheme());
    ASSERT_STREQ("mariadb", data.get_scheme().c_str());

    ASSERT_TRUE(data.has_user());
    ASSERT_STREQ("user", data.get_user().c_str());

    ASSERT_TRUE(data.has_password());
    ASSERT_STREQ("password", data.get_password().c_str());

    ASSERT_TRUE(data.has_host());
    ASSERT_EQ(test[1], data.get_host());

    ASSERT_TRUE(data.has_port());
    ASSERT_EQ(3300, data.get_port());

    ASSERT_TRUE(data.has_schema());
    ASSERT_STREQ("myschema", data.get_schema().c_str());

    ASSERT_FALSE(data.has_socket());
    ASSERT_FALSE(data.has_pipe());
    ASSERT_TRUE(data.get_ssl_options().has_data());

    auto ssl_options = data.get_ssl_options();
    ASSERT_TRUE(ssl_options.has_mode());
    ASSERT_EQ(mysqlshdk::db::Ssl_mode::Required, ssl_options.get_mode());
    ASSERT_FALSE(ssl_options.has_ca());
    ASSERT_FALSE(ssl_options.has_capath());
    ASSERT_FALSE(ssl_options.has_cert());
    ASSERT_FALSE(ssl_options.has_cipher());
    ASSERT_FALSE(ssl_options.has_crl());
    ASSERT_FALSE(ssl_options.has_crlpath());
    ASSERT_FALSE(ssl_options.has_key());
    ASSERT_FALSE(ssl_options.has_tls_version());

    ASSERT_EQ(uri, data.as_uri(mysqlshdk::db::uri::formats::full()));
  }
}

#ifndef MARIADB_BUILD
// WL17311-AUTO-02
TEST(Connection_options, pqc_uri_round_trip) {
  const std::string uri =
      "mysqlx://user@host:33060?tls-kex=X25519MLKEM768%3AX25519&"
      "force-pqc=true&use-pqc-sign=false";

  Connection_options options(uri);
  const auto &ssl = options.get_ssl_options();

  EXPECT_EQ("X25519MLKEM768:X25519", ssl.get_tls_kex());
  EXPECT_TRUE(ssl.get_force_pqc());
  EXPECT_FALSE(ssl.get_use_pqc_sign());
  EXPECT_EQ(
      "mysqlx://user@host:33060?force-pqc=true&"
      "tls-kex=X25519MLKEM768%3AX25519&use-pqc-sign=false",
      options.as_uri(mysqlshdk::db::uri::formats::full()));
}

// WL17311-AUTO-02
TEST(Connection_options, pqc_login_options_copy_and_override) {
  Connection_options source;
  auto &source_ssl = source.get_ssl_options();
  source_ssl.set_tls_kex("X25519MLKEM768:X25519");
  source_ssl.set_force_pqc(true);
  source_ssl.set_use_pqc_sign(false);

  Connection_options copied;
  copied.set_login_options_from(source);
  EXPECT_EQ("X25519MLKEM768:X25519", copied.get_ssl_options().get_tls_kex());
  EXPECT_TRUE(copied.get_ssl_options().get_force_pqc());
  EXPECT_FALSE(copied.get_ssl_options().get_use_pqc_sign());

  Connection_options overridden;
  overridden.override_with(source);
  EXPECT_EQ("X25519MLKEM768:X25519",
            overridden.get_ssl_options().get_tls_kex());
  EXPECT_TRUE(overridden.get_ssl_options().get_force_pqc());
  EXPECT_FALSE(overridden.get_ssl_options().get_use_pqc_sign());

  Connection_options empty;
  overridden.set_login_options_from(empty);
  EXPECT_FALSE(overridden.get_ssl_options().has_tls_kex());
  EXPECT_FALSE(overridden.get_ssl_options().has_force_pqc());
  EXPECT_FALSE(overridden.get_ssl_options().has_use_pqc_sign());
}
#else
// MariaDB Connector/C has no setting for the post-quantum TLS options, so
// MariaDB builds do not offer them.
TEST(Connection_options, pqc_options_not_supported) {
  for (const char *name : {"tls-kex", "force-pqc", "use-pqc-sign"}) {
    SCOPED_TRACE(name);

    try {
      Connection_options options(std::string{"mysql://user@host?"} + name +
                                 "=1");
      ADD_FAILURE() << "expected an exception";
    } catch (const std::invalid_argument &e) {
      EXPECT_STREQ(
          (std::string{"Invalid URI: Invalid connection option '"} + name +
           "'.")
              .c_str(),
          e.what());
    }

    Connection_options options;
    try {
      options.set(name, "1");
      ADD_FAILURE() << "expected an exception";
    } catch (const std::invalid_argument &e) {
      EXPECT_STREQ(
          (std::string{"Invalid connection option '"} + name + "'.").c_str(),
          e.what());
    }
  }
}
#endif

void combine(
    const std::string &input,
    std::function<void(const std::string &, const std::string)> callback) {
  std::string my_string(input);

  callback(input, my_string);

  // Turn first character of each word to uppercase
  bool convert = true;
  for (size_t index = 0; index < my_string.size(); index++) {
    if (convert) {
      my_string[index] = std::toupper(my_string[index]);
      convert = false;
      callback(input, my_string);
    } else {
      convert = my_string[index] == '-';
    }
  }

  // Now try with all characters uppercase
  my_string = shcore::str_upper(my_string);
  callback(input, my_string);
}

namespace case_insensitive {
auto callback = [](const std::string &property, const std::string &twisted,
                   const std::string &arg_value) {
  std::string uri = "mysql://root@host?" + twisted + "=" + arg_value;
  mysqlshdk::db::Connection_options data(uri);
  if (!data.has(property)) {
    std::string failed = "Failed Property: " + twisted;
    SCOPED_TRACE(failed);
    ADD_FAILURE();
  } else {
    std::string value = data.get(property);
    std::string failed = "Unexpected Value: " + value;
    SCOPED_TRACE(failed);
    EXPECT_STREQ(arg_value.c_str(), value.c_str());
  }
};

using get_prop_t =
    std::function<int(const mysqlshdk::db::Connection_options &data)>;

auto callback_int = [](const std::string &property, const std::string &twisted,
                       const std::string &arg_value, get_prop_t get_property) {
  std::string uri = "mysql://root@host?" + twisted + "=" + arg_value;
  mysqlshdk::db::Connection_options data(uri);
  if (!data.has(property)) {
    std::string failed = "Failed Property: " + twisted;
    SCOPED_TRACE(failed);
    ADD_FAILURE();
  } else {
    std::string value = std::to_string(get_property(data));
    std::string failed = "Unexpected Value: " + value;
    SCOPED_TRACE(failed);
    EXPECT_STREQ(arg_value.c_str(), value.c_str());
  }
};
}  // namespace case_insensitive

TEST(Connection_options, case_insensitive_ssl_mode) {
  // This callback will get called with every combination of
  // uppercase/lowercase letters on ssl-mode
  auto callback = std::bind(case_insensitive::callback, std::placeholders::_1,
                            std::placeholders::_2, "REQUIRED");

  combine(mysqlshdk::db::kSslMode, callback);
}

TEST(Connection_options, case_insensitive_get_server_public_key) {
  // This callback will get called with every combination of
  // uppercase/lowercase letters on get-server-public-key
  auto callback = std::bind(case_insensitive::callback, std::placeholders::_1,
                            std::placeholders::_2, "true");

  combine(mysqlshdk::db::kGetServerPublicKey, callback);
}

#ifdef MARIADB_BUILD
TEST(Connection_options, get_server_public_key_mariadb) {
  // Accepted for MySQL Shell's option files and scripts. Connector/C asks the
  // server for the key whenever it has no key file, so true is what happens
  // anyway, and false, which it cannot honour, warns.
  for (const auto *value : {"true", "1"}) {
    Connection_options options(std::string("root@localhost?") +
                               mysqlshdk::db::kGetServerPublicKey + "=" + value);
    EXPECT_TRUE(options.get_warnings().empty()) << value;
  }

  for (const auto *value : {"false", "0"}) {
    Connection_options options(std::string("root@localhost?") +
                               mysqlshdk::db::kGetServerPublicKey + "=" + value);
    ASSERT_EQ(1, options.get_warnings().size()) << value;
    EXPECT_NE(std::string::npos,
              options.get_warnings()[0].find(
                  "get-server-public-key=false has no effect on this build"))
        << value;
  }

  Connection_options options;
  EXPECT_THROW(options.set(mysqlshdk::db::kGetServerPublicKey, "maybe"),
               std::invalid_argument);
}
#endif

TEST(Connection_options, case_insensitive_interactive) {
  // This callback will get called with every combination of
  // uppercase/lowercase letters on get-server-public-key
  auto callback = std::bind(case_insensitive::callback, std::placeholders::_1,
                            std::placeholders::_2, "true");

  combine(mysqlshdk::db::kClientInteractive, callback);
}

TEST(Connection_options, case_insensitive_server_public_key_path) {
  // This callback will get called with every combination of
  // uppercase/lowercase letters on server-public-key-path
  auto callback = std::bind(case_insensitive::callback, std::placeholders::_1,
                            std::placeholders::_2, "pubkey.pem");

  combine(mysqlshdk::db::kServerPublicKeyPath, callback);
}

TEST(Connection_options, case_insensitive_options) {
  // This callback will get called with every combination of
  // uppercase/lowercase letters for each property
  auto callback = std::bind(case_insensitive::callback, std::placeholders::_1,
                            std::placeholders::_2, "whatever");

#ifndef MARIADB_BUILD
  // WL17311-AUTO-02
  auto bool_callback =
      std::bind(case_insensitive::callback, std::placeholders::_1,
                std::placeholders::_2, "true");

  combine(mysqlshdk::db::kSslForcePqc, bool_callback);
  combine(mysqlshdk::db::kSslUsePqcSign, bool_callback);
#endif
#ifdef MARIADB_BUILD
  combine(mysqlshdk::db::kEnableCleartextPlugin,
          std::bind(case_insensitive::callback, std::placeholders::_1,
                    std::placeholders::_2, "true"));
#endif

  std::set<std::string> attributes(uri_connection_attributes.begin(),
                                   uri_connection_attributes.end());

  // handled by other, more specific tests
  attributes.erase(mysqlshdk::db::kSslMode);
  attributes.erase(mysqlshdk::db::kGetServerPublicKey);
  attributes.erase(mysqlshdk::db::kClientInteractive);
  attributes.erase(mysqlshdk::db::kServerPublicKeyPath);
#ifdef MARIADB_BUILD
  attributes.erase(mysqlshdk::db::kEnableCleartextPlugin);
#endif
  attributes.erase(mysqlshdk::db::kConnectTimeout);
  attributes.erase(mysqlshdk::db::kNetReadTimeout);
  attributes.erase(mysqlshdk::db::kNetWriteTimeout);
  attributes.erase(mysqlshdk::db::kCompression);
#ifndef MARIADB_BUILD
  attributes.erase(mysqlshdk::db::kCompressionLevel);
#endif
  attributes.erase(mysqlshdk::db::kConnectionAttributes);
#ifndef MARIADB_BUILD
  attributes.erase(mysqlshdk::db::kSslForcePqc);
  attributes.erase(mysqlshdk::db::kSslUsePqcSign);
#endif
#ifndef MARIADB_BUILD
#ifdef _WIN32
  attributes.erase(mysqlshdk::db::kKerberosClientAuthMode);
#endif
  attributes.erase(mysqlshdk::db::kOpenIdConnectAuthenticationClientTokenFile);
#endif

  for (auto property : attributes) {
    combine(property, callback);
  }
}

void test_int_timeout(const char *timeout_param,
                      case_insensitive::get_prop_t get_property) {
  auto callback_int =
      std::bind(case_insensitive::callback_int, std::placeholders::_1,
                std::placeholders::_2, "1000", get_property);

  combine(timeout_param, callback_int);

  // Test rejection of invalid values

  auto invalid_values = {"-1", "-100", "10.0", "whatever"};

  for (const auto &value : invalid_values) {
    std::string uri("root@host?");
    uri.append(timeout_param);
    uri.append("=");
    uri.append(value);

    std::string msg("Invalid value '");
    msg.append(value);
    msg.append("' for '");
    msg.append(timeout_param);
    msg.append(
        "'. The timeout value must be a positive integer (including "
        "0).");

    std::string uri_msg("Invalid URI: ");
    uri_msg.append(msg);
    MY_EXPECT_THROW(std::invalid_argument, uri_msg.c_str(),
                    { mysqlshdk::db::Connection_options data(uri); });

    mysqlshdk::db::Connection_options sample;
    MY_EXPECT_THROW(std::invalid_argument, msg.c_str(),
                    sample.set(timeout_param, value));
  }

  // Tests acceptance of valid values
  auto valid_values = {"0", "1000", "10000"};

  for (const auto &value : valid_values) {
    std::string uri("root@host?");
    uri.append(timeout_param);
    uri.append("=");
    uri.append(value);

    EXPECT_NO_THROW({ mysqlshdk::db::Connection_options data(uri); });

    mysqlshdk::db::Connection_options sample;
    EXPECT_NO_THROW(sample.set(timeout_param, value));
  }
}

TEST(Connection_options, connect_timeout) {
  // Tests case insensitiveness of the connect-timeout option
  // This callback will get called with every combination of
  // uppercase/lowercase letters for connect-timeout

  test_int_timeout(mysqlshdk::db::kConnectTimeout,
                   &mysqlshdk::db::Connection_options::get_connect_timeout);
}

TEST(Connection_options, net_read_timeout) {
  // Tests case insensitiveness of the net-read-timeout option
  // This callback will get called with every combination of
  // uppercase/lowercase letters for net-read-timeout

  test_int_timeout(mysqlshdk::db::kNetReadTimeout,
                   &mysqlshdk::db::Connection_options::get_net_read_timeout);
}

TEST(Connection_options, net_write_timeout) {
  // Tests case insensitiveness of the net-read-timeout option
  // This callback will get called with every combination of
  // uppercase/lowercase letters for net-read-timeout

  test_int_timeout(mysqlshdk::db::kNetWriteTimeout,
                   &mysqlshdk::db::Connection_options::get_net_write_timeout);
}

TEST(Connection_options, compression) {
  // Tests case insensitiveness of the compression option
  // This callback will get called with every combination of
  // uppercase/lowercase letters for connect-timeout
  auto callback = std::bind(case_insensitive::callback, std::placeholders::_1,
                            std::placeholders::_2, "REQUIRED");

  combine(mysqlshdk::db::kCompression, callback);

  // Test rejection of invalid values
  auto invalid_values = {"-1", "-100", "10.0", "whatever"};

  for (const auto &value : invalid_values) {
    std::string uri("root@host?compression=");
    uri.append(value);

    std::string msg("Invalid value '");
    msg.append(value);
    msg.append(
        "' for 'compression'. Allowed values: 'REQUIRED', 'PREFERRED', "
        "'DISABLED', 'True', 'False', '1', and '0'.");

    std::string uri_msg("Invalid URI: ");
    uri_msg.append(msg);
    MY_EXPECT_THROW(std::invalid_argument, uri_msg.c_str(),
                    { mysqlshdk::db::Connection_options data(uri); });

    mysqlshdk::db::Connection_options sample;
    MY_EXPECT_THROW(std::invalid_argument, msg.c_str(),
                    sample.set(mysqlshdk::db::kCompression, value));
  }

  // Tests acceptance of valid values
  std::vector<std::string> valid_values = {
      "1", "true", "0", "false", "required", "Disabled", "PREFERRED"};

  for (const auto &value : valid_values) {
    std::string uri("root@host?compression=");
    uri.append(value);

    EXPECT_NO_THROW({
      mysqlshdk::db::Connection_options data(uri);
      try {
        if (shcore::lexical_cast<bool>(value))
          EXPECT_EQ("REQUIRED", data.get_compression());
        else
          EXPECT_EQ("DISABLED", data.get_compression());
      } catch (...) {
        EXPECT_EQ(shcore::str_upper(value), data.get_compression());
      }
    });

    mysqlshdk::db::Connection_options sample;
    EXPECT_NO_THROW(sample.set(mysqlshdk::db::kCompression, {value}));
  }
}

TEST(Connection_options, compression_level) {
  auto invalid_values = {"-1e", "-0.5", "10.0", "whatever"};

  for (const auto &value : invalid_values) {
    std::string uri("root@host?compression-level=");
    uri.append(value);

    std::string msg = "The value of 'compression-level' must be an integer.";
    std::string uri_msg("Invalid URI: ");
    uri_msg.append(msg);
    MY_EXPECT_THROW(std::invalid_argument, uri_msg.c_str(),
                    { mysqlshdk::db::Connection_options data(uri); });

    mysqlshdk::db::Connection_options sample;
    MY_EXPECT_THROW(std::invalid_argument, msg.c_str(),
                    sample.set(mysqlshdk::db::kCompressionLevel, value));
  }

  // Tests acceptance of valid values
  std::vector<std::string> valid_values = {"-10", "1", "7", "22", "200"};

  for (const auto &value : valid_values) {
    std::string uri("root@host?compression-level=");
    uri.append(value);

    EXPECT_NO_THROW({
      mysqlshdk::db::Connection_options data(uri);
      EXPECT_EQ(shcore::lexical_cast<int>(value), data.get_compression_level());
    });

    mysqlshdk::db::Connection_options sample;
    EXPECT_NO_THROW(sample.set(mysqlshdk::db::kCompressionLevel, {value}));
  }
}

TEST(Connection_options, set_host) {
  // localhost defaults to socket for mysql, tcp for mysqlx
  // NOTE: mysqlx is default now, but it should be changed to mysql
  {
    mysqlshdk::db::Connection_options data;
    data.set_host("localhost");

    EXPECT_TRUE(data.has_host());
    EXPECT_STREQ("localhost", data.get_host().c_str());
    data.set_default_data();
    EXPECT_TRUE(data.has_transport_type());
    EXPECT_EQ(Transport_type::Tcp, data.get_transport_type());
  }

  {
    mysqlshdk::db::Connection_options data;
    data.set_host("localhost");
    data.set_scheme("mysql");
    data.set_default_data();

    EXPECT_TRANSPORT_TYPE(data);
  }

  // Any other host would set the connection type to tcp
  {
    mysqlshdk::db::Connection_options data;
    data.set_host("127.0.0.1");
    data.set_default_data();
    EXPECT_TRUE(data.has_host());
    EXPECT_TRUE(data.has_transport_type());
    EXPECT_STREQ("127.0.0.1", data.get_host().c_str());
    EXPECT_EQ(Transport_type::Tcp, data.get_transport_type());
  }

  // Setting host causes no error if i.e. port was set before
  {
    mysqlshdk::db::Connection_options data;
    data.set_port(3306);
    data.set_host("localhost");
    data.set_default_data();
    EXPECT_TRUE(data.has_host());
    EXPECT_STREQ("localhost", data.get_host().c_str());
    EXPECT_EQ(Transport_type::Tcp, data.get_transport_type());
  }

  // Setting host causes no error if a pipe connection is set
  {
    mysqlshdk::db::Connection_options data;
    data.set_pipe("PipeName");

    data.set_host("localhost");
  }
}

TEST(Connection_options, set_socket) {
  {
    mysqlshdk::db::Connection_options data;
#ifdef _WIN32
    data.set_pipe("/Path/To/Socket");
#else
    data.set_socket("/Path/To/Socket");
#endif
    data.set_default_data();
    EXPECT_TRUE(data.has_socket());
    EXPECT_STREQ("/Path/To/Socket", data.get_socket().c_str());
    EXPECT_TRUE(data.has_transport_type());
    EXPECT_EQ(mysqlshdk::db::k_default_local_transport_type,
              data.get_transport_type());
  }

  // Using socket is allowed for localhost
  {
    mysqlshdk::db::Connection_options data;
    data.set_host("localhost");
    EXPECT_NO_THROW(data.set_socket("/Path/To/Socket"));
    data.set_default_data();
    EXPECT_TRUE(data.has_host());
    EXPECT_TRUE(data.has_socket());

    EXPECT_STREQ("localhost", data.get_host().c_str());
    EXPECT_STREQ("/Path/To/Socket", data.get_socket().c_str());
    EXPECT_TRANSPORT_TYPE(data);
  }

  // Using socket is now allowed for localhost if port was defined
  {
    mysqlshdk::db::Connection_options data;
    data.set_host("localhost");
    data.set_port(3307);
    data.set_default_data();
    EXPECT_EQ(Transport_type::Tcp, data.get_transport_type());
  }

  {
    mysqlshdk::db::Connection_options data;
    data.set_host("localhost");
    data.set_port(3307);
    EXPECT_NO_THROW(data.set_socket("/Path/To/Socket"));
    data.set_default_data();
    EXPECT_TRANSPORT_TYPE(data);
  }

  // Setting socket is allowed if host is 127.0.0.1, but socket is only used if
  // host is localhost
  {
    mysqlshdk::db::Connection_options data;
    data.set_host("127.0.0.1");
    EXPECT_NO_THROW(data.set_socket("/Path/To/Socket"));
    data.set_default_data();

    EXPECT_TRUE(data.has_host());
    EXPECT_TRUE(data.has_socket());
    EXPECT_TRUE(data.has_transport_type());
    EXPECT_STREQ("127.0.0.1", data.get_host().c_str());
    EXPECT_EQ(Transport_type::Tcp, data.get_transport_type());
  }
  {
    mysqlshdk::db::Connection_options data;
    data.set_host("127.0.0.1");
    EXPECT_NO_THROW(data.set_socket("/Path/To/Socket"));
    data.set_host("localhost");
    data.set_default_data();

    EXPECT_TRANSPORT_TYPE(data);
  }

  // Using socket is now allowed for 127.0.0.1 if port was defined
  {
    mysqlshdk::db::Connection_options data;
    data.set_host("127.0.0.1");
    data.set_port(3307);

    EXPECT_NO_THROW(data.set_socket("/Path/To/Socket"));
  }

  // NO Error trying to set a socket when a host was previously set
  {
    mysqlshdk::db::Connection_options data;
    data.set_host("192.168.1.110");

    EXPECT_NO_THROW(data.set_socket("/Path/To/Socket"));
  }

  // NO Error trying to set socket when a port was previously set
  {
    mysqlshdk::db::Connection_options data;
    data.set_port(3307);

    EXPECT_NO_THROW(data.set_socket("/Path/To/Socket"));
  }

  // set a socket when a pipe was previously set = override
  {
    mysqlshdk::db::Connection_options data;
    data.set_pipe("PipeName");

    EXPECT_NO_THROW(data.set_socket("/Path/To/Socket"));
  }
}

TEST(Connection_options, case_insensitive_duplicated_attribute) {
  // This callback will get called with every combination of
  // uppercase/lowercase letters on ssl-mode
  auto callback = [](const std::string & /* property */,
                     const std::string &twisted) {
    mysqlshdk::db::Connection_options data;
    data.set(mysqlshdk::db::kAuthMethod, "Value");

    std::string message = "The option '" + twisted +
                          "' is already defined as "
                          "'Value'.";

    MY_EXPECT_THROW(std::invalid_argument, message.c_str(),
                    data.set(twisted, "Whatever"));
  };

  combine(mysqlshdk::db::kAuthMethod, callback);
}

TEST(Connection_options, invalid_options_after_WL10912) {
  // This callback will get called with every combination of
  // uppercase/lowercase letters for each property
  auto callback = [](const std::string & /* property */,
                     const std::string &twisted) {
    std::string uri = "mysql://root@host?" + twisted + "=whatever";
    std::string message =
        "Invalid URI: Invalid connection option '" + twisted + "'.";

    MY_EXPECT_THROW(std::invalid_argument, message.c_str(),
                    mysqlshdk::db::Connection_options data(uri));
  };

  std::set<std::string> invalid_options = {
      "sslMode",   "sslCa",   "sslCaPath", "sslCrl",     "sslCrlPath",
      "sslCipher", "sslCert", "sslKey",    "authMethod", "sslTlsVersion"};

  for (auto property : invalid_options) combine(property, callback);
}

TEST(Connection_options, local_infile) {
  // Test rejection of invalid values
  auto invalid_values = {"on", "off", "whatever", ""};

  for (const auto &value : invalid_values) {
    std::string uri("root@host?local-infile=");
    uri.append(value);

    std::string msg("Invalid value '");
    msg.append(value);
    msg.append("' for 'local-infile'. Allowed values: true, false, 1, 0.");

    std::string uri_msg("Invalid URI: ");
    uri_msg.append(msg);
    MY_EXPECT_THROW(std::invalid_argument, uri_msg.c_str(),
                    { mysqlshdk::db::Connection_options data(uri); });

    mysqlshdk::db::Connection_options sample;
    MY_EXPECT_THROW(std::invalid_argument, msg.c_str(),
                    sample.set(mysqlshdk::db::kLocalInfile, value));
  }

  std::vector<std::string> valid_values = {"1", "true", "0", "false"};

  for (const auto &value : valid_values) {
    std::string uri("root@host?local-infile=");
    uri.append(value);

    EXPECT_NO_THROW({
      mysqlshdk::db::Connection_options data(uri);
      EXPECT_EQ(value, data.get(mysqlshdk::db::kLocalInfile));
    });

    mysqlshdk::db::Connection_options sample;
    EXPECT_NO_THROW(sample.set(mysqlshdk::db::kLocalInfile, value));
    EXPECT_EQ(value, sample.get(mysqlshdk::db::kLocalInfile));
  }
}

TEST(Connection_options, reject_local_infile_requests) {
  mysqlshdk::db::Connection_options options;

  EXPECT_FALSE(options.reject_local_infile_requests());

  options.set_reject_local_infile_requests(true);
  EXPECT_TRUE(options.reject_local_infile_requests());

  mysqlshdk::db::Connection_options copy(options);
  EXPECT_TRUE(copy.reject_local_infile_requests());

  mysqlshdk::db::Connection_options overridden;
  overridden.override_with(options);
  EXPECT_TRUE(overridden.reject_local_infile_requests());

  overridden.set_reject_local_infile_requests(false);
  EXPECT_FALSE(overridden.reject_local_infile_requests());
}

// -- mariadb scheme, mysql as its synonym -----------------------------------

TEST(Connection_options, mariadb_is_a_scheme_and_mysql_is_its_synonym) {
  // Both name the classic client-server protocol, so a URI written for
  // either shell means the same connection.
  for (const auto scheme : {"mariadb", "mysql"}) {
    Connection_options options(std::string(scheme) + "://dba@localhost:3306");

    EXPECT_STREQ(scheme, options.get_scheme().c_str());
    EXPECT_EQ(mysqlsh::SessionType::Classic, options.get_session_type());
  }

#ifdef HAVE_X_PROTOCOL
  // And mysqlx is untouched, still naming the X protocol.
  Connection_options x("mysqlx://dba@localhost:33060");
  EXPECT_STREQ("mysqlx", x.get_scheme().c_str());
#else
  // Without the X protocol, mysqlx is not a scheme at all.
  EXPECT_THROW(Connection_options("mysqlx://dba@localhost:33060"),
               std::invalid_argument);
#endif

  EXPECT_THROW(Connection_options("nonsense://dba@localhost"),
               std::invalid_argument);
}

// -- the +ssh scheme extension ----------------------------------------------

TEST(Connection_options, ssh_extension_defaults_the_endpoint_to_the_authority) {
  // The authority is the DATABASE. With no ssh-host, the database is on the
  // machine being reached over SSH, so the SSH endpoint is that host and the
  // tunnel forwards to loopback THERE - forwarding to the public name would
  // miss a server bound to 127.0.0.1, which is the whole point of tunnelling.
  Connection_options options("mariadb+ssh://dba@remote-host.com:3306");

  EXPECT_STREQ("mariadb", options.get_scheme().c_str());
  EXPECT_STREQ("remote-host.com", options.get_host().c_str());
  EXPECT_EQ(3306, options.get_port());
  EXPECT_STREQ("dba", options.get_user().c_str());

  const auto &ssh = options.get_ssh_options();
  ASSERT_TRUE(ssh.has_data());
  EXPECT_STREQ("remote-host.com", ssh.get_host().c_str());
  EXPECT_STREQ("127.0.0.1", ssh.get_remote_host().c_str());
  EXPECT_EQ(3306, ssh.get_remote_port());
  EXPECT_FALSE(options.ssh_host_was_given());
}

TEST(Connection_options, ssh_extension_takes_a_named_host_as_a_bastion) {
  // ssh-host given: the database is elsewhere on the far side, so the tunnel
  // forwards to the authority host as the SSH SERVER resolves it.
  Connection_options options(
      "mariadb+ssh://dba@db-01.internal:3306"
      "?ssh-host=bastion.example.com&ssh-user=mikez&ssh-port=2222");

  EXPECT_STREQ("db-01.internal", options.get_host().c_str());

  const auto &ssh = options.get_ssh_options();
  EXPECT_STREQ("bastion.example.com", ssh.get_host().c_str());
  EXPECT_STREQ("mikez", ssh.get_user().c_str());
  EXPECT_EQ(2222, ssh.get_port());
  EXPECT_STREQ("db-01.internal", ssh.get_remote_host().c_str());
  EXPECT_EQ(3306, ssh.get_remote_port());
  EXPECT_TRUE(options.ssh_host_was_given());
}

TEST(Connection_options, ssh_extension_survives_being_written_back_out) {
  // The trap this replaces: as_uri() used to drop the tunnel silently, so a
  // URI that went through a normalization step came back as a DIRECT
  // connection with nothing said about it.
  for (const auto uri : {
           "mariadb+ssh://dba@remote-host.com:3306",
           "mariadb+ssh://dba@remote-host.com:3306?ssh-user=mikez",
           "mariadb+ssh://dba@db-01.internal:3306?ssh-host=bastion.example.com",
           "mysql+ssh://dba@remote-host.com:3306",
       }) {
    Connection_options options{uri};
    const auto written = options.as_uri();

    EXPECT_NE(std::string::npos, written.find("+ssh"))
        << "the tunnel vanished from " << uri;

    // And what comes back means the same thing, endpoint included.
    Connection_options again{written};
    EXPECT_EQ(options.get_ssh_options().get_host(),
              again.get_ssh_options().get_host());
    EXPECT_EQ(options.get_ssh_options().get_remote_host(),
              again.get_ssh_options().get_remote_host());
    EXPECT_EQ(written, again.as_uri()) << "not stable for " << uri;
  }
}

TEST(Connection_options, ssh_options_need_the_extension) {
  // The extension is what says the connection tunnels, so the options are
  // meaningless - and almost certainly a mistake - without it.
  EXPECT_THROW(Connection_options("mariadb://dba@h:3306?ssh-user=mikez"),
               std::invalid_argument);
  EXPECT_THROW(Connection_options("dba@h:3306?ssh-host=jump"),
               std::invalid_argument);
}

TEST(Connection_options, ssh_secrets_are_refused_in_a_uri) {
  // A URI is an identity: it names a connection, keys a credential store and
  // gets logged. The database password is kept out of it for that reason and
  // these are no different.
  EXPECT_THROW(Connection_options("mariadb+ssh://dba@h:3306?ssh-password=s"),
               std::invalid_argument);
  EXPECT_THROW(
      Connection_options("mariadb+ssh://dba@h:3306?ssh-identity-file-password=s"),
      std::invalid_argument);
  // The nested-URI form belongs to the dictionary, not to a URI.
  EXPECT_THROW(Connection_options("mariadb+ssh://dba@h:3306?ssh=jump"),
               std::invalid_argument);
}

TEST(Connection_options, only_ssh_is_a_known_scheme_extension) {
  EXPECT_THROW(Connection_options("mariadb+srv://dba@h:3306"),
               std::invalid_argument);
  // Two extensions were already refused and stay refused.
  EXPECT_THROW(Connection_options("mariadb+ssh+srv://dba@h:3306"),
               std::invalid_argument);
  // The X protocol has no tunnelling path here; silence would be worse.
  EXPECT_THROW(Connection_options("mysqlx+ssh://dba@h:33060"),
               std::invalid_argument);
}

TEST(Connection_options, ssh_extension_rides_on_the_scheme_in_a_dictionary) {
  // A dictionary has to be able to say everything a URI can, or a tunnelled
  // connection turned into a map and back would come out direct.
  Connection_options options;
  options.set_scheme("mariadb+ssh");
  options.set_user("dba");
  options.set_host("remote-host.com");
  options.set_port(3306);
  options.apply_ssh_scheme_extension();

  EXPECT_STREQ("mariadb", options.get_scheme().c_str());
  EXPECT_EQ("ssh", options.get_scheme_extension());
  EXPECT_STREQ("remote-host.com", options.get_ssh_options().get_host().c_str());
  EXPECT_STREQ("127.0.0.1",
               options.get_ssh_options().get_remote_host().c_str());
}

// getlogin() names the owner of the LOGIN SESSION, which is not this
// process's user whenever the session was opened by somebody else: it
// reports "root" in a good few CI and agent environments. The defaults are
// the account the shell runs as instead, as for MariaDB's own client.
//
// Hosts with no stanza anywhere, so that a User directive in the developer's
// own ~/.ssh/config cannot decide the answer.

TEST(Connection_options, the_database_user_defaults_to_this_process) {
  Connection_options options;
  options.set_host("no-such-host.invalid");
  options.set_default_data();

  EXPECT_EQ(effective_user(), options.get_user());
}

TEST(Connection_options, ssh_extension_defaults_the_user_to_this_process) {
  Connection_options options(
      "mariadb+ssh://dba@no-such-host.invalid:3306");
  options.set_default_data();

  EXPECT_EQ(effective_user(), options.get_ssh_options().get_user());
}

TEST(Connection_options, an_explicit_ssh_user_still_wins) {
  Connection_options options(
      "mariadb+ssh://dba@no-such-host.invalid:3306?ssh-user=someone");
  options.set_default_data();

  EXPECT_STREQ("someone", options.get_ssh_options().get_user().c_str());
}

TEST(Connection_options, the_older_ssh_form_defaults_to_this_process_too) {
  Connection_options options;
  options.set_user("dba");
  options.set_host("no-such-host.invalid");
  options.set_port(3306);

  mysqlshdk::ssh::Ssh_connection_options ssh;
  ssh.set_host("jump.invalid");
  options.set_ssh_options(std::move(ssh));
  options.set_default_data();

  EXPECT_EQ(effective_user(), options.get_ssh_options().get_user());
}

}  // namespace testing
