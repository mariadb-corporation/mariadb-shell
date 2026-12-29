#@ {__server_is_maria_db}
#@<> Initialization
# The REST metadata schema is named mariadb_rest_service, optionally with a
# prefix and a postfix (e.g. acme_mariadb_rest_service_eu), so a cloud
# provider can deploy one per customer into the same server. The roles carry
# the same prefix and postfix. A session uses the schema it chose with
# USE REST METADATA SCHEMA, else the default name if visible, else the only
# one visible. The test shell has no msm plugin, so the module deploys the
# bundled MSM project itself.

import json

testutil.deploy_sandbox(__mysql_sandbox_port1, "root")
shell.connect(__sandbox_uri1)

def rest(sql, s=None):
    return (s or session).run_sql(sql)

def rest_rows(sql, s=None):
    return [list(row) for row in rest(sql, s).fetch_all()]

def rest_info(sql, s=None):
    return rest(sql, s).get_info()

def status_schema(s=None):
    return rest("SHOW REST METADATA STATUS", s).fetch_one()[11]

def query_one(sql, s=None):
    return (s or session).run_sql(sql).fetch_one()[0]

def roles_like(pattern):
    return [row[0] for row in session.run_sql("SELECT User FROM mysql.user WHERE is_role = 'Y' AND User LIKE ? ORDER BY User", [pattern]).fetch_all()]

#@<> Nothing deployed: the default name is the one CONFIGURE would deploy
EXPECT_EQ("mariadb_rest_service", status_schema())
EXPECT_EQ([], rest_rows("SHOW REST METADATA SCHEMAS"))
EXPECT_EQ([["[]"]], rest_rows("SHOW REST METADATA SCHEMAS FORMAT=JSON"))
EXPECT_EQ(["REST METADATA SCHEMAS"], rest("SHOW REST METADATA SCHEMAS FORMAT=JSON").get_column_names())
EXPECT_THROWS(lambda: rest("SHOW REST SERVICES"), "The MRS metadata schema `mariadb_rest_service` is not installed. Run CONFIGURE REST METADATA first.")
# The IF EXISTS removals have nothing to do: a deployment script runs them on
# a fresh install too. Without IF EXISTS, and anything else, they still fail.
nothing = "The REST metadata is not configured, so there is nothing to remove."
for statement in ["DROP REST SERVICE IF EXISTS /svc",
                  "DROP REST SCHEMA IF EXISTS /s FROM SERVICE /svc",
                  "DROP REST SCHEMA IF EXISTS /s FROM SERVICE /svc FOR DATABASE db",
                  "DROP REST VIEW IF EXISTS /v FROM SERVICE /svc SCHEMA /s",
                  "DROP REST PROCEDURE IF EXISTS /p FROM SERVICE /svc SCHEMA /s",
                  "DROP REST FUNCTION IF EXISTS /f FROM SERVICE /svc SCHEMA /s",
                  "ALTER REST SERVICE /svc REMOVE AUTH APP 'app' IF EXISTS"]:
    res = rest(statement)
    EXPECT_EQ(nothing, res.get_info(), statement)
    EXPECT_EQ(0, res.get_affected_items_count(), statement)
for statement in ["DROP REST SERVICE /svc",
                  "DROP REST SCHEMA /s FROM SERVICE /svc",
                  "ALTER REST SERVICE /svc REMOVE AUTH APP 'app'",
                  "ALTER REST SERVICE /svc COMMENT 'x' REMOVE AUTH APP 'app' IF EXISTS"]:
    EXPECT_THROWS(lambda: rest(statement), "The MRS metadata schema `mariadb_rest_service` is not installed.")

#@<> CONFIGURE REST METADATA deploys the default schema and roles
# In one script with IF EXISTS removals: the one before it has nothing to
# remove, the one after it runs on the new metadata
res = rest("DROP REST SERVICE IF EXISTS /svc; CONFIGURE REST METADATA; DROP REST SERVICE IF EXISTS /svc")
infos = [res.get_info()]
while res.next_result():
    infos.append(res.get_info())
EXPECT_EQ(["The REST metadata is not configured, so there is nothing to remove.",
           "REST metadata configured successfully.",
           "REST SERVICE `/svc` dropped successfully."], infos)
EXPECT_EQ("5.0.1", query_one("SELECT CONCAT(major, '.', minor, '.', patch) FROM mariadb_rest_service.msm_schema_version"))
EXPECT_EQ(["mariadb_rest_service_admin", "mariadb_rest_service_data_provider", "mariadb_rest_service_dev", "mariadb_rest_service_meta_provider", "mariadb_rest_service_schema_admin", "mariadb_rest_service_user"], roles_like("mariadb_rest_service_%"))
EXPECT_EQ([["mariadb_rest_service", "5.0.1", "YES"]], rest_rows("SHOW REST METADATA SCHEMAS"))
# MySQL's mysql_tasks role is not created
EXPECT_EQ([], roles_like("mysql_task%"))
rest("CREATE REST SERVICE /default")

#@<> CONFIGURE REST METADATA SCHEMA deploys a prefixed and postfixed schema
EXPECT_EQ("REST metadata configured successfully.", rest_info("CONFIGURE REST METADATA SCHEMA acme_mariadb_rest_service_eu"))
EXPECT_EQ(["acme_mariadb_rest_service_admin_eu", "acme_mariadb_rest_service_data_provider_eu", "acme_mariadb_rest_service_dev_eu", "acme_mariadb_rest_service_meta_provider_eu", "acme_mariadb_rest_service_schema_admin_eu", "acme_mariadb_rest_service_user_eu"], roles_like("acme_mariadb_rest_service_%"))
EXPECT_IN("GRANT SELECT, INSERT, UPDATE, DELETE ON `acme_mariadb_rest_service_eu`.`service` TO `acme_mariadb_rest_service_admin_eu`", [row[0] for row in session.run_sql("SHOW GRANTS FOR acme_mariadb_rest_service_admin_eu").fetch_all()])
# The routines, triggers and events are the same in both schemas
for table, column in [("ROUTINES", "ROUTINE_SCHEMA"), ("TRIGGERS", "TRIGGER_SCHEMA"), ("EVENTS", "EVENT_SCHEMA")]:
    counts = [query_one(f"SELECT COUNT(*) FROM information_schema.{table} WHERE {column} = '{schema}'") for schema in ["mariadb_rest_service", "acme_mariadb_rest_service_eu"]]
    EXPECT_EQ(counts[0], counts[1], table)

#@<> After CONFIGURE ... SCHEMA, the session uses that schema
EXPECT_EQ("acme_mariadb_rest_service_eu", status_schema())
EXPECT_EQ([], rest_rows("SHOW REST SERVICES"))
rest("CREATE REST SERVICE /acme")
EXPECT_EQ([["/acme", "ENABLED", "NO", ""]], rest_rows("SHOW REST SERVICES"))
EXPECT_EQ(1, query_one("SELECT COUNT(*) FROM acme_mariadb_rest_service_eu.service"))
EXPECT_EQ(1, query_one("SELECT COUNT(*) FROM mariadb_rest_service.service"))
EXPECT_EQ([["acme_mariadb_rest_service_eu", "5.0.1", "YES"], ["mariadb_rest_service", "5.0.1", "NO"]], rest_rows("SHOW REST METADATA SCHEMAS"))
EXPECT_EQ([{"schema_name": "acme_mariadb_rest_service_eu", "version": "5.0.1", "current": True}, {"schema_name": "mariadb_rest_service", "version": "5.0.1", "current": False}], json.loads(rest("SHOW REST METADATA SCHEMAS FORMAT=JSON").fetch_one()[0]))

#@<> A session that chose nothing uses the default name while it is visible
other = shell.open_session(__sandbox_uri1)
EXPECT_EQ("mariadb_rest_service", status_schema(other))
EXPECT_EQ([["/default", "ENABLED", "NO", ""]], rest_rows("SHOW REST SERVICES", other))

#@<> USE REST METADATA SCHEMA switches, and clears the current service
rest("USE REST SERVICE /default", other)
EXPECT_EQ("Now using REST METADATA SCHEMA `acme_mariadb_rest_service_eu`.", rest_info("USE REST METADATA SCHEMA acme_mariadb_rest_service_eu", other))
EXPECT_EQ([["/acme", "ENABLED", "NO", ""]], rest_rows("SHOW REST SERVICES", other))
EXPECT_THROWS(lambda: rest("SHOW REST SCHEMAS", other), "No REST SERVICE specified.")
EXPECT_THROWS(lambda: rest("USE REST METADATA SCHEMA nope_mariadb_rest_service", other), "Cannot USE the REST metadata schema `nope_mariadb_rest_service`. It is not a REST metadata schema, or not visible to the current account.")
EXPECT_THROWS(lambda: rest("USE REST METADATA SCHEMA sakila", other), "Invalid REST metadata schema name `sakila`.")

#@<> USE REST METADATA SCHEMA of the schema in use keeps the current service and schema
rest("CREATE REST SCHEMA /s ON SERVICE /acme FROM mysql", other)
rest("USE REST SERVICE /acme SCHEMA /s", other)
EXPECT_EQ("Now using REST METADATA SCHEMA `acme_mariadb_rest_service_eu`.", rest_info("USE REST METADATA SCHEMA acme_mariadb_rest_service_eu", other))
EXPECT_EQ([["/acme", "ENABLED", "YES", ""]], rest_rows("SHOW REST SERVICES", other))
EXPECT_EQ([True], [d["is_current"] for d in json.loads(rest("SHOW REST SERVICES FORMAT=JSON", other).fetch_one()[0])])
EXPECT_EQ("CREATE REST SCHEMA", rest("SHOW CREATE REST SCHEMA", other).get_column_names()[0])
# Switching to another schema still clears them
rest("USE REST METADATA SCHEMA mariadb_rest_service", other)
EXPECT_THROWS(lambda: rest("SHOW REST SCHEMAS", other), "No REST SERVICE specified.")
rest("USE REST METADATA SCHEMA acme_mariadb_rest_service_eu", other)
EXPECT_EQ([["/acme", "ENABLED", "NO", ""]], rest_rows("SHOW REST SERVICES", other))
rest("DROP REST SCHEMA /s FROM SERVICE /acme", other)
other.close()

#@<> A FORMAT=JSON list after USE REST METADATA SCHEMA in the same script
testutil.call_mysqlsh([__sandbox_uri1, "--sql", "-e", "USE REST METADATA SCHEMA acme_mariadb_rest_service_eu; SHOW REST SERVICES FORMAT=JSON; SHOW REST METADATA SCHEMAS FORMAT=JSON;"], "", ["MARIADB_SHELL_TERM_COLOR_MODE=nocolor"])
EXPECT_STDOUT_CONTAINS("Now using REST METADATA SCHEMA `acme_mariadb_rest_service_eu`.")
EXPECT_STDOUT_CONTAINS("REST SERVICES")
EXPECT_STDOUT_CONTAINS('"full_service_path": "/acme"')
EXPECT_STDOUT_CONTAINS('"schema_name": "acme_mariadb_rest_service_eu"')
WIPE_OUTPUT()

#@<> Without the default schema, several visible schemas make the statements fail
rest("CONFIGURE REST METADATA SCHEMA beta_mariadb_rest_service")
session.run_sql("DROP SCHEMA mariadb_rest_service")
other = shell.open_session(__sandbox_uri1)
EXPECT_THROWS(lambda: rest("SHOW REST SERVICES", other), "There are several REST metadata schemas: `acme_mariadb_rest_service_eu`, `beta_mariadb_rest_service`. Choose one with USE REST METADATA SCHEMA <name>.")
EXPECT_THROWS(lambda: rest("SHOW REST METADATA STATUS", other), "There are several REST metadata schemas")
# Metadata the session has not chosen still counts: an IF EXISTS removal
# fails as the other statements do, rather than leave endpoints behind
EXPECT_THROWS(lambda: rest("DROP REST SERVICE IF EXISTS /svc", other), "There are several REST metadata schemas")
EXPECT_EQ([["acme_mariadb_rest_service_eu", "5.0.1", "NO"], ["beta_mariadb_rest_service", "5.0.1", "NO"]], rest_rows("SHOW REST METADATA SCHEMAS", other))
rest("USE REST METADATA SCHEMA beta_mariadb_rest_service", other)
EXPECT_EQ([], rest_rows("SHOW REST SERVICES", other))
EXPECT_EQ("beta_mariadb_rest_service", status_schema(other))
other.close()

#@<> An account that sees only its own metadata schema finds it without USE
# The privileges come with the customer's admin role, which has to be the
# account's default role: INFORMATION_SCHEMA only shows what active roles
# grant.
session.run_sql("CREATE USER tenant@'%' IDENTIFIED BY 'tenantpwd'")
session.run_sql("GRANT acme_mariadb_rest_service_admin_eu TO tenant@'%'")
session.run_sql("SET DEFAULT ROLE acme_mariadb_rest_service_admin_eu FOR tenant@'%'")
tenant = shell.open_session(f"tenant:tenantpwd@localhost:{__mysql_sandbox_port1}")
EXPECT_EQ([["acme_mariadb_rest_service_eu", "5.0.1", "YES"]], rest_rows("SHOW REST METADATA SCHEMAS", tenant))
EXPECT_EQ("acme_mariadb_rest_service_eu", status_schema(tenant))
EXPECT_EQ([["/acme", "ENABLED", "NO", ""]], rest_rows("SHOW REST SERVICES", tenant))
rest("CREATE REST SERVICE /tenant", tenant)
EXPECT_EQ(2, query_one("SELECT COUNT(*) FROM acme_mariadb_rest_service_eu.service"))
tenant.close()

#@<> A schema deployed with 5.0.0 is updated to the current version
# The released 5.0.0 deployment script, with the prefix zeta_
import os, tempfile
project = os.path.join(__test_home_path, "..", "mysqlshdk", "libs", "mrs", "db_schema", "mariadb_rest_service.msm.project")
with open(os.path.join(project, "releases", "deployment", "mariadb_rest_service_deployment_5.0.0.sql"), encoding="utf-8") as f:
    script = f.read().replace("/*<msm:schema_prefix>*/", "zeta_").replace("/*<msm:schema_postfix>*/", "")
script_file = os.path.join(tempfile.mkdtemp(), "zeta_5.0.0.sql")
with open(script_file, "w", encoding="utf-8") as f:
    f.write(script)
testutil.import_data(__sandbox_uri1, script_file)
EXPECT_EQ("5.0.0", query_one("SELECT CONCAT(major, '.', minor, '.', patch) FROM zeta_mariadb_rest_service.msm_schema_version"))

rest("USE REST METADATA SCHEMA zeta_mariadb_rest_service")
EXPECT_EQ("REST metadata configured successfully.", rest_info("CONFIGURE REST METADATA UPDATE IF AVAILABLE"))
EXPECT_EQ("5.0.1", query_one("SELECT CONCAT(major, '.', minor, '.', patch) FROM zeta_mariadb_rest_service.msm_schema_version"))
# msm's metadata VIEW was called msm_schema_diagrams in 5.0.0
EXPECT_EQ(["msm_metadata"], [row[0] for row in session.run_sql("SELECT TABLE_NAME FROM information_schema.VIEWS WHERE TABLE_SCHEMA = 'zeta_mariadb_rest_service' AND TABLE_NAME LIKE 'msm\\_%' AND TABLE_NAME <> 'msm_schema_version'").fetch_all()])

#@<> The status cleanup takes only identifier names and counter columns from the daemon
# The list of status variables comes from rest_daemon.attributes, which the
# daemon account writes, and the hourly rest_daemon_status_cleanup event runs
# the downsampling with it as the account that deployed the schema
daemon_id = "99000000-0000-0000-0000-000000000000"

def set_status_variables(variables):
    session.run_sql("UPDATE zeta_mariadb_rest_service.rest_daemon SET attributes = ? WHERE id = ?", [json.dumps({"statusVariables": variables}), daemon_id])

def add_status_rows():
    session.run_sql("INSERT INTO zeta_mariadb_rest_service.rest_daemon_status (rest_daemon_id, status_time, timespan, http_requests_get, details) VALUES (?, NOW() - INTERVAL 3 DAY, 1000, 2, '{\"restReturnedItems\": 5}'), (?, NOW() - INTERVAL 3 DAY, 1000, 3, '{\"restReturnedItems\": 7}')", [daemon_id, daemon_id])

def downsampled_rows():
    return [list(row) for row in session.run_sql("SELECT `timespan`, http_requests_get, CAST(JSON_EXTRACT(details, '$.restReturnedItems') AS UNSIGNED) FROM zeta_mariadb_rest_service.rest_daemon_status WHERE rest_daemon_id = ?", [daemon_id]).fetch_all()]

session.run_sql("INSERT INTO zeta_mariadb_rest_service.rest_daemon (id, name, address, product_name, version) VALUES (?, 'daemon', 'host', 'MariaDB REST Daemon', '9.9.9')", [daemon_id])
counted = [{"name": "httpRequestGet", "column": "http_requests_get"}, {"name": "restReturnedItems"}]

# A name that would close the JSON path and run SQL of its own
set_status_variables(counted + [{"name": "a')) + ((@leak := CURRENT_USER()) IS NULL) + SUM(JSON_EXTRACT(details, '$.a"}])
add_status_rows()
session.run_sql("SET @leak = NULL")
session.run_sql("CALL zeta_mariadb_rest_service.rest_daemon_status_do_cleanup(NOW())")
EXPECT_EQ(None, query_one("SELECT @leak"))
EXPECT_EQ([[86400000, 5, 12]], downsampled_rows())

# Columns that are not counters of rest_daemon_status
session.run_sql("DELETE FROM zeta_mariadb_rest_service.rest_daemon_status WHERE rest_daemon_id = ?", [daemon_id])
set_status_variables(counted + [{"name": "missing", "column": "no_such_column"}, {"name": "key", "column": "id"}, {"name": "spliced", "column": "http_requests_get`, `http_requests_put"}])
add_status_rows()
session.run_sql("CALL zeta_mariadb_rest_service.rest_daemon_status_do_cleanup(NOW())")
EXPECT_EQ([[86400000, 5, 12]], downsampled_rows())

session.run_sql("DELETE FROM zeta_mariadb_rest_service.rest_daemon_status WHERE rest_daemon_id = ?", [daemon_id])
session.run_sql("DELETE FROM zeta_mariadb_rest_service.rest_daemon WHERE id = ?", [daemon_id])

#@<> Older versions cannot be updated
rest("USE REST METADATA SCHEMA beta_mariadb_rest_service")
session.run_sql("CREATE OR REPLACE VIEW beta_mariadb_rest_service.msm_schema_version (major, minor, patch) AS SELECT 4, 1, 5")
EXPECT_THROWS(lambda: rest("CONFIGURE REST METADATA UPDATE IF AVAILABLE"), "Failed to configure the REST metadata. Update of database schema `beta_mariadb_rest_service` to version 5.0.1 requested but the version 4.1.5 cannot be updated.")

#@<> Invalid names are refused
EXPECT_THROWS(lambda: rest("CONFIGURE REST METADATA SCHEMA mysql_rest_service_metadata"), "Invalid REST metadata schema name `mysql_rest_service_metadata`.")

#@<> With the msm plugin loaded, msm deploys on a connection of its own
# A stand-in for the msm plugin: deploySchema() changes its session like the
# deployment script does, then fails; version() says which msm it stands
# for. A global cannot be removed again, so this runs last.
msm_calls = []
msm_version = ["26.10.2"]

def msm_deploy_schema(options):
    msm_session = options["session"]
    msm_calls.append([msm_session.connection_id, options["substitutions"]])
    msm_session.run_sql("USE mysql")
    msm_session.run_sql("SET FOREIGN_KEY_CHECKS = 0")
    raise Exception("msm failed")

msm = shell.create_extension_object()
shell.add_extension_object_member(msm, "deploySchema", msm_deploy_schema, {
    "brief": "Stands in for the msm plugin's deploySchema().",
    "parameters": [{"name": "options", "type": "dictionary"}]})
shell.add_extension_object_member(msm, "version", lambda: msm_version[0], {
    "brief": "Stands in for the msm plugin's version()."})
shell.register_global("msm", msm, {"brief": "Stands in for the msm plugin."})

current_schema = query_one("SELECT DATABASE()")
EXPECT_THROWS(lambda: rest("CONFIGURE REST METADATA SCHEMA gamma_mariadb_rest_service"), "Failed to configure the REST metadata. msm failed")
EXPECT_EQ(1, len(msm_calls))
EXPECT_NE(session.connection_id, msm_calls[0][0])
EXPECT_EQ({"schema_prefix": "gamma_", "schema_postfix": ""}, msm_calls[0][1])
# The session the statement ran on is left as it was
EXPECT_EQ(current_schema, query_one("SELECT DATABASE()"))
EXPECT_EQ(1, query_one("SELECT @@foreign_key_checks"))

#@<> An msm plugin older than 26.10.2 does not take the substitutions: the shell deploys itself
msm_version[0] = "26.10.1"
EXPECT_EQ("REST metadata configured successfully.", rest_info("CONFIGURE REST METADATA SCHEMA delta_mariadb_rest_service"))
EXPECT_EQ(1, len(msm_calls))
EXPECT_EQ("5.0.1", query_one("SELECT CONCAT(major, '.', minor, '.', patch) FROM delta_mariadb_rest_service.msm_schema_version"))

#@<> Cleanup
session.close()
testutil.destroy_sandbox(__mysql_sandbox_port1)
