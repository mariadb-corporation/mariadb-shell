/*
 * Copyright (c) 2020, 2026, Oracle and/or its affiliates.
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

#include "modules/util/dump/dump_options.h"

#ifdef _WIN32
#include <io.h>
#else
#include <unistd.h>
#endif
#include <mutex>

#include <algorithm>
#include <iterator>

#include "modules/util/common/dump/server_features.h"
#include "modules/util/common/dump/utils.h"
#include "mysqlshdk/include/shellcore/console.h"
#include "mysqlshdk/libs/db/mysql/result.h"
#include "mysqlshdk/libs/storage/utils.h"
#include "mysqlshdk/libs/utils/shell_naming.h"
#include "mysqlshdk/libs/utils/strformat.h"
#include "mysqlshdk/libs/utils/utils_general.h"
#include "mysqlshdk/libs/utils/utils_lexing.h"
#include "mysqlshdk/libs/utils/utils_sqlstring.h"
#include "mysqlshdk/libs/utils/utils_string.h"
#include "mysqlshdk/libs/utils/version.h"

namespace mysqlsh {
namespace dump {

Dump_options::Dump_options(const char *name, bool url_is_directory)
    : Common_options(Common_options::Config{name, "dumping to a URL", false,
                                            false, url_is_directory}) {}

const shcore::Option_pack_def<Dump_options> &Dump_options::options() {
  static const auto opts =
      shcore::Option_pack_def<Dump_options>()
          .include<Common_options>()
          .on_start(&Dump_options::on_start_unpack)
          .optional("maxRate", &Dump_options::set_string_option)
          .optional("compression", &Dump_options::set_string_option)
          .optional("defaultCharacterSet", &Dump_options::m_character_set)
          // WL17279-FR1.2: `allowDataMasking` option
          .optional("allowDataMasking", &Dump_options::m_allow_data_masking)
          .include(&Dump_options::m_dialect_unpacker)
          .on_done(&Dump_options::on_unpacked_options);

  return opts;
}

void Dump_options::on_set_session(
    const std::shared_ptr<mysqlshdk::db::ISession> &session) {
  Common_options::on_set_session(session);

  // the vendor is cached off the client-side handshake data, so this costs no
  // round trip
  m_source_is_maria_db =
      mysqlshdk::db::ServerVendor::MariaDB == session->get_server_vendor();
}

const mysqlshdk::utils::Version &Dump_options::current_version() const {
  // MariaDB version numbers are not on the Shell's version scale, so a MariaDB
  // source is measured against the MariaDB release this Shell was built from
  // - see MARIADB_DUMP_LOAD.md section 2.4
  return common::reference_version(m_source_is_maria_db);
}

void Dump_options::on_start_unpack(const shcore::Dictionary_t &options) {
  m_options = options;
}

void Dump_options::set_string_option(const std::string &option,
                                     const std::string &value) {
  if (option == "maxRate") {
    if (!value.empty()) {
      m_max_rate = mysqlshdk::utils::expand_to_bytes(value);
    }
  } else if (option == "compression") {
    if (value.empty()) {
      throw std::invalid_argument(
          "The option 'compression' cannot be set to an empty string.");
    }

    m_compression =
        mysqlshdk::storage::to_compression(value, &m_compression_options);
  } else {
    // This function should only be called with the options above.
    assert(false);
  }
}

void Dump_options::on_unpacked_options() {
  m_dialect = m_dialect_unpacker;

  if (import_table::Dialect::json() == dialect()) {
    throw std::invalid_argument("The 'json' dialect is not supported.");
  }
}

void Dump_options::on_validate() const {
  Common_options::on_validate();

  // cross-filter conflicts cannot be checked earlier, as filters are not
  // initialized at the same time
  m_filter_conflicts |= filters().tables().error_on_cross_filters_conflicts();
  m_filter_conflicts |= filters().events().error_on_cross_filters_conflicts();
  m_filter_conflicts |= filters().routines().error_on_cross_filters_conflicts();
  m_filter_conflicts |=
      filters().libraries().error_on_cross_filters_conflicts();
  m_filter_conflicts |= filters().triggers().error_on_cross_filters_conflicts();

  if (m_filter_conflicts) {
    throw std::invalid_argument("Conflicting filtering options");
  }

  validate_partitions();
  validate_target_version();

#ifdef HAVE_HEATWAVE
  // MySQL HeatWave Service is a MySQL product; every compatibility rewrite the
  // 'ocimds' option performs targets MySQL DDL. Refuse it outright rather than
  // let it run and report nonsense - see MARIADB_DUMP_LOAD.md section 1.3.
  if (m_source_is_maria_db && mds_compatibility()) {
    throw std::invalid_argument(
        "The 'ocimds' option is not supported when dumping from MariaDB.");
  }

  // The 'compatibility' options exist solely to resolve MySQL HeatWave Service
  // restrictions, and every one of them rewrites MySQL DDL or MySQL account
  // statements. None of those restrictions applies to a MariaDB source, so
  // refuse the option instead of silently rewriting DDL that was never in
  // conflict.
  if (m_source_is_maria_db && !compatibility_options().empty()) {
    throw std::invalid_argument(
        "The 'compatibility' option is not supported when dumping from "
        "MariaDB.");
  }
#endif  // HAVE_HEATWAVE
}

bool Dump_options::exists(const std::string &schema) const {
  return find_missing({schema}).empty();
}

bool Dump_options::exists(const std::string &schema,
                          const std::string &table) const {
  return find_missing(schema, {table}).empty();
}

std::set<std::string> Dump_options::find_missing(
    const std::unordered_set<std::string> &schemas) const {
  return find_missing_impl(
      "SELECT SCHEMA_NAME AS name FROM information_schema.schemata", schemas);
}

std::set<std::string> Dump_options::find_missing(
    const std::string &schema,
    const std::unordered_set<std::string> &tables) const {
  // Unlike MySQL, MariaDB lists TEMPORARY tables in information_schema.tables
  // for the session that created them. The dump utility never dumps temporary
  // tables, so they must be treated as not found here, same as on MySQL.
  return find_missing_impl(
      shcore::sqlstring("SELECT TABLE_NAME AS name "
                        "FROM information_schema.tables WHERE TABLE_SCHEMA = ? "
                        "AND TABLE_TYPE != 'TEMPORARY'",
                        0)
          << schema,
      tables);
}

std::set<std::string> Dump_options::find_missing_impl(
    const std::string &subquery,
    const std::unordered_set<std::string> &objects) const {
  std::string query =
      "SELECT n.name FROM (SELECT " +
      shcore::str_join(objects, " UNION SELECT ",
                       [&objects](const std::string &v) {
                         return (shcore::sqlstring("?", 0) << v).str() +
                                (v == *objects.begin() ? " AS name" : "");
                       });

  // o.name is an information_schema name column (utf8mb3), n.name comes from
  // string literals (the connection charset, utf8mb4): compare the binary
  // representation rather than forcing a collation, see
  // Query_helper::case_sensitive_compare() for why 'COLLATE utf8_bin' is not
  // portable across servers.
  query += ") AS n LEFT JOIN (" + subquery +
           ") AS o ON STRCMP(CAST(o.name AS BINARY), n.name)=0 "
           "WHERE o.name IS NULL";

  const auto result = session()->query(query);
  std::set<std::string> missing;

  while (const auto row = result->fetch_one()) {
    missing.emplace(row->get_string(0));
  }

  return missing;
}

void Dump_options::set_where_clause(
    const std::map<std::string, std::string> &where) {
  std::string schema;
  std::string table;

  for (const auto &w : where) {
    schema.clear();
    table.clear();

    shcore::parse_schema_and_object(w.first,
                                    "table name key of the 'where' option",
                                    "table", &schema, &table);

    set_where_clause(schema, table, w.second);
  }
}

void Dump_options::set_where_clause(const std::string &schema,
                                    const std::string &table,
                                    const std::string &where) {
  if (where.empty()) {
    return;
  }

  // prevent SQL injection
  mysqlshdk::utils::SQL_iterator it{where};
  int parentheses = 0;

  const auto throw_error = [&schema, &table, &where]() {
    throw std::invalid_argument("Malformed condition used for table '" +
                                schema + "'.'" + table + "': " + where);
  };

  while (it.valid()) {
    const auto token = it.next_token();

    if (shcore::str_caseeq("(", token)) {
      ++parentheses;
    } else if (shcore::str_caseeq(")", token)) {
      --parentheses;

      if (parentheses < 0) {
        throw_error();
      }
    }
  }

  if (parentheses != 0) {
    throw_error();
  }

  m_where[schema][table] = '(' + where + ')';
}

void Dump_options::set_partitions(
    const std::map<std::string, std::unordered_set<std::string>> &partitions) {
  std::string schema;
  std::string table;

  for (const auto &p : partitions) {
    schema.clear();
    table.clear();

    shcore::parse_schema_and_object(p.first,
                                    "table name key of the 'partitions' option",
                                    "table", &schema, &table);

    set_partitions(schema, table, p.second);
  }
}

void Dump_options::set_partitions(
    const std::string &schema, const std::string &table,
    const std::unordered_set<std::string> &partitions) {
  if (partitions.empty()) {
    return;
  }

  m_partitions[schema][table] = partitions;
}

const std::string &Dump_options::where(const std::string &schema,
                                       const std::string &table) const {
  static std::string def;

  const auto s = m_where.find(schema);

  if (m_where.end() == s) {
    return def;
  }

  const auto t = s->second.find(table);

  if (s->second.end() == t) {
    return def;
  }

  return t->second;
}

void Dump_options::validate_partitions() const {
  bool valid = true;
  const auto console = current_console();

  for (const auto &schema : m_partitions) {
    for (const auto &table : schema.second) {
      if (!filters().tables().is_included(schema.first, table.first)) {
        // the table is not going to be dumped anyway (its schema or the table
        // itself is excluded), so there is nothing to validate its partitions
        // against - the 'where' option is tolerant of this in the same way,
        // by simply never consulting an entry for a table that is not dumped
        log_warning(
            "Table '%s'.'%s' is not going to be dumped, 'partition' option "
            "was ignored for this table",
            schema.first.c_str(), table.first.c_str());
        continue;
      }

      if (!exists(schema.first, table.first)) {
        log_warning(
            "Table '%s'.'%s' does not exist, 'partition' option was ignored "
            "for this table",
            schema.first.c_str(), table.first.c_str());
        continue;
      }

      // MariaDB refuses partition selection on a system-versioned table (error
      // 1726), so such a table is always dumped whole, as its current rows
      // (MARIADB_DUMP_LOAD.md section 5.4). Asking for some of its partitions
      // cannot be honoured, and ignoring the request would hand back a dump
      // other than the one asked for - for the HISTORY partition, the opposite
      // of what it holds.
      if (m_source_is_maria_db &&
          session()
              ->query(shcore::sqlformat(
                  "SELECT 1 FROM information_schema.tables WHERE "
                  "TABLE_SCHEMA=? AND TABLE_NAME=? AND "
                  "TABLE_TYPE='SYSTEM VERSIONED'",
                  schema.first, table.first))
              ->fetch_one()) {
        console->print_error(shcore::str_format(
            "Table '%s'.'%s' is system-versioned, and MariaDB does not allow "
            "selecting its partitions. Remove it from the 'partitions' option "
            "to dump the whole table (its current rows).",
            schema.first.c_str(), table.first.c_str()));
        valid = false;
        continue;
      }

      const auto condition = shcore::sqlformat(
          "PARTITION_NAME IS NOT NULL AND TABLE_SCHEMA=? AND TABLE_NAME=?",
          schema.first, table.first);
      const auto missing = find_missing_impl(
          "SELECT PARTITION_NAME AS name FROM information_schema.partitions "
          "WHERE " +
              condition +
              " UNION SELECT SUBPARTITION_NAME FROM "
              "information_schema.partitions WHERE SUB" +
              condition,
          table.second);

      if (!missing.empty()) {
        console->print_error(
            "Following partitions were not found in table '" + schema.first +
            "'.'" + table.first +
            "': " + shcore::str_join(missing, ", ", [](const std::string &p) {
              return "'" + p + "'";
            }));
        valid = false;
      }
    }
  }

  if (!valid) {
    throw std::invalid_argument("Invalid partitions");
  }
}

void Dump_options::set_target_version(const mysqlshdk::utils::Version &version,
                                      bool fatal) {
  m_target_version = version;
  m_target_version_is_fatal = fatal;

  // The checks below are a MySQL version policy, and the vendor is not known
  // yet when targetVersion arrives as a user option - options are unpacked
  // before the session is set. Validation therefore happens in on_validate(),
  // which runs after set_session().
}

void Dump_options::validate_target_version() const {
  if (!m_target_version.has_value()) {
    return;
  }

  const auto &version = *m_target_version;
  std::string error;

  if (m_source_is_maria_db) {
    // MariaDB versions are not on MySQL's scale, so neither the MDS minimum nor
    // the supported-MySQL-servers list means anything here. The one question
    // that does carry over is whether this Shell knows the target at all.
    if (const auto &reference = common::reference_version(true);
        version > reference) {
      // say what the option means here: a Shell version, which is what the
      // option takes for a MySQL source, is the easy mistake to make
      error = "Target MariaDB version '" + version.get_base() +
              "' is newer than the MariaDB version this Shell was built "
              "against (" +
              reference.get_base() +
              "). When dumping from MariaDB, the 'targetVersion' option "
              "takes a MariaDB server version.";
    }
  } else if (const auto k_minimum_version = mysqlshdk::utils::Version(8, 0, 25);
             version < k_minimum_version) {
    // 8.0.25 is the minimum MDS version we support
    error = "Target MySQL version '" + version.get_base() +
            "' is older than the minimum version '" +
            k_minimum_version.get_base() +
            "' supported by this version of " +
            shcore::k_shell_product_name;
  } else if (!mysqlshdk::utils::version::is_supported_server(version)) {
    error = "Target MySQL version '" + version.get_base() +
            "' is not supported by this version of " +
            shcore::k_shell_product_name +
            ". Supported MySQL Server versions are " +
            mysqlshdk::utils::version::supported_servers();
  }

  if (!error.empty()) {
    if (m_target_version_is_fatal) {
      throw std::invalid_argument{error};
    } else {
      current_console()->print_warning(error);
    }
  }
}

}  // namespace dump
}  // namespace mysqlsh
