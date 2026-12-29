/*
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

#include "mysqlshdk/libs/mrs/metadata_auth.h"
#include "mysqlshdk/libs/mrs/strings.h"
#include "mysqlshdk/libs/utils/utils_general.h"

#include <openssl/evp.h>
#include <openssl/hmac.h>
#include <openssl/rand.h>

#include <algorithm>
#include <cctype>
#include <cstdint>
#include <set>
#include <stdexcept>

namespace mrs {
namespace metadata {

using sql::Value;

namespace {

// Whether a privilege's service pattern names the service with this host_ctx,
// as the REST daemon matches it (case-sensitive glob, * and ?). The daemon
// applies a service role's privileges to that service only, so for such a
// role any matching pattern means the service itself. `*` is left out: it
// names every service, so it is kept as written.
bool names_service(const std::string &pattern, const std::string &host_ctx) {
  return pattern != "*" && shcore::match_glob(pattern, host_ctx, true);
}

// -- Password hashing -----------------------------------------------------
//
// The MariaDB REST Daemon verifies MRS passwords with a SCRAM-like scheme:
// the stored key is SHA256(HMAC(PBKDF2(password, salt), "Client Key")).
// OpenSSL does the hashing, which the server links as well.

std::string sha256(std::string_view input) {
  std::string digest(EVP_MAX_MD_SIZE, '\0');
  unsigned int size = 0;
  if (EVP_Digest(input.data(), input.size(),
                 reinterpret_cast<unsigned char *>(digest.data()), &size,
                 EVP_sha256(), nullptr) != 1) {
    throw std::runtime_error("SHA-256 failed.");
  }
  digest.resize(size);
  return digest;
}

std::string hmac_sha256(std::string_view key, std::string_view data) {
  std::string mac(EVP_MAX_MD_SIZE, '\0');
  unsigned int size = 0;
  if (HMAC(EVP_sha256(), key.data(), static_cast<int>(key.size()),
           reinterpret_cast<const unsigned char *>(data.data()), data.size(),
           reinterpret_cast<unsigned char *>(mac.data()), &size) == nullptr) {
    throw std::runtime_error("HMAC-SHA256 failed.");
  }
  mac.resize(size);
  return mac;
}

// PBKDF2-HMAC-SHA256 with a derived key of one digest length.
std::string pbkdf2_sha256(std::string_view password, std::string_view salt,
                          int iterations) {
  std::string key(32, '\0');
  if (PKCS5_PBKDF2_HMAC(password.data(), static_cast<int>(password.size()),
                        reinterpret_cast<const unsigned char *>(salt.data()),
                        static_cast<int>(salt.size()), iterations, EVP_sha256(),
                        static_cast<int>(key.size()),
                        reinterpret_cast<unsigned char *>(key.data())) != 1) {
    throw std::runtime_error("PBKDF2 failed.");
  }
  return key;
}

std::string random_bytes(size_t count) {
  std::string bytes(count, '\0');
  if (RAND_bytes(reinterpret_cast<unsigned char *>(bytes.data()),
                 static_cast<int>(count)) != 1) {
    throw std::runtime_error("Could not generate a random salt.");
  }
  return bytes;
}

bool password_strength_valid(std::string_view password) {
  constexpr std::string_view special = "!#$%&'()*+,-./:;<=>?@[\\]^_`{|}~";
  bool upper = false, lower = false, digit = false, punctuation = false;
  for (const char c : password) {
    const auto uc = static_cast<unsigned char>(c);
    upper = upper || std::isupper(uc);
    lower = lower || std::islower(uc);
    digit = digit || std::isdigit(uc);
    punctuation = punctuation || special.find(c) != std::string_view::npos;
  }
  return upper && lower && digit && punctuation;
}

// Throws unless the password may be stored for an MRS user.
void check_password(const std::string &password) {
  if (password.size() < 8) {
    throw std::runtime_error(
        "The minimum authentication string length is 8 characters.");
  }
  if (!password_strength_valid(password)) {
    throw std::runtime_error(
        "The authentication string needs to contain at least one uppercase, "
        "lowercase, a special and a numeric character.");
  }
}

// -- Small helpers --------------------------------------------------------

// "text" as the Python plugin's quote_str writes it.
std::string double_quote(std::string_view text) {
  std::string result = "\"";
  for (const char c : text) {
    if (c == '\\' || c == '"' || c == '\'') result += '\\';
    result += c;
  }
  return result + "\"";
}

// Whether a JSON text holds anything worth printing in SHOW CREATE output:
// null and empty objects or arrays are left out.
bool json_has_content(const std::optional<std::string> &text) {
  if (!text || text->empty()) return false;
  const auto doc = json::try_parse(*text);
  if (!doc) return true;
  if (doc->is_null()) return false;
  if (doc->is_object()) return !doc->as_object().empty();
  if (doc->is_array()) return !doc->as_array().empty();
  return true;
}

bool contains(const std::vector<std::string> &items, const std::string &item) {
  return std::find(items.begin(), items.end(), item) != items.end();
}

// The operations in the order of the SET column, so the stored value and
// the SHOW output agree.
std::vector<std::string> canonical_operations(
    const std::vector<std::string> &operations) {
  std::vector<std::string> result;
  for (const char *name : {"CREATE", "READ", "UPDATE", "DELETE"}) {
    if (contains(operations, name)) result.emplace_back(name);
  }
  return result;
}

std::string role_service_clause(const Role &role) {
  if (!role.specific_to_service) return "ON ANY SERVICE";
  return "ON SERVICE " + format_developers(role.specific_to_service_developers) +
         quote_request_path(*role.specific_to_service);
}

// -- Queries --------------------------------------------------------------

const char *k_role_select = R"(
SELECT r.id, r.derived_from_role_id, pr.caption AS derived_from_role_caption,
    r.specific_to_service_id,
    CONCAT(h.name, s.url_context_root) AS specific_to_service_request_path,
    s.url_context_root AS specific_to_service,
    s.in_development AS specific_to_service_in_development,
    r.caption, r.description, r.options
FROM `{metadata_schema}`.`mrs_role` r
    LEFT JOIN `{metadata_schema}`.`mrs_role` pr
        ON r.derived_from_role_id = pr.id
    LEFT JOIN `{metadata_schema}`.`service` s
        ON r.specific_to_service_id = s.id
    LEFT JOIN `{metadata_schema}`.`url_host` h
        ON s.url_host_id = h.id
)";

Role role_from_row(const Db_row &row) {
  Role r;
  r.id = row["id"].as_string();
  r.derived_from_role_id = row["derived_from_role_id"].as_optional_string();
  r.derived_from_role_caption = row["derived_from_role_caption"].as_optional_string();
  r.specific_to_service_id = row["specific_to_service_id"].as_optional_string();
  r.specific_to_service = row["specific_to_service"].as_optional_string();
  r.specific_to_service_developers =
      developers_of(row["specific_to_service_in_development"].as_optional_string());
  r.specific_to_service_request_path =
      row["specific_to_service_request_path"].as_string();
  r.caption = row["caption"].as_string();
  r.description = row["description"].as_optional_string();
  r.options = row["options"].as_optional_string();
  return r;
}

std::vector<Role> query_roles(Db_session *session, const std::string &where,
                              std::vector<Value> params = {}) {
  std::string query = k_role_select;
  if (!where.empty()) query += " WHERE " + where;
  query += " ORDER BY r.caption, specific_to_service_request_path";

  std::vector<Role> roles;
  for (const auto &row : session->query(query, std::move(params)).rows) {
    roles.push_back(role_from_row(row));
  }
  return roles;
}

const char *k_privilege_select = R"(
SELECT p.id, p.role_id, r.caption AS role_caption, p.crud_operations,
    p.service_path, p.schema_path, p.object_path, p.options
FROM `{metadata_schema}`.`mrs_privilege` p
    JOIN `{metadata_schema}`.`mrs_role` r ON p.role_id = r.id
)";

Privilege privilege_from_row(const Db_row &row) {
  Privilege p;
  p.id = row["id"].as_string();
  p.role_id = row["role_id"].as_string();
  p.role_caption = row["role_caption"].as_string();
  p.crud_operations = split(row["crud_operations"].as_string(), ',', true);
  p.service_path = row["service_path"].as_string();
  p.schema_path = row["schema_path"].as_string();
  p.object_path = row["object_path"].as_string();
  p.options = row["options"].as_optional_string();
  return p;
}

// How GRANT stores privileges: one per role and paths, whose operations
// are the union of all granted on those paths. GRANT, the clone and the dump
// go through these, so they agree.

bool on_paths(const Privilege &privilege, const std::string &service_path,
              const std::string &schema_path, const std::string &object_path) {
  return privilege.service_path == service_path &&
         privilege.schema_path == schema_path &&
         privilege.object_path == object_path;
}

std::vector<std::string> merged_operations(
    std::vector<std::string> operations,
    const std::vector<std::string> &more) {
  for (const auto &operation : more) {
    if (!contains(operations, operation)) operations.push_back(operation);
  }
  return canonical_operations(operations);
}

// Adds a privilege to a role's list: merged into one on the same paths,
// which keeps its id and options
void merge_privilege(std::vector<Privilege> *privileges, Privilege privilege) {
  const auto same = std::find_if(
      privileges->begin(), privileges->end(), [&](const Privilege &p) {
        return on_paths(p, privilege.service_path, privilege.schema_path,
                        privilege.object_path);
      });
  if (same == privileges->end()) {
    privileges->push_back(std::move(privilege));
  } else {
    same->crud_operations =
        merged_operations(same->crud_operations, privilege.crud_operations);
  }
}

// The privileges of every role of a service, by role
std::map<Id, std::vector<Privilege>> get_service_role_privileges(
    Db_session *session, const Id &service_id) {
  const std::string query =
      std::string(k_privilege_select) +
      " WHERE r.specific_to_service_id = ?"
      " ORDER BY p.service_path, p.schema_path, p.object_path";

  std::map<Id, std::vector<Privilege>> privileges;
  for (const auto &row : session->query(query, {Value::id(service_id)}).rows) {
    auto privilege = privilege_from_row(row);
    privileges[privilege.role_id].push_back(std::move(privilege));
  }
  return privileges;
}

// The privileges of a role of the service with host_ctx, for the service
// under new_path: those that name the service (names_service) are moved to
// the new path, the others are kept as they are (`*` works on the new path as
// on the old one, a path of another service works on neither), and those
// that end up on the same paths (`/a` and `/a*`, or `/b` when moving to /b)
// become one, as GRANT would have made them (merge_privilege). The clone
// and the dump both go through this, so they agree.
std::vector<Privilege> privileges_under_path(std::vector<Privilege> privileges,
                                             const std::string &host_ctx,
                                             const std::string &new_path) {
  std::vector<Privilege> result;
  for (auto &privilege : privileges) {
    if (names_service(privilege.service_path, host_ctx)) {
      privilege.service_path = new_path;
    }
    merge_privilege(&result, std::move(privilege));
  }
  return result;
}

// Inserts a privilege row as GRANT writes it, the operations in canonical
// order. GRANT and the clone both go through this.
Id insert_privilege(Db_session *session, const Id &role_id,
                    const std::vector<std::string> &operations,
                    const std::string &service_path,
                    const std::string &schema_path,
                    const std::string &object_path,
                    const std::optional<std::string> &options = std::nullopt) {
  const Id id = new_id(session);
  session->execute(sql::Insert("mrs_privilege")
                       .set("id", Value::id(id))
                       .set("role_id", Value::id(role_id))
                       .set("crud_operations",
                            join(canonical_operations(operations), ","))
                       .set("service_path", service_path)
                       .set("schema_path", schema_path)
                       .set("object_path", object_path)
                       .set("options", options));
  return id;
}

const char *k_auth_app_select = R"(
SELECT a.id, a.auth_vendor_id, a.name, a.description, a.url,
    a.url_direct_auth, a.access_token, a.app_id, a.enabled,
    a.limit_to_registered_users, a.default_role_id, a.options,
    v.name AS auth_vendor
FROM `{metadata_schema}`.`auth_app` a
    LEFT JOIN `{metadata_schema}`.`auth_vendor` v
        ON v.id = a.auth_vendor_id
)";

Auth_app auth_app_from_row(const Db_row &row) {
  Auth_app a;
  a.id = row["id"].as_string();
  a.auth_vendor_id = row["auth_vendor_id"].as_string();
  a.auth_vendor = row["auth_vendor"].as_string();
  a.name = row["name"].as_string();
  a.description = row["description"].as_optional_string();
  a.url = row["url"].as_optional_string();
  a.url_direct_auth = row["url_direct_auth"].as_optional_string();
  a.access_token = row["access_token"].as_optional_string();
  a.app_id = row["app_id"].as_optional_string();
  // The column is nullable; an unset flag counts as enabled
  a.enabled = row["enabled"].is_null() || row["enabled"].as_bool();
  a.limit_to_registered_users = row["limit_to_registered_users"].as_bool();
  a.default_role_id = row["default_role_id"].as_optional_string();
  a.options = row["options"].as_optional_string();
  return a;
}

std::vector<Auth_app> query_auth_apps(Db_session *session,
                                      const std::string &where,
                                      std::vector<Value> params = {}) {
  std::string query = k_auth_app_select;
  if (!where.empty()) query += " WHERE " + where;
  query += " ORDER BY a.name";

  std::vector<Auth_app> auth_apps;
  for (const auto &row : session->query(query, std::move(params)).rows) {
    auth_apps.push_back(auth_app_from_row(row));
  }
  return auth_apps;
}

const char *k_user_select = R"(
SELECT u.id, u.auth_app_id, u.name, u.email, u.vendor_user_id,
    u.login_permitted, u.mapped_user_id, u.app_options, u.options,
    (u.auth_string IS NOT NULL) AS has_auth_string,
    a.name AS auth_app_name
FROM `{metadata_schema}`.`mrs_user` u
    JOIN `{metadata_schema}`.`auth_app` a ON a.id = u.auth_app_id
)";

User user_from_row(const Db_row &row) {
  User u;
  u.id = row["id"].as_string();
  u.auth_app_id = row["auth_app_id"].as_string();
  u.auth_app_name = row["auth_app_name"].as_string();
  u.name = row["name"].as_string();
  u.email = row["email"].as_optional_string();
  u.vendor_user_id = row["vendor_user_id"].as_optional_string();
  u.mapped_user_id = row["mapped_user_id"].as_optional_string();
  u.login_permitted = row["login_permitted"].as_bool();
  u.app_options = row["app_options"].as_optional_string();
  u.options = row["options"].as_optional_string();
  u.has_auth_string = row["has_auth_string"].as_bool();
  return u;
}

std::vector<User> query_users(Db_session *session, const std::string &where,
                              std::vector<Value> params = {},
                              const std::string &order_by = "u.name") {
  std::string query = k_user_select;
  if (!where.empty()) query += " WHERE " + where;
  query += " ORDER BY " + order_by;

  std::vector<User> users;
  for (const auto &row : session->query(query, std::move(params)).rows) {
    users.push_back(user_from_row(row));
  }
  return users;
}

// Whether users of an auth app have their password stored by MRS.
bool stores_passwords(Db_session *session, const Id &auth_app_id) {
  const auto auth_app = get_auth_app(session, auth_app_id);
  if (!auth_app) throw std::runtime_error("The auth_app was not found");
  return auth_app->auth_vendor_id == mrs_vendor_id();
}

// The OPTIONS document of a user as SHOW CREATE prints it: the stored
// options with the columns that came out of them put back.
std::string user_options_document(const User &user) {
  json::Value options = json::Value::object();
  if (user.options) {
    if (const auto doc = json::try_parse(*user.options); doc && doc->is_object()) {
      options = *doc;
    }
  }
  if (user.email && !user.email->empty()) options.set("email", *user.email);
  if (user.vendor_user_id && !user.vendor_user_id->empty()) {
    options.set("vendor_user_id", *user.vendor_user_id);
  }
  if (user.mapped_user_id && !user.mapped_user_id->empty()) {
    options.set("mapped_user_id", *user.mapped_user_id);
  }
  if (options.as_object().empty()) return {};
  return options.dump();
}

}  // namespace

// -- Auth vendors ---------------------------------------------------------

namespace {

std::string auth_vendor_select() {
  return "SELECT id, name, enabled, comments, validation_url FROM " +
         sql::metadata_table("auth_vendor");
}

Auth_vendor auth_vendor_from_row(const Db_row &row) {
  Auth_vendor vendor;
  vendor.id = row["id"].as_string();
  vendor.name = row["name"].as_string();
  vendor.enabled = row["enabled"].as_bool();
  vendor.comments = row["comments"].as_optional_string();
  vendor.validation_url = row["validation_url"].as_optional_string();
  return vendor;
}

}  // namespace

std::optional<Auth_vendor> find_auth_vendor(Db_session *session,
                                            std::string_view name) {
  const auto result = session->query(
      auth_vendor_select() + " WHERE UPPER(name) = UPPER(?)", {name});
  if (result.empty()) return std::nullopt;
  return auth_vendor_from_row(result.first());
}

std::vector<Auth_vendor> get_auth_vendors(Db_session *session) {
  std::vector<Auth_vendor> vendors;
  for (const auto &row :
       session->query(auth_vendor_select() + " ORDER BY name").rows) {
    vendors.push_back(auth_vendor_from_row(row));
  }
  return vendors;
}

// -- Roles ----------------------------------------------------------------

std::optional<Role> get_role(Db_session *session, const Id &id) {
  auto roles = query_roles(session, "r.id = ?", {Value::id(id)});
  if (roles.empty()) return std::nullopt;
  return std::move(roles.front());
}

std::optional<Role> find_role(Db_session *session, std::string_view caption,
                              const std::optional<Id> &service_id) {
  std::string where = "r.caption = ?";
  std::vector<Value> params{caption};
  if (service_id) {
    where += " AND r.specific_to_service_id = ?";
    params.push_back(Value::id(*service_id));
  } else {
    where += " AND r.specific_to_service_id IS NULL";
  }
  auto roles = query_roles(session, where, std::move(params));
  if (roles.empty()) return std::nullopt;
  return std::move(roles.front());
}

std::vector<Role> get_roles(Db_session *session,
                            const std::optional<Id> &service_id,
                            bool include_global) {
  std::string where;
  std::vector<Value> params;
  if (service_id) {
    where = "r.specific_to_service_id = ?";
    params.push_back(Value::id(*service_id));
    if (include_global) where += " OR r.specific_to_service_id IS NULL";
  } else if (!include_global) {
    where = "r.specific_to_service_id IS NOT NULL";
  }
  return query_roles(session, where, std::move(params));
}

std::vector<Granted_role> get_granted_roles(
    Db_session *session, const std::optional<Id> &service_id,
    const std::optional<std::string> &user_name,
    const std::optional<std::string> &auth_app_name, bool include_users) {
  std::string query = R"(
SELECT r.id, r.derived_from_role_id, pr.caption AS derived_from_role_caption,
    r.specific_to_service_id,
    CONCAT(h.name, s.url_context_root) AS specific_to_service_request_path,
    s.url_context_root AS specific_to_service,
    s.in_development AS specific_to_service_in_development,
    r.caption, r.description, r.options)";
  if (include_users) {
    query +=
        ",\n    GROUP_CONCAT(CONCAT(u.name, '@', a.name) ORDER BY u.name, a.name "
        "SEPARATOR ', ') AS users";
  }
  query += R"(
FROM `{metadata_schema}`.`mrs_role` r
    JOIN `{metadata_schema}`.`mrs_user_has_role` ur
        ON ur.role_id = r.id
    LEFT JOIN `{metadata_schema}`.`mrs_user` u ON u.id = ur.user_id
    LEFT JOIN `{metadata_schema}`.`auth_app` a ON a.id = u.auth_app_id
    LEFT JOIN `{metadata_schema}`.`service` s
        ON r.specific_to_service_id = s.id
    LEFT JOIN `{metadata_schema}`.`url_host` h ON s.url_host_id = h.id
    LEFT JOIN `{metadata_schema}`.`mrs_role` pr
        ON r.derived_from_role_id = pr.id
)";

  std::vector<std::string> conditions;
  std::vector<Value> params;
  if (service_id) {
    conditions.push_back(
        "(r.specific_to_service_id IS NULL OR r.specific_to_service_id = ?)");
    params.push_back(Value::id(*service_id));
  }
  if (user_name) {
    conditions.push_back("u.name = ?");
    params.emplace_back(*user_name);
  }
  if (auth_app_name) {
    conditions.push_back("a.name = ?");
    params.emplace_back(*auth_app_name);
  }
  if (!conditions.empty()) query += " WHERE " + join(conditions, " AND ");

  // Every selected column is listed: ONLY_FULL_GROUP_BY does not derive the
  // columns that depend on r.id.
  if (include_users) {
    query +=
        " GROUP BY r.id, r.derived_from_role_id, pr.caption,"
        " r.specific_to_service_id, h.name, s.url_context_root, s.in_development,"
        " r.caption, r.description, r.options";
  }
  query += " ORDER BY r.caption, specific_to_service_request_path";

  std::vector<Granted_role> roles;
  for (const auto &row : session->query(query, std::move(params)).rows) {
    Granted_role granted;
    granted.role = role_from_row(row);
    if (include_users) granted.users = row["users"].as_optional_string();
    roles.push_back(std::move(granted));
  }
  return roles;
}

namespace {

// The columns a CREATE [OR REPLACE] REST ROLE sets, for a new role and for
// the one it replaces in place alike.
template <typename Statement>
void set_role_columns(Statement *statement, const Role_definition &definition) {
  statement->set("derived_from_role_id", Value::id(definition.derived_from_role_id));
  statement->set("caption", definition.caption);
  statement->set("description", definition.description);
  statement->set("options", definition.options);
}

}  // namespace

Id add_role(Db_session *session, const Role_definition &definition) {
  const std::string duplicate_message =
      "DUPLICATION ERROR: The REST role `" + definition.caption +
      "` has already been defined for the given service. Use the SHOW REST "
      "ROLES; command to display all existing roles.";

  // The unique index does not catch global roles (NULL service), so they
  // are checked here
  if (!definition.specific_to_service_id &&
      find_role(session, definition.caption, std::nullopt)) {
    throw std::runtime_error(duplicate_message);
  }

  const Id id = definition.id ? *definition.id : new_id(session);
  sql::Insert insert("mrs_role");
  insert.set("id", Value::id(id));
  insert.set("specific_to_service_id",
             Value::id(definition.specific_to_service_id));
  set_role_columns(&insert, definition);
  try {
    session->execute(insert);
  } catch (const Db_error &e) {
    if (e.code() == 1062) throw std::runtime_error(duplicate_message);
    throw;
  }
  return id;
}

void replace_role(Db_session *session, const Id &id,
                  const Role_definition &definition) {
  // A role cannot extend itself, directly or through the roles it extends;
  // a cycle among other roles (metadata edited by hand) ends the walk too
  std::set<Id> seen;
  for (auto parent = definition.derived_from_role_id;
       parent && seen.insert(*parent).second;) {
    if (*parent == id) {
      throw std::runtime_error("The REST role `" + definition.caption +
                               "` cannot extend itself.");
    }
    const auto role = get_role(session, *parent);
    parent = role ? role->derived_from_role_id : std::nullopt;
  }

  // The caption and the service found the role; its privileges and its
  // grants to users and groups stay
  sql::Update update("mrs_role");
  set_role_columns(&update, definition);
  update.where("id", Value::id(id));
  session->execute(update);
}

void delete_role(Db_session *session, const Id &id) {
  try {
    session->execute(sql::Delete("mrs_role").where("id", Value::id(id)));
  } catch (const Db_error &e) {
    if (e.code() == 1451) {
      throw std::runtime_error(
          "REFERENCE ERROR: This role is referenced by other roles. Please "
          "drop those roles first. Use the SHOW REST ROLES; command to "
          "display all existing roles.");
    }
    throw;
  }
}

std::string role_create_statement(Db_session *session, const Role &role,
                                  bool on_current_service) {
  std::string output = "CREATE REST ROLE " + sql::quote_identifier(role.caption);
  if (role.derived_from_role_caption) {
    output += " EXTENDS " + sql::quote_identifier(*role.derived_from_role_caption);
  }

  if (!role.specific_to_service_id) {
    output += " ON ANY SERVICE";
  } else if (!on_current_service) {
    const auto service = get_service(session, *role.specific_to_service_id);
    output += " ON SERVICE " + (service ? service->full_service_path
                                        : role.specific_to_service_request_path);
  }

  if (role.description) {
    output += "\n    COMMENT " + sql::quote(*role.description);
  }
  if (json_has_content(role.options)) {
    output += "\n" + format_json_entry("OPTIONS", role.options);
  }
  return output + ";";
}

// The roles specific to the service, each after the role it extends when that
// one is specific to the service too
std::vector<Role> service_roles_parents_first(Db_session *session,
                                              const Id &service_id) {
  auto pending = get_roles(session, service_id, false);
  std::set<Id> waiting;
  for (const auto &role : pending) waiting.insert(role.id);

  std::vector<Role> ordered;
  while (!pending.empty()) {
    const auto before = pending.size();
    for (auto it = pending.begin(); it != pending.end();) {
      if (it->derived_from_role_id && waiting.count(*it->derived_from_role_id)) {
        ++it;
        continue;
      }
      waiting.erase(it->id);
      ordered.push_back(std::move(*it));
      it = pending.erase(it);
    }
    if (pending.size() == before) {
      throw std::runtime_error("The REST roles of the service extend each other in a cycle.");
    }
  }
  return ordered;
}

std::vector<std::string> role_create_statements(
    Db_session *session, const Id &service_id,
    const std::string &service_host_ctx) {
  // Parents first: CREATE REST ROLE ... EXTENDS needs the role it extends
  std::vector<std::string> statements;
  auto privileges = get_service_role_privileges(session, service_id);
  for (const auto &role : service_roles_parents_first(session, service_id)) {
    statements.push_back(role_create_statement(session, role, true));
    // Privileges that name the service all become ON CURRENT SERVICE, so
    // those on the same schema and object paths are written as one GRANT:
    // loaded, they would be merged into one privilege anyway
    for (const auto &grant :
         privileges_under_path(std::move(privileges[role.id]),
                               service_host_ctx, service_host_ctx)) {
      statements.push_back(
          privilege_grant_statement(grant, role, service_host_ctx) + ";");
    }
  }
  return statements;
}

void delete_service_roles(Db_session *session, const Id &service_id) {
  // Children first, for the foreign key
  const auto roles = service_roles_parents_first(session, service_id);
  for (auto it = roles.rbegin(); it != roles.rend(); ++it) {
    delete_role(session, it->id);
  }
}

std::map<Id, Id> clone_service_roles(Db_session *session, const Id &service_id,
                                     const Id &new_service_id,
                                     const std::string &service_path,
                                     const std::string &new_service_path) {
  const auto roles = service_roles_parents_first(session, service_id);
  std::map<Id, Id> role_ids;
  for (const auto &role : roles) role_ids.emplace(role.id, new_id(session));

  // A role that extends another role of the service extends that one's copy,
  // inserted before it
  for (const auto &role : roles) {
    auto parent = role.derived_from_role_id;
    if (parent && role_ids.count(*parent)) parent = role_ids.at(*parent);
    Role_definition definition;
    definition.id = role_ids.at(role.id);
    definition.derived_from_role_id = parent;
    definition.specific_to_service_id = new_service_id;
    definition.caption = role.caption;
    definition.description = role.description;
    definition.options = role.options.value_or("{}");
    add_role(session, definition);
  }

  // The privileges of the source under the copy's path
  const auto user_roles = sql::metadata_table("mrs_user_has_role");
  auto privileges = get_service_role_privileges(session, service_id);
  for (const auto &[role_id, new_role_id] : role_ids) {
    for (const auto &copy :
         privileges_under_path(std::move(privileges[role_id]), service_path,
                               new_service_path)) {
      insert_privilege(session, new_role_id, copy.crud_operations,
                       copy.service_path, copy.schema_path, copy.object_path,
                       copy.options);
    }
    // The users of the auth apps are shared, so they keep their roles
    session->execute("INSERT INTO " + user_roles +
                         " (user_id, role_id, comments, options) SELECT user_id,"
                         " ?, comments, options FROM " + user_roles +
                         " WHERE role_id = ?",
                     {Value::id(new_role_id), Value::id(role_id)});
  }

  // The privileges of the global roles are not copied: privilege paths ignore
  // developers, so a copy on the path of another service would extend that
  // service's privileges, and nothing would remove it with the copy
  return role_ids;
}

void clone_service_groups(Db_session *session, const Id &service_id,
                          const Id &new_service_id,
                          const std::map<Id, Id> &role_ids) {
  const auto mapped = [](const std::map<Id, Id> &ids, const Id &id) {
    const auto it = ids.find(id);
    return it == ids.end() ? id : it->second;
  };

  // User hierarchy types, with the hierarchies of the users along them
  const auto types = sql::metadata_table("mrs_user_hierarchy_type");
  const auto hierarchies = sql::metadata_table("mrs_user_hierarchy");
  for (const auto &row :
       session
           ->query("SELECT id FROM " + types + " WHERE specific_to_service_id = ?",
                   {Value::id(service_id)})
           .rows) {
    const Id type_id = row["id"].as_string();
    const Id new_type_id = new_id(session);
    session->execute("INSERT INTO " + types +
                         " (id, caption, description, specific_to_service_id,"
                         " options) SELECT ?, caption, description, ?, options"
                         " FROM " + types + " WHERE id = ?",
                     {Value::id(new_type_id), Value::id(new_service_id),
                      Value::id(type_id)});
    session->execute(
        "INSERT INTO " + hierarchies +
            " (user_id, reporting_to_user_id, user_hierarchy_type_id, options)"
            " SELECT user_id, reporting_to_user_id, ?, options FROM " +
            hierarchies + " WHERE user_hierarchy_type_id = ?",
        {Value::id(new_type_id), Value::id(type_id)});
  }

  // User groups, with their members and roles, then the hierarchies between
  // them once every group has its copy
  const auto groups = sql::metadata_table("mrs_user_group");
  const auto members = sql::metadata_table("mrs_user_has_group");
  const auto group_roles = sql::metadata_table("mrs_user_group_has_role");
  const auto group_hierarchies = sql::metadata_table("mrs_user_group_hierarchy");
  std::map<Id, Id> group_ids;
  for (const auto &row :
       session
           ->query("SELECT id FROM " + groups + " WHERE specific_to_service_id = ?",
                   {Value::id(service_id)})
           .rows) {
    group_ids.emplace(row["id"].as_string(), new_id(session));
  }
  for (const auto &[group_id, new_group_id] : group_ids) {
    session->execute("INSERT INTO " + groups +
                         " (id, specific_to_service_id, caption, description,"
                         " options) SELECT ?, ?, caption, description, options"
                         " FROM " + groups + " WHERE id = ?",
                     {Value::id(new_group_id), Value::id(new_service_id),
                      Value::id(group_id)});
    session->execute("INSERT INTO " + members +
                         " (user_id, user_group_id, comments, options) SELECT"
                         " user_id, ?, comments, options FROM " + members +
                         " WHERE user_group_id = ?",
                     {Value::id(new_group_id), Value::id(group_id)});
    for (const auto &role :
         session
             ->query("SELECT role_id, options FROM " + group_roles +
                         " WHERE user_group_id = ?",
                     {Value::id(group_id)})
             .rows) {
      session->execute(
          sql::Insert("mrs_user_group_has_role")
              .set("user_group_id", Value::id(new_group_id))
              .set("role_id", Value::id(mapped(role_ids, role["role_id"].as_string())))
              .set("options", role["options"].as_optional_string()));
    }
  }
  for (const auto &[group_id, new_group_id] : group_ids) {
    for (const auto &row :
         session
             ->query("SELECT parent_group_id, group_hierarchy_type_id, level, "
                     "options FROM " + group_hierarchies +
                         " WHERE user_group_id = ?",
                     {Value::id(group_id)})
             .rows) {
      session->execute(
          sql::Insert("mrs_user_group_hierarchy")
              .set("user_group_id", Value::id(new_group_id))
              .set("parent_group_id",
                   Value::id(mapped(group_ids, row["parent_group_id"].as_string())))
              .set("group_hierarchy_type_id",
                   Value::id(row["group_hierarchy_type_id"].as_string()))
              .set("level", row["level"].as_int())
              .set("options", row["options"].as_optional_string()));
    }
  }
}

// -- Privileges -----------------------------------------------------------

std::vector<Privilege> get_role_privileges(Db_session *session,
                                           const Id &role_id) {
  const std::string query =
      std::string(k_privilege_select) +
      " WHERE p.role_id = ? ORDER BY p.service_path, p.schema_path, p.object_path";

  std::vector<Privilege> privileges;
  for (const auto &row : session->query(query, {Value::id(role_id)}).rows) {
    privileges.push_back(privilege_from_row(row));
  }
  return privileges;
}

Id add_role_privilege(Db_session *session, const Id &role_id,
                      const std::vector<std::string> &operations,
                      const std::string &service_path,
                      const std::string &schema_path,
                      const std::string &object_path) {
  // Grants on the same paths extend the existing privilege
  for (const auto &privilege : get_role_privileges(session, role_id)) {
    if (!on_paths(privilege, service_path, schema_path, object_path)) continue;
    session->execute(
        sql::Update("mrs_privilege")
            .set("crud_operations",
                 join(merged_operations(privilege.crud_operations, operations),
                      ","))
            .where("id", Value::id(privilege.id)));
    return privilege.id;
  }

  return insert_privilege(session, role_id, operations, service_path,
                          schema_path, object_path);
}

bool delete_role_privilege(Db_session *session, const Id &role_id,
                           const std::vector<std::string> &operations,
                           const std::string &service_path,
                           const std::string &schema_path,
                           const std::string &object_path) {
  bool found = false;
  for (const auto &privilege : get_role_privileges(session, role_id)) {
    if (!on_paths(privilege, service_path, schema_path, object_path)) continue;
    found = true;

    std::vector<std::string> remaining;
    for (const auto &operation : privilege.crud_operations) {
      if (!contains(operations, operation)) remaining.push_back(operation);
    }
    if (remaining.size() == privilege.crud_operations.size()) continue;

    if (remaining.empty()) {
      session->execute(
          sql::Delete("mrs_privilege").where("id", Value::id(privilege.id)));
    } else {
      session->execute(sql::Update("mrs_privilege")
                           .set("crud_operations", join(remaining, ","))
                           .where("id", Value::id(privilege.id)));
    }
  }
  return found;
}

std::string privilege_grant_statement(
    const Privilege &privilege, const Role &role,
    const std::optional<std::string> &current_service_host_ctx) {
  const bool on_current_service = current_service_host_ctx.has_value();
  const auto &service = privilege.service_path;

  std::string target;
  if (on_current_service && names_service(service, *current_service_host_ctx)) {
    target = "CURRENT SERVICE";
  } else {
    // A service path may carry a host name in front of the request path
    std::string host;
    std::string request_path;
    if (service.empty() || service[0] == '/' || service == "*") {
      request_path = service;
    } else {
      const auto slash = service.find('/');
      host = service.substr(0, slash);
      if (slash != std::string::npos) request_path = service.substr(slash);
    }
    target = "SERVICE ";
    if (!host.empty()) target += double_quote(host) + " ";
    target += quote_request_path(request_path);
  }
  target += " SCHEMA " + quote_request_path(privilege.schema_path);
  target += " OBJECT " + quote_request_path(privilege.object_path);

  return "GRANT REST " + join(privilege.crud_operations, ",") + " ON " + target +
         " TO " + sql::quote_identifier(privilege.role_caption) +
         (on_current_service ? "" : " " + role_service_clause(role));
}

// -- Auth apps ------------------------------------------------------------

std::optional<Auth_app> get_auth_app(Db_session *session, const Id &id) {
  auto auth_apps = query_auth_apps(session, "a.id = ?", {Value::id(id)});
  if (auth_apps.empty()) return std::nullopt;
  return std::move(auth_apps.front());
}

std::optional<Auth_app> find_auth_app(Db_session *session, std::string_view name) {
  auto auth_apps = query_auth_apps(session, "UPPER(a.name) = UPPER(?)", {name});
  if (auth_apps.empty()) return std::nullopt;
  return std::move(auth_apps.front());
}

std::vector<Auth_app> get_auth_apps(Db_session *session,
                                    const std::optional<Id> &service_id) {
  if (!service_id) return query_auth_apps(session, {});
  return query_auth_apps(session,
                         "a.id IN (SELECT auth_app_id FROM " +
                             sql::metadata_table("service_has_auth_app") +
                             " WHERE service_id = ?)",
                         {Value::id(*service_id)});
}

namespace {

// The columns a CREATE [OR REPLACE] REST AUTH APP sets, for a new app and
// for the one it replaces in place alike. The secret is not among them: a
// statement without one keeps the stored secret. Nor are url_direct_auth
// and options, which no statement sets.
template <typename Statement>
void set_auth_app_columns(Statement *statement,
                          const Auth_app_definition &definition) {
  statement->set("auth_vendor_id", Value::id(definition.auth_vendor_id));
  statement->set("name", definition.name);
  statement->set("description", definition.description);
  statement->set("url", definition.url);
  statement->set("app_id", definition.app_id);
  statement->set("enabled", definition.enabled);
  statement->set("limit_to_registered_users",
                 definition.limit_to_registered_users);
  statement->set("default_role_id", Value::id(definition.default_role_id));
}

}  // namespace

Id add_auth_app(Db_session *session, const Auth_app_definition &definition) {
  const Id id = new_id(session);
  sql::Insert insert("auth_app");
  insert.set("id", Value::id(id));
  set_auth_app_columns(&insert, definition);
  insert.set("url_direct_auth", definition.url_direct_auth);
  insert.set("access_token", Value::secret(definition.access_token));
  insert.set("options", definition.options);
  session->execute(insert);
  return id;
}

void replace_auth_app(Db_session *session, const Auth_app &auth_app,
                      const Auth_app_definition &definition) {
  // The users of an app are those of its vendor: an MRS user has a password
  // hash, the users of the others a vendor_user_id
  if (definition.auth_vendor_id != auth_app.auth_vendor_id &&
      row_exists(session, "mrs_user", auth_app.id, "auth_app_id")) {
    throw std::runtime_error(
        "The vendor of the REST AUTH APP `" + auth_app.name +
        "` cannot be changed as it has users. Drop the REST AUTH APP first.");
  }

  sql::Update update("auth_app");
  set_auth_app_columns(&update, definition);
  // The secret of another vendor does not carry over
  if (definition.access_token ||
      definition.auth_vendor_id != auth_app.auth_vendor_id) {
    update.set("access_token", Value::secret(definition.access_token));
  }
  update.where("id", Value::id(auth_app.id));
  session->execute(update);
}

void update_auth_app(Db_session *session, const Id &id,
                     const Auth_app_changes &changes) {
  sql::Update update("auth_app");
  update.set_if("name", changes.name);
  update.set_if("description", changes.description);
  update.set_if("enabled", changes.enabled);
  if (changes.limit_to_registered_users) {
    update.set("limit_to_registered_users", *changes.limit_to_registered_users);
  }
  if (changes.default_role_id) {
    update.set("default_role_id", Value::id(*changes.default_role_id));
  }
  update.set_if("url", changes.url);
  if (changes.access_token) {
    update.set("access_token", Value::secret(*changes.access_token));
  }
  update.set_if("app_id", changes.app_id);

  if (update.empty()) return;
  update.where("id", Value::id(id));
  session->execute(update);
}

void delete_auth_app(Db_session *session, const Id &id) {
  session->execute(
      sql::Delete("service_has_auth_app").where("auth_app_id", Value::id(id)));
  // The users of the app are deleted by the auth_app_BEFORE_DELETE trigger
  session->execute(sql::Delete("auth_app").where("id", Value::id(id)));
}

bool link_auth_app(Db_session *session, const Id &auth_app_id,
                   const Id &service_id) {
  try {
    session->execute(sql::Insert("service_has_auth_app")
                         .set("service_id", Value::id(service_id))
                         .set("auth_app_id", Value::id(auth_app_id)));
  } catch (const Db_error &e) {
    if (e.code() == 1062) return false;
    throw;
  }
  return true;
}

bool unlink_auth_app(Db_session *session, const Id &auth_app_id,
                     const Id &service_id) {
  return session->execute(sql::Delete("service_has_auth_app")
                              .where("service_id", Value::id(service_id))
                              .where("auth_app_id", Value::id(auth_app_id))) > 0;
}

std::string auth_app_create_statement(Db_session *session,
                                      const Auth_app &auth_app,
                                      bool include_users) {
  const std::string upper_vendor = to_upper(auth_app.auth_vendor);
  std::string vendor;
  if (upper_vendor == "MRS") {
    vendor = "MRS";
  } else if (upper_vendor == "MARIADB INTERNAL") {
    vendor = "MARIADB";
  } else {
    vendor = sql::quote_identifier(auth_app.auth_vendor);
  }

  std::string output = "CREATE OR REPLACE REST AUTH APP " +
                       sql::quote_identifier(auth_app.name) + "\n    VENDOR " +
                       vendor;
  if (!auth_app.enabled) output += "\n    DISABLED";
  if (auth_app.description && !auth_app.description->empty()) {
    output += "\n    COMMENT " + sql::quote(*auth_app.description);
  }
  if (!auth_app.limit_to_registered_users) {
    output += "\n    ALLOW NEW USERS TO REGISTER";
  }
  if (auth_app.default_role_id) {
    if (const auto role = get_role(session, *auth_app.default_role_id)) {
      output += "\n    DEFAULT ROLE " + sql::quote_identifier(role->caption);
    }
  }
  output += ";";

  if (include_users) {
    for (const auto &user : get_users(session, auth_app.id)) {
      output += "\n\n" + user_create_statement(session, user, true);
    }
  }
  return output;
}

// -- Users ----------------------------------------------------------------

std::optional<User> find_user(Db_session *session, const Id &auth_app_id,
                              std::string_view name) {
  auto users = query_users(session, "u.auth_app_id = ? AND u.name = ?",
                           {Value::id(auth_app_id), name});
  if (users.empty()) return std::nullopt;
  return std::move(users.front());
}

std::vector<User> get_users(Db_session *session, const Id &auth_app_id) {
  return query_users(session, "u.auth_app_id = ?", {Value::id(auth_app_id)});
}

std::vector<User> get_users(Db_session *session,
                            const std::optional<Id> &service_id,
                            const std::optional<Id> &auth_app_id) {
  std::vector<std::string> conditions;
  std::vector<Value> params;
  if (service_id) {
    conditions.push_back("u.auth_app_id IN (SELECT auth_app_id FROM " +
                         sql::metadata_table("service_has_auth_app") +
                         " WHERE service_id = ?)");
    params.push_back(Value::id(*service_id));
  }
  if (auth_app_id) {
    conditions.push_back("u.auth_app_id = ?");
    params.push_back(Value::id(*auth_app_id));
  }
  return query_users(session, join(conditions, " AND "), std::move(params),
                     "a.name, u.name");
}

std::string hash_password(std::string_view password) {
  constexpr int k_iterations = 5000;
  const std::string salt = random_bytes(20);
  const std::string salted = pbkdf2_sha256(password, salt, k_iterations);
  const std::string client_key = hmac_sha256(salted, "Client Key");
  const std::string stored_key = sha256(client_key);

  // "$A$005$<salt>$<key>": the scheme letter and the iterations in
  // thousands, as the router expects them
  return "$A$005$" + base64_encode(salt) + "$" + base64_encode(stored_key);
}

namespace {

// The columns a CREATE [OR REPLACE] REST USER sets, for a new user and for
// the one it replaces in place alike; the password is apart.
template <typename Statement>
void set_user_columns(Statement *statement, const User_definition &definition) {
  statement->set("name", definition.name);
  statement->set("email", definition.email);
  statement->set("vendor_user_id", definition.vendor_user_id);
  statement->set("login_permitted", definition.login_permitted);
  statement->set("mapped_user_id", definition.mapped_user_id);
  statement->set("options", definition.options);
  statement->set("app_options", definition.app_options);
}

// The auth_string stored for the password of a user of the auth app. An
// app that stores passwords (MRS) requires one, which is checked for
// strength and hashed; the other apps reject one.
std::optional<std::string> auth_string_of(
    Db_session *session, const Id &auth_app_id,
    const std::optional<std::string> &password) {
  if (stores_passwords(session, auth_app_id)) {
    if (!password || password->empty()) {
      throw std::runtime_error(
          "The authentication string is required for this app.");
    }
    check_password(*password);
    return hash_password(*password);
  }
  if (password) {
    throw std::runtime_error(
        "Password changing not supported for this authentication method");
  }
  return std::nullopt;
}

}  // namespace

Id add_user(Db_session *session, const User_definition &definition) {
  const auto auth_string =
      auth_string_of(session, definition.auth_app_id, definition.password);

  const Id id = new_id(session);
  sql::Insert insert("mrs_user");
  insert.set("id", Value::id(id));
  insert.set("auth_app_id", Value::id(definition.auth_app_id));
  set_user_columns(&insert, definition);
  insert.set("auth_string", Value::secret(auth_string));
  if (session->execute(insert) == 0) {
    throw std::runtime_error("Failed to insert the new user.");
  }
  return id;
}

void replace_user(Db_session *session, const User &user,
                  const User_definition &definition) {
  sql::Update update("mrs_user");
  set_user_columns(&update, definition);
  // An absent password keeps the stored one: a deployment must not reset
  // the passwords users have changed since
  if (definition.password) {
    update.set("auth_string", Value::secret(auth_string_of(
                                  session, user.auth_app_id,
                                  definition.password)));
  }
  update.where("id", Value::id(user.id));
  session->execute(update);
}

void update_user(Db_session *session, const User &user,
                 const User_changes &changes) {
  sql::Update update("mrs_user");
  if (changes.password && !changes.password->empty()) {
    if (!stores_passwords(session, user.auth_app_id)) {
      throw std::runtime_error(
          "Password change not supported for the authentication method");
    }
    check_password(*changes.password);
    update.set("auth_string",
               Value::secret(hash_password(*changes.password)));
  }
  update.set_if("login_permitted", changes.login_permitted);
  update.set_if("email", changes.email);
  update.set_if("vendor_user_id", changes.vendor_user_id);
  update.set_if("mapped_user_id", changes.mapped_user_id);
  update.set_if("app_options", changes.app_options);
  if (changes.options) {
    if (changes.merge_options) {
      update.set_raw("options = JSON_MERGE_PATCH(COALESCE(options, '{}'), ?)",
                     {*changes.options});
    } else {
      update.set("options", *changes.options);
    }
  }

  if (update.empty()) return;
  update.where("id", Value::id(user.id));
  session->execute(update);
}

void delete_user(Db_session *session, const Id &id) {
  session->execute(sql::Delete("mrs_user").where("id", Value::id(id)));
}

std::vector<User_role> get_user_roles(Db_session *session, const Id &user_id) {
  const std::string query = R"(
SELECT ur.comments AS grant_comments, ur.options AS grant_options,
    r.id, r.derived_from_role_id, pr.caption AS derived_from_role_caption,
    r.specific_to_service_id,
    CONCAT(h.name, s.url_context_root) AS specific_to_service_request_path,
    s.url_context_root AS specific_to_service,
    s.in_development AS specific_to_service_in_development,
    r.caption, r.description, r.options
FROM `{metadata_schema}`.`mrs_user_has_role` ur
    JOIN `{metadata_schema}`.`mrs_role` r ON ur.role_id = r.id
    LEFT JOIN `{metadata_schema}`.`mrs_role` pr
        ON r.derived_from_role_id = pr.id
    LEFT JOIN `{metadata_schema}`.`service` s
        ON s.id = r.specific_to_service_id
    LEFT JOIN `{metadata_schema}`.`url_host` h ON s.url_host_id = h.id
WHERE ur.user_id = ? ORDER BY r.caption, specific_to_service_request_path)";

  std::vector<User_role> roles;
  for (const auto &row : session->query(query, {Value::id(user_id)}).rows) {
    User_role user_role;
    user_role.role = role_from_row(row);
    user_role.comments = row["grant_comments"].as_optional_string();
    user_role.options = row["grant_options"].as_optional_string();
    roles.push_back(std::move(user_role));
  }
  return roles;
}

void add_user_role(Db_session *session, const Id &user_id, const Id &role_id,
                   const std::optional<std::string> &comments) {
  session->execute(sql::Insert("mrs_user_has_role")
                       .set("user_id", Value::id(user_id))
                       .set("role_id", Value::id(role_id))
                       .set("comments", comments));
}

void delete_user_role(Db_session *session, const Id &user_id,
                      const Id &role_id) {
  session->execute(sql::Delete("mrs_user_has_role")
                       .where("user_id", Value::id(user_id))
                       .where("role_id", Value::id(role_id)));
}

std::string user_role_grant_statement(const User &user,
                                      const User_role &user_role) {
  std::string output = "GRANT REST ROLE " +
                       sql::quote_identifier(user_role.role.caption) + " " +
                       role_service_clause(user_role.role) + " TO " +
                       sql::quote_identifier(user.name) + "@" +
                       sql::quote_identifier(user.auth_app_name);
  if (user_role.comments) {
    output += "\n    COMMENT " + sql::quote(*user_role.comments);
  }
  const auto options = format_json_entry("OPTIONS", user_role.options);
  if (!options.empty()) output += "\n" + options;
  return output + ";";
}

std::string user_create_statement(Db_session *session, const User &user,
                                  bool include_grants) {
  std::string output = "CREATE OR REPLACE REST USER " +
                       sql::quote_identifier(user.name) + "@" +
                       sql::quote_identifier(user.auth_app_name);
  if (!user.login_permitted) output += "\n    ACCOUNT LOCK";
  if (user.has_auth_string) output += "\n    IDENTIFIED BY '[Stored Password]'";

  const auto options = user_options_document(user);
  if (!options.empty()) output += "\n" + format_json_entry("OPTIONS", options);
  const auto app_options = format_json_entry("APP OPTIONS", user.app_options);
  if (!app_options.empty()) output += "\n" + app_options;
  output += ";";

  if (include_grants) {
    for (const auto &user_role : get_user_roles(session, user.id)) {
      output += "\n\n" + user_role_grant_statement(user, user_role);
    }
  }
  return output;
}

}  // namespace metadata
}  // namespace mrs
