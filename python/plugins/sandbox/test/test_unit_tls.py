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

"""Which servers serve TLS with a certificate of their own, and which can't."""


def test_version_tuple(sandboxlib):
    assert sandboxlib._version_tuple("11.8.10-MariaDB") == (11, 8, 10)
    assert sandboxlib._version_tuple("13.2.0-MariaDB-debug") == (13, 2, 0)
    assert sandboxlib._version_tuple("9.7.1") == (9, 7, 1)
    assert sandboxlib._version_tuple("unknown") == ()
    assert sandboxlib._version_tuple("") == ()


def test_no_wolfssl_outside_windows(sandboxlib, monkeypatch, tmp_path):
    monkeypatch.setattr(sandboxlib, "_on_windows", lambda: False)
    assert not sandboxlib._uses_wolfssl(str(tmp_path / "mariadbd"))


def test_a_windows_server_without_openssl_dlls_uses_wolfssl(sandboxlib, monkeypatch, tmp_path):
    monkeypatch.setattr(sandboxlib, "_on_windows", lambda: True)
    (tmp_path / "mariadbd.exe").write_bytes(b"")
    assert sandboxlib._uses_wolfssl(str(tmp_path / "mariadbd.exe"))


def test_a_windows_server_with_openssl_dlls_does_not(sandboxlib, monkeypatch, tmp_path):
    monkeypatch.setattr(sandboxlib, "_on_windows", lambda: True)
    (tmp_path / "mariadbd.exe").write_bytes(b"")
    (tmp_path / "libssl-3-x64.dll").write_bytes(b"")
    assert not sandboxlib._uses_wolfssl(str(tmp_path / "mariadbd.exe"))


def test_who_makes_their_own_certificate(sandboxlib, monkeypatch, tmp_path):
    monkeypatch.setattr(sandboxlib, "_on_windows", lambda: False)
    server = str(tmp_path / "mariadbd")
    mariadb, mysql = sandboxlib._VENDOR_MARIADB, sandboxlib._VENDOR_MYSQL
    assert sandboxlib._makes_own_certificate(mysql, "9.7.1", server)
    assert sandboxlib._makes_own_certificate(mysql, "unknown", server)
    assert sandboxlib._makes_own_certificate(mariadb, "11.4.0-MariaDB", server)
    assert sandboxlib._makes_own_certificate(mariadb, "13.2.0-MariaDB", server)
    assert not sandboxlib._makes_own_certificate(mariadb, "11.3.2-MariaDB", server)
    assert not sandboxlib._makes_own_certificate(mariadb, "10.11.9-MariaDB", server)
    assert not sandboxlib._makes_own_certificate(mariadb, "unknown", server)


def test_a_wolfssl_build_makes_none(sandboxlib, monkeypatch, tmp_path):
    monkeypatch.setattr(sandboxlib, "_on_windows", lambda: True)
    (tmp_path / "mariadbd.exe").write_bytes(b"")
    assert not sandboxlib._makes_own_certificate(
        sandboxlib._VENDOR_MARIADB, "13.2.0-MariaDB", str(tmp_path / "mariadbd.exe"))
