/*
 * Copyright (c) 2026, 2027, MariaDB plc.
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

#ifndef MYSQLSHDK_LIBS_MRS_METADATA_H_
#define MYSQLSHDK_LIBS_MRS_METADATA_H_

// Access to the MRS metadata schema (`mariadb_rest_service`): the
// common pieces, the REST services and the REST schemas. The other object
// types are in metadata_rest_objects.h, metadata_auth.h and
// metadata_content.h.
//
// The functions take the session explicitly and know nothing about the
// current service or schema; that is the executor's business.

#include <compare>
#include <cstdint>
#include <map>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

#include "mysqlshdk/libs/mrs/db_session.h"
#include "mysqlshdk/libs/mrs/json.h"
#include "mysqlshdk/libs/mrs/sql.h"

namespace mrs {
namespace metadata {

// -- Common ---------------------------------------------------------------

struct Version {
  int major = 0;
  int minor = 0;
  int patch = 0;

  std::string str() const {
    return std::to_string(major) + "." + std::to_string(minor) + "." +
           std::to_string(patch);
  }
  friend auto operator<=>(const Version &, const Version &) = default;
};

// The version of the metadata schema this module deploys and expects.
inline constexpr Version k_schema_version{5, 0, 1};
// The oldest major version this module can manage: ids are UUIDs since 5.0.0.
inline constexpr int k_supported_major_version = 5;

// -- The metadata schema name ------------------------------------------------
//
// A metadata schema is named k_default_metadata_schema, optionally with a
// prefix and a postfix, e.g. acme_mariadb_rest_service_eu: a cloud provider
// can deploy one per customer into the same server. Its roles carry the same
// prefix and postfix: acme_mariadb_rest_service_admin_eu.

// The prefix and postfix of a metadata schema name.
struct Schema_name_parts {
  std::string prefix;   // empty or a letter or _, then letters, digits, _
  std::string postfix;  // empty or _, then letters, digits, _
};

// The parts of a metadata schema name; nothing when the name does not
// contain the default name exactly once or a part has other characters.
std::optional<Schema_name_parts> schema_name_parts(std::string_view name);

// Throws unless the name is a valid metadata schema name.
void check_metadata_schema_name(std::string_view name);

// A role of the session's metadata schema, e.g. role_name(session,
// "data_provider") is acme_mariadb_rest_service_data_provider_eu.
std::string role_name(const Db_session *session, std::string_view role);

// The metadata schemas the session can see: names with valid parts that
// hold an msm_schema_version view. INFORMATION_SCHEMA only lists the
// schemas the account has privileges on (through its active roles).
std::vector<std::string> find_metadata_schemas(Db_session *session);

// The metadata schema to use when none was chosen with USE REST METADATA
// SCHEMA: the default name if visible, else the only one visible, else
// (none deployed yet) the default name. Throws when several are visible.
std::string resolve_metadata_schema(Db_session *session);

// Whether the session's metadata schema exists at all.
bool schema_exists(Db_session *session);

// The version of the deployed schema, from the msm_schema_version view (or
// the schema_version view of versions before 4.0.0). Throws when there is
// none. The name of the view that answered is stored in `view`, if given.
Version schema_version(Db_session *session, std::string *view = nullptr);

// Throws a descriptive error unless the metadata schema is present and of
// a version this module can work with. Returns that version; the name of
// its version view is stored in `view`, if given.
Version check_schema(Db_session *session, std::string *view = nullptr);

// The newest id and the number of rows of the audit log. Ids follow the
// order the rows were inserted in, not the order their transactions
// committed: with concurrent writers, and much more so on a Galera cluster
// with several write nodes, a row with a lower id can become visible after
// a higher one. That leaves MAX(id) unchanged but raises the count.
struct Audit_log_mark {
  int64_t max_id = 0;
  int64_t rows = 0;
  bool operator==(const Audit_log_mark &) const = default;
};

// What the checks before each REST statement depend on, read in one query:
// the session's sql_mode, the schema version and the audit log mark. Every
// change of a service or schema writes an audit log row (triggers), so an
// unchanged mark means a current service or schema checked before still
// exists. A redeployment changes the version, not the audit log.
struct Metadata_fingerprint {
  std::string sql_mode;
  // false when the schema, its version view or the audit log could not be
  // read; version and audit are unset then.
  bool valid = false;
  std::optional<Version> version;
  Audit_log_mark audit;
};
Metadata_fingerprint read_fingerprint(Db_session *session,
                                      std::string_view version_view);

// A new id from the get_sequence_id() function. Ids are fetched in growing
// batches and kept in the session's id pool.
Id new_id(Db_session *session);

// Whether a metadata table has a row with the id in the given id column.
bool row_exists(Db_session *session, std::string_view table, const Id &id,
                std::string_view column = "id");

// The ids and names used as "enabled" captions in SHOW output.
std::string enabled_caption(int enabled);

// The developers of a service's in_development JSON ($.developers).
std::vector<std::string> developers_of(
    const std::optional<std::string> &in_development);

// The developer list of a service formatted as `a,'b c'@`, sorted, for
// messages. Its order is the metadata's for ASCII names only, so lookups do
// not compare against it (see find_service()). Empty for no developers.
std::string format_developers(std::vector<std::string> developers);

// A request path (/a/b) is returned as is; anything else is backtick quoted.
std::string quote_request_path(std::string_view path);

// Appends `    KEY value` for a JSON option document in SHOW CREATE output
// (pretty printed, indented by 4). Returns the empty string for no value.
std::string format_json_entry(std::string_view key,
                              const std::optional<std::string> &json);

// Appends the SET of the options column of a metadata row to an UPDATE,
// honouring MERGE OPTIONS: merged into existing options, replaced when
// there are none yet.
void set_json_options(Db_session *session, sql::Update *update,
                      std::string_view table, const Id &id,
                      const std::string &options, bool merge);

// -- Services -------------------------------------------------------------

struct Service {
  Id id;
  Id url_host_id;
  std::optional<Id> parent_id;
  std::string url_host_name;
  std::string url_context_root;
  std::string url_protocol;  // HTTP, HTTPS or HTTP,HTTPS
  std::string name;
  int enabled = 1;
  bool published = false;
  std::optional<std::string> comments;
  std::optional<std::string> options;   // JSON text
  std::optional<std::string> metadata;  // JSON text
  std::string auth_path;
  std::optional<std::string> auth_completed_url;
  std::optional<std::string> auth_completed_url_validation;
  std::optional<std::string> auth_completed_page_content;
  std::optional<std::string> in_development;  // JSON text, {"developers": [...]}
  std::vector<std::string> developers;         // from in_development
  std::string host_ctx;                        // host + url_context_root
  std::string full_service_path;  // developers@ + host + url_context_root
  std::vector<std::string> auth_apps;  // names of the linked auth apps
};

// The service with the given id.
std::optional<Service> get_service(Db_session *session, const Id &id);

// The service with the given request path. With no developers only a
// service that is not in development matches; with developers the one in
// development for exactly those developers.
std::optional<Service> find_service(Db_session *session,
                                    std::string_view url_context_root,
                                    const std::vector<std::string> &developers);

// All services, ordered by request path.
std::vector<Service> get_services(Db_session *session);

// The services an auth app is linked to.
std::vector<Service> get_services_of_auth_app(Db_session *session,
                                              const Id &auth_app_id);

// -- Daemons --------------------------------------------------------------
//
// The MariaDB REST Daemon instances serving the REST services; each one
// registers itself in the rest_daemon table of the metadata.

struct Daemon {
  Id id;
  std::string name;
  std::string address;
  std::string product_name;
  std::optional<std::string> version;
  std::optional<std::string> last_check_in;
  bool active = false;  // checked in within the last 10 seconds
  std::optional<std::string> developer;   // options.developer
  std::optional<std::string> attributes;  // JSON text
  std::optional<std::string> options;     // JSON text
};

// All daemons, ordered by id.
std::vector<Daemon> get_daemons(Db_session *session);
std::optional<Daemon> get_daemon(Db_session *session, const Id &id);

// The services a daemon serves (the rest_daemon_services view).
std::vector<Service> get_services_of_daemon(Db_session *session,
                                            const Id &id);

// Deletes a daemon with its status reports and log entries.
void delete_daemon(Db_session *session, const Id &id);

// The values of a service to create. Unset fields take the column defaults.
struct Service_definition {
  std::string url_context_root;
  std::vector<std::string> developers;
  std::optional<bool> enabled;
  std::optional<bool> published;
  std::optional<std::string> url_protocol;
  std::optional<std::string> comments;
  std::optional<std::string> options;  // JSON; the default options when unset
  std::optional<std::string> metadata;
  std::optional<std::string> auth_path;
  std::optional<std::string> auth_completed_url;
  std::optional<std::string> auth_completed_url_validation;
  std::optional<std::string> auth_completed_page_content;
};

// Inserts a service, creating the (empty) url_host entry when needed.
// Returns its id. Throws for the reserved path /mrs.
Id add_service(Db_session *session, const Service_definition &definition);

// CREATE OR REPLACE REST SERVICE on an existing service: writes all its
// settings anew from the definition (an absent one takes its default, as
// for a new service), in place. Its id, path, developers, schemas, content
// sets, roles and auth app links stay.
void replace_service(Db_session *session, const Id &id,
                     const Service_definition &definition);

// The changes ALTER REST SERVICE makes. An unset field is left alone; a
// field set to nullopt inside the outer optional is set to NULL.
struct Service_changes {
  std::optional<std::string> url_context_root;
  std::optional<std::vector<std::string>> developers;  // empty: not in development
  std::optional<bool> enabled;
  std::optional<bool> published;
  std::optional<std::string> url_protocol;
  std::optional<std::string> comments;
  std::optional<std::string> options;
  bool merge_options = false;
  std::optional<std::string> metadata;
  std::optional<std::optional<std::string>> auth_path;
  std::optional<std::optional<std::string>> auth_completed_url;
  std::optional<std::optional<std::string>> auth_completed_url_validation;
  std::optional<std::optional<std::string>> auth_completed_page_content;
};

void update_service(Db_session *session, const Id &id,
                    const Service_changes &changes);

void delete_service(Db_session *session, const Id &id);

// The CREATE OR REPLACE REST SERVICE statement of a service, optionally
// followed by the statements of its roles and schemas (database endpoints)
// and content sets (static and dynamic endpoints).
std::string service_create_statement(Db_session *session,
                                     const Service &service,
                                     bool include_database_endpoints,
                                     bool include_static_endpoints,
                                     bool include_dynamic_endpoints);

// Copies a service under a new request path: its schemas and objects, its
// content sets with the links of their scripts and triggers, its auth app
// links, roles, user groups and user hierarchy types. The privileges of the
// global roles are not copied. Returns the new id.
Id clone_service(Db_session *session, const Service &service,
                 const std::string &new_url_context_root,
                 const std::vector<std::string> &new_developers);

// -- Schemas --------------------------------------------------------------

struct Schema {
  Id id;
  Id service_id;
  std::string name;  // the database schema
  std::string schema_type;  // DATABASE_SCHEMA or SCRIPT_MODULE
  std::string request_path;
  bool requires_auth = false;
  int enabled = 1;
  bool internal = false;
  std::optional<int64_t> items_per_page;
  std::optional<std::string> comments;
  std::optional<std::string> options;
  std::optional<std::string> metadata;
  std::string host_ctx;  // of the service
};

std::optional<Schema> get_schema(Db_session *session, const Id &id);
std::optional<Schema> find_schema(Db_session *session, const Id &service_id,
                                  std::string_view request_path);
std::vector<Schema> get_schemas(Db_session *session, const Id &service_id);

struct Schema_definition {
  Id service_id;
  std::string name;
  std::optional<std::string> request_path;  // defaults to /<name>
  std::optional<bool> requires_auth;
  std::optional<int> enabled;
  std::optional<int64_t> items_per_page;
  std::optional<std::string> comments;
  std::optional<std::string> options;
  std::optional<std::string> metadata;
  std::string schema_type = "DATABASE_SCHEMA";
  bool internal = false;
  std::optional<Id> id;  // a fixed id, for cloning
};

// Inserts a schema. For a DATABASE_SCHEMA the database schema has to
// exist; its name is taken as the server reports it.
Id add_schema(Db_session *session, const Schema_definition &definition);

// CREATE OR REPLACE REST SCHEMA on an existing schema: writes its database
// schema and settings anew from the definition (an absent setting takes its
// default, as for a new schema), in place. Its id, service, request path and
// REST objects stay. Throws when the database schema changes while the
// schema has REST objects.
void replace_schema(Db_session *session, const Schema &schema,
                    const Schema_definition &definition);

// The page size of a REST schema that names none
inline constexpr int64_t k_default_items_per_page = 25;

struct Schema_changes {
  std::optional<Id> service_id;
  std::optional<std::string> name;
  std::optional<std::string> request_path;
  std::optional<bool> requires_auth;
  std::optional<int> enabled;
  std::optional<int64_t> items_per_page;
  std::optional<std::string> comments;
  std::optional<std::string> options;
  bool merge_options = false;
  std::optional<std::string> metadata;
};

// Throws when the database schema (name) changes while the schema has REST
// objects.
void update_schema(Db_session *session, const Schema &schema,
                   const Schema_changes &changes);

void delete_schema(Db_session *session, const Id &id);

// The CREATE OR REPLACE REST SCHEMA statement, optionally followed by the
// statements of its objects. With on_current_service, the
// statement names no service (ON SERVICE ...) and acts on the current one,
// as in the script of SHOW CREATE REST SERVICE ... INCLUDING ... ENDPOINTS.
std::string schema_create_statement(Db_session *session, const Schema &schema,
                                    bool include_database_endpoints,
                                    bool on_current_service = false);

// Copies a schema with its objects into another service. Adds the ids of
// the objects and of their copies to rest_object_ids when it is given.
Id clone_schema(Db_session *session, const Schema &schema,
                const Id &new_service_id,
                std::map<Id, Id> *rest_object_ids = nullptr);

// -- Database schema (INFORMATION_SCHEMA) ---------------------------------

// The name of a database schema as the server reports it, or nullopt.
std::optional<std::string> database_schema_name(Db_session *session,
                                                std::string_view name);

// Whether two database schema names name the same schema, compared as the
// server compares them: exactly with lower_case_table_names = 0, else
// case-insensitively.
bool same_database_schema(Db_session *session, std::string_view a,
                          std::string_view b);

}  // namespace metadata
}  // namespace mrs

#endif  // MYSQLSHDK_LIBS_MRS_METADATA_H_
