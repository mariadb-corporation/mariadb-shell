FROM rockylinux:9

# Install EPEL & CRB
RUN dnf install -y epel-release dnf-plugins-core && \
    crb enable && \
    dnf update -y

# MariaDB sandbox server build dependencies.
#
# WITH_PCRE=bundled and the excluded plugins/features (RocksDB, Mroonga,
# Connect, OQGraph, embedded server) keep this list short: no pcre-devel, no
# boost-devel (extra/boost ships bundled in the source tree), no
# judy/snappy/lz4-devel. wsrep needs nothing more: wsrep-lib is a submodule of
# the server source.
#
# No openssl-devel: the server builds against the OpenSSL built below, which
# the package ships. Leaving the system one out means a build that failed to
# pick ours up fails at configure time (cmake's SSL detection falls through to
# GnuTLS, "Could NOT find GnuTLS") instead of silently linking Rocky's.
RUN dnf install -y \
    gcc-toolset-14-gcc gcc-toolset-14-gcc-c++ gcc-toolset-14-binutils \
    gcc-toolset-14-annobin-annocheck gcc-toolset-14-annobin-plugin-gcc \
    git cmake ninja-build bison perl-core ccache \
    ncurses-devel libaio-devel libxml2-devel \
    libxcrypt-static cpio \
    zip unzip tar pkgconfig patchelf python3 \
    && dnf clean all

# Static libncurses.a and libtinfo.a for the mariadb client, so the package
# does not depend on the target's libncurses/libtinfo (they changed SONAME
# before, and minimal images may lack them; see entrypoint-sandbox-server.sh).
# Rocky 9 ships ncurses-static only in its devel repo, built from the same
# source as the ncurses-devel above; the repo is enabled for this package only.
# The two archives are merged into one, since the server's CMake takes curses
# as a single library: libtinfo.a has the terminal functions (tputs, setupterm)
# and libncurses.a the rest (vidattr). ncurses is under an MIT-style license,
# whose notice goes with the package (LICENSE.ncurses, from ncurses-base).
RUN dnf install -y --enablerepo=devel ncurses-static && dnf clean all && \
    mkdir -p /opt/static-libs && \
    printf 'CREATE /opt/static-libs/libcurses.a\nADDLIB /usr/lib64/libncurses.a\nADDLIB /usr/lib64/libtinfo.a\nSAVE\nEND\n' | ar -M && \
    cp /usr/share/licenses/ncurses-base/COPYING /opt/static-libs/LICENSE.ncurses && \
    rpm -q --qf 'ncurses=%{VERSION}:%{RELEASE}\n' ncurses-static >> /opt/sbom-bundled.txt && \
    rpm -q --qf 'libxcrypt=%{VERSION}:%{RELEASE}\n' libxcrypt-static >> /opt/sbom-bundled.txt

# Ensure 'ninja' command is available if the distro defaults to 'ninja-build'
RUN command -v ninja || ln -s /usr/bin/ninja-build /usr/bin/ninja

# Static libaio.a, so the sandbox binary doesn't depend on libaio.so at
# runtime (it's more portable that way: libaio isn't installed by default on
# every distro/version, and the .so it links carries a distro-specific
# SONAME). libaio-devel only ships libaio.so + headers here -- no .a -- so
# build the archive from libaio's own upstream Makefile, which does produce
# one, using the same source RPM as the installed libaio-devel to keep them
# in lockstep. libxcrypt-static (installed above) gives us the matching
# /usr/lib64/libcrypt.a for the same reason; see entrypoint-sandbox-server.sh
# for how both are actually linked in.
RUN dnf download --source -y libaio --destdir /tmp/libaio-src && \
    cd /tmp/libaio-src && \
    rpm2cpio libaio-*.src.rpm | cpio -idmv && \
    tar xzf libaio-*.tar.gz && \
    make -C libaio-*/src libaio.a && \
    rpm -qp --qf 'libaio=%{VERSION}:%{RELEASE}\n' libaio-*.src.rpm >> /opt/sbom-bundled.txt && \
    mkdir -p /opt/static-libs && \
    cp libaio-*/src/libaio.a /opt/static-libs/libaio.a && \
    cd / && rm -rf /tmp/libaio-src

# Bake Toolset 14 Environment
ENV PATH="/opt/rh/gcc-toolset-14/root/usr/bin:${PATH}" \
    LD_LIBRARY_PATH="/opt/rh/gcc-toolset-14/root/usr/lib64:${LD_LIBRARY_PATH}" \
    CC="/opt/rh/gcc-toolset-14/root/usr/bin/gcc" \
    CXX="/opt/rh/gcc-toolset-14/root/usr/bin/g++"

# OpenSSL for the server, built here and shipped in the package's lib/.
#
# The packages run on every glibc >= 2.34 distro, and those do not agree on
# OpenSSL: Fedora 45 moved to OpenSSL 4 (libssl.so.4) and has libssl.so.3 only
# in a compat package, and minimal images such as debian:12 have no libssl at
# all. So the server cannot link the system OpenSSL, any more than libaio or
# libcrypt (above). It is built shared, not static: with a static OpenSSL the
# server's CMake would have to build auth_mysql_sha2 and auth_parsec into
# mariadbd (as it does for bundled wolfSSL) to keep a second copy out of the
# process, while shared, the plugins stay .so files and reuse the libssl.so.3
# mariadbd already loaded. entrypoint-sandbox-server.sh copies the libraries
# into the package and points every binary at them with an RPATH.
#
# --openssldir names a directory that exists on no user's machine, so OpenSSL
# reads no host openssl.cnf and runs on its built-in defaults everywhere. With
# Rocky's own libcrypto it would read /etc/pki/tls/openssl.cnf, which on
# Fedora 45 is written for OpenSSL 4 and on RHEL pulls in crypto-policies.
# The server needs no OpenSSL config file: its TLS settings are its own
# options. no-module: no provider .so files, the default provider is built in.
#
# The version is pinned, so a security fix in OpenSSL means bumping it here
# and rebuilding the sandbox servers. The SHA-256 is the one published with the
# release, checked against an independent download.
ARG OPENSSL_VERSION=3.5.10
ARG OPENSSL_SHA256=809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03
RUN mkdir -p /tmp/openssl-src && cd /tmp/openssl-src && \
    curl -fsSL -o openssl.tar.gz \
      "https://github.com/openssl/openssl/releases/download/openssl-${OPENSSL_VERSION}/openssl-${OPENSSL_VERSION}.tar.gz" && \
    echo "${OPENSSL_SHA256}  openssl.tar.gz" | sha256sum -c - && \
    tar xzf openssl.tar.gz && cd "openssl-${OPENSSL_VERSION}" && \
    ./Configure --prefix=/opt/sandbox-openssl --libdir=lib \
      --openssldir=/opt/mariadb-sandbox-openssl-no-config \
      shared no-module no-tests no-docs no-apps && \
    make -j"$(nproc)" && make install_sw && \
    cp LICENSE.txt /opt/sandbox-openssl/LICENSE.txt && \
    cd / && rm -rf /tmp/openssl-src

# The Galera library (libgalera_smm.so), the wsrep provider a node loads to join
# a Galera cluster, shipped in the Linux package's lib/. It is not part of the
# server source, and does not depend on the server version: every series built
# with this image gets the same library, and moving to a new Galera release is
# a matter of these two values (release.py then rebuilds every series).
#
# The source is MariaDB's fork, the Galera MariaDB ships and tests its servers
# with, at a release tag; the tag is cloned and checked against the commit it
# must point at, which also pins the wsrep-API submodule.
#
# Only the library is built. It links the OpenSSL built above, so it loads the
# libssl.so.3 the package ships, and uses Boost and asio as headers only, so
# nothing Boost goes with it. Galera's configure step still insists on Boost's
# program_options and filesystem and on the check library, which only garbd
# (not shipped) and the unit tests (not built) link.
ARG GALERA_TAG=mariadb-26.4.27a
ARG GALERA_COMMIT=f032a4600c5d1fca481440e7a6c766f430f8776a
RUN dnf install -y boost-devel check-devel && dnf clean all && \
    git clone --depth 1 --branch "${GALERA_TAG}" --recurse-submodules \
      --shallow-submodules https://github.com/MariaDB/galera.git /tmp/galera-src && \
    cd /tmp/galera-src && \
    test "$(git rev-parse HEAD)" = "${GALERA_COMMIT}" && \
    cmake -S . -B bld -G Ninja -DCMAKE_BUILD_TYPE=Release \
      -DGALERA_WITH_SSL=ON -DOPENSSL_ROOT_DIR=/opt/sandbox-openssl && \
    cmake --build bld --parallel "$(nproc)" --target galera_smm && \
    mkdir -p /opt/galera && \
    cp "$(find bld -name libgalera_smm.so -type f)" /opt/galera/libgalera_smm.so && \
    cp COPYING /opt/galera/LICENSE.Galera && \
    cp asio/LICENSE_1_0.txt /opt/galera/LICENSE.asio && \
    echo "galera=${GALERA_TAG#mariadb-}:${GALERA_COMMIT}" >> /opt/sbom-bundled.txt && \
    asio=$(sed -n 's|^#define ASIO_VERSION \([0-9]*\).*|\1|p' asio/asio/version.hpp) && \
    test -n "$asio" && \
    echo "asio=$((asio / 100000)).$((asio / 100 % 1000)).$((asio % 100))" >> /opt/sbom-bundled.txt && \
    cd / && rm -rf /tmp/galera-src

# The entrypoint is baked into the image rather than resolved through the
# bind-mounted source tree (as docker/entrypoint.sh is for the shell build):
# the source bind-mounted at /workspace/src here is the MariaDB/server repo,
# not this one, so it does not carry this script.
COPY docker/entrypoint-sandbox-server.sh /usr/local/bin/entrypoint-sandbox-server.sh
RUN chmod +x /usr/local/bin/entrypoint-sandbox-server.sh

# Baked in for the same reason, and used by the entrypoint's packaging step.
COPY scripts/prune_sandbox_server.sh /usr/local/bin/prune_sandbox_server.sh
RUN chmod +x /usr/local/bin/prune_sandbox_server.sh

# Same again for the self-containment check the entrypoint runs last.
COPY scripts/check_sandbox_server_deps.sh /usr/local/bin/check_sandbox_server_deps.sh
RUN chmod +x /usr/local/bin/check_sandbox_server_deps.sh

# And for the SBOM the entrypoint writes into the package. Every library the
# steps above build or install for the package to carry adds a
# NAME=VERSION:REVISION line to /opt/sbom-bundled.txt, which the entrypoint hands to it.
COPY scripts/sbom.py /usr/local/bin/sbom.py

WORKDIR /workspace/src

ENTRYPOINT ["/usr/local/bin/entrypoint-sandbox-server.sh"]
