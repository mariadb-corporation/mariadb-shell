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

#ifndef MODULES_UTIL_DUMP_INSTANCE_CACHE_H_
#define MODULES_UTIL_DUMP_INSTANCE_CACHE_H_

#include <cinttypes>
#include <functional>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#include "mysqlshdk/libs/db/column.h"
#include "mysqlshdk/libs/db/filtering_options.h"
#include "mysqlshdk/libs/db/query_helper.h"
#include "mysqlshdk/libs/db/session.h"
#include "mysqlshdk/libs/parser/mysql_parser_utils.h"
#include "mysqlshdk/libs/utils/utils_general.h"
#include "mysqlshdk/libs/utils/version.h"

#include "modules/util/common/dump/server_info.h"

namespace mysqlshdk::db {
class SHCORE_PUBLIC IRow;
}

namespace mysqlsh {
namespace dump {

struct Instance_cache {
  struct Column {
    std::string name;
    std::string quoted_name;
    bool csv_unsafe = false;
    bool generated = false;
    bool auto_increment = false;
    bool nullable = true;
    mysqlshdk::db::Type type = mysqlshdk::db::Type::Null;
#ifdef HAVE_HEATWAVE
    bool is_innodb_vector_store_column = false;
#endif  // HAVE_HEATWAVE
    std::string collation;
    bool masking_policy = false;
  };

  class Index final {
   public:
    Index() = default;

    Index(const Index &) = default;
    Index(Index &&) = default;

    Index &operator=(const Index &) = default;
    Index &operator=(Index &&) = default;

    ~Index() = default;

    inline const std::vector<const Column *> &columns() const {
      return m_columns;
    }

    inline const std::string &columns_sql() const { return m_columns_sql; }

    inline const std::string &quoted_name() const { return m_quoted_name; }

    void set_name(const std::string &name);

    void add_column(const Column *column);

   private:
    std::string m_quoted_name;

    std::vector<const Column *> m_columns;

    std::string m_columns_sql;
  };

  struct Histogram {
    std::string column;
    std::size_t buckets = 0;
  };

  struct Partition {
    std::string name;
    std::string quoted_name;
    uint64_t row_count = 0;
    uint64_t average_row_length = 0;
  };

  struct Table {
    uint64_t row_count = 0;
    uint64_t average_row_length = 0;
    std::string engine;
    // upper case name of the secondary engine
    std::string secondary_engine;
    std::string create_options;
    std::string comment;
    std::string collation;
    std::unordered_map<std::string, Index> indexes;
    const Index *primary_key = nullptr;
    // indexes are ordered to ensure repeatability of the selection algorithm
    std::vector<const Index *> primary_key_equivalents;
    std::vector<const Index *> unique_keys;
    std::vector<const Column *> columns;
    std::vector<Column> all_columns;
    std::vector<Histogram> histograms;
    std::vector<std::string> triggers;  // order of triggers is important
    std::vector<Partition> partitions;
#ifdef HAVE_HEATWAVE
    bool is_innodb_vector_store_table = false;
#endif  // HAVE_HEATWAVE
    bool has_masking_policy = false;
    // MariaDB, I_S.TABLES reports TABLE_TYPE='SYSTEM VERSIONED' - the table
    // keeps superseded row versions of its own
    bool system_versioned = false;
    // MariaDB, I_S.KEY_PERIOD_USAGE - a unique constraint declared WITHOUT
    // OVERLAPS over an application-time period, which makes the table refuse
    // REPLACE
    bool period_unique_key = false;
  };

  struct View : public Table {
    std::string character_set_client;
    std::string collation_connection;
    std::set<mysqlshdk::parser::Table_reference> table_references;
  };

  struct Parameter {
    std::string name;
    std::string collation;
  };

  struct Routine {
    struct Library_reference {
      std::string schema;
      std::string library;
      bool exists;
    };

    std::vector<Library_reference> library_references;
    std::vector<Parameter> parameters;
    Parameter return_value;
  };

  struct Schema {
    std::string default_collation;
    std::unordered_map<std::string, Table> tables;
    std::unordered_map<std::string, Table *> tables_lowercase;
    std::unordered_map<std::string, View> views;
    std::unordered_map<std::string, View *> views_lowercase;
    std::unordered_set<std::string> events;
    std::unordered_map<std::string, Routine> functions;
    std::unordered_map<std::string, Routine> procedures;
    std::unordered_set<std::string> libraries;
    // MariaDB only, Oracle-mode packages. They are routines - I_S.ROUTINES
    // reports them and the routine filters select them - but they have their
    // own namespace, so a package and a function may share a name, and they
    // take no parameters of their own
    std::unordered_set<std::string> packages;
    std::unordered_set<std::string> package_bodies;
    // MariaDB only, sequences share the table namespace and are filtered as
    // tables, but they hold no data of their own
    std::unordered_set<std::string> sequences;
  };

  struct Stats {
    uint64_t schemas = 0;
    uint64_t tables = 0;
    uint64_t views = 0;
    uint64_t events = 0;
    uint64_t routines = 0;
    uint64_t libraries = 0;
    uint64_t sequences = 0;
    uint64_t triggers = 0;
    uint64_t users = 0;
  };

  bool has_ndbinfo = false;
  bool has_library_ddl = false;
#ifdef HAVE_HEATWAVE
  bool has_innodb_vector_store_tables = false;
#endif  // HAVE_HEATWAVE
  bool has_masking_policy_tables = false;
#ifdef HAVE_HEATWAVE
  uint64_t innodb_vector_store_tables = 0;
#endif  // HAVE_HEATWAVE
  uint64_t masking_policy_tables = 0;
  std::string user;
  std::string hostname;
  common::Server_info server;

  std::unordered_set<std::string> data_masking_policies;

  std::unordered_map<std::string, Schema> schemas;
  std::unordered_map<std::string, Schema *> schemas_lowercase;
  std::vector<shcore::Account> users;
  std::vector<shcore::Account> roles;

  Stats total;
  Stats filtered;
};

class Instance_cache_builder final {
  using Filtering_options = mysqlshdk::db::Filtering_options;

 public:
  using Partition_filters = std::unordered_map<
      std::string,
      std::unordered_map<std::string, std::unordered_set<std::string>>>;

  Instance_cache_builder() = delete;

  Instance_cache_builder(
      const std::shared_ptr<mysqlshdk::db::ISession> &session,
      const Filtering_options &filters, Instance_cache &&cache = {});

  Instance_cache_builder(const Instance_cache_builder &) = delete;
  Instance_cache_builder(Instance_cache_builder &&) = default;

  ~Instance_cache_builder() = default;

  Instance_cache_builder &operator=(const Instance_cache_builder &) = delete;
  Instance_cache_builder &operator=(Instance_cache_builder &&) = delete;

  Instance_cache_builder &metadata(const Partition_filters &partitions);

  Instance_cache_builder &data_masking_policies();

  Instance_cache_builder &users();

  Instance_cache_builder &events();

  Instance_cache_builder &routines();

  Instance_cache_builder &libraries();

  Instance_cache_builder &triggers();

  Instance_cache_builder &binlog_info();

  Instance_cache build();

 private:
  using Object_filters = Filtering_options::Object_filters::Filter;
  using Trigger_filters = Filtering_options::Trigger_filters::Filter;

  using Iterate_schema = mysqlshdk::db::Iterate_schema;
  using Iterate_table = mysqlshdk::db::Iterate_table;

  // schema -> table (or view) -> ordinal position -> column
  using Column_map = std::unordered_map<
      std::string,
      std::unordered_map<std::string,
                         std::map<uint64_t, Instance_cache::Column>>>;

  void filter_schemas();

  void filter_tables();

  void fetch_metadata(const Partition_filters &partitions);

  void fetch_version();

  void fetch_server_metadata();

  void fetch_ndbinfo();

  void fetch_view_metadata();

  void fetch_columns();

  void fetch_json_check_constraints(Column_map *table_columns);

  void fetch_table_indexes();

  void fetch_table_histograms();

  void fetch_table_partitions(const Partition_filters &partitions);

  void fetch_routine_parameters();

  void iterate_schemas(
      const Iterate_schema &info,
      const std::function<void(const std::string &, Instance_cache::Schema *,
                               const mysqlshdk::db::IRow *)> &callback);

  void iterate_tables(
      const Iterate_table &info,
      const std::function<void(const std::string &, const std::string &,
                               Instance_cache::Table *,
                               const mysqlshdk::db::IRow *)> &callback);

  void iterate_views(
      const Iterate_table &info,
      const std::function<void(const std::string &, const std::string &,
                               Instance_cache::View *,
                               const mysqlshdk::db::IRow *)> &callback);

  void iterate_tables_and_views(
      const Iterate_table &info,
      const std::function<void(const std::string &, const std::string &,
                               Instance_cache::Table *,
                               const mysqlshdk::db::IRow *)> &table_callback,
      const std::function<void(const std::string &, const std::string &,
                               Instance_cache::View *,
                               const mysqlshdk::db::IRow *)> &view_callback);

  inline bool has_tables() const { return m_has_tables; }

  inline void set_has_tables() { m_has_tables = true; }

  inline bool has_views() const { return m_has_views; }

  inline void set_has_views() { m_has_views = true; }

  inline std::shared_ptr<mysqlshdk::db::IResult> query(
      std::string_view sql) const {
    return m_session->query(sql);
  }

  /**
   * Counts the number of rows in the given information_schema table, optionally
   * using a condition.
   *
   * @param table Name of the information_schema table.
   * @param where Optional condition.
   * @param column Optional column to use to do the counting.
   *
   * @returns The number of rows.
   */
  uint64_t count(const std::string &table, const std::string &where = {},
                 const std::string &column = "*") const;

  /**
   * Counts the number of rows in the given information_schema table matching
   * the schema filter, optionally using an additional condition.
   *
   * @param info Information about the information_schema table.
   * @param where Optional condition.
   *
   * @returns The number of rows.
   */
  uint64_t count(const Iterate_schema &info,
                 const std::string &where = {}) const;

  /**
   * Counts the number of rows in the given information_schema table matching
   * the table filter, optionally using an additional condition.
   *
   * @param info Information about the information_schema table.
   * @param where Optional condition.
   *
   * @returns The number of rows.
   */
  uint64_t count(const Iterate_table &info,
                 const std::string &where = {}) const;

  void initialize_lowercase_names();

  /**
   * MariaDB stores the schema of a routine or an event lower-cased whenever
   * lower_case_table_names is non-zero, while with lower_case_table_names=2 the
   * schema of a table keeps its case. Then the schema column of such a view
   * does not match the schema names in the cache or in the filters, and
   * everything in a schema with an upper-case name is silently left out.
   *
   * In that case, this changes the query to read the schema name from
   * information_schema.schemata, which holds the case the schema was created
   * with. Otherwise the query is left unchanged.
   *
   * @param info Information about the information_schema table, its
   *        schema_column holds the lower-cased schema name. Must be called
   *        before any filter is built from it.
   */
  void use_schemata_case(Iterate_schema *info) const;

  std::vector<shcore::Account> fetch_users() const;

  std::vector<shcore::Account> fetch_roles() const;

  void add_granted_roles();

  void fetch_period_unique_keys();

  std::vector<shcore::Account> fetch_users(const std::string &select,
                                           const std::string &where) const;

  uint64_t count_users() const;

  std::shared_ptr<mysqlshdk::db::ISession> m_session;

  Instance_cache m_cache;

  mysqlshdk::db::Query_helper m_query_helper;

  const Filtering_options &m_filters;

  std::string m_schema_filter;

  std::string m_table_filter;

  bool m_has_tables = false;

  bool m_has_views = false;
};

}  // namespace dump
}  // namespace mysqlsh

#endif  // MODULES_UTIL_DUMP_INSTANCE_CACHE_H_
