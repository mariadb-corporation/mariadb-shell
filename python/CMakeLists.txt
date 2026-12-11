# Copyright (c) 2017, 2024, Oracle and/or its affiliates.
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

add_custom_target(python_extensions ALL)

# The build tree gets complete copies (the unit tests run from there); these
# patterns only keep tests and Python caches out of the installed packages.
set(PYTHON_INSTALL_EXCLUDES
    PATTERN "__pycache__" EXCLUDE
    PATTERN ".pytest_cache" EXCLUDE
)

set(PYTHON_PACKAGES_INSTALL_EXCLUDES
    ${PYTHON_INSTALL_EXCLUDES}
    PATTERN "tests" EXCLUDE
)
if(NOT HAVE_ADMIN_API)
  # mysql_gadgets backs only the AdminAPI's mysqlprovision.
  list(APPEND PYTHON_PACKAGES_INSTALL_EXCLUDES PATTERN "mysql_gadgets" EXCLUDE)
endif()

install_bundled_directory(
    DESCRIPTION "Shell Python packages"
    CONTENTS "${CMAKE_CURRENT_SOURCE_DIR}/packages"
    DESTINATION "${INSTALL_LIBDIR}/python-packages"
    TARGET python_extensions
    # depend on every (nested) file so editing any package source re-copies it
    DEPS_ON_ALL
    EXTRA_INSTALL_COMMANDS ${PYTHON_PACKAGES_INSTALL_EXCLUDES}
)

install_bundled_plugins(
    DESCRIPTION "Shell plugin"
    DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/plugins"
    TARGET python_extensions
    EXTRA_INSTALL_COMMANDS
        ${PYTHON_INSTALL_EXCLUDES}
        PATTERN "test" EXCLUDE
        PATTERN "runtests.py" EXCLUDE
)
