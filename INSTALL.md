# Build Instructions for MariaDB Shell

This file describes the build instructions for the MariaDB Shell project on the
different platforms.

The requirements depend on the kind of package to be built, the sections below
contain the instructions for the different packages based on complexity,
including:

- Portable Package
- Developer Package

Independently of the build method, the following build dependencies are required
on each platform:

## 1. Build Tooling

The following build tooling is required on each platform.

**Debian**
```bash
sudo apt install build-essential git cmake ninja-build curl bison zip unzip tar pkg-config libncurses-dev libkrb5-dev patchelf
```

**Fedora**
```bash
sudo dnf install gcc-c++ git cmake ninja-build perl-core bison zip unzip tar pkg-config ncurses-devel krb5-devel patchelf
```

This is build tooling only. The libraries the shell and the bundled Python link
against (OpenSSL, zlib, sqlite, libffi, xz, bzip2, ...) are deliberately *not*
installed from the distribution: they come from vcpkg and are shipped inside the
package, so it runs on a minimal install that has none of them. Installing the
distribution's `-devel`/`-dev` packages for those libraries on a build host is
counterproductive -- the build may link the system copy, and the dependency then
leaves the package. The configure step verifies the built interpreter can import
every module the package ships, so a dependency resolved the wrong way is a
build error rather than an `ImportError` on a user's machine.

**MacOS**
```bash
# Install the build system
xcode-select --install

# Install brew
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

# Install cmake and bison
brew install cmake ninja bison pkg-config ncurses

# Update PATH
echo 'export PATH="$(brew --prefix bison)/bin:$PATH"' >> ~/.zshrc
source ~/.zshrc
```

**Windows**

Install Visual Studio, at least the Community Edition, specifically Desktop
development with C++.

Python does not need to be installed: the configure step below builds it from
source (`-DWITH_PYTHON_SOURCE`, see [6.2](#62-bundled-python-from-source)).
Without that option, install Python 3.15 using the MSI installer from
www.python.org, and the build bundles that install instead.

Install bison, which the REST SQL grammar needs at configure time. The build
looks for `win_bison` where Chocolatey puts it:
```bat
choco install winflexbison3 -y
```


## 2 Clone the MariaDB Shell Repository

This process is exactly the same in any platform, just make sure that in windows
all the build steps are executed in a Developer Command Prompt.

```bash
git clone --depth 1 --recurse-submodules --shallow-submodules https://github.com/mariadb-corporation/mariadb-shell.git
```

`--recurse-submodules` fetches `src/lsp-server`, the MariaDB SQL language
server, built into `mariadb-lsp` next to `mariadb-shell` (see 5.2). Without
it, the shell is built without `mariadb-lsp`. In an existing clone, run
`git submodule update --init` after pulls that move it, or set
`git config submodule.recurse true` once.


## 3. Building Portable Packages

This is the simplest build but the slowest, it includes automatic download and
building of the required dependencies, for this reason, network access is
assumed.

### 3.1 Configure the project

This is the crucial step to get the dev environment set, as it will automatically:

- Download and bootstrap the vcpkg package manager.
- Download the source code, build and install the required libraries to build
  the MariaDB Shell.
- Download the source code and build the Python package to be bundled in the
  final Packages
- Download the MariaDB Server source code and build the build dependencies.

On the following cmake call, the value of triplet to value that corresponds to
the platform where the MariaDB Shell is being built:

* x64-windows
* arm64-windows
* x64-osx-dynamic
* arm64-osx-dynamic
* x64-linux-dynamic
* arm64-linux-dynamic

`<server ref>` is the MariaDB server to build against (see 4.2): the release
tag the shell ships with, which `gh variable get MARIADB_SERVER_REF` prints
(for example `mariadb-13.1.2`), or `main` for the server's development branch.


**Linux/Macos**
```bash
mkdir bld && cd bld
cmake .. -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo -DWITH_PYTHON_SOURCE=3.15.3 -DWITH_VCPKG_TRIPLET=<triplet> -DMARIADB_GIT_TAG=<server ref>
```

**Windows**

Using a *Developer Command Prompt* for VS execute the following:

```bash
rem The prompt's VCPKG_ROOT (Visual Studio's bundled vcpkg) is ignored: only
rem a vcpkg git checkout is honored, so vcpkg is cloned to ..\vcpkg

mkdir bld && cd bld

rem Using Ninja is on  purpose, avoid conflicts resulting from the
rem build paths resulting from the multi-configuration nature of MSBuild
cmake .. -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo -DWITH_PYTHON_SOURCE=3.15.3 -DWITH_VCPKG_TRIPLET=<triplet> -DMARIADB_GIT_TAG=<server ref>
```

### 3.2 Build the MariaDB Shell

After the previous step completes, we are ready to build MariaDB Shell:

**all platforms**
```bash
cmake --build . --parallel
```

### 3.3 Create the Portable Package

Execute the following command on the bld directory to create a portable tar.gz
package.

**all platforms**
```bash
cpack -G TGZ -C RelWithDebInfo
```


## 4. Building Development Packages

The development packages are meant to work using dependencies available on the
system used to build the MariaDB shell, these builds are not meant to be
portable, but only to be used in a development environment

### 4.1 Additional Build Dependencies

**Debian**

```bash
$ sudo apt install build-essential git cmake libssh-dev python3-dev libssl-dev libantlr4-runtime-dev rapidjson-dev googletest libgtest-dev libgmock-dev libcurl4-openssl-dev libzstd-dev patchelf
```

**Fedora**

```bash
$ sudo dnf install gcc-c++ git cmake libssh-devel python3-devel openssl-devel antlr4-cpp-runtime-devel rapidjson-devel gtest-devel gmock-devel libcurl-devel libzstd-devel patchelf
```

**MacOS**

```bash
$ brew install libssh openssl@3 python@3.14 antlr4-cpp-runtime rapidjson googletest curl zstd
```

**Windows**

In windows, this package is identical to the portable one.


### 4.2. Configure the project

The shell links libraries of the MariaDB server. At this point the configure
clones the MariaDB server at the ref given with `-DMARIADB_GIT_TAG` into
`../mariadb-server`, builds what the shell needs from it, and then configures
the shell. There is no default: name the server every time you configure a new
build directory. CI and the release builds use the release tag in the
repository variable `MARIADB_SERVER_REF` (`gh variable get MARIADB_SERVER_REF`
prints it, for example `mariadb-13.1.2`, for anyone with access to the
repository's settings; the latest release's notes name it too, in their
"Source" section), and a daily CI run builds against `main`, the server's
development branch. Any branch, tag or commit of the
server works. The server ref and commit, like those of mariadb-lsp and the
bundled plugins, are recorded in the package's `INFO_SRC`.

**Linux**

```bash
$ cd mariadb-shell && mkdir bld && cd bld
$ cmake .. -DCMAKE_BUILD_TYPE=RelWithDebInfo -DMARIADB_GIT_TAG=<server ref>
```

**MacOS**

```bash
$ cd mariadb-shell && mkdir bld && cd bld
$ cmake .. -DCMAKE_BUILD_TYPE=RelWithDebInfo -DMARIADB_GIT_TAG=<server ref> -DCMAKE_PREFIX_PATH="$(brew --prefix openssl@3);$(brew --prefix curl)"
```

### 4.3. Build the project

**Linux/MacOS**

```bash
$ cmake --build . -j$(nproc)
```

**Windows**

```bash
> cmake --build . --parallel
```

## 5. Optional Configuration

There are several options to change what is built and the way it is built, the
following are some examples:

### 5.1 Disabling Test Build

By default, the MariaDB Shell builds the test suite, but that can be disabled by
passing the `-DWITH_TESTS=0` to the cmake configure call.

### 5.2 The SQL Language Server (mariadb-lsp)

`mariadb-lsp`, the MariaDB SQL language server, is built from the
`src/lsp-server` submodule (mariadb-corporation/lsp-server) as a separate
CMake build, with the same compiler, vcpkg triplet and MariaDB server tree,
and installed next to `mariadb-shell`, where the MCP server's `sql` tools find
it. Its code and tests are maintained in its own repository; this tree pins
the commit it builds.

- `-DWITH_LSP=AUTO` (default) builds it when the submodule is checked out,
  `ON` requires it (release builds), `OFF` leaves it out.
- `-DLSP_SERVER_SOURCE_DIR=<dir>` builds another lsp-server checkout, to try
  a change in both repositories together.
- `-DLSP_SERVER_BUILD_JOBS=<n>` caps the parallel jobs of its build, which
  runs beside the shell's (default: half the cores).

The configure step warns when the submodule is not at the pinned commit, and
fails when `src/lsp-server/vcpkg.json` does not have this tree's vcpkg
baseline and OpenSSL and zlib versions, which `mariadb-lsp` links from the
package.

To move the pin, run `npm run lsp-server:update`. It fetches lsp-server, shows
the pinned commit and the latest on its `main`, and asks which commit to pin:
Enter takes the latest, or type a commit, tag or branch; when the pin is
already the latest, it says so and stops. `npm run lsp-server:update --
<commit>` pins `<commit>` without asking. It warns when
the commit is not ahead of the current pin, or when its `vcpkg.json` would
fail the configure check above, then checks the submodule out at the commit
and stages the new pin for you to commit.

### 5.3 Using Custom Builds for Dependencies

It is possible to use custom builds of different dependencies as described below:

**Using a custom build of the MariaDB Server

Clone the specific version of the MariaDB server, configure and build the
required dependencies and pass the source and build paths to the configure
cmake call

```bash
my-mariadb-src/bld $ cmake --build . --target mariadbclient mysys mysys_ssl GenError caching_sha2_password client_ed25519 parsec mysql_clear_password sha256_password auth_gssapi_client
my-shell-src/bld $ cmake .. -DMARIADB_SOURCE_DIR=my-mariadb-src -DMARIADB_BUILD_DIR=my-mariadb-src/bld ....
```

The `auth_gssapi_client` target exists only if the MariaDB configure found
`krb5-config`: install `libkrb5-dev` (Ubuntu) or `krb5-devel` (Fedora, Rocky)
first. On macOS, `krb5-config` is in `/usr/bin` but the MariaDB configure
doesn't look there, so configure the MariaDB tree with
`-DKRB5_CONFIG=/usr/bin/krb5-config`.

**Using a custom build of openssl, python, antlr4

Just as above, get the package of the dependency to be used, and unpack it,
handle it to the cmake configure call as follows:

```bash
my-shell-src/bld $ cmake .. -DBUNDLED_PYTHON_DIR=<path-to-python> \
                            -DBUNDLED_OPENSSL_DIR=<path-to-openssl> \
                            -BUNDLED_SSH_DIR=<path-to-openssl> \
                            ...
```

### 5.4 Software Bill of Materials (SBOM)

`-DWITH_SBOM=ON` (release builds; default `OFF`) writes a CycloneDX 1.6 SBOM
of the package into it, as `share/mariadb-shell/Docs/sbom.cdx.json`. The
release publishes the same file next to each package as `<package>.cdx.json`.

`scripts/sbom.py generate` writes it at install time, as the last install rule,
from the staged tree and from what the build used: the vcpkg ports of the
target triplet (vcpkg's `vcpkg.spdx.json` and file lists), the bundled CPython
and the code it vendors (CPython's `Misc/sbom.spdx.json`), every installed
Python distribution (with the SBOMs wheels carry in `dist-info/sboms`), Connector/C
and the MariaDB server libraries, `mariadb-lsp`, the bundled plugins and the
libraries in `ext/`. Each component names the package files that are its own.
It needs a vcpkg build (`WITH_VCPKG_TRIPLET`); a missing input fails the
install rather than leaving a gap.

`scripts/sbom.py check <unpacked package>` checks an SBOM against its package:
every native file and Python distribution in the package belongs to a component,
at its version. `scripts/verify_package.sh` runs it. A new vcpkg port needs an
entry in `PORT_CPES` (or `PORT_NO_CPE`) in `scripts/sbom.py`, and a new library
in `ext/` one in `VENDORED`: `generate` fails until they have one.

The sandbox server packages (`.github/workflows/sandbox-server.yml`) carry one
too, at their top as `sbom.cdx.json`, published next to them the same way.
`scripts/sbom.py generate-sandbox` writes it before the package is tarred: the
server, the third-party code its build compiled in as the server's
`CMakeCache.txt` records it (OpenSSL or wolfSSL, PCRE2, zlib, fmt, readline,
Connector/C, wsrep-lib), the VC++ runtime on Windows, and on Linux the
libraries the builder image makes for the package (Galera, asio, libaio,
libxcrypt, ncurses), which `docker/linux-rocky9-server.Dockerfile` lists in
`/opt/sbom-bundled.txt`. It fails if the package holds a native file no
component accounts for; `check` works on these packages too.

## 6. Configuration Details

## 6.1 Any platform (vcpkg, auto-bootstrapped)

If you don't want to clone and bootstrap vcpkg yourself (step 1), pass only the
triplet and the build will fetch vcpkg from github, run its bootstrap script,
and derive the toolchain file and triplet for you:

$ cd mariadb-shell && mkdir bld && cd bld
$ cmake .. -DCMAKE_BUILD_TYPE=RelWithDebInfo -DWITH_VCPKG_TRIPLET=<triplet> -DMARIADB_GIT_TAG=<server ref>

vcpkg is cloned to `../vcpkg` (next to the shell source) by default; set
`-DVCPKG_ROOT=<path>` to clone/reuse it elsewhere (an existing checkout, or the
`VCPKG_ROOT` environment variable when it names a vcpkg git checkout, is reused
instead of re-cloning; Visual Studio's bundled vcpkg, which its developer
environment puts there, is not one and is ignored). A directory that exists and
isn't a vcpkg checkout is never replaced: configure stops instead.

The checkout follows the `builtin-baseline` of `vcpkg.json`: when it changes,
the next configure (of a new or an existing build directory) moves the checkout
to the new baseline, fetching it if needed, and bootstraps vcpkg again when the
new baseline needs a newer vcpkg executable. A checkout with local changes is
left where it is, with a warning. `-DVCPKG_GIT_TAG=<ref>` opts out: that ref is
what a fresh clone checks out, and an existing checkout is not moved. Passing `-DCMAKE_TOOLCHAIN_FILE`/`-DVCPKG_TARGET_TRIPLET`
explicitly still works and takes precedence over `-DWITH_VCPKG_TRIPLET`.

When the vcpkg toolchain file and target triplet are supplied, on any platform,
the build detects it and makes the package self-contained: a dynamic triplet
automatically bundles the full runtime dependency closure (OpenSSL, libssh,
antlr4, curl, zlib, zstd and anything they depend on), and a static triplet
(vcpkg's default on Linux) links them into `mariadb-shell` directly so there is
nothing to bundle. This is the equivalent of the `-DBUNDLED_*_DIR` options and,
on Linux, an alternative to the DEB/RPM dependency metadata used by the
system-package build. (A Homebrew-based macOS build does not bundle: it is
intended to run locally against the Homebrew libraries.)


## 6.2. Bundled Python from source

To build and ship a self-contained interpreter of a specific version tell the
build at what Python to build and it will configure, build and install it
for you, then bundle it:

```bash
-DWITH_PYTHON_SOURCE=<path-or-version>
```

`WITH_PYTHON_SOURCE` accepts either:

- a **path** to an existing CPython source tree, or
- a **version**: `X.Y.Z` fetches the release tag `v<X.Y.Z>`, and `X.Y` fetches the
  maintenance branch (latest patch of that series), from
  `github.com/python/cpython`.

The build installs Python into `Python-<version>` (e.g. `Python-3.12.4`) next to
the shell source and sets `-DBUNDLED_PYTHON_DIR` to that folder automatically.
The install prefix (and, for the version form, the cloned source) is treated as a
cache: it is built once and reused on later configures — delete it (or set
`-DPYTHON_INSTALL_ROOT=<dir>` to relocate it) to force a rebuild.

When combined with a vcpkg build (`-DWITH_VCPKG_TRIPLET` or an explicit vcpkg
toolchain), Python is configured *after* the vcpkg dependencies are installed
and links its extension modules (`_ssl`, `zlib`, …) against the vcpkg closure
rather than the system libraries. The build type (`-DCMAKE_BUILD_TYPE`) is honored
for the interpreter's optimization/debug-info flags. Passing `-DBUNDLED_PYTHON_DIR`
explicitly still works and takes precedence over `-DWITH_PYTHON_SOURCE`.

On **Windows** Python is built with CPython's own Visual Studio projects, which
needs a vcpkg build (`-DWITH_VCPKG_TRIPLET`) and MSBuild (a Developer Command
Prompt provides both): every library comes from the vcpkg tree (OpenSSL, SQLite,
zlib, bzip2, xz, zstd, mpdecimal, libffi), so nothing is downloaded besides
CPython itself. Tcl/Tk (`tkinter`, IDLE) and the test modules are not built. The
interpreter is always a Release build, whatever `-DCMAKE_BUILD_TYPE` says, and
it is used in place of a python.org install rather than through
`BUNDLED_PYTHON_DIR`. Without `-DWITH_PYTHON_SOURCE`, Windows builds bundle the
python.org install they find.

On **Linux and macOS** the package leaves out the parts of the installed Python
that the shell cannot use: the test suite and test modules, IDLE, `tkinter` and
`turtle` (no Tcl/Tk is built), the static `libpython` with `python.o`, and the
`-O`/`-OO` bytecode (`*.opt-1.pyc`, `*.opt-2.pyc`). The excludes are in
`src/CMakeLists.txt`, where the Python library is installed, so they apply to
any `BUNDLED_PYTHON_DIR`, not only one built from source.

## 6.3. Third-party Python packages in the bundle

To ship extra Python packages inside the bundle, have the bundled interpreter
install them itself (so any C extensions match its exact ABI and OpenSSL):

```bash
-DPYTHON_DEPS_PACKAGES="certifi;PyYAML;"
```

At configure time the bundled interpreter runs `pip install` into a staging
directory (the source Python is never mutated), and that directory is then
bundled into the packaged interpreter's `site-packages` via the same path as
`PYTHON_DEPS` — so it is picked up automatically at startup. This works for every
bundled build: **Windows** (the Python built or found) and
**Linux/macOS** (`BUNDLED_PYTHON_DIR` / `WITH_PYTHON_SOURCE`). It needs network
access to PyPI, and the set is cached — packages are (re)installed only when the
list changes.

`PYTHON_DEPS_PACKAGES` and `PYTHON_DEPS` are alternatives (both target
`site-packages`); set at most one. For a **system** (non-bundled) Python build,
use `-DPYTHON_DEPS=<dir>` (a pre-populated folder that is copied in).

When a bundled Python is in use and you don't set `PYTHON_DEPS_PACKAGES`, it
**defaults to `certifi;pyyaml;antlr4-python3-runtime;mcp`**, plus `pywin32` on
Windows — the packages the bundled shell plugins need. Override with your own
list, or pass `-DPYTHON_DEPS_PACKAGES=` (empty) to install none.

On Windows the packaged `site-packages` deliberately drops the pywin32 that a
python.org install on the build host may already contain, and ships the one `pip`
installed for this build instead; a `PYTHON_DEPS_PACKAGES` list without pywin32
therefore produces a package with no pywin32 at all, even on a host that has it.

That bundled pywin32 is also **pruned to the modules `mcp` imports** —
`pywintypes`, `win32api`, `win32con`, `win32job` and the DLL loader behind them
(~0.7 MB of the wheel's 17 MB). COM (`win32com`), ADO, ISAPI and `pythonwin` are
dropped; `pythonwin` must be, because its `win32ui.pyd` needs `mfc140u.dll` — a
Visual C++ redistributable component this package neither bundles nor requires,
and which the `win_arm64` wheel does not ship at all. `import win32com` (or
anything else outside that list) therefore fails in the bundled interpreter; the
prune's keep list is in the top-level `CMakeLists.txt`, next to the pip install.

On every platform the staging directory also loses what `pip` writes besides the
packages: the console scripts in `bin/` (`mcp`, `uvicorn`, …), which point at
the build machine's interpreter and could not run from the package, and each
package's own `tests/` directory.

## 6.4. Additional Python modules

Note that if you'd like to install additional Python modules, you must install
them in the Python runtime directories that MariaDB Shell was compiled with.
To make sure that's the case, execute `pip` from mariadb-shell itself.

Example:

```bash
mariadb-shell --pym pip install debugpy
```

# 7 Unit Testing

If the project was built using WITH_TESTS=1 (the default configuration) the following
binaries should have been built as well:

- `run_unit_tests`
- `mariadb-shell-rec`

The first one is the test suite itself, while the second one is a shell binary with
additional test helper functionality.

The test suite is a google test application, for this reason it supports the standard
command line arguments:

- `--gtest_filter` to define a regular expression to select the tests to be
  included/excluded in the execution
- `--gtest_list_tests` to list the tests included on the suite

## 7.1 Executing the Test Suite

The test suite requires the following environment:

- A running MariaDB Server with a root user
- The MariaDB Server binary in PATH

The following environment variables:

- `MYSQL_PORT`: the port where the MariaDB server is listening
- `MYSQL_PWD`: the root user password (if not empty)

With the above environment in place, simply execute

```bash
$ ./run_unit_tests
```


Copyright (c) 2016, 2026, Oracle and/or its affiliates.
Copyright (c) 2026, MariaDB plc.

