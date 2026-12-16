/*
 * Copyright (c) 2014, 2026, Oracle and/or its affiliates.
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

#ifndef MYSQLSHDK_LIBS_DB_UTILS_CONNECTION_H_
#define MYSQLSHDK_LIBS_DB_UTILS_CONNECTION_H_

#include <set>
#include <string>

#include "mysqlshdk/include/mysqlshdk_export.h"
#include "mysqlshdk/libs/utils/utils_string.h"

#ifdef _WIN32
#include <string.h>
#else
#include <strings.h>
#endif

namespace mysqlshdk {
namespace db {

/**
 * Bidirectional map of modes values:
 * "DISABLED" <-> 1
 * "PREFERRED" <-> 2
 * "REQUIRED" <-> 3
 * "VERIFY_CA" <-> 4
 * "VERIFY_IDENTITY" <-> 5
 */
class SHCORE_PUBLIC MapSslModeNameToValue {
 private:
  MapSslModeNameToValue() = default;

 public:
  static int get_value(std::string value);
  static const std::string &get_value(int value);
};

// common keys for dictionary connection data
inline constexpr const char kHost[] = "host";
inline constexpr const char kPort[] = "port";
inline constexpr const char kSocket[] = "socket";
inline constexpr const char kPipe[] = "pipe";
inline constexpr const char kScheme[] = "scheme";
// schema in mysql uri is actually a path in generic URI
// so this two will point to the exact same place then
inline constexpr const char kPath[] = "schema";
inline constexpr const char kSchema[] = "schema";
inline constexpr const char kUser[] = "user";
inline constexpr const char kPassword[] = "password";
#ifndef MARIADB_BUILD
// Multi-factor authentication: MariaDB Connector/C has none, so MariaDB builds
// do not offer it, nor password1, its name for the first factor's password.
inline constexpr const char kPassword1[] = "password1";
inline constexpr const char kPassword2[] = "password2";
inline constexpr const char kPassword3[] = "password3";
inline constexpr const char kRegisterFactor[] = "register-factor";
#endif
inline constexpr const char kNoPassword[] = "no-password";
inline constexpr const char kSshRemoteHost[] = "ssh-remote-host";
// The SSH endpoint, spelled as three scalars so that a tunnelled connection
// fits in a URI. `ssh-host` is optional: left out, the tunnel is opened to the
// host in the URI's authority, which is the common case of a database running
// on the machine being reached over SSH. See Connection_options::
// set_default_data for how the forwarding target follows from it.
inline constexpr const char kSshHost[] = "ssh-host";
inline constexpr const char kSshUser[] = "ssh-user";
inline constexpr const char kSshPort[] = "ssh-port";
inline constexpr const char kSshPassword[] = "ssh-password";
inline constexpr const char kSshIdentityFile[] = "ssh-identity-file";
inline constexpr const char kSshIdentityFilePassword[] =
    "ssh-identity-file-password";
inline constexpr const char kSshConfigFile[] = "ssh-config-file";
inline constexpr const char kSslCa[] = "ssl-ca";
inline constexpr const char kSslCaPath[] = "ssl-capath";
inline constexpr const char kSslCert[] = "ssl-cert";
inline constexpr const char kSslKey[] = "ssl-key";
inline constexpr const char kSslCrl[] = "ssl-crl";
inline constexpr const char kSslCrlPath[] = "ssl-crlpath";
inline constexpr const char kSslCipher[] = "ssl-cipher";
inline constexpr const char kSslTlsVersion[] = "tls-version";
inline constexpr const char kSslTlsVersions[] = "tls-versions";
#ifdef MARIADB_BUILD
// Certificate pinning, as in the mariadb client: the server certificate's
// fingerprint, or a file of accepted ones. Connector/C then requires TLS and
// checks the fingerprint instead of the CA chain and the host name.
// libmysqlclient has no such setting.
inline constexpr const char kSslFp[] = "ssl-fp";
inline constexpr const char kSslFpList[] = "ssl-fplist";
#endif
// MariaDB Connector/C has no setting of its own for the TLS v1.3 cipher suites:
// with OpenSSL, it applies the ssl-cipher list to them first, so a MariaDB
// build passes tls-ciphersuites through it (Session_impl::setup_ssl()).
inline constexpr const char kSslTlsCiphersuites[] = "tls-ciphersuites";
#ifndef MARIADB_BUILD
// MariaDB Connector/C has no setting for any of the post-quantum TLS settings,
// so MariaDB builds do not offer them at all.
inline constexpr const char kSslTlsKex[] = "tls-kex";
inline constexpr const char kSslForcePqc[] = "force-pqc";
inline constexpr const char kSslUsePqcSign[] = "use-pqc-sign";
#endif
inline constexpr const char kSslMode[] = "ssl-mode";
inline constexpr const char kAuthMethod[] = "auth-method";
// MariaDB Connector/C asks the server for its public key whenever it needs one
// and has no key file, so on MariaDB builds this option only exists so option
// files and scripts written for MySQL Shell keep working: true is what happens
// anyway, false warns (Connection_options::set()).
inline constexpr const char kGetServerPublicKey[] = "get-server-public-key";
inline constexpr const char kServerPublicKeyPath[] = "server-public-key-path";
#ifdef MARIADB_BUILD
// MySQL's way to allow mysql_clear_password, which mysql:// connections follow
// (see Session_impl::setup_auth_plugins()).
inline constexpr const char kEnableCleartextPlugin[] =
    "enable-cleartext-plugin";
#endif
inline constexpr const char kConnectTimeout[] = "connect-timeout";
inline constexpr const char kNetReadTimeout[] = "net-read-timeout";
inline constexpr const char kNetWriteTimeout[] = "net-write-timeout";
inline constexpr const char kCompression[] = "compression";
#ifndef MARIADB_BUILD
// MariaDB Connector/C has one on/off compression option: it picks zstd when
// the server offers it and the zstd plugin loads, else zlib.
inline constexpr const char kCompressionAlgorithms[] = "compression-algorithms";
#endif
inline constexpr const char kCompressionLevel[] = "compression-level";
inline constexpr const char kLocalInfile[] = "local-infile";
// An SQL statement Connector/C (libmysqlclient too) runs after connecting,
// and again after a reconnection (MYSQL_INIT_COMMAND).
inline constexpr const char kInitCommand[] = "init-command";
inline constexpr const char kNetBufferLength[] = "net-buffer-length";
inline constexpr const char kMaxAllowedPacket[] = "max-allowed-packet";
inline constexpr const char kMysqlPluginDir[] = "mysql-plugin-dir";
inline constexpr const char kClientInteractive[] = "client-interactive";
inline constexpr const char kCanHandleExpiredPasswords[] =
    "can-handle-expired-passwords";
#ifndef MARIADB_BUILD
// Options of MySQL client authentication plugins MariaDB Connector/C does not
// have (see also kKerberosClientAuthMode, kOciConfigFile...).
inline constexpr const char kWebauthnClientPreservePrivacy[] =
    "plugin-authentication-webauthn-client-preserve-privacy";
inline constexpr const char kWebauthnClientDeviceIndex[] =
    "plugin-authentication-webauthn-device";
#endif
inline constexpr const char kConnectionAttributes[] = "connection-attributes";
inline constexpr const char kUri[] = "uri";
inline constexpr const char kSsh[] = "ssh";
#ifndef MARIADB_BUILD
// Options of MySQL client authentication plugins MariaDB Connector/C does not
// have.
inline constexpr const char kKerberosClientAuthMode[] =
    "plugin-authentication-kerberos-client-mode";
inline constexpr const char kOciConfigFile[] = "oci-config-file";
inline constexpr const char kOciAuthenticationClientConfigProfile[] =
    "authentication-oci-client-config-profile";
inline constexpr const char kOpenIdConnectAuthenticationClientTokenFile[] =
    "authentication-openid-connect-client-id-token-file";
#endif

// The connection schemes. `mariadb` is this shell's own name for the classic
// MariaDB/MySQL client-server protocol and is the default; `mysql` is accepted
// as a synonym of it, so that URIs written for MySQL Shell keep working.
inline constexpr const char kSchemeMariaDb[] = "mariadb";
inline constexpr const char kSchemeMySQL[] = "mysql";
inline constexpr const char kSchemeMySQLx[] = "mysqlx";

// The one scheme extension that is supported, as in `mariadb+ssh://`. RFC 3986
// allows `+` in a scheme name and the URI specification reserves it for
// extensions; the parser has always understood the grammar, and this is the
// first extension given a meaning.
inline constexpr const char kSchemeExtensionSsh[] = "ssh";

inline constexpr const char kSslModeDisabled[] = "disabled";
inline constexpr const char kSslModePreferred[] = "preferred";
inline constexpr const char kSslModeRequired[] = "required";
inline constexpr const char kSslModeVerifyCA[] = "verify_ca";
inline constexpr const char kSslModeVerifyIdentity[] = "verify_identity";

inline constexpr const char kCompressionRequired[] = "REQUIRED";
inline constexpr const char kCompressionPreferred[] = "PREFERRED";
inline constexpr const char kCompressionDisabled[] = "DISABLED";

inline constexpr char kAuthMethodClearPassword[] = "mysql_clear_password";
#ifdef MARIADB_BUILD
inline constexpr char kAuthMethodDialog[] = "dialog";
// MariaDB's Kerberos plugin: it uses the cached ticket, never a password
inline constexpr char kAuthMethodGssapi[] = "auth_gssapi_client";
#endif
inline constexpr char kAuthMethodLdapSasl[] = "authentication_ldap_sasl_client";
inline constexpr char kAuthMethodKerberos[] = "authentication_kerberos_client";
inline constexpr char kAuthMethodOci[] = "authentication_oci_client";
inline constexpr char kAuthMethodOpenIdConnect[] =
    "authentication_openid_connect_client";
inline constexpr char kKerberosAuthModeSSPI[] = "SSPI";
inline constexpr char kKerberosAuthModeGSSAPI[] = "GSSAPI";

inline const std::set<std::string> ssh_uri_connection_attributes = {
    kSsh,       kSshConfigFile, kSshIdentityFile, kSshIdentityFilePassword,
    kSshPassword, kSshHost,     kSshUser,         kSshPort};

// The SSH options a URI may carry, which is deliberately NOT all of them.
//
// The two passwords are missing on purpose. A URI is an identity: it is what
// names a connection, what a credential store keys on, and what gets written
// to logs and printed back to the user. A secret has no business in it - the
// database password is already kept out for the same reason, even though the
// grammar has a place for it - so they stay dictionary- and prompt-only.
inline const std::set<std::string> ssh_uri_query_attributes = {
    kSshHost, kSshUser, kSshPort, kSshConfigFile, kSshIdentityFile};

std::set<std::string> connection_attributes();

inline const std::set<std::string> uri_connection_attributes = {
    kSslCa,
    kSslCaPath,
    kSslCert,
    kSslKey,
    kSslCrl,
    kSslCrlPath,
    kSslCipher,
    kSslTlsVersion,
#ifdef MARIADB_BUILD
    kSslFp,
    kSslFpList,
#endif
    kSslTlsCiphersuites,
#ifndef MARIADB_BUILD
    kSslTlsKex,
    kSslForcePqc,
    kSslUsePqcSign,
#endif
    kSslMode,
    kAuthMethod,
    kGetServerPublicKey,
    kServerPublicKeyPath,
#ifdef MARIADB_BUILD
    kEnableCleartextPlugin,
#endif
    kConnectTimeout,
    kNetReadTimeout,
    kNetWriteTimeout,
    kCompression,
#ifndef MARIADB_BUILD
    kCompressionAlgorithms,
    kCompressionLevel,
#endif
    kConnectionAttributes,
#ifndef MARIADB_BUILD
#ifdef _WIN32
    kKerberosClientAuthMode,
#endif
    kOciConfigFile,
    kOciAuthenticationClientConfigProfile,
#endif
};

}  // namespace db
}  // namespace mysqlshdk

#endif  // MYSQLSHDK_LIBS_DB_UTILS_CONNECTION_H_
