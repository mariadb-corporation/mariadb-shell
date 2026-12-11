# Copyright (c) 2026, MariaDB plc.
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License, version 2.0,
# as published by the Free Software Foundation.
#
# This program is distributed in the hope that it will be useful,  but
# WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See
# the GNU General Public License, version 2.0, for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software
# Foundation, Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301  USA

# The oldest macOS the packages support. Without it every component takes the
# version of the machine that builds it: the compilers stamp that version as the
# minimum into each binary, and CPython's configure also picks the system
# functions it uses by it. A runner image update then raises the minimum with
# no change here.
#
# MariaDB Shell supports the two latest macOS releases, so this is the older of
# the two. Raise it when a new macOS ships, together with the macOS runners of
# .github/workflows/verify-packages.yml and sandbox-verification.yml, which test
# the packages on each supported release. The sandbox server packages
# (.github/workflows/sandbox-server.yml) are built for the same target, read
# from the SET below.
#
# It must be settled before anything is built: bootstrap_vcpkg.cmake,
# bootstrap_python.cmake and bootstrap_mariadb.cmake all build before the first
# project() call. -DCMAKE_OSX_DEPLOYMENT_TARGET=<ver>, or the
# MACOSX_DEPLOYMENT_TARGET environment variable, overrides it.

SET(MYSH_MACOS_MIN_VERSION "15.0")

IF(NOT CMAKE_HOST_APPLE)
  RETURN()
ENDIF()

IF(NOT CMAKE_OSX_DEPLOYMENT_TARGET)
  IF(DEFINED ENV{MACOSX_DEPLOYMENT_TARGET}
     AND NOT "$ENV{MACOSX_DEPLOYMENT_TARGET}" STREQUAL "")
    SET(_mysh_osx_target "$ENV{MACOSX_DEPLOYMENT_TARGET}")
  ELSE()
    SET(_mysh_osx_target "${MYSH_MACOS_MIN_VERSION}")
  ENDIF()
  SET(CMAKE_OSX_DEPLOYMENT_TARGET "${_mysh_osx_target}" CACHE STRING
    "Oldest macOS the build supports" FORCE)
ENDIF()

# The compilers vcpkg's ports run, CPython's configure, and pip's source builds
# of the bundled Python packages read the environment, not this cache variable.
SET(ENV{MACOSX_DEPLOYMENT_TARGET} "${CMAKE_OSX_DEPLOYMENT_TARGET}")

# The major version names the package (cmake/packaging.cmake) and the server's
# SYSTEM_TYPE (cmake/bootstrap_mariadb.cmake), so both say what the build
# supports rather than what the build machine runs.
STRING(REGEX MATCH "^[0-9]+" MYSH_MACOS_TARGET_MAJOR
       "${CMAKE_OSX_DEPLOYMENT_TARGET}")

MESSAGE(STATUS "macOS deployment target: ${CMAKE_OSX_DEPLOYMENT_TARGET}")
