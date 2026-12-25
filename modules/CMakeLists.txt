# Copyright (c) 2014, 2026, Oracle and/or its affiliates.
# Copyright (c) 2026, MariaDB plc.
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License, version 2.0,
# as published by the Free Software Foundation.
#
# This program is designed to work with certain software (including
# but not limited to OpenSSL) that is licensed under separate terms,
# as designated in a particular file or component or in included license
# documentation.  The authors of MySQL hereby grant you an additional
# permission to link the program and your derivative works with the
# separately licensed software that they have either included with
# the program or referenced in the documentation.
#
# This program is distributed in the hope that it will be useful,  but
# WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See
# the GNU General Public License, version 2.0, for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software Foundation, Inc.,
# 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA

include_directories(SYSTEM "${CMAKE_SOURCE_DIR}/ext/rapidjson/include")

INCLUDE_DIRECTORIES(BEFORE
    ${CMAKE_CURRENT_SOURCE_DIR}
    ${CMAKE_BINARY_DIR}
    ${CMAKE_SOURCE_DIR}
    ${CMAKE_SOURCE_DIR}/mysqlshdk/libs
    ${CMAKE_SOURCE_DIR}/mysqlshdk/include
    ${CMAKE_SOURCE_DIR}/common/uuid/include
    ${MYSQL_INCLUDE_DIRS})

file(GLOB api_module_SOURCES
      "dynamic_*.cc"
      "util/common/common_options.cc"
      "util/common/data_masking.cc"
      "util/common/storage_options.cc"
      "util/common/utils.cc"

      "util/import_table/chunk_file.cc"
      "util/import_table/load_data.cc"
      "util/import_table/dialect.cc"
      "util/import_table/import_table_options.cc"
      "util/import_table/import_table.cc"
      "util/import_table/scanner.cc"
      "util/mod_util.cc"
      "mod_mysql.cc"
      "mod_mysql_*.cc"
      "mod_mysqlsh.cc"
      "mod_shell.cc"
      "mod_extensible_object.cc"
      "mod_shell.cc"
      "mod_shell_context.cc"
      "mod_shell_options.cc"
      "mod_shell_reports.cc"
      "mod_shell_result.cc"
      "mod_ssh_session.cc"
      "mod_utils.cc"
      "mod_mysql_constants.cc"
      "reports/native_report.cc"
      "reports/query.cc"
      "reports/thread.cc"
      "reports/threads.cc"
      "reports/utils.cc"
)

# The dump/load utilities are supported against both MySQL and MariaDB servers.
# MySQL-only sub-features inside them (BULK LOAD and the like) are turned off by
# vendor-aware feature predicates at run time; migration to MySQL HeatWave
# Service is left out of MariaDB builds (HAVE_HEATWAVE below). See
# MARIADB_DUMP_LOAD.md section 1.3.
list(APPEND api_module_SOURCES
      "util/common/dump/basenames.cc"
      "util/common/dump/checksums.cc"
      "util/common/dump/dump_info.cc"
      "util/common/dump/dump_version.cc"
      "util/common/dump/server_features.cc"
      "util/common/dump/server_info.cc"
      "util/common/dump/utils.cc"
      "util/copy/copy_instance_options.cc"
      "util/copy/copy_operation.cc"
      "util/copy/copy_schemas_options.cc"
      "util/copy/copy_tables_options.cc"
      "util/dump/capability.cc"
      "util/dump/common_errors.cc"
      "util/dump/compatibility.cc"
      "util/dump/compatibility_issue.cc"
      "util/dump/console_with_progress.cc"
      "util/dump/ddl_dumper.cc"
      "util/dump/ddl_dumper_options.cc"
      "util/dump/decimal.cc"
      "util/dump/dump_instance_options.cc"
      "util/dump/dump_options.cc"
      "util/dump/dump_schemas_options.cc"
      "util/dump/dump_tables_options.cc"
      "util/dump/dump_writer.cc"
      "util/dump/dumper.cc"
      "util/dump/export_table.cc"
      "util/dump/export_table_options.cc"
      "util/dump/indexes.cc"
      "util/dump/instance_cache.cc"
      "util/dump/progress_thread.cc"
      "util/dump/schema_dumper.cc"
      "util/dump/text_dump_writer.cc"
      "util/load/dump_loader.cc"
      "util/load/dump_reader.cc"
      "util/load/load_dump_options.cc")

# util.dumpBinlogs()/loadBinlogs() still need MySQL's client binlog API and
# libbinlogevents; MySQL-only until ported (see HAVE_BINLOG_UTILS in the
# top-level CMake). Independent of dump/load above.
IF(HAVE_BINLOG_UTILS)
  list(APPEND api_module_SOURCES
      "util/binlog/binlog_dump_info.cc"
      "util/binlog/binlog_dumper.cc"
      "util/binlog/binlog_loader.cc"
      "util/binlog/dump_binlogs_options.cc"
      "util/binlog/load_binlogs_options.cc"
      "util/binlog/utils.cc")
ENDIF()

# Migration to MySQL HeatWave Service (HeatWave target handling of load and copy,
# the ocimds/compatibility/lakehouseTarget dump options); excluded from MariaDB
# builds (HAVE_HEATWAVE is unset there).
IF(HAVE_HEATWAVE)
  list(APPEND api_module_SOURCES
      "util/common/dump/resource_principals_info.cc"
      "util/common/dump/vector_store_info.cc"
      "util/dump/compatibility_option.cc"
      "util/dump/lakehouse_target_option.cc"
      "util/load/convert_vector_store.cc"
      "util/load/heatwave_load.cc"
      "util/load/lakehouse_source_option.cc")
ENDIF()

# The Upgrade Checker is MySQL-server specific; it is excluded from MariaDB
# builds (HAVE_UPGRADE_CHECKER is unset there).
IF(HAVE_UPGRADE_CHECKER)
  list(APPEND api_module_SOURCES
      "util/upgrade_check.cc"
      "util/upgrade_checker/common.cc"
      "util/upgrade_checker/custom_check.cc"
      "util/upgrade_checker/sql_upgrade_check.cc"
      "util/upgrade_checker/upgrade_check_config.cc"
      "util/upgrade_checker/upgrade_check_formatter.cc"
      "util/upgrade_checker/upgrade_check_options.cc"
      "util/upgrade_checker/upgrade_check.cc"
      "util/upgrade_checker/feature_life_cycle_check.cc"
      "util/upgrade_checker/upgrade_check_registry.cc"
      "util/upgrade_checker/upgrade_check_creators.cc"
      "util/upgrade_checker/upgrade_check_condition.cc"
      "util/upgrade_checker/sysvar_check.cc"
  )
ENDIF()

IF(HAVE_JS)
  # The os, os.path and sys global objects exist in JavaScript mode only.
  list(APPEND api_module_SOURCES
      "mod_os.cc"
      "mod_path.cc"
      "mod_sys.cc"
  )
ENDIF()

IF(NOT HAVE_X_PROTOCOL)
  # X DevAPI (collections/CRUD/X session) and the X-only JSON importer are not
  # built for MariaDB. Only the shared DevAPI base classes (used by the classic
  # resultset/object model) are compiled.
  # base_database_object (DatabaseObject) is X-only; the classic path only needs
  # the result/constants/dynamic-object base classes.
  list(APPEND api_module_SOURCES
      "devapi/base_constants.cc"
      "devapi/base_resultset.cc"
      "devapi/dynamic_object.cc"
  )
ELSE()
  file(GLOB devapi_SOURCES "devapi/*.cc")
  list(APPEND api_module_SOURCES ${devapi_SOURCES} "util/json_importer.cc")
ENDIF()

IF(WITH_PARFAIT)
  # The binlog sources include MySQL server GTID parser headers that currently
  # crash Parfait's clang-15 translator. Keep them in the native build, but do
  # not translate them to Parfait bitcode.
  SET_SOURCE_FILES_PROPERTIES(
      "util/binlog/binlog_dump_info.cc"
      "util/binlog/binlog_dumper.cc"
      "util/binlog/binlog_loader.cc"
      "util/binlog/dump_binlogs_options.cc"
      "util/binlog/load_binlogs_options.cc"
      "util/binlog/utils.cc"
      PROPERTIES COMPILE_OPTIONS "--parfait-native-only")
ENDIF()

IF(CMAKE_COMPILER_IS_GNUCXX)
    SET_SOURCE_FILES_PROPERTIES(
        "mod_shell.cc"
        PROPERTIES COMPILE_FLAGS "-fno-var-tracking-assignments"
    )
ENDIF()

IF(MYSQL_SOURCE_DIR AND MYSQL_BUILD_DIR)

static_mysql_lib(NAME "mysql_binlog_event_standalone" PATH MYSQL_BINLOG_EVENT_LIB)

if(NOT BUILD_SOURCE_PACKAGE AND NOT EXISTS "${MYSQL_BINLOG_EVENT_LIB}")
    message(FATAL_ERROR "The binlog event library was not found, please compile it using: cmake --build '${MYSQL_BUILD_DIR}' --target mysql_binlog_event_standalone")
else()
    message(STATUS "MYSQL_BINLOG_EVENT_LIB: ${MYSQL_BINLOG_EVENT_LIB}")
endif()

set(MYSQL_BINLOG_LIBS "${MYSQL_BINLOG_EVENT_LIB}")

foreach(__lib "mysql_serialization")
    static_mysql_lib(NAME "${__lib}" PATH __path)
    list(APPEND MYSQL_BINLOG_LIBS "${__path}")
endforeach()

ENDIF()

add_convenience_library(api_modules ${api_module_SOURCES} INCLUDE_DIRECTORIES "${MYSQL_SOURCE_DIR}/libs" COMPILE_DEFINITIONS STANDALONE_BINLOG)
IF(NOT HAVE_ADMIN_API)
  # AdminAPI is not built for MariaDB.
  target_link_libraries(api_modules utils)
ELSE()
  target_link_libraries(api_modules utils adminapi_modules ${MYSQL_BINLOG_LIBS})
ENDIF()

IF(MYSQL_SOURCE_DIR AND MYSQL_BUILD_DIR)
    ADD_SUBDIRECTORY(adminapi)
ENDIF()

ADD_STAN_TARGET(api_modules ${api_module_SOURCES})

# If defined, installs the mysqlbinlog binary into the shell bundle
IF(BUNDLED_MYSQLBINLOG)
  if(APPLE)
    # add rpath to allow executable to import bundled dylibs
    get_filename_component(_file_name "${BUNDLED_MYSQLBINLOG}" NAME)
    file(RELATIVE_PATH __relative_path "${CMAKE_BINARY_DIR}/${INSTALL_LIBEXECDIR}" "${CMAKE_BINARY_DIR}/${INSTALL_LIBDIR}")
    set(EXTRA_COPY_COMMANDS COMMAND install_name_tool -add_rpath "@executable_path/${__relative_path}" "${CMAKE_BINARY_DIR}/${INSTALL_LIBEXECDIR}/${_file_name}")
  endif()

  install_bundled_binaries(
      DESCRIPTION "mysqlbinlog binary"
      BINARIES "${BUNDLED_MYSQLBINLOG}"
      DESTINATION "${INSTALL_LIBEXECDIR}"
      TARGET api_modules
      EXTRA_COPY_COMMANDS ${EXTRA_COPY_COMMANDS}
  )
ENDIF()
