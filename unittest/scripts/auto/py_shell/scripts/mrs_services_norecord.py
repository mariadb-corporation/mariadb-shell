#@ {__server_is_maria_db}
#@<> Initialization
# The REST SQL statements of the mrs module: metadata, services and schemas.
# They run through the SQL handler the module registers, so session.run_sql()
# returns their results like those of any SQL statement.
import json
import os

testutil.deploy_sandbox(__mysql_sandbox_port1, "root")
shell.connect(__sandbox_uri1)

def rest(sql):
    return session.run_sql(sql)

def rest_rows(sql):
    return [list(row) for row in rest(sql).fetch_all()]

def rest_info(sql):
    return rest(sql).get_info()

#@<> The built-in SQL handler
EXPECT_EQ([{"name": "MRS", "description": "MariaDB REST Service SQL Extension"}], shell.list_sql_handlers())

#@<> Statements need the metadata schema
EXPECT_THROWS(lambda: rest("SHOW REST SERVICES"), "The MRS metadata schema `mariadb_rest_service` is not installed. Run CONFIGURE REST METADATA first.")

#@<> SHOW REST METADATA STATUS before the schema exists
res = rest("SHOW REST METADATA STATUS")
EXPECT_EQ(["service_configured", "service_enabled", "service_upgradeable", "service_upgrade_ignored", "service_count", "service_being_upgraded", "major_upgrade_required", "current_metadata_version", "available_metadata_version", "required_rest_daemon_version", "metadata_version", "metadata_schema"], res.get_column_names())
row = res.fetch_one()
EXPECT_EQ("false", row[0])
EXPECT_EQ(None, row[7])
EXPECT_EQ(None, row[10])
# The oldest MariaDB REST Daemon that serves this metadata version
EXPECT_EQ("26.10.0", row[9])
# The JSON form adds the released versions the shell can deploy and the
# configuration options
doc = json.loads(rest("SHOW REST METADATA STATUS FORMAT=JSON").fetch_one()[0])
EXPECT_EQ([False, None, None], [doc["service_configured"], doc["current_metadata_version"], doc["metadata_version"]])
EXPECT_EQ("5.0.1", doc["available_metadata_version"])
EXPECT_EQ("26.10.0", doc["required_rest_daemon_version"])
EXPECT_EQ(["5.0.0", "5.0.1"], doc["available_metadata_versions"])
EXPECT_EQ({}, doc["configuration_options"])

#@<> CONFIGURE REST METADATA creates the schema
EXPECT_EQ("REST metadata configured successfully.", rest_info("CONFIGURE REST METADATA ENABLED"))
EXPECT_EQ([[5, 0, 1]], [list(r) for r in session.run_sql("SELECT major, minor, patch FROM mariadb_rest_service.msm_schema_version").fetch_all()])
EXPECT_EQ(1, session.run_sql("SELECT service_enabled FROM mariadb_rest_service.config").fetch_one()[0])

#@<> SHOW REST METADATA STATUS with the schema
row = rest("SHOW REST METADATA STATUS").fetch_one()
EXPECT_EQ("true", row[0])
EXPECT_EQ("true", row[1])
EXPECT_EQ(0, row[4])
EXPECT_EQ("5.0.1", row[7])
EXPECT_EQ("5.0.1", row[8])
# The metadata version is the id of the last audit log entry
metadata_version = row[10]
EXPECT_EQ(session.run_sql("SELECT CAST(COALESCE(MAX(id), 0) AS SIGNED) FROM mariadb_rest_service.audit_log").fetch_one()[0], metadata_version)
res = rest("SHOW REST STATUS FORMAT=JSON")
EXPECT_EQ(["REST METADATA STATUS"], res.get_column_names())
doc = json.loads(res.fetch_one()[0])
EXPECT_EQ({"service_configured": True, "service_enabled": True, "service_count": 0, "current_metadata_version": "5.0.1", "metadata_version": metadata_version}, {k: doc[k] for k in ["service_configured", "service_enabled", "service_count", "current_metadata_version", "metadata_version"]})
EXPECT_EQ(json.loads(session.run_sql("SELECT data FROM mariadb_rest_service.config").fetch_one()[0]), doc["configuration_options"])
EXPECT_EQ(dict, type(doc["configuration_options"]))

#@<> CONFIGURE REST METADATA again: no changes, options are applied
EXPECT_EQ("REST Metadata updated successfully.", rest_info("CONFIGURE REST METADATA DISABLED OPTIONS {\"a\": 1}"))
EXPECT_EQ(0, session.run_sql("SELECT service_enabled FROM mariadb_rest_service.config").fetch_one()[0])
EXPECT_EQ({"a": 1}, json.loads(session.run_sql("SELECT data FROM mariadb_rest_service.config").fetch_one()[0]))
rest("CONFIGURE REST METADATA ENABLED MERGE OPTIONS {\"b\": 2}")
EXPECT_EQ({"a": 1, "b": 2}, json.loads(session.run_sql("SELECT data FROM mariadb_rest_service.config").fetch_one()[0]))
#@<> CONFIGURE REST METADATA UPDATE IF AVAILABLE with the current version
EXPECT_NO_THROWS(lambda: rest("CONFIGURE REST METADATA UPDATE IF AVAILABLE ENABLED"))

#@<> Syntax errors
EXPECT_THROWS(lambda: rest("CREATE REST SERVICE"), "Syntax Error: Syntax error, unexpected end of input")
EXPECT_THROWS(lambda: rest("CREATE REST SERVICE `noslash`"), "Syntax Error: Invalid REST request path or wildcard [Ln 1: Col 20]")
EXPECT_THROWS(lambda: rest("SHOW REST FOO"), "Syntax Error: Syntax error, unexpected identifier")

#@<> CREATE REST SERVICE
EXPECT_EQ("REST SERVICE `/myService` created successfully.", rest_info("CREATE REST SERVICE /myService"))
EXPECT_THROWS(lambda: rest("CREATE REST SERVICE /myService"), "Failed to create the REST SERVICE `/myService`. The request_path is already used by another entity.")
EXPECT_THROWS(lambda: rest("CREATE REST SERVICE /mrs"), "Failed to create the REST SERVICE `/mrs`. The REST service path `/mrs` is reserved and cannot be used.")
EXPECT_EQ("REST SERVICE `/myService` created successfully.", rest_info("CREATE REST SERVICE IF NOT EXISTS /myService"))
EXPECT_EQ("REST SERVICE `/myService` created successfully.", rest_info("CREATE OR REPLACE REST SERVICE /myService"))
EXPECT_EQ([["/myService", "ENABLED", "NO", ""]], rest_rows("SHOW REST SERVICES"))

#@<> CREATE REST SERVICE with all options
rest("""CREATE REST SERVICE /full
    DISABLED
    PUBLISHED
    PROTOCOL HTTP
    COMMENT "A full service"
    AUTHENTICATION
        PATH "/auth"
        REDIRECTION "/done"
        VALIDATION "^/done.*$"
        PAGE CONTENT "<html></html>"
    OPTIONS {"headers": {"X": "y"}, "list": [1, 2.5, true, null]}
    METADATA {"position": 1}""")
EXPECT_EQ([["/full", "DISABLED", "NO", ""], ["/myService", "ENABLED", "NO", ""]], rest_rows("SHOW REST SERVICES"))
EXPECT_EQ("""CREATE OR REPLACE REST SERVICE /full
    DISABLED
    COMMENT 'A full service'
    PUBLISHED
    AUTHENTICATION
        PATH '/auth'
        REDIRECTION '/done'
        VALIDATION '^/done.*$'
        PAGE CONTENT '<html></html>'
    OPTIONS {
        "headers": {
            "X": "y"
        },
        "list": [
            1,
            2.5,
            true,
            null
        ]
    }
    METADATA {
        "position": 1
    };""", rest("SHOW CREATE REST SERVICE /full").fetch_one()[0])
EXPECT_EQ("HTTP", session.run_sql("SELECT url_protocol FROM mariadb_rest_service.service WHERE url_context_root = '/full'").fetch_one()[0])

#@<> A service gets the default options
options = session.run_sql("SELECT options FROM mariadb_rest_service.service WHERE url_context_root = '/myService'").fetch_one()[0]
EXPECT_EQ("true", json.loads(options)["headers"]["Access-Control-Allow-Credentials"])
EXPECT_EQ(True, json.loads(options)["returnInternalErrorDetails"])
# The daemon leaves the links out by default, so no option is needed
EXPECT_FALSE("includeLinks" in options)

#@<> Services in development
EXPECT_EQ("REST SERVICE `mike@/myService` created successfully.", rest_info("CREATE REST SERVICE mike@/myService"))
EXPECT_EQ("REST SERVICE `'alfredo@oracle.com',miguel@/myService` created successfully.", rest_info("CREATE REST SERVICE miguel,'alfredo@oracle.com'@/myService"))
EXPECT_EQ([["/full", "DISABLED", "NO", ""], ["/myService", "ENABLED", "NO", ""], ["'alfredo@oracle.com',miguel@/myService", "ENABLED", "NO", ""], ["mike@/myService", "ENABLED", "NO", ""]], rest_rows("SHOW REST SERVICES"))
EXPECT_THROWS(lambda: rest("CREATE REST SERVICE mike@/myService"), "Failed to create the REST SERVICE `mike@/myService`. The request_path is already used by another entity.")
EXPECT_EQ([["alfredo@oracle.com", "miguel"], ["mike"]], sorted(sorted(json.loads(r[0])["developers"]) for r in session.run_sql("SELECT in_development FROM mariadb_rest_service.service WHERE url_context_root = '/myService' AND in_development IS NOT NULL").fetch_all()))

#@<> ALTER REST SERVICE
res = rest("ALTER REST SERVICE /full ENABLED UNPUBLISHED PROTOCOL HTTPS COMMENT 'changed' AUTHENTICATION PATH DEFAULT REDIRECTION DEFAULT")
EXPECT_EQ(1, res.get_affected_items_count())
EXPECT_EQ("""CREATE OR REPLACE REST SERVICE /full
    COMMENT 'changed'
    AUTHENTICATION
        VALIDATION '^/done.*$'
        PAGE CONTENT '<html></html>'
    OPTIONS {
        "headers": {
            "X": "y"
        },
        "list": [
            1,
            2.5,
            true,
            null
        ]
    }
    METADATA {
        "position": 1
    };""", rest("SHOW CREATE REST SERVICE /full").fetch_one()[0])

#@<> ALTER REST SERVICE: options and MERGE OPTIONS
rest("ALTER REST SERVICE /full OPTIONS {\"test\": 1}")
rest("ALTER REST SERVICE /full MERGE OPTIONS {\"test2\": 2}")
EXPECT_IN('OPTIONS {\n        "test": 1,\n        "test2": 2\n    }', rest("SHOW CREATE REST SERVICE /full").fetch_one()[0])
rest("ALTER REST SERVICE /full MERGE OPTIONS {\"test\": null}")
EXPECT_IN('OPTIONS {\n        "test2": 2\n    }', rest("SHOW CREATE REST SERVICE /full").fetch_one()[0])
rest("ALTER REST SERVICE /full OPTIONS {\"test3\": 3}")
EXPECT_IN('OPTIONS {\n        "test3": 3\n    }', rest("SHOW CREATE REST SERVICE /full").fetch_one()[0])

#@<> Developer names with quotes and backslashes are found again
# The names are shown quoted like the server's QUOTE() does (backslash
# escapes, whatever the sql_mode); the service lookup has the server quote
# and order both the given names and the stored ones.
quoted = "'back\\\\slash','o\\'brien'@/quoted"
EXPECT_EQ("REST SERVICE `%s` created successfully." % quoted, rest_info("CREATE REST SERVICE 'o''brien','back\\\\slash'@/quoted"))
EXPECT_EQ([quoted], [r[0] for r in rest_rows("SHOW REST SERVICES") if r[0].endswith("/quoted")])
EXPECT_EQ("Now using REST SERVICE `%s`." % quoted, rest_info("USE REST SERVICE %s" % quoted))
EXPECT_EQ(["back\\slash", "o'brien"], sorted(json.loads(rest("SHOW CREATE REST SERVICE %s FORMAT=JSON" % quoted).fetch_one()[0])["developers"]))
EXPECT_EQ("REST SERVICE `%s` dropped successfully." % quoted, rest_info("DROP REST SERVICE %s" % quoted))

#@<> Developer names beyond ASCII are found again
# The metadata orders the names in the collation of its JSON_TABLE column,
# where 'émile' sorts with 'e', before 'zoe'; the lookup orders the given
# names the same way, in whatever order they are written
rest("CREATE REST SERVICE zoe,'émile',Bob@/accents")
for developers in ["zoe,'émile',Bob", "'émile',Bob,zoe", "Bob,zoe,'émile'"]:
    path = developers + "@/accents"
    EXPECT_EQ("Now using REST SERVICE `Bob,zoe,'émile'@/accents`.", rest_info("USE REST SERVICE %s" % path))
    rest("ALTER REST SERVICE %s COMMENT 'found'" % path)
    EXPECT_EQ(sorted(["Bob", "émile", "zoe"]), sorted(json.loads(rest("SHOW CREATE REST SERVICE %s FORMAT=JSON" % path).fetch_one()[0])["developers"]))
EXPECT_EQ("REST SERVICE `Bob,zoe,'émile'@/accents` dropped successfully.", rest_info("DROP REST SERVICE Bob,zoe,'émile'@/accents"))

#@<> ALTER REST SERVICE: new request path and developers
rest("ALTER REST SERVICE mike@/myService NEW REQUEST PATH mike,alfredo@/myService")
rest("ALTER REST SERVICE miguel,'alfredo@oracle.com'@/myService NEW REQUEST PATH /myService2")
EXPECT_EQ([["/full", "ENABLED", "NO", ""], ["/myService", "ENABLED", "NO", ""], ["alfredo,mike@/myService", "ENABLED", "NO", ""], ["/myService2", "ENABLED", "NO", ""]], rest_rows("SHOW REST SERVICES"))
EXPECT_THROWS(lambda: rest("ALTER REST SERVICE /nope DISABLED"), "Failed to update the REST SERVICE `/nope`. Could not find the REST SERVICE /nope.")
EXPECT_THROWS(lambda: rest("ALTER REST SERVICE joe@/myService DISABLED"), "Could not find the REST SERVICE joe@/myService.")

#@<> USE REST SERVICE
EXPECT_THROWS(lambda: rest("SHOW REST SCHEMAS"), "Cannot SHOW the REST schemas. No REST SERVICE specified.")
EXPECT_EQ("Now using REST SERVICE `/myService`.", rest_info("USE REST SERVICE /myService"))
EXPECT_EQ([["/full", "ENABLED", "NO", ""], ["/myService", "ENABLED", "YES", ""], ["alfredo,mike@/myService", "ENABLED", "NO", ""], ["/myService2", "ENABLED", "NO", ""]], rest_rows("SHOW REST SERVICES"))
EXPECT_EQ([], rest_rows("SHOW REST SCHEMAS"))
EXPECT_THROWS(lambda: rest("USE REST SERVICE /nope"), "Cannot USE the specified REST object. A REST SERVICE with the request path /nope could not be found.")
EXPECT_EQ("Now using REST SERVICE `alfredo,mike@/myService`.", rest_info("USE REST SERVICE mike,alfredo@/myService"))
rest("USE REST SERVICE /myService")

#@<> Each session has its own current service
other = shell.open_session(__sandbox_uri1)
EXPECT_THROWS(lambda: other.run_sql("SHOW REST SCHEMAS"), "No REST SERVICE specified.")
other.run_sql("USE REST SERVICE /full")
EXPECT_EQ([["/full", "ENABLED", "YES", ""], ["/myService", "ENABLED", "NO", ""], ["alfredo,mike@/myService", "ENABLED", "NO", ""], ["/myService2", "ENABLED", "NO", ""]], [list(row) for row in other.run_sql("SHOW REST SERVICES").fetch_all()])
EXPECT_EQ([["/full", "ENABLED", "NO", ""], ["/myService", "ENABLED", "YES", ""], ["alfredo,mike@/myService", "ENABLED", "NO", ""], ["/myService2", "ENABLED", "NO", ""]], rest_rows("SHOW REST SERVICES"))

#@<> A current service dropped by another session is no longer used
# The checks before a statement are skipped while the metadata fingerprint
# is unchanged; the DROP writes the audit log, which changes it.
other.run_sql("CREATE REST SERVICE /gone")
rest("USE REST SERVICE /gone")
EXPECT_EQ([], rest_rows("SHOW REST SCHEMAS"))
other.run_sql("DROP REST SERVICE /gone")
EXPECT_THROWS(lambda: rest("SHOW REST SCHEMAS"), "Cannot SHOW the REST schemas. No REST SERVICE specified.")

#@<> A change committed late with a lower audit log id is noticed
# Audit log ids are not in commit order: with concurrent writers, or on a
# Galera cluster with several write nodes, a row with a lower id can become
# visible after a higher one and leave MAX(id) unchanged. The fingerprint
# also counts the rows. Simulated with a high id from "another node" and the
# DROP's rows moved below it.
def max_audit_id():
    return session.run_sql("SELECT MAX(id) FROM mariadb_rest_service.audit_log").fetch_one()[0]

other.run_sql("CREATE REST SERVICE /late")
high = max_audit_id() + 1000000
other.run_sql("INSERT INTO mariadb_rest_service.audit_log (id, table_name, dml_type, changed_by, changed_at) VALUES (?, 'service', 'UPDATE', 'node2', NOW(6))", [high])
rest("USE REST SERVICE /late")
EXPECT_EQ([], rest_rows("SHOW REST SCHEMAS"))
other.run_sql("DROP REST SERVICE /late")
other.run_sql("UPDATE mariadb_rest_service.audit_log SET id = id - 500000 WHERE id > ?", [high])
EXPECT_EQ(high, max_audit_id())
EXPECT_THROWS(lambda: rest("SHOW REST SCHEMAS"), "Cannot SHOW the REST schemas. No REST SERVICE specified.")

#@<> A metadata version changed by another client is noticed
view = session.run_sql("SHOW CREATE VIEW mariadb_rest_service.msm_schema_version").fetch_one()[1]
other.run_sql("CREATE OR REPLACE VIEW mariadb_rest_service.msm_schema_version (major, minor, patch) AS SELECT 4, 1, 6")
EXPECT_THROWS(lambda: rest("SHOW REST SERVICES"), "The MRS metadata schema version 4.1.6 is too old to be managed by this version of MariaDB Shell.")
other.run_sql("DROP VIEW mariadb_rest_service.msm_schema_version")
other.run_sql(view)
EXPECT_EQ(4, len(rest_rows("SHOW REST SERVICES")))
other.close()
rest("USE REST SERVICE /myService")

#@<> Values are stored as written whatever the session's sql_mode
# The module binds the values of its metadata statements in the quoting the
# session's sql_mode needs.
def stored_comment(path):
    return session.run_sql("SELECT comments FROM mariadb_rest_service.service WHERE url_context_root = ?", [path]).fetch_one()[0]

old_mode = session.run_sql("SELECT @@SESSION.sql_mode").fetch_one()[0]
session.run_sql("SET SESSION sql_mode = CONCAT(@@SESSION.sql_mode, ',NO_BACKSLASH_ESCAPES')")
rest("CREATE REST SERVICE /nbe COMMENT 'a\\b''c'")
EXPECT_EQ("a\\b'c", stored_comment("/nbe"))
rest("ALTER REST SERVICE /nbe COMMENT 'x\\y'")
EXPECT_EQ("x\\y", stored_comment("/nbe"))
EXPECT_EQ("x\\y", json.loads(rest("SHOW CREATE REST SERVICE /nbe FORMAT=JSON").fetch_one()[0])["comments"])
session.run_sql("SET SESSION sql_mode = ?", [old_mode])
rest("CREATE REST SERVICE /bs COMMENT 'a\\\\b\\'c'")
EXPECT_EQ("a\\b'c", stored_comment("/bs"))
rest("DROP REST SERVICE /nbe")
rest("DROP REST SERVICE /bs")

#@<> SHOW CREATE REST SERVICE of the current service
EXPECT_EQ("CREATE REST SERVICE", rest("SHOW CREATE REST SERVICE").get_column_names()[0])
EXPECT_IN("CREATE OR REPLACE REST SERVICE /myService\n", rest("SHOW CREATE REST SERVICE").fetch_one()[0])

#@<> The metadata version changes with the metadata
EXPECT_LT(metadata_version, rest("SHOW REST METADATA STATUS").fetch_one()[10])

#@<> SHOW CREATE REST SERVICE FORMAT=JSON
res = rest("SHOW CREATE REST SERVICE /full FORMAT=JSON")
EXPECT_EQ(["CREATE REST SERVICE"], res.get_column_names())
doc = json.loads(res.fetch_one()[0])
EXPECT_EQ("/full", doc["url_context_root"])
EXPECT_EQ("/full", doc["full_service_path"])
EXPECT_EQ(session.run_sql("SELECT id FROM mariadb_rest_service.service WHERE url_context_root = '/full'").fetch_one()[0], doc["id"])
EXPECT_EQ([], doc["developers"])
EXPECT_EQ([], doc["auth_apps"])
EXPECT_FALSE("rest_schemas" in doc)
# The option columns are embedded as JSON
EXPECT_EQ(dict, type(doc["options"]))
EXPECT_EQ(json.loads(session.run_sql("SELECT options FROM mariadb_rest_service.service WHERE url_context_root = '/full'").fetch_one()[0]), doc["options"])
# The current service, any case of the format name, and the default format
EXPECT_EQ("/myService", json.loads(rest("SHOW CREATE REST SERVICE FORMAT = json").fetch_one()[0])["url_context_root"])
EXPECT_EQ("/myService", json.loads(rest("SHOW CREATE REST SERVICE /myService FORMAT='Json'").fetch_one()[0])["url_context_root"])
EXPECT_EQ(rest("SHOW CREATE REST SERVICE").fetch_one()[0], rest("SHOW CREATE REST SERVICE FORMAT=TRADITIONAL").fetch_one()[0])
EXPECT_THROWS(lambda: rest("SHOW CREATE REST SERVICE FORMAT=XML"), "Unknown REST format name: 'XML'")

#@<> CREATE REST SCHEMA
testutil.import_data(__sandbox_uri1, os.path.join(__data_path, "sql", "sakila-schema.sql"))
EXPECT_THROWS(lambda: rest("CREATE REST SCHEMA /nope FROM nope"), "Failed to create the REST SCHEMA `/myService/nope`. The given database schema name 'nope' does not exists.")
EXPECT_EQ("REST SCHEMA `/myService/sakila` created successfully.", rest_info("CREATE REST SCHEMA /sakila FROM sakila"))
EXPECT_EQ("REST SCHEMA `/full/sakila` created successfully.", rest_info("CREATE REST SCHEMA ON SERVICE /full FROM `sakila` DISABLED ITEMS PER PAGE 10 COMMENT 'The sakila schema' AUTHENTICATION REQUIRED OPTIONS {\"o\": 1} METADATA {\"m\": 2}"))
EXPECT_EQ([["/sakila", "ENABLED"]], rest_rows("SHOW REST SCHEMAS"))
EXPECT_EQ([["/sakila", "DISABLED"]], rest_rows("SHOW REST SCHEMAS FROM SERVICE /full"))
EXPECT_EQ("""CREATE OR REPLACE REST SCHEMA /sakila ON SERVICE /full
    FROM `sakila`
    DISABLED
    AUTHENTICATION REQUIRED
    ITEMS PER PAGE 10
    COMMENT 'The sakila schema'
    OPTIONS {
        "o": 1
    }
    METADATA {
        "m": 2
    };""", rest("SHOW CREATE REST SCHEMA /sakila ON SERVICE /full").fetch_one()[0])
EXPECT_EQ("""CREATE OR REPLACE REST SCHEMA /sakila ON SERVICE /myService
    FROM `sakila`
    AUTHENTICATION NOT REQUIRED;""", rest("SHOW CREATE REST SCHEMA /sakila").fetch_one()[0])

#@<> SHOW CREATE REST SCHEMA FORMAT=JSON
res = rest("SHOW CREATE REST SCHEMA /sakila ON SERVICE /full FORMAT=JSON")
EXPECT_EQ(["CREATE REST SCHEMA"], res.get_column_names())
doc = json.loads(res.fetch_one()[0])
EXPECT_EQ({"name": "sakila", "schema_type": "DATABASE_SCHEMA", "request_path": "/sakila", "requires_auth": True, "enabled": 0, "items_per_page": 10, "comments": "The sakila schema", "options": {"o": 1}, "metadata": {"m": 2}}, {k: doc[k] for k in ["name", "schema_type", "request_path", "requires_auth", "enabled", "items_per_page", "comments", "options", "metadata"]})
# A service with its database endpoints carries its schemas
doc = json.loads(rest("SHOW CREATE REST SERVICE /full INCLUDING DATABASE ENDPOINTS FORMAT=JSON").fetch_one()[0])
EXPECT_EQ(["/sakila"], [schema["request_path"] for schema in doc["rest_schemas"]])
EXPECT_EQ([], doc["rest_schemas"][0]["rest_objects"])

#@<> CREATE REST SCHEMA: IF NOT EXISTS and OR REPLACE
EXPECT_EQ("REST SCHEMA `/myService/sakila` created successfully.", rest_info("CREATE REST SCHEMA IF NOT EXISTS /sakila FROM sakila PRIVATE"))
EXPECT_EQ([["/sakila", "ENABLED"]], rest_rows("SHOW REST SCHEMAS"))
EXPECT_EQ("REST SCHEMA `/myService/sakila` created successfully.", rest_info("CREATE OR REPLACE REST SCHEMA /sakila FROM sakila PRIVATE"))
EXPECT_EQ([["/sakila", "PRIVATE"]], rest_rows("SHOW REST SCHEMAS"))

#@<> The first schema of the current service becomes the current schema
EXPECT_EQ("Now using REST SCHEMA `/sakila` on REST SERVICE `/myService`.", rest_info("USE REST SCHEMA /sakila"))
EXPECT_THROWS(lambda: rest("USE REST SCHEMA /nope"), "A REST SCHEMA with the request path /nope could not be found.")
EXPECT_EQ("Now using REST SCHEMA `/sakila` on REST SERVICE `/full`.", rest_info("USE REST SERVICE /full SCHEMA /sakila"))
rest("USE REST SERVICE /myService")

#@<> A replaced current service or schema stays the current one
# The statements of one script share the state, which is checked once per
# script: the replacement takes the place of the replaced object
def current_service_row(path):
    return [r for r in rest_rows("SHOW REST SERVICES") if r[0] == path][0]

rest("CREATE REST SERVICE /replaced")
rest("USE REST SERVICE /replaced; CREATE OR REPLACE REST SERVICE /replaced COMMENT 'new'; CREATE REST SCHEMA /s1 FROM sakila")
EXPECT_EQ([["/s1", "ENABLED"]], rest_rows("SHOW REST SCHEMAS FROM SERVICE /replaced"))
EXPECT_EQ("YES", current_service_row("/replaced")[2])
# /s1 became the current schema; its replacement does too
rest("CREATE OR REPLACE REST SCHEMA /s1 FROM sakila COMMENT 'new'; CREATE REST VIEW /city AS sakila.city")
EXPECT_EQ([["/city", "ENABLED"]], rest_rows("SHOW REST VIEWS ON SERVICE /replaced SCHEMA /s1"))
# A replacement that fails leaves the state as it was
EXPECT_THROWS(lambda: rest("CREATE OR REPLACE REST SCHEMA /s1 FROM sakila ITEMS PER PAGE 99999"), "CONSTRAINT `rest_schema_max_page_size` failed")
EXPECT_EQ([["/city", "ENABLED"]], rest_rows("SHOW REST VIEWS"))
rest("USE REST SERVICE /myService")
rest("DROP REST SERVICE /replaced")

#@<> CREATE OR REPLACE REST SERVICE and SCHEMA update in place
# A deployment script runs its statements again on every deploy: OR REPLACE
# keeps the ids and what hangs on them, and writes the settings anew
def md_one(sql):
    return session.run_sql(sql).fetch_one()[0]

rest("""CREATE REST SERVICE /inPlace PUBLISHED PROTOCOL HTTP COMMENT 'old'
    AUTHENTICATION PATH '/auth' OPTIONS {"a": 1} METADATA {"m": 1}""")
rest("CREATE REST SCHEMA /s ON SERVICE /inPlace FROM sakila PRIVATE AUTHENTICATION REQUIRED ITEMS PER PAGE 10 COMMENT 'old' OPTIONS {\"a\": 1}")
rest("CREATE REST VIEW /city ON SERVICE /inPlace SCHEMA /s AS sakila.city")
rest("CREATE REST ROLE \"inPlaceRole\" ON SERVICE /inPlace")
rest("CREATE REST CONTENT SET /cs ON SERVICE /inPlace")
rest("CREATE REST AUTH APP \"inPlaceKept\" VENDOR MRS")
rest("CREATE REST AUTH APP \"inPlaceAdded\" VENDOR MRS")
rest("ALTER REST SERVICE /inPlace ADD AUTH APP \"inPlaceKept\"")
def current_ids():
    return [md_one("SELECT id FROM mariadb_rest_service.service WHERE url_context_root = '/inPlace'"),
            md_one("SELECT id FROM mariadb_rest_service.rest_schema WHERE request_path = '/s'"),
            md_one("SELECT o.id FROM mariadb_rest_service.rest_object o JOIN mariadb_rest_service.rest_schema s ON o.rest_schema_id = s.id WHERE s.request_path = '/s'")]
ids = current_ids()
def linked_apps():
    return [r[0] for r in rest_rows("SHOW REST AUTH APPS FROM SERVICE /inPlace")]

replace_service = "CREATE OR REPLACE REST SERVICE /inPlace COMMENT 'new' ADD AUTH APP \"inPlaceAdded\""
EXPECT_EQ("REST SERVICE `/inPlace` created successfully.", rest_info(replace_service))
EXPECT_EQ(ids, current_ids())
# An option the statement leaves out takes the default of a new service
EXPECT_EQ(["new", 0, "/authentication", None],
          list(session.run_sql("SELECT comments, published, auth_path, metadata FROM mariadb_rest_service.service WHERE id = ?", [ids[0]]).fetch_one()))
EXPECT_EQ(md_one("SELECT options FROM mariadb_rest_service.service WHERE url_context_root = '/myService'"),
          md_one("SELECT options FROM mariadb_rest_service.service WHERE id = '%s'" % ids[0]))
# The schemas, roles, content sets and the auth app links it had stay
EXPECT_EQ([["/s", "PRIVATE"]], rest_rows("SHOW REST SCHEMAS FROM SERVICE /inPlace"))
EXPECT_EQ(1, md_one("SELECT COUNT(*) FROM mariadb_rest_service.mrs_role WHERE caption = 'inPlaceRole' AND specific_to_service_id = '%s'" % ids[0]))
EXPECT_EQ(1, md_one("SELECT COUNT(*) FROM mariadb_rest_service.content_set WHERE service_id = '%s'" % ids[0]))
EXPECT_EQ(["inPlaceAdded", "inPlaceKept"], sorted(linked_apps()))
# Running it again changes nothing: ADD skips a linked auth app
EXPECT_EQ("REST SERVICE `/inPlace` created successfully.", rest_info(replace_service))
EXPECT_EQ(["inPlaceAdded", "inPlaceKept"], sorted(linked_apps()))
# REMOVE ... IF EXISTS unlinks, and skips an auth app that is not linked
for _ in range(2):
    rest("CREATE OR REPLACE REST SERVICE /inPlace COMMENT 'new' REMOVE AUTH APP \"inPlaceAdded\" IF EXISTS")
    EXPECT_EQ(["inPlaceKept"], linked_apps())
EXPECT_THROWS(lambda: rest("ALTER REST SERVICE /inPlace REMOVE AUTH APP \"inPlaceAdded\""), "The REST auth app cannot be removed as it is not assigned to the REST service.")
rest("ALTER REST SERVICE /inPlace REMOVE AUTH APP \"inPlaceAdded\" IF EXISTS")
# On a missing service, a statement that only removes auth apps, each IF
# EXISTS, is nothing to do; one that also changes the service needs it
EXPECT_EQ(0, rest("ALTER REST SERVICE /nope REMOVE AUTH APP \"inPlaceAdded\" IF EXISTS").get_affected_items_count())
EXPECT_THROWS(lambda: rest("ALTER REST SERVICE /nope REMOVE AUTH APP \"inPlaceAdded\""), "Could not find the REST SERVICE /nope.")
EXPECT_THROWS(lambda: rest("ALTER REST SERVICE /nope COMMENT 'x' REMOVE AUTH APP \"inPlaceAdded\" IF EXISTS"), "Could not find the REST SERVICE /nope.")

# The schema: its settings anew, its id and its objects kept
EXPECT_EQ("REST SCHEMA `/inPlace/s` created successfully.", rest_info("CREATE OR REPLACE REST SCHEMA /s ON SERVICE /inPlace FROM sakila COMMENT 'new'"))
EXPECT_EQ(ids, current_ids())
EXPECT_EQ(["sakila", 1, 0, 25, "new", None],
          list(session.run_sql("SELECT name, enabled, requires_auth, items_per_page, comments, options FROM mariadb_rest_service.rest_schema WHERE id = ?", [ids[1]]).fetch_one()))
EXPECT_EQ([["/city", "ENABLED"]], rest_rows("SHOW REST VIEWS ON SERVICE /inPlace SCHEMA /s"))
# A database schema that does not exist fails and leaves the schema as it was
EXPECT_THROWS(lambda: rest("CREATE OR REPLACE REST SCHEMA /s ON SERVICE /inPlace FROM nope"), "The given database schema name 'nope' does not exists.")
EXPECT_EQ("new", md_one("SELECT comments FROM mariadb_rest_service.rest_schema WHERE id = '%s'" % ids[1]))
# The database schema cannot change under REST objects: they name only
# their table, and would point at another database's table, without grants
moved = "Its database schema cannot change from `sakila` to `mysql` while it has REST objects. Drop them, or the REST SCHEMA, first."
EXPECT_THROWS(lambda: rest("CREATE OR REPLACE REST SCHEMA /s ON SERVICE /inPlace FROM mysql"), "Failed to create the REST SCHEMA `/inPlace/s`. " + moved)
EXPECT_THROWS(lambda: rest("ALTER REST SCHEMA /s ON SERVICE /inPlace FROM mysql COMMENT 'x'"), "Failed to update the REST SCHEMA `/inPlace/s`. " + moved)
EXPECT_EQ("sakila", md_one("SELECT name FROM mariadb_rest_service.rest_schema WHERE id = '%s'" % ids[1]))
# Without REST objects the database schema can change
rest("CREATE REST SCHEMA /empty ON SERVICE /inPlace FROM sakila")
rest("CREATE OR REPLACE REST SCHEMA /empty ON SERVICE /inPlace FROM mysql")
rest("ALTER REST SCHEMA /empty ON SERVICE /inPlace FROM sakila COMMENT 'back'")
EXPECT_EQ("sakila", md_one("SELECT name FROM mariadb_rest_service.rest_schema WHERE request_path = '/empty'"))

rest("DROP REST SERVICE /inPlace")
rest("DROP REST AUTH APP \"inPlaceKept\"")
rest("DROP REST AUTH APP \"inPlaceAdded\"")

#@<> SHOW REST SERVICES FORMAT=JSON
def json_list(sql, column):
    res = rest(sql)
    EXPECT_EQ([column], res.get_column_names())
    rows = res.fetch_all()
    EXPECT_EQ(1, len(rows))
    return json.loads(rows[0][0])

docs = json_list("SHOW REST SERVICES FORMAT=JSON", "REST SERVICES")
EXPECT_EQ(list, type(docs))
traditional = rest_rows("SHOW REST SERVICES")
EXPECT_EQ(sorted(r[0] for r in traditional), [d["full_service_path"] for d in docs])
# The documents of SHOW CREATE REST SERVICE without rest_schemas, plus is_current
for doc in docs:
    EXPECT_FALSE("rest_schemas" in doc)
    if "'" in doc["full_service_path"]:
        continue  # quoted developer names, checked above
    shown = json.loads(rest("SHOW CREATE REST SERVICE %s FORMAT=JSON" % doc["full_service_path"]).fetch_one()[0])
    EXPECT_EQ(shown, {k: v for k, v in doc.items() if k != "is_current"})
EXPECT_EQ(["/myService"], [d["full_service_path"] for d in docs if d["is_current"]])
EXPECT_EQ([bool], list(set(type(d["is_current"]) for d in docs)))
EXPECT_EQ(dict, type(docs[0]["options"]))
# The traditional form is unchanged
EXPECT_EQ(["REST SERVICE Path", "enabled", "current", "auth_apps"], rest("SHOW REST SERVICES FORMAT=TRADITIONAL").get_column_names())
EXPECT_EQ(traditional, rest_rows("SHOW REST SERVICES FORMAT=TRADITIONAL"))

#@<> SHOW REST SCHEMAS FORMAT=JSON
docs = json_list("SHOW REST SCHEMAS FROM SERVICE /full FORMAT=JSON", "REST SCHEMAS")
EXPECT_EQ([json.loads(rest("SHOW CREATE REST SCHEMA /sakila ON SERVICE /full FORMAT=JSON").fetch_one()[0])], docs)
EXPECT_EQ("DATABASE_SCHEMA", docs[0]["schema_type"])
# The current service is the default
EXPECT_EQ(["/sakila"], [d["request_path"] for d in json_list("SHOW REST SCHEMAS FORMAT=JSON", "REST SCHEMAS")])
EXPECT_EQ([["/sakila", "PRIVATE"]], rest_rows("SHOW REST SCHEMAS FORMAT=TRADITIONAL"))
# An empty list is one row holding []
rest("CREATE REST SERVICE /empty")
EXPECT_EQ([], json_list("SHOW REST SCHEMAS ON /empty FORMAT=JSON", "REST SCHEMAS"))
rest("DROP REST SERVICE /empty")

#@<> ALTER REST SCHEMA
res = rest("ALTER REST SCHEMA /sakila NEW REQUEST PATH /sakila2 ENABLED AUTHENTICATION REQUIRED ITEMS PER PAGE 5 COMMENT 'c' MERGE OPTIONS {\"x\": 1}")
EXPECT_EQ(1, res.get_affected_items_count())
rest("ALTER REST SCHEMA /sakila2 MERGE OPTIONS {\"y\": 2}")
EXPECT_EQ("""CREATE OR REPLACE REST SCHEMA /sakila2 ON SERVICE /myService
    FROM `sakila`
    AUTHENTICATION REQUIRED
    ITEMS PER PAGE 5
    COMMENT 'c'
    OPTIONS {
        "x": 1,
        "y": 2
    };""", rest("SHOW CREATE REST SCHEMA /sakila2").fetch_one()[0])
EXPECT_THROWS(lambda: rest("ALTER REST SCHEMA /nope DISABLED"), "Failed to update the REST SCHEMA `/myService/nope`. Could not find the REST SCHEMA /myService/nope.")
rest("ALTER REST SCHEMA /sakila2 ON SERVICE /myService NEW REQUEST PATH /sakila")

#@<> DROP REST SCHEMA
EXPECT_THROWS(lambda: rest("DROP REST SCHEMA /nope"), "Failed to drop the REST SCHEMA `/myService/nope`. The given REST SCHEMA `/myService/nope` could not be found.")
EXPECT_EQ("REST SCHEMA `/myService/nope` dropped successfully.", rest_info("DROP REST SCHEMA IF EXISTS /nope"))
# IF EXISTS: a missing service is nothing to do either
EXPECT_EQ("REST SCHEMA `/nope/x` dropped successfully.", rest_info("DROP REST SCHEMA IF EXISTS /x FROM SERVICE /nope"))
EXPECT_THROWS(lambda: rest("DROP REST SCHEMA /x FROM SERVICE /nope"), "Could not find the REST SERVICE /nope.")
# FOR DATABASE: only a REST schema on that database schema is dropped, so a
# deployment script can drop one that moved to another database every time
rest("CREATE REST SCHEMA /moved ON SERVICE /full FROM sakila")
rest("CREATE REST VIEW /city ON SERVICE /full SCHEMA /moved AS sakila.city")
EXPECT_EQ(0, rest("DROP REST SCHEMA IF EXISTS /moved FROM SERVICE /full FOR DATABASE mysql").get_affected_items_count())
EXPECT_EQ([["/moved", "ENABLED"]], [r for r in rest_rows("SHOW REST SCHEMAS FROM SERVICE /full") if r[0] == "/moved"])
EXPECT_THROWS(lambda: rest("DROP REST SCHEMA /moved FROM SERVICE /full FOR DATABASE mysql"), "The given REST SCHEMA `/full/moved` could not be found.")
EXPECT_EQ("REST SCHEMA `/nope/moved` dropped successfully.", rest_info("DROP REST SCHEMA IF EXISTS /moved FROM SERVICE /nope FOR DATABASE sakila"))
EXPECT_EQ("REST SCHEMA `/full/moved` dropped successfully.", rest_info("DROP REST SCHEMA IF EXISTS /moved FROM SERVICE /full FOR DATABASE sakila"))
EXPECT_EQ([], [r for r in rest_rows("SHOW REST SCHEMAS FROM SERVICE /full") if r[0] == "/moved"])
EXPECT_EQ(0, session.run_sql("SELECT COUNT(*) FROM mariadb_rest_service.rest_object WHERE request_path = '/city' AND rest_schema_id NOT IN (SELECT id FROM mariadb_rest_service.rest_schema)").fetch_one()[0])
EXPECT_EQ("REST SCHEMA `/full/sakila` dropped successfully.", rest_info("DROP REST SCHEMA /sakila FROM SERVICE /full"))
EXPECT_EQ([], rest_rows("SHOW REST SCHEMAS FROM /full"))
EXPECT_EQ([["/sakila", "ENABLED"]], rest_rows("SHOW REST SCHEMAS"))

#@<> CLONE REST SERVICE
res = rest("CLONE REST SERVICE /myService NEW REQUEST PATH /myClone")
EXPECT_EQ(1, res.get_affected_items_count())
EXPECT_EQ("REST SERVICE `/myService` cloned to `/myClone` successfully.", res.get_info())
EXPECT_EQ([["/sakila", "ENABLED"]], rest_rows("SHOW REST SCHEMAS FROM SERVICE /myClone"))
EXPECT_EQ("REST SERVICE `/myClone` dropped successfully.", rest_info("DROP REST SERVICE /myClone"))

#@<> CLONE REST SERVICE copies roles, groups, auth app links and row security
md = "mariadb_rest_service."
def sql_rows(sql):
    return [list(r) for r in session.run_sql(sql).fetch_all()]
def service_id(path, developers=False):
    return "(SELECT id FROM %sservice WHERE url_context_root = '%s' AND in_development IS %sNULL)" % (md, path, "NOT " if developers else "")

rest("CREATE REST SERVICE /cloneSrc COMMENT 'source'")
rest("CREATE REST SCHEMA /sakila ON SERVICE /cloneSrc FROM sakila")
rest("CREATE REST VIEW /city ON SERVICE /cloneSrc SCHEMA /sakila AS sakila.city")
rest("CREATE REST AUTH APP \"Clone App\" VENDOR MRS")
rest("ALTER REST SERVICE /cloneSrc ADD AUTH APP \"Clone App\"")
rest("CREATE REST USER \"cloner\"@\"Clone App\" IDENTIFIED BY \"MariaDBR0cks!\"")
rest("CREATE REST ROLE \"base\" ON SERVICE /cloneSrc")
rest("CREATE REST ROLE \"derived\" EXTENDS \"base\" ON SERVICE /cloneSrc COMMENT 'more'")
rest("GRANT REST READ ON SERVICE /cloneSrc SCHEMA /sakila TO \"base\" ON SERVICE /cloneSrc")
rest("GRANT REST READ ON SERVICE `*` SCHEMA /sakila OBJECT /city TO \"derived\" ON SERVICE /cloneSrc")
rest("GRANT REST ROLE \"derived\" ON SERVICE /cloneSrc TO \"cloner\"@\"Clone App\"")
# A pattern that matches the source works on it as its path does; one that
# differs only in case does not match (the daemon's glob is case-sensitive)
rest("CREATE REST ROLE \"pattern\" ON SERVICE /cloneSrc")
rest("GRANT REST READ ON SERVICE `/clone?r*` SCHEMA /sakila TO \"pattern\" ON SERVICE /cloneSrc")
# Two privileges that end up on the same paths in the clone become one
rest("GRANT REST DELETE ON SERVICE /cloneSrc SCHEMA /sakila TO \"pattern\" ON SERVICE /cloneSrc")
rest("CREATE REST ROLE \"otherCase\" ON SERVICE /cloneSrc")
rest("GRANT REST UPDATE ON SERVICE /CloneSrc SCHEMA /sakila TO \"otherCase\" ON SERVICE /cloneSrc")
rest("CREATE REST ROLE \"cloneGlobal\" ON ANY SERVICE")
rest("GRANT REST READ, UPDATE ON SERVICE /cloneSrc SCHEMA /sakila TO \"cloneGlobal\" ON ANY SERVICE")
rest("GRANT REST READ ON SERVICE /elsewhere TO \"cloneGlobal\" ON ANY SERVICE")
# What REST SQL does not reach: service columns, user groups, hierarchies and
# row group security
src = service_id("/cloneSrc")
session.run_sql("UPDATE %sservice SET enable_sql_endpoint = 1, custom_metadata_schema = 'custom' WHERE id = %s" % (md, src))
session.run_sql("UPDATE %sservice_has_auth_app SET options = '{\"o\": 1}' WHERE service_id = %s" % (md, src))
session.run_sql("INSERT INTO %smrs_user_hierarchy_type (caption, specific_to_service_id) SELECT 'reports', %s" % (md, src))
session.run_sql("INSERT INTO %smrs_user_hierarchy (user_id, reporting_to_user_id, user_hierarchy_type_id) SELECT u.id, u.id, t.id FROM %smrs_user u, %smrs_user_hierarchy_type t WHERE u.name = 'cloner' AND t.caption = 'reports'" % (md, md, md))
session.run_sql("INSERT INTO %smrs_user_group (caption, specific_to_service_id) VALUES ('team', %s), ('dept', %s)" % (md, src, src))
session.run_sql("INSERT INTO %smrs_user_has_group (user_id, user_group_id) SELECT u.id, g.id FROM %smrs_user u, %smrs_user_group g WHERE u.name = 'cloner' AND g.caption = 'team'" % (md, md, md))
session.run_sql("INSERT INTO %smrs_user_group_has_role (user_group_id, role_id) SELECT g.id, r.id FROM %smrs_user_group g, %smrs_role r WHERE g.caption = 'team' AND r.caption = 'derived'" % (md, md, md))
session.run_sql("INSERT INTO %smrs_group_hierarchy_type (caption) VALUES ('org')" % md)
session.run_sql("INSERT INTO %smrs_user_group_hierarchy (user_group_id, parent_group_id, group_hierarchy_type_id, level) SELECT t.id, d.id, h.id, 1 FROM %smrs_user_group t, %smrs_user_group d, %smrs_group_hierarchy_type h WHERE t.caption = 'team' AND d.caption = 'dept' AND h.caption = 'org'" % (md, md, md, md))
session.run_sql("INSERT INTO %smrs_rest_object_row_group_security (rest_object_id, group_hierarchy_type_id, row_group_ownership_column, level) SELECT o.id, h.id, 'city_id', 2 FROM %srest_object o, %smrs_group_hierarchy_type h WHERE o.rest_schema_id IN (SELECT id FROM %srest_schema WHERE service_id = %s) AND h.caption = 'org'" % (md, md, md, md, src))

EXPECT_EQ("REST SERVICE `/cloneSrc` cloned to `/cloneCopy` successfully.", rest_info("CLONE REST SERVICE /cloneSrc NEW REQUEST PATH /cloneCopy"))
copy = service_id("/cloneCopy")

# The dump of the copy is the one of the source under the new path
EXPECT_EQ(rest("SHOW CREATE REST SERVICE /cloneSrc INCLUDING ALL ENDPOINTS").fetch_one()[0].replace("/cloneSrc", "/cloneCopy"),
          rest("SHOW CREATE REST SERVICE /cloneCopy INCLUDING ALL ENDPOINTS").fetch_one()[0])
EXPECT_EQ([[1, "custom", "{\"o\": 1}"]], sql_rows("SELECT s.enable_sql_endpoint, s.custom_metadata_schema, l.options FROM %sservice s JOIN %sservice_has_auth_app l ON l.service_id = s.id WHERE s.id = %s" % (md, md, copy)))

# The roles extend the copies, their privileges name the new path, the user keeps the role
EXPECT_EQ([["GRANT REST READ ON SERVICE /cloneCopy SCHEMA /sakila OBJECT `*` TO `base` ON SERVICE /cloneCopy"]], rest_rows("SHOW REST GRANTS FOR \"base\" ON SERVICE /cloneCopy"))
EXPECT_EQ([["GRANT REST READ ON SERVICE `*` SCHEMA /sakila OBJECT /city TO `derived` ON SERVICE /cloneCopy"]], rest_rows("SHOW REST GRANTS FOR \"derived\" ON SERVICE /cloneCopy"))
# The pattern that matches the source names the copy; the dead one stays dead
EXPECT_EQ([["GRANT REST READ,DELETE ON SERVICE /cloneCopy SCHEMA /sakila OBJECT `*` TO `pattern` ON SERVICE /cloneCopy"]], rest_rows("SHOW REST GRANTS FOR \"pattern\" ON SERVICE /cloneCopy"))
EXPECT_EQ([["GRANT REST UPDATE ON SERVICE /CloneSrc SCHEMA /sakila OBJECT `*` TO `otherCase` ON SERVICE /cloneCopy"]], rest_rows("SHOW REST GRANTS FOR \"otherCase\" ON SERVICE /cloneCopy"))
EXPECT_EQ([["base"]], sql_rows("SELECT p.caption FROM %smrs_role r JOIN %smrs_role p ON p.id = r.derived_from_role_id WHERE r.caption = 'derived' AND r.specific_to_service_id = %s AND p.specific_to_service_id = %s" % (md, md, copy, copy)))
EXPECT_EQ([["cloner"]], sql_rows("SELECT u.name FROM %smrs_user_has_role ur JOIN %smrs_user u ON u.id = ur.user_id JOIN %smrs_role r ON r.id = ur.role_id WHERE r.specific_to_service_id = %s" % (md, md, md, copy)))
# The privileges of the global role are left as they are: none on the new path
global_grants = [
    ["GRANT REST READ,UPDATE ON SERVICE /cloneSrc SCHEMA /sakila OBJECT `*` TO `cloneGlobal` ON ANY SERVICE"],
    ["GRANT REST READ ON SERVICE /elsewhere SCHEMA `*` OBJECT `*` TO `cloneGlobal` ON ANY SERVICE"]]
EXPECT_EQ(global_grants, rest_rows("SHOW REST GRANTS FOR \"cloneGlobal\" ON ANY SERVICE"))

# Groups with their members, roles and hierarchy; the user hierarchy type
EXPECT_EQ([["dept", None, None], ["team", "cloner", "derived"]], sql_rows("SELECT g.caption, u.name, r.caption FROM %smrs_user_group g LEFT JOIN %smrs_user_has_group ug ON ug.user_group_id = g.id LEFT JOIN %smrs_user u ON u.id = ug.user_id LEFT JOIN %smrs_user_group_has_role gr ON gr.user_group_id = g.id LEFT JOIN %smrs_role r ON r.id = gr.role_id AND r.specific_to_service_id = %s WHERE g.specific_to_service_id = %s ORDER BY g.caption" % (md, md, md, md, md, copy, copy)))
EXPECT_EQ([["team", "dept", 1]], sql_rows("SELECT c.caption, p.caption, h.level FROM %smrs_user_group_hierarchy h JOIN %smrs_user_group c ON c.id = h.user_group_id JOIN %smrs_user_group p ON p.id = h.parent_group_id WHERE c.specific_to_service_id = %s AND p.specific_to_service_id = %s" % (md, md, md, copy, copy)))
EXPECT_EQ([["reports", 1]], sql_rows("SELECT t.caption, COUNT(h.user_id) FROM %smrs_user_hierarchy_type t LEFT JOIN %smrs_user_hierarchy h ON h.user_hierarchy_type_id = t.id WHERE t.specific_to_service_id = %s GROUP BY t.caption" % (md, md, copy)))
# Row group security of the copied object
EXPECT_EQ([["/city", "city_id", 2]], sql_rows("SELECT o.request_path, s.row_group_ownership_column, s.level FROM %smrs_rest_object_row_group_security s JOIN %srest_object o ON o.id = s.rest_object_id WHERE o.rest_schema_id IN (SELECT id FROM %srest_schema WHERE service_id = %s)" % (md, md, md, copy)))

#@<> CLONE REST SERVICE for a developer on the same path
EXPECT_EQ("REST SERVICE `/cloneSrc` cloned to `dev@/cloneSrc` successfully.", rest_info("CLONE REST SERVICE /cloneSrc NEW REQUEST PATH dev@/cloneSrc"))
EXPECT_EQ([["/sakila", "ENABLED"]], rest_rows("SHOW REST SCHEMAS FROM SERVICE dev@/cloneSrc"))
EXPECT_EQ([["GRANT REST READ ON SERVICE /cloneSrc SCHEMA /sakila OBJECT `*` TO `base` ON SERVICE dev@/cloneSrc"]], rest_rows("SHOW REST GRANTS FOR \"base\" ON SERVICE dev@/cloneSrc"))
# The global role's privilege on the path already covers the copy
EXPECT_EQ(global_grants, rest_rows("SHOW REST GRANTS FOR \"cloneGlobal\" ON ANY SERVICE"))

#@<> CLONE REST SERVICE never extends the privileges of a global role on the new path
# Privilege paths ignore developers: a clone for dev@/elsewhere must not add the
# source's operations to the global role's privilege on the published /elsewhere
rest("CREATE REST SERVICE /elsewhere PUBLISHED")
EXPECT_EQ("REST SERVICE `/cloneSrc` cloned to `dev@/elsewhere` successfully.", rest_info("CLONE REST SERVICE /cloneSrc NEW REQUEST PATH dev@/elsewhere"))
EXPECT_EQ(global_grants, rest_rows("SHOW REST GRANTS FOR \"cloneGlobal\" ON ANY SERVICE"))
rest("DROP REST SERVICE dev@/elsewhere")
rest("DROP REST SERVICE /elsewhere")

#@<> Dropping a clone leaves the source alone
dump = rest("SHOW CREATE REST SERVICE /cloneSrc INCLUDING ALL ENDPOINTS").fetch_one()[0]
rest("DROP REST SERVICE dev@/cloneSrc")
rest("DROP REST SERVICE /cloneCopy")
EXPECT_EQ(dump, rest("SHOW CREATE REST SERVICE /cloneSrc INCLUDING ALL ENDPOINTS").fetch_one()[0])
EXPECT_EQ(global_grants, rest_rows("SHOW REST GRANTS FOR \"cloneGlobal\" ON ANY SERVICE"))
EXPECT_EQ([[4, 2, 1, 1]], sql_rows("SELECT (SELECT COUNT(*) FROM %smrs_role WHERE specific_to_service_id = %s), (SELECT COUNT(*) FROM %smrs_user_group WHERE specific_to_service_id = %s), (SELECT COUNT(*) FROM %smrs_user_hierarchy_type WHERE specific_to_service_id = %s), (SELECT COUNT(*) FROM %smrs_rest_object_row_group_security)" % (md, src, md, src, md, src, md)))

#@<> The dump of a service holds the GRANTs of its roles, parents before the roles extending them
rest("CREATE REST ROLE \"aChild\" EXTENDS \"base\" ON SERVICE /cloneSrc")
rest("GRANT REST DELETE ON SERVICE /cloneSrc SCHEMA /sakila OBJECT /city TO \"aChild\" ON SERVICE /cloneSrc")
dump = rest("SHOW CREATE REST SERVICE /cloneSrc INCLUDING ALL ENDPOINTS").fetch_one()[0]
# Privileges on the service's own path are ON CURRENT SERVICE, so the
# script names the service only in CREATE REST SERVICE and USE REST SERVICE
EXPECT_IN("CREATE REST ROLE `base`;\n\nGRANT REST READ ON CURRENT SERVICE SCHEMA /sakila OBJECT `*` TO `base`;\n\n", dump)
EXPECT_IN("CREATE REST ROLE `aChild` EXTENDS `base`;\n\nGRANT REST DELETE ON CURRENT SERVICE SCHEMA /sakila OBJECT /city TO `aChild`;\n\n", dump)
# So is a pattern that matches the service's path; one that does not keeps its path
EXPECT_IN("GRANT REST READ,DELETE ON CURRENT SERVICE SCHEMA /sakila OBJECT `*` TO `pattern`;", dump)
EXPECT_IN("GRANT REST UPDATE ON SERVICE /CloneSrc SCHEMA /sakila OBJECT `*` TO `otherCase`;", dump)
EXPECT_TRUE(dump.index("CREATE REST ROLE `base`") < dump.index("CREATE REST ROLE `aChild`"), dump)
EXPECT_EQ(2, dump.count("/cloneSrc"), dump)
# Loaded under another path by changing those two statements only
reloaded = dump.replace("REST SERVICE /cloneSrc", "REST SERVICE /reloaded")
dump_file = os.path.join(__tmp_dir, "cloneSrc.mrs.sql")
testutil.create_file(dump_file, reloaded)
testutil.call_mysqlsh([__sandbox_uri1, "--sql", "-f", dump_file], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS("REST SERVICE `/reloaded` created successfully.")
WIPE_OUTPUT()
EXPECT_EQ(reloaded, rest("SHOW CREATE REST SERVICE /reloaded INCLUDING ALL ENDPOINTS").fetch_one()[0])
EXPECT_EQ([["GRANT REST READ ON SERVICE /reloaded SCHEMA /sakila OBJECT `*` TO `base` ON SERVICE /reloaded"]], rest_rows("SHOW REST GRANTS FOR \"base\" ON SERVICE /reloaded"))
os.remove(dump_file)
rest("DROP REST SERVICE /reloaded")
rest("DROP REST SERVICE /cloneSrc")
rest("DROP REST ROLE \"cloneGlobal\" ON ANY SERVICE")
rest("DROP REST USER \"cloner\"@\"Clone App\"")
rest("DROP REST AUTH APP \"Clone App\"")
session.run_sql("DELETE FROM %smrs_group_hierarchy_type WHERE caption = 'org'" % md)

#@<> SHOW CREATE REST SERVICE ... INCLUDING ... ENDPOINTS is the dump; running it loads the service
# The script any client saves and runs: there are no DUMP or LOAD
# statements, a server cannot reach the client's files
EXPECT_THROWS(lambda: rest("DUMP REST SERVICE /myService AS SCRIPT INCLUDING ALL ENDPOINTS TO '/tmp/x'"), "")
EXPECT_THROWS(lambda: rest("LOAD REST SERVICE FROM '/tmp/x'"), "")
dump = rest("SHOW CREATE REST SERVICE /myService INCLUDING ALL ENDPOINTS").fetch_one()[0]
EXPECT_IN("CREATE OR REPLACE REST SERVICE /myService\n", dump)
# The script names the service once: the endpoints act on the current one
EXPECT_IN("CREATE OR REPLACE REST SERVICE /myService\n", dump)
EXPECT_IN(";\n\nUSE REST SERVICE /myService;\n\n", dump)
EXPECT_IN("CREATE OR REPLACE REST SCHEMA /sakila\n    FROM `sakila`", dump)
EXPECT_FALSE("ON SERVICE" in dump, dump)
EXPECT_EQ(dump, rest("SHOW CREATE REST SERVICE /myService INCLUDING DATABASE AND STATIC AND DYNAMIC ENDPOINTS").fetch_one()[0])
dump_file = os.path.join(__tmp_dir, "myService.mrs.sql")
# Loaded under another path by rewriting the script
testutil.create_file(dump_file, dump.replace("/myService", "/loaded"))
testutil.call_mysqlsh([__sandbox_uri1, "--sql", "-f", dump_file], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS("REST SERVICE `/loaded` created successfully.")
WIPE_OUTPUT()
EXPECT_EQ([["/sakila", "ENABLED"]], rest_rows("SHOW REST SCHEMAS FROM SERVICE /loaded"))
EXPECT_EQ(dump.replace("/myService", "/loaded"), rest("SHOW CREATE REST SERVICE /loaded INCLUDING ALL ENDPOINTS").fetch_one()[0])
rest("DROP REST SERVICE /loaded")
os.remove(dump_file)

#@<> SHOW REST DAEMONS
EXPECT_EQ([], rest_rows("SHOW REST DAEMONS"))
# Daemons register themselves in the rest_daemon table of the metadata; the
# ids are UUIDs (given here to fix the order)
daemon_ids = ["0199a1b2-0000-7000-8000-000000000001", "0199a1b2-0000-7000-8000-000000000002"]
session.run_sql("""INSERT INTO mariadb_rest_service.rest_daemon
    (id, name, address, product_name, version, last_check_in, attributes, options) VALUES
    (?, 'daemon1', '127.0.0.1', 'MariaDB REST Daemon', '1.0.0', NOW(), '{}', '{}'),
    (?, 'daemon2', '127.0.0.2', 'MariaDB REST Daemon', '1.0.0', NOW() - INTERVAL 1 HOUR, '{"a": 1}', '{"developer": "mike"}')""", daemon_ids)
res = rest("SHOW REST DAEMONS")
EXPECT_EQ(["id", "name", "address", "product_name", "version", "last_check_in", "active", "developer"], res.get_column_names())
rows = [list(r) for r in res.fetch_all()]
EXPECT_EQ([[daemon_ids[0], "daemon1", "127.0.0.1", "MariaDB REST Daemon", "1.0.0", "YES", None], [daemon_ids[1], "daemon2", "127.0.0.2", "MariaDB REST Daemon", "1.0.0", "NO", "mike"]], [r[:5] + r[6:] for r in rows])
doc = json.loads(rest("SHOW REST DAEMONS FORMAT=JSON").fetch_one()[0])
EXPECT_EQ(daemon_ids, [d["id"] for d in doc])
EXPECT_EQ(["daemon1", "daemon2"], [d["name"] for d in doc])
EXPECT_EQ([{}, {"a": 1}], [d["attributes"] for d in doc])
EXPECT_EQ({"developer": "mike"}, doc[1]["options"])
# The audit log names the daemon by its id
EXPECT_EQ(daemon_ids, [r[0] for r in session.run_sql("SELECT new_row_id FROM mariadb_rest_service.audit_log WHERE table_name = 'rest_daemon' ORDER BY new_row_id").fetch_all()])

#@<> SHOW REST SERVICES FOR DAEMON
missing = "0199a1b2-0000-7000-8000-000000000999"
for daemon_id in daemon_ids:
    served = session.run_sql("SELECT COUNT(DISTINCT service_id) FROM mariadb_rest_service.rest_daemon_services WHERE rest_daemon_id = ?", [daemon_id]).fetch_one()[0]
    EXPECT_EQ(served, len(rest_rows("SHOW REST SERVICES FOR DAEMON '%s'" % daemon_id.upper())))
EXPECT_THROWS(lambda: rest("SHOW REST SERVICES FOR DAEMON '%s'" % missing), "Cannot SHOW the REST services. The given REST DAEMON `%s` could not be found." % missing)
EXPECT_THROWS(lambda: rest("SHOW REST SERVICES FOR DAEMON 999"), "Syntax Error")
for daemon_id in daemon_ids:
    docs = json_list("SHOW REST SERVICES FOR DAEMON '%s' FORMAT=JSON" % daemon_id, "REST SERVICES")
    EXPECT_EQ(sorted(r[0] for r in rest_rows("SHOW REST SERVICES FOR DAEMON '%s'" % daemon_id)), [d["full_service_path"] for d in docs])

#@<> The status cleanup aggregates the reports of the daemons of each version
# Reports older than 4 hours are summed up per minute, per daemon; the
# daemons of one version must not lose the reports of the other version.
session.run_sql("UPDATE mariadb_rest_service.rest_daemon SET version = '2.0.0' WHERE id = ?", [daemon_ids[1]])
for daemon_id in daemon_ids:
    for requests in [3, 4]:
        session.run_sql("INSERT INTO mariadb_rest_service.rest_daemon_status (rest_daemon_id, status_time, timespan, http_requests_get) VALUES (?, DATE_FORMAT(NOW() - INTERVAL 5 HOUR, '%Y-%m-%d %H:%i:10'), 10, ?)", [daemon_id, requests])
session.run_sql("CALL mariadb_rest_service.rest_daemon_status_do_cleanup(NOW())")
EXPECT_EQ([[daemon_ids[0], 60000, 7], [daemon_ids[1], 60000, 7]], [list(r) for r in session.run_sql("SELECT rest_daemon_id, timespan, CAST(http_requests_get AS SIGNED) FROM mariadb_rest_service.rest_daemon_status ORDER BY rest_daemon_id").fetch_all()])
session.run_sql("DELETE FROM mariadb_rest_service.rest_daemon_status")

#@<> DROP REST DAEMON removes its status reports and log entries
session.run_sql("INSERT INTO mariadb_rest_service.rest_daemon_status (rest_daemon_id, timespan) VALUES (?, 10)", [daemon_ids[0]])
session.run_sql("INSERT INTO mariadb_rest_service.rest_daemon_general_log (rest_daemon_id, log_type, message) VALUES (?, 'INFO', 'started')", [daemon_ids[0]])
res = rest("DROP REST DAEMON '%s'" % daemon_ids[0])
EXPECT_EQ("REST DAEMON `%s` dropped successfully." % daemon_ids[0], res.get_info())
EXPECT_EQ(1, res.get_affected_items_count())
EXPECT_EQ(0, session.run_sql("SELECT COUNT(*) FROM mariadb_rest_service.rest_daemon_status").fetch_one()[0])
EXPECT_EQ(0, session.run_sql("SELECT COUNT(*) FROM mariadb_rest_service.rest_daemon_general_log").fetch_one()[0])
EXPECT_EQ(["daemon2"], [r[1] for r in rest_rows("SHOW REST DAEMONS")])
EXPECT_THROWS(lambda: rest("DROP REST DAEMON '%s'" % missing), "Failed to drop the REST DAEMON `%s`. The given REST DAEMON `%s` could not be found." % (missing, missing))
EXPECT_EQ("REST DAEMON `%s` dropped successfully." % missing, rest_info("DROP REST DAEMON IF EXISTS '%s'" % missing))
rest("DROP REST DAEMON '%s'" % daemon_ids[1])
EXPECT_EQ([], rest_rows("SHOW REST DAEMONS"))

#@<> DROP REST SERVICE
EXPECT_THROWS(lambda: rest("DROP REST SERVICE /nope"), "Failed to drop the REST SERVICE `/nope`. The given REST SERVICE `/nope` could not be found.")
EXPECT_EQ("REST SERVICE `/nope` dropped successfully.", rest_info("DROP REST SERVICE IF EXISTS /nope"))
EXPECT_EQ("REST SERVICE `alfredo,mike@/myService` dropped successfully.", rest_info("DROP REST SERVICE mike,alfredo@/myService"))
EXPECT_EQ("REST SERVICE `/myService` dropped successfully.", rest_info("DROP REST SERVICE /myService"))
EXPECT_THROWS(lambda: rest("SHOW REST SCHEMAS"), "No REST SERVICE specified.")
rest("DROP REST SERVICE /myService2")
rest("DROP REST SERVICE /full")
EXPECT_EQ([], rest_rows("SHOW REST SERVICES"))
EXPECT_EQ([["[]"]], rest_rows("SHOW REST SERVICES FORMAT=JSON"))
EXPECT_EQ(["REST SERVICES"], rest("SHOW REST SERVICES FORMAT=JSON").get_column_names())

#@<> Statements through the command line in SQL mode
testutil.call_mysqlsh([__sandbox_uri1, "--sql", "-e", "CREATE REST SERVICE /cli; SHOW REST SERVICES; DROP REST SERVICE /cli;"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS("REST SERVICE `/cli` created successfully.")
EXPECT_STDOUT_CONTAINS("/cli\tENABLED\tNO\t")
EXPECT_STDOUT_CONTAINS("REST SERVICE `/cli` dropped successfully.")
WIPE_OUTPUT()

#@<> A REST SQL script runs like any SQL script
script_file = os.path.join(__tmp_dir, "mrs_script.sql")
testutil.create_file(script_file, "CREATE REST SERVICE /scripted COMMENT 'from a script';\nSELECT 1 AS plain_sql;\nSHOW REST SERVICES;\n")
testutil.call_mysqlsh([__sandbox_uri1, "--sql", "-f", script_file], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS("REST SERVICE `/scripted` created successfully.")
EXPECT_STDOUT_CONTAINS("plain_sql")
EXPECT_STDOUT_CONTAINS("/scripted")
WIPE_OUTPUT()
rest("DROP REST SERVICE /scripted")
os.remove(script_file)

#@<> Cleanup
session.close()
testutil.destroy_sandbox(__mysql_sandbox_port1)
