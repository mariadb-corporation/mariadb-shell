/*
 * Copyright (c) 2026, Oracle and/or its affiliates.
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

#include "modules/util/common/dump/server_features.h"

#include <mysqld_error.h>

#include "mysqlshdk/libs/utils/utils_string.h"

namespace mysqlsh {
namespace dump {
namespace common {

namespace {

using mysqlshdk::utils::Version;

/**
 * A feature MySQL has from the given version on, and MariaDB does not have at
 * all. This is the shape of most of the gates in the dump & load code.
 */
inline bool mysql_only(const Server_version &v, uint32_t since) {
  return !v.is_maria_db && v.number.numeric() >= since;
}

/**
 * A feature only MariaDB has, from the given version on.
 */
inline bool maria_db_only(const Server_version &v, uint32_t since) {
  return v.is_maria_db && v.number.numeric() >= since;
}

// MariaDB grew roles in 10.0.5
constexpr uint32_t k_maria_db_roles = 100005;

}  // namespace

const Version &reference_version(bool is_maria_db) {
  return is_maria_db ? mysqlshdk::utils::k_build_server_version
                     : mysqlshdk::utils::k_shell_version;
}

bool produces_maria_db_dialect(bool source_is_maria_db) {
#ifdef MARIADB_BUILD
  return source_is_maria_db;
#else   // !MARIADB_BUILD
  // mirrors the 5.6 remap in server_version() - a MySQL build always writes
  // MySQL-shaped dumps, whatever it read them from
  (void)source_is_maria_db;
  return false;
#endif  // !MARIADB_BUILD
}

bool supports_lock_instance_for_backup(const Server_version &v) {
  return mysql_only(v, 80000);
}

bool supports_backup_stage(const Server_version &v) {
  return v.is_maria_db && v.number.numeric() >= 100400;
}

bool supports_flush_tables_privilege(const Server_version &v) {
  return mysql_only(v, 80023);
}

bool requires_explicit_select_privilege(const Server_version &v) {
  // the MySQL 8.0 data dictionary filters by privilege and reports what is
  // missing; everything else quietly returns fewer rows
  return !v.is_8_0;
}

bool requires_super_to_dump_users(const Server_version &v) { return v.is_5_6; }

bool requires_select_on_mysql_to_dump_users(const Server_version &v) {
  return v.is_maria_db || v.is_8_0;
}

bool supports_show_create_user(const Server_version &v) {
  return v.is_maria_db ? v.number.numeric() >= 100200 : !v.is_5_6;
}

bool show_create_user_autocommits(const Server_version &v) {
  // BUG in some 8.0 releases: SHOW CREATE USER commits the open transaction
  return !v.is_maria_db && v.number >= Version(8, 0, 21) &&
         v.number <= Version(8, 0, 23);
}

bool supports_partial_revokes(const Server_version &v) {
  return mysql_only(v, 80016);
}

bool supports_column_statistics(const Server_version &v) { return v.is_8_0; }

bool engine_manages_external_data(const std::string &engine) {
  // MED_ENGINES in MariaDB's client/mysqldump.cc; MySQL spells MERGE's engine
  // MRG_MYISAM, MariaDB MRG_MyISAM
  return shcore::str_caseeq(engine, "MRG_MyISAM", "MRG_ISAM", "FEDERATED",
                            "CONNECT", "OQGRAPH", "SPIDER", "VP");
}

bool is_rolled_back_deadlock(int error_code,
                             mysqlshdk::db::ServerVendor vendor) {
  return ER_LOCK_DEADLOCK == error_code ||
         (mysqlshdk::db::ServerVendor::MariaDB == vendor &&
          k_maria_db_er_rollback_only == error_code);
}

bool supports_role_dumping(const Server_version &v) {
  return v.is_maria_db ? v.number.numeric() >= k_maria_db_roles : v.is_8_0;
}

bool roles_are_hostless(const Server_version &v) {
  return maria_db_only(v, k_maria_db_roles);
}

bool show_grants_expands_roles(const Server_version &v) {
  return maria_db_only(v, k_maria_db_roles);
}

bool default_role_in_show_grants(const Server_version &v) {
  return maria_db_only(v, k_maria_db_roles);
}

bool supports_library_ddl(const Server_version &v) {
  return mysql_only(v, 90200);
}

bool supports_check_constraint_checks(const Server_version &v) {
  // the version mariadb-import gates the same statement on
  return v.is_maria_db && v.number.numeric() >= 100200;
}

bool supports_sequences(const Server_version &v) {
  // FIRST_SEQUENCE_VERSION in client/mysqldump.cc
  return v.is_maria_db && v.number.numeric() >= 100300;
}

bool supports_key_period_usage(const Server_version &v) {
  // application-time periods, and the WITHOUT OVERLAPS keys over them, are
  // 10.5
  return v.is_maria_db && v.number.numeric() >= 100500;
}

bool supports_packages(const Server_version &v) {
  // the version routine_dump_param_array in client/mysqldump.cc gates the
  // PACKAGE and PACKAGE BODY entries on
  return v.is_maria_db && v.number.numeric() >= 100300;
}

bool json_columns_use_check_constraints(const Server_version &v) {
  // JSON became an alias for LONGTEXT + json_valid() in 10.2.7, but the
  // extended column metadata which reports such a column as JSON came with
  // 10.5.0 (MDEV-20016). Below that the server calls the column a string on
  // both paths, so there is nothing to reconcile.
  return v.is_maria_db && v.number.numeric() >= 100500;
}

bool supports_view_table_usage(const Server_version &v) {
  return mysql_only(v, 80013);
}

bool supports_optimizer_hints(const Server_version &v) { return v.is_8_0; }

bool supports_wide_bit_xor(const Server_version &v) { return v.is_8_0; }

bool supports_gtid_set_functions(const Server_version &v) {
  return mysql_only(v, 80000);
}

bool supports_set_any_definer_privilege(const Server_version &v) {
  return mysql_only(v, 80200);
}

bool supports_histograms(const Server_version &v) {
  return !v.is_maria_db && v.number > Version(8, 0, 0);
}

bool supports_parallel_index_creation(const Server_version &v) {
  return mysql_only(v, 80027);
}

bool supports_ps_current_thread_id(const Server_version &v) {
  return mysql_only(v, 80016);
}

bool supports_gipks(const Server_version &v) { return mysql_only(v, 80030); }

bool supports_invisible_pks(const Server_version &v) {
  // MySQL has had INVISIBLE columns since 8.0.23, but this option has always
  // asked for 8.0.24. MariaDB has had them since 10.3.0 - verified against
  // 12.3.2, which takes `my_row_id BIGINT UNSIGNED AUTO_INCREMENT INVISIBLE
  // PRIMARY KEY` and hides the column from SELECT * exactly as MySQL does.
  return mysql_only(v, 80024) || maria_db_only(v, 100300);
}

bool supports_invisible_pk_replication(const Server_version &v) {
  return mysql_only(v, 80032);
}

bool supports_pke_as_pk(const Server_version &v) {
  return mysql_only(v, 90700);
}

bool supports_require_primary_key(const Server_version &v) {
  return mysql_only(v, 80013);
}

bool supports_non_standard_fk_restriction(const Server_version &v) {
  return mysql_only(v, 80400);
}

bool supports_bulk_load(const Server_version &v) {
  // minimum version which supports the required syntax
  return mysql_only(v, 80400);
}

bool supports_dynamic_data_masking(const Server_version &v) {
  return mysql_only(v, 90700);
}

#ifdef HAVE_HEATWAVE
bool supports_vector_store_conversion(const Server_version &v) {
  return mysql_only(v, 90401);
}
#endif  // HAVE_HEATWAVE

bool supports_mle_component(const Server_version &v) { return !v.is_maria_db; }

}  // namespace common
}  // namespace dump
}  // namespace mysqlsh
