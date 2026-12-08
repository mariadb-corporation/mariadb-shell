# Assumptions: ensure_schema_does_not_exist is available
# Assumes __uripwd is defined as <user>:<pwd>@<host>:<mysql_port>
from __future__ import print_function
from mysqlsh import mysql

#@<> Session: validating members
classicSession = mysql.get_classic_session(__uripwd)

validate_members(classicSession, [
  'clone',
  'close',
  'commit',
  'get_client_data',
  'get_connection_id',
  'get_server_vendor',
  'get_uri',
  'get_sql_mode',
  'get_ssh_uri',
  'help',
  'in_transaction',
  'is_open',
  'rollback',
  'run_sql',
  'server_vendor',  'start_transaction',
  'set_client_data',
  'track_system_variable',
  'connection_id',
  'uri',
  'ssh_uri',
  '_get_socket_fd'] +
  # query attributes, and option tracking, which sends one, need
  # mysql_bind_param, which Connector/C does not have
  ([] if __mariadb_build else ['set_option_tracker_feature_id',
                               'set_query_attributes']))

#@ ClassicSession: accessing Schemas
schemas = classicSession.get_schemas()

#@ ClassicSession: accessing individual schema
schema = classicSession.get_schema('mysql')

#@ ClassicSession: accessing default schema
dschema = classicSession.get_default_schema()

#@ ClassicSession: accessing current schema
cschema = classicSession.get_current_schema()

#@ ClassicSession: create schema
sf = classicSession.create_schema('classic_session_schema')

#@ ClassicSession: set current schema
classicSession.set_current_schema('classic_session_schema')

#@ ClassicSession: drop schema
classicSession.drop_schema('node_session_schema')

#@Preparation for transaction tests
result = classicSession.run_sql('drop schema if exists classic_session_schema')
result = classicSession.run_sql('create schema classic_session_schema')
result = classicSession.run_sql('use classic_session_schema')

#@ ClassicSession: Transaction handling: rollback
result = classicSession.run_sql('create table sample (name varchar(50) primary key)')
classicSession.start_transaction()
res1 = classicSession.run_sql('insert into sample values ("john")')
res2 = classicSession.run_sql('insert into sample values ("carol")')
res3 = classicSession.run_sql('insert into sample values ("jack")')
classicSession.rollback()

result = classicSession.run_sql('select * from sample')
print('Inserted Documents:', len(result.fetch_all()))

#@ ClassicSession: Transaction handling: commit
//! [ClassicSession: SQL execution example]
# Begins a transaction
classicSession.start_transaction()

# Inserts some records
res1 = classicSession.run_sql('insert into sample values ("john")')
res2 = classicSession.run_sql('insert into sample values ("carol")')
res3 = classicSession.run_sql('insert into sample values ("jack")')

# Commits the transaction
classicSession.commit()
//! [ClassicSession: SQL execution example]

result = classicSession.run_sql('select * from sample')
print('Inserted Documents:', len(result.fetch_all()))

#@ ClassicSession: date handling
classicSession.run_sql("select cast('9999-12-31 23:59:59.999999' as datetime(6))")

#@# ClassicSession: run_sql errors
classicSession.run_sql()
classicSession.run_sql(1, 2, 3)
classicSession.run_sql(1)
classicSession.run_sql('select ?', 5)
classicSession.run_sql('select ?, ?', [1, 2, 3])
classicSession.run_sql('select ?, ?', [1])

#@<OUT> ClassicSession: run_sql placeholders
classicSession.run_sql("select ?, ?", ['hello', 1234])

#@<> ClassicSession: run_sql binds dates and times
import datetime
row = classicSession.run_sql("select cast(? as date), cast(? as time(6)), cast(? as datetime(6)), ? = '2024-02-29'", [datetime.date(2024, 2, 29), datetime.time(13, 45, 7, 120000), datetime.datetime(2024, 2, 29, 13, 45, 7, 120000), datetime.date(2024, 2, 29)]).fetch_one()
assert datetime.date(2024, 2, 29) == row[0], row[0]
assert datetime.time(13, 45, 7, 120000) == row[1], row[1]
assert datetime.datetime(2024, 2, 29, 13, 45, 7, 120000) == row[2], row[2]
assert 1 == row[3], row[3]

row = classicSession.run_sql("select cast(? as time), cast(? as time(6))", [datetime.timedelta(hours=-1, minutes=-30), datetime.timedelta(hours=100, seconds=7, microseconds=120000)]).fetch_one()
assert datetime.timedelta(hours=-1, minutes=-30) == row[0], row[0]
assert datetime.timedelta(hours=100, seconds=7, microseconds=120000) == row[1], row[1]

#@<> ClassicSession: runSql with ! placeholders
assert __user == classicSession.run_sql('select user from !.! where user=?', ['mysql', 'user', __user]).fetch_one()[0]

#@<> BUG#38661681 - queries with '!=' should work
assert 1 == classicSession.run_sql('select 1 != 2').fetch_one()[0]
assert 1 == classicSession.run_sql('select 1 != ?', [2]).fetch_one()[0]
assert 1 == classicSession.run_sql('select ?!=2', [1]).fetch_one()[0]

assert __user == classicSession.run_sql('select user from mysql.user where ! != ? and user=?', ['host', __user, __user]).fetch_one()[0]
assert __user == classicSession.run_sql('select user from mysql.user where ? != ! and user=?', [__user, 'host', __user]).fetch_one()[0]
assert __user == classicSession.run_sql('select user from mysql.user where user=? and ? != !', [__user, __user, 'host']).fetch_one()[0]
assert __user == classicSession.run_sql('select user from mysql.user where user=? and ! != ?', [__user, 'host', __user]).fetch_one()[0]

#@ BUG#38661681 - exceptions
classicSession.run_sql('select user from mysql.user where ? != !', [__user]).fetch_one()[0]
classicSession.run_sql('select user from mysql.user where ! != ?', ['host']).fetch_one()[0]

# Cleanup
classicSession.run_sql('drop schema if exists classic_session_schema')
classicSession.close()
