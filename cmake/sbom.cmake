# Copyright (c) 2026, MariaDB plc.
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License, version 2.0,
# as published by the Free Software Foundation.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License, version 2.0, for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software
# Foundation, Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301  USA

# WITH_SBOM: write a CycloneDX SBOM of the package into the install tree
# (${INSTALL_DOCDIR}/sbom.cdx.json), so every package CPack makes carries it.
# The release builds turn it on; the release publishes the same file next to
# each package.
#
# scripts/sbom.py does the work, at install time, over the staged tree: what
# it lists is what the package holds. That makes this the last install rule:
# it is included at the end of the top-level CMakeLists.txt, and install rules
# run in the order they were declared (CMP0082).
#
# Its inputs are what this build used: the vcpkg ports of the target triplet,
# the CPython source tree (or CPython's release tag, when a reused Python
# install comes without its checkout), the MariaDB server checkout, the
# mariadb-lsp submodule and the bundled plugins. A missing input fails the
# install instead of leaving a gap in the SBOM.

OPTION(WITH_SBOM "Write a CycloneDX SBOM of the package into it" OFF)

IF(NOT WITH_SBOM)
  RETURN()
ENDIF()

IF(NOT USING_VCPKG)
  MESSAGE(FATAL_ERROR "WITH_SBOM needs a vcpkg build (WITH_VCPKG_TRIPLET): "
    "the SBOM lists the libraries the package bundles from vcpkg's records")
ENDIF()

SET(_sbom_python "${PYTHON_EXECUTABLE}")
IF(NOT _sbom_python)
  SET(_sbom_python "${Python3_EXECUTABLE}")
ENDIF()
IF(NOT _sbom_python)
  MESSAGE(FATAL_ERROR "WITH_SBOM: no Python to run scripts/sbom.py with")
ENDIF()

# The CPython version and source tree, as cmake/bootstrap_python.cmake
# resolves WITH_PYTHON_SOURCE: a version is cloned into
# PYTHON_INSTALL_ROOT/cpython-<version>, a path is the source tree itself.
SET(_sbom_python_args)
IF(WITH_PYTHON_SOURCE MATCHES "^[0-9]+\\.[0-9]+\\.[0-9]+$")
  LIST(APPEND _sbom_python_args --python-version "${WITH_PYTHON_SOURCE}")
ENDIF()
IF(WITH_PYTHON_SOURCE MATCHES "^[0-9]+\\.[0-9]+(\\.[0-9]+)?$")
  IF(PYTHON_INSTALL_ROOT)
    LIST(APPEND _sbom_python_args
      --python-source-dir "${PYTHON_INSTALL_ROOT}/cpython-${WITH_PYTHON_SOURCE}")
  ENDIF()
ELSEIF(WITH_PYTHON_SOURCE)
  GET_FILENAME_COMPONENT(_sbom_py_src "${WITH_PYTHON_SOURCE}" ABSOLUTE)
  LIST(APPEND _sbom_python_args --python-source-dir "${_sbom_py_src}")
ENDIF()

SET(_sbom_args
  --version "${MYSH_VERSION}"
  --source-dir "${CMAKE_SOURCE_DIR}"
  --vcpkg-installed "${VCPKG_INSTALLED_DIR}"
  --triplet "${VCPKG_TARGET_TRIPLET}"
  --mariadb-source-dir "${MARIADB_SOURCE_DIR}"
  --mariadb-ref "${MARIADB_GIT_TAG}"
  --plugins-dir "${CMAKE_SOURCE_DIR}/plugins/external"
  ${_sbom_python_args})
IF(NOT WITH_LSP STREQUAL "OFF")
  LIST(APPEND _sbom_args --lsp-source-dir "${LSP_SERVER_SOURCE_DIR}")
ENDIF()
IF(SHELL_PLUGINS_REVISION)
  LIST(APPEND _sbom_args --plugins-revision "${SHELL_PLUGINS_REVISION}")
ENDIF()

# Quoted for the install script, which gets this list as CMake code.
SET(_sbom_cmd "\"${_sbom_python}\" \"${CMAKE_SOURCE_DIR}/scripts/sbom.py\" generate")
FOREACH(_arg ${_sbom_args})
  STRING(APPEND _sbom_cmd " \"${_arg}\"")
ENDFOREACH()

MESSAGE(STATUS "WITH_SBOM: the package gets ${INSTALL_DOCDIR}/sbom.cdx.json")

# The staged tree is DESTDIR + CMAKE_INSTALL_PREFIX: CPack's archive
# generators set the prefix to their staging directory, `cmake --install`
# with DESTDIR prepends it.
INSTALL(CODE "
  set(_sbom_root \"\${CMAKE_INSTALL_PREFIX}\")
  if(DEFINED ENV{DESTDIR} AND NOT \"\$ENV{DESTDIR}\" STREQUAL \"\")
    set(_sbom_root \"\$ENV{DESTDIR}\${CMAKE_INSTALL_PREFIX}\")
  endif()
  execute_process(
    COMMAND ${_sbom_cmd} --root \"\${_sbom_root}\" --out \"${INSTALL_DOCDIR}/sbom.cdx.json\"
    RESULT_VARIABLE _sbom_rc)
  if(NOT _sbom_rc EQUAL 0)
    message(FATAL_ERROR \"scripts/sbom.py failed (\${_sbom_rc}): no SBOM\")
  endif()
" COMPONENT main)
