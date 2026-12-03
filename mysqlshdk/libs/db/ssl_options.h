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

#ifndef MYSQLSHDK_LIBS_DB_SSL_OPTIONS_H_
#define MYSQLSHDK_LIBS_DB_SSL_OPTIONS_H_

#include <string>
#include <vector>

#include "mysqlshdk/include/mysqlshdk_export.h"
#include "mysqlshdk/libs/db/utils_connection.h"
#include "mysqlshdk/libs/utils/nullable_options.h"

namespace mysqlshdk {
namespace db {

enum class SHCORE_PUBLIC Ssl_mode {
  Disabled = 1,
  Preferred = 2,
  Required = 3,
  VerifyCa = 4,
  VerifyIdentity = 5
};

struct SHCORE_PUBLIC Ssl_options : public mysqlshdk::utils::Nullable_options {
  explicit Ssl_options(
      mysqlshdk::utils::nullable_options::Comparison_mode mode = mysqlshdk::
          utils::nullable_options::Comparison_mode::CASE_INSENSITIVE);

  bool has_data() const;
  bool has_mode() const { return has_value(kSslMode); }
  bool has_ca() const { return has_value(kSslCa); }
  bool has_capath() const { return has_value(kSslCaPath); }
  bool has_cert() const { return has_value(kSslCert); }
  bool has_key() const { return has_value(kSslKey); }
  bool has_crl() const { return has_value(kSslCrl); }
  bool has_crlpath() const { return has_value(kSslCrlPath); }
  bool has_cipher() const { return has_value(kSslCipher); }
  bool has_tls_version() const { return has_value(kSslTlsVersion); }
#ifdef MARIADB_BUILD
  bool has_fp() const { return has_value(kSslFp); }
  bool has_fplist() const { return has_value(kSslFpList); }
  // A fingerprint pins the server certificate (see kSslFp).
  bool has_pinned_certificate() const { return has_fp() || has_fplist(); }
#endif
#ifndef MARIADB_BUILD
  bool has_tls_ciphersuites() const { return has_value(kSslTlsCiphersuites); }
  bool has_tls_kex() const { return has_value(kSslTlsKex); }
  bool has_force_pqc() const { return has_value(kSslForcePqc); }
  bool has_use_pqc_sign() const { return has_value(kSslUsePqcSign); }
#endif

  Ssl_mode get_mode() const;
  std::string get_mode_name() const;
  const std::string &get_ca() const { return _get(kSslCa); }
  const std::string &get_capath() const { return _get(kSslCaPath); }
  const std::string &get_cert() const { return _get(kSslCert); }
  const std::string &get_key() const { return _get(kSslKey); }
  const std::string &get_crl() const { return _get(kSslCrl); }
  const std::string &get_crlpath() const { return _get(kSslCrlPath); }
  const std::string &get_cipher() const { return _get(kSslCipher); }
  const std::string &get_tls_version() const { return _get(kSslTlsVersion); }
#ifdef MARIADB_BUILD
  const std::string &get_fp() const { return _get(kSslFp); }
  const std::string &get_fplist() const { return _get(kSslFpList); }
#endif
#ifndef MARIADB_BUILD
  const std::string &get_tls_ciphersuites() const {
    return _get(kSslTlsCiphersuites);
  }
  const std::string &get_tls_kex() const { return _get(kSslTlsKex); }
  bool get_force_pqc() const { return _get_bool(kSslForcePqc); }
  bool get_use_pqc_sign() const { return _get_bool(kSslUsePqcSign); }
#endif

  void clear_mode() { clear_value(kSslMode); }
  void clear_ca() { clear_value(kSslCa); }
  void clear_capath() { clear_value(kSslCaPath); }
  void clear_cert() { clear_value(kSslCert); }
  void clear_key() { clear_value(kSslKey); }
  void clear_crl() { clear_value(kSslCrl); }
  void clear_crlpath() { clear_value(kSslCrlPath); }
  void clear_cipher() { clear_value(kSslCipher); }
  void clear_tls_version() { clear_value(kSslTlsVersion); }
#ifdef MARIADB_BUILD
  void clear_fp() { clear_value(kSslFp); }
  void clear_fplist() { clear_value(kSslFpList); }
#endif
#ifndef MARIADB_BUILD
  void clear_tls_ciphersuites() { clear_value(kSslTlsCiphersuites); }
  void clear_tls_kex() { clear_value(kSslTlsKex); }
  void clear_force_pqc() { clear_value(kSslForcePqc); }
  void clear_use_pqc_sign() { clear_value(kSslUsePqcSign); }
#endif

  void set_mode(Ssl_mode value);
  void set_ca(const std::string &value);
  void set_capath(const std::string &value);
  void set_crl(const std::string &value);
  void set_crlpath(const std::string &value);
  void set_cipher(const std::string &value);
  void set_tls_version(const std::string &value);
#ifdef MARIADB_BUILD
  void set_fp(const std::string &value);
  void set_fplist(const std::string &value);
#endif
#ifndef MARIADB_BUILD
  void set_tls_ciphersuites(const std::string &value);
  void set_tls_kex(const std::string &value);
  void set_force_pqc(bool value);
  void set_use_pqc_sign(bool value);
#endif
  void set_cert(const std::string &value);
  void set_key(const std::string &value);

  void set(const std::string &name, const std::string &value);
  void remove(const std::string &name);
  void validate() const;

 private:
  const std::string &_get(const std::string &attribute) const;
  bool _get_bool(const std::string &attribute) const;
};

#ifdef MARIADB_BUILD
/**
 * Checks a tls-version value and returns it as Connector/C needs it: a
 * comma-separated list of TLSv1.2 and TLSv1.3, in that spelling.
 *
 * Connector/C looks for those names case-sensitively and, when it finds none,
 * allows every protocol version its TLS library does, so a misspelled value
 * would silently remove the restriction it asks for.
 *
 * TLSv1, TLSv1.0 and TLSv1.1 are left out of the result and added to
 * `ignored`, so that a list copied from an older server's @@tls_version still
 * connects, as it does with the mariadb client.
 *
 * @throws std::invalid_argument for any other version, or when no TLSv1.2 or
 * TLSv1.3 is left.
 */
SHCORE_PUBLIC std::string normalize_tls_version(
    const std::string &value, std::vector<std::string> *ignored = nullptr);
#endif

}  // namespace db
}  // namespace mysqlshdk
#endif  // MYSQLSHDK_LIBS_DB_SSL_OPTIONS_H_
