#!/usr/bin/env bash
# Copyright (c) 2026, MariaDB plc.
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; version 2 of the License.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software
# Foundation, Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1335 USA

set -e

SRC_DIR="/workspace/src"
BUILD_DIR="/workspace/bld"
OUTPUT_DIR="/workspace/output"
ARCH="${SANDBOX_ARCH:?SANDBOX_ARCH not set}"
CCACHE_DIR="${CCACHE_DIR:-/workspace/ccache}"

# Package name, computed up front so the install step below can use it as the
# staged directory name directly (see step 3).
#
# Mirrors cmake/packaging.cmake's MYSH_VERSION/MYSH_PLATFORM scheme from the
# shell build (shell-release.yml) and the macOS/Windows sandbox-server.yml
# "Compute Package Version & Platform" step: <product>-<version>-<platform>,
# with a trailing "-sandbox" tag distinguishing this from a regular server
# package. The version comes from the server source's own VERSION file
# (MYSQL_VERSION_MAJOR/MINOR/PATCH/EXTRA, same formula as
# cmake/mysql_version.cmake).
MAJOR=$(grep '^MYSQL_VERSION_MAJOR=' "$SRC_DIR/VERSION" | cut -d= -f2)
MINOR=$(grep '^MYSQL_VERSION_MINOR=' "$SRC_DIR/VERSION" | cut -d= -f2)
PATCH=$(grep '^MYSQL_VERSION_PATCH=' "$SRC_DIR/VERSION" | cut -d= -f2)
EXTRA=$(grep '^MYSQL_VERSION_EXTRA=' "$SRC_DIR/VERSION" | cut -d= -f2 || true)
PKG_VERSION="${MAJOR}.${MINOR}.${PATCH}${EXTRA}"

case "$ARCH" in
  x86) PKG_ARCH="x86-64bit" ;;
  arm) PKG_ARCH="arm-64bit" ;;
  *) echo "Unknown SANDBOX_ARCH: $ARCH" >&2; exit 1 ;;
esac
GLIBC_VER=$(getconf GNU_LIBC_VERSION | grep -oE '[0-9]+\.[0-9]+')

PKG_NAME="mariadb-${PKG_VERSION}-linux-glibc${GLIBC_VER}-${PKG_ARCH}-sandbox"

# Bind-mounted directories keep their host ownership, which is not root -- and
# git refuses to touch a repository owned by another user. This container is a
# disposable build sandbox running as root, so trust every path rather than
# enumerating the mounts.
git config --global --add safe.directory '*'

echo "==> OS: $(grep '^PRETTY_NAME=' /etc/os-release | cut -d'=' -f2 | tr -d '"')"
echo "==> Ninja Version: $(ninja --version)"
echo "==> Using CPU Cores: $(nproc)"

ccache --set-config=cache_dir="$CCACHE_DIR"
ccache --set-config=max_size=15G

# 1. Generate Ninja build files
#
# LIBAIO_LIBRARIES/CMAKE_EXE_LINKER_FLAGS link libaio and libcrypt statically
# (see the Dockerfile for where /opt/static-libs/libaio.a and
# /usr/lib64/libcrypt.a come from) so the resulting binary doesn't depend on
# libaio.so / libcrypt.so at runtime -- both are pulled in transitively
# (libaio by tpool's AIO backend, libcrypt by ENCRYPT()) and neither is
# guaranteed to be installed, or to have a matching SONAME, on every target
# distro. -Wl,--undefined=crypt forces the archive member in despite
# CMAKE_EXE_LINKER_FLAGS placing these flags before the object files that
# reference crypt() on the link line; without it, ld never sees an undefined
# `crypt` symbol at the point it processes libcrypt.a and silently drops it,
# and the build fails with "undefined reference to `crypt'" instead of
# linking it in.
#
# WITH_SSL points at the OpenSSL the Dockerfile builds into
# /opt/sandbox-openssl; step 3c ships it in the package. WITH_ZLIB=bundled
# compiles the server's own zlib copy in, so libz.so.1 is not needed either.
#
# The Linux package also carries the tools for managing replicated nodes, which
# a replication or Galera node runs: mariadb-backup and mbstream
# (WITH_MARIABACKUP), and the mariadb client, mariadb-upgrade and
# mariadb-check. The client links curses, which is linked statically for the
# same reason as libaio and libcrypt (libncurses.a and libtinfo.a merged into
# /opt/static-libs/libcurses.a, see the Dockerfile), and
# WITH_READLINE uses the server's bundled readline rather than whatever
# readline or libedit the image happens to have.
#
# WITH_WSREP builds the wsrep API into mariadbd, so the node can join a Galera
# cluster once given a wsrep_provider library; with wsrep_on left OFF, the
# default, the server behaves as one built without it. The state transfer
# scripts it runs come from the server-galera component (step 3). It also adds
# the wsrep_info plugin (the WSREP_MEMBERSHIP and WSREP_STATUS information
# schema tables) to what cmake --install expects built.
cmake -S "$SRC_DIR" -B "$BUILD_DIR" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_C_COMPILER_LAUNCHER=ccache \
  -DCMAKE_CXX_COMPILER_LAUNCHER=ccache \
  -DWITH_UNIT_TESTS=OFF \
  -DWITH_EMBEDDED_SERVER=OFF \
  -DWITH_WSREP=ON \
  -DWITHOUT_DYNAMIC_PLUGINS=OFF \
  -DPLUGIN_ROCKSDB=NO \
  -DPLUGIN_MROONGA=NO \
  -DPLUGIN_CONNECT=NO \
  -DPLUGIN_OQGRAPH=NO \
  -DWITH_MARIABACKUP=ON \
  -DWITH_READLINE=ON \
  -DCURSES_LIBRARY=/opt/static-libs/libcurses.a \
  -DPLUGIN_DUCKDB=NO \
  -DCOMPILATION_COMMENT="Development Sandbox" \
  -DWITH_PCRE=bundled \
  -DWITH_SSL=/opt/sandbox-openssl \
  -DWITH_ZLIB=bundled \
  -DLIBAIO_LIBRARIES=/opt/static-libs/libaio.a \
  -DLIBAIO_INCLUDE_DIRS=/usr/include \
  -DCMAKE_EXE_LINKER_FLAGS="-Wl,--undefined=crypt -Wl,-Bstatic -lcrypt -Wl,-Bdynamic"

# 2. Build the minimal server, then the sandbox plugins/tools it needs on top
cmake --build "$BUILD_DIR" --parallel "$(nproc)" --target minbuild

# auth_parsec only where the server has it: the PARSEC plugin arrived in 11.6.
OPTIONAL_TARGETS=()
[ -d "$SRC_DIR/plugin/auth_parsec" ] && OPTIONAL_TARGETS+=(auth_parsec)
cmake --build "$BUILD_DIR" --parallel "$(nproc)" --target \
  archive blackhole disks federated federatedx aria_ftdump aria_chk aria_pack \
  aria_read_log aria_dump_log sphinx spider auth_ed25519 auth_mysql_sha2 \
  file_key_management locales handlersocket mariadbd-safe-helper \
  metadata_lock_info password_reuse_check query_cache_info query_response_time \
  server_audit simple_password_check sql_errlog type_mysql_json innochecksum \
  resolveip mariadb-backup mbstream mariadb mariadb-check wsrep_info \
  "${OPTIONAL_TARGETS[@]}"

echo "==> Build finished successfully."

# 3. Install the Server component under a DESTDIR, then hand-copy the one
#    binary the component omits (my_print_defaults), exactly as the tested
#    procedure does on bare-metal Linux. The Readme component holds the
#    license files (COPYING, THIRDPARTY, CREDITS, README.md), installed at the
#    top of the package; the server is GPLv2, so its binaries must ship with
#    them. The Backup component is mariadb-backup and mbstream. The mariadb
#    client and mariadb-check are hand-copied too: their component would bring
#    every other client tool, only for the prune step to remove them again.
#    mariadb-upgrade is already in the Server component. The server-galera
#    component is the wsrep_sst_* state transfer scripts.
DESTDIR="$BUILD_DIR/install_root" cmake --install "$BUILD_DIR" --component Server
DESTDIR="$BUILD_DIR/install_root" cmake --install "$BUILD_DIR" --component Readme
DESTDIR="$BUILD_DIR/install_root" cmake --install "$BUILD_DIR" --component Backup
DESTDIR="$BUILD_DIR/install_root" cmake --install "$BUILD_DIR" --component server-galera
cp "$BUILD_DIR/extra/my_print_defaults" "$BUILD_DIR/install_root/usr/local/mysql/bin"
cp "$BUILD_DIR/client/mariadb" "$BUILD_DIR/client/mariadb-check" \
   "$BUILD_DIR/install_root/usr/local/mysql/bin"
strip --strip-unneeded "$BUILD_DIR/install_root/usr/local/mysql/bin/mariadb" \
   "$BUILD_DIR/install_root/usr/local/mysql/bin/mariadb-check"

mv "$BUILD_DIR/install_root/usr/local/mysql" "$BUILD_DIR/$PKG_NAME"

# 3b. Drop everything a sandbox never touches. The Server component installs
#     the full tool set -- and the build above has to produce all of it, since
#     cmake --install refuses to run otherwise -- but a sandbox only ever runs
#     mariadbd and mariadb-install-db, and a managed node the tools added in
#     step 3. See the script (baked into the image by
#     the Dockerfile, for the same reason this entrypoint is) for the keep-lists
#     and the assertions that fail the build rather than ship a tree that cannot
#     bootstrap.
/usr/local/bin/prune_sandbox_server.sh "$BUILD_DIR/$PKG_NAME"

# 3c. Ship the OpenSSL the server was built against (see the Dockerfile for
#     why the system one cannot be used), and make every binary find it
#     through an RPATH relative to its own location. DT_RPATH (--force-rpath),
#     not DT_RUNPATH: RPATH also applies to the libraries' own dependency
#     (libssl -> libcrypto) and is not overridden by a LD_LIBRARY_PATH that
#     points at a system libssl.so.3.
PKG_DIR="$BUILD_DIR/$PKG_NAME"
mkdir -p "$PKG_DIR/lib"
# OpenSSL is Apache-2.0: its license goes with the copy shipped here (the
# Dockerfile keeps it, since `make install_sw` does not install it).
cp /opt/sandbox-openssl/LICENSE.txt "$PKG_DIR/LICENSE.OpenSSL"
# The mariadb client links ncurses statically (step 1), and its MIT-style
# license asks for its notice to go with every copy.
cp /opt/static-libs/LICENSE.ncurses "$PKG_DIR/LICENSE.ncurses"
for lib in libssl.so.3 libcrypto.so.3; do
  cp -L "/opt/sandbox-openssl/lib/$lib" "$PKG_DIR/lib/$lib"
  chmod 755 "$PKG_DIR/lib/$lib"
  strip --strip-unneeded "$PKG_DIR/lib/$lib"
  patchelf --force-rpath --set-rpath '$ORIGIN' "$PKG_DIR/lib/$lib"
done
# The Galera library (built by the Dockerfile) goes next to OpenSSL, whose
# libssl.so.3 it loads through the same $ORIGIN RPATH; a node points
# wsrep_provider at <package>/lib/libgalera_smm.so. Galera is GPLv2, and
# bundles asio (Boost Software License): both licenses ship with it.
cp /opt/galera/libgalera_smm.so "$PKG_DIR/lib/libgalera_smm.so"
chmod 755 "$PKG_DIR/lib/libgalera_smm.so"
strip --strip-unneeded "$PKG_DIR/lib/libgalera_smm.so"
patchelf --force-rpath --set-rpath '$ORIGIN' "$PKG_DIR/lib/libgalera_smm.so"
cp /opt/galera/LICENSE.Galera "$PKG_DIR/LICENSE.Galera"
cp /opt/galera/LICENSE.asio "$PKG_DIR/LICENSE.asio"
for f in "$PKG_DIR"/bin/*; do
  [ "$(head -c4 "$f" | od -An -tx1 | tr -d ' ')" = "7f454c46" ] || continue
  patchelf --force-rpath --set-rpath '$ORIGIN/../lib' "$f"
done
for f in "$PKG_DIR"/lib/plugin/*.so; do
  patchelf --force-rpath --set-rpath '$ORIGIN/..' "$f"
done

# 3d. The package's SBOM (sbom.cdx.json, next to the license files): the
#     server, the code its build compiled in (from the CMake cache), and the
#     libraries this image built or installed for it (/opt/sbom-bundled.txt,
#     written by the Dockerfile). It fails if the package holds a native file
#     none of those accounts for.
BUNDLED_ARGS=()
while IFS= read -r line; do
  [ -n "$line" ] && BUNDLED_ARGS+=(--bundled "$line")
done < /opt/sbom-bundled.txt
python3 /usr/local/bin/sbom.py generate-sandbox --root "$PKG_DIR" \
  --server-source-dir "$SRC_DIR" --build-dir "$BUILD_DIR" \
  ${SANDBOX_SERVER_REF:+--server-ref "$SANDBOX_SERVER_REF"} \
  "${BUNDLED_ARGS[@]}"

# 3e. Fail the build if any binary still needs a library the package does not
#     carry and the target distros cannot be relied on to have.
/usr/local/bin/check_sandbox_server_deps.sh "$PKG_DIR"

# 4. Package and publish to the output mount, declaring the package name for
#    downstream consumers (e.g. CI artifact naming).
cd "$BUILD_DIR"
tar -czvf "${PKG_NAME}.tar.gz" "$PKG_NAME"
echo "==> Packaging finished successfully."

mv "${PKG_NAME}.tar.gz" "$OUTPUT_DIR/"
echo "$PKG_NAME" > "$OUTPUT_DIR/package-name.txt"
echo "==> Package: $(< "$OUTPUT_DIR/package-name.txt")"
