/*
  Copyright (c) 2026, MariaDB plc.

  This program is free software; you can redistribute it and/or modify
  it under the terms of the GNU General Public License as published by
  the Free Software Foundation; version 2 of the License.

  This program is distributed in the hope that it will be useful,
  but WITHOUT ANY WARRANTY; without even the implied warranty of
  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
  GNU General Public License for more details.

  You should have received a copy of the GNU General Public License
  along with this program; if not, write to the Free Software
  Foundation, Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1335 USA
*/

#ifndef MODULES_MOD_SSH_SESSION_H_
#define MODULES_MOD_SSH_SESSION_H_

#include <memory>
#include <string>

#include "mysqlshdk/include/scripting/types/cpp.h"
#include "mysqlshdk/libs/ssh/ssh_remote_session.h"

namespace mysqlsh {

/**
 * \ingroup ShellAPI
 * $(SSHCOMMAND_BRIEF)
 */
class SHCORE_PUBLIC SshCommand : public shcore::Cpp_object_bridge {
 public:
#if DOXYGEN_JS
  Undefined write(Bytes data);
  Undefined closeStdin();
  Dictionary readNew(Float timeout);
  Dictionary poll();
  Dictionary wait(Float timeout);
  Undefined signal(String name);
  Undefined cancel();
#elif DOXYGEN_PY
  None write(bytes data);
  None close_stdin();
  dict read_new(float timeout);
  dict poll();
  dict wait(float timeout);
  None signal(str name);
  None cancel();
#endif

  explicit SshCommand(std::shared_ptr<mysqlshdk::ssh::Ssh_remote_command> c);
  std::string class_name() const override { return "SshCommand"; }

  // For SshSession::run().
  shcore::Dictionary_t status_dict(
      const mysqlshdk::ssh::Ssh_remote_command::Status &s) const;
  const std::shared_ptr<mysqlshdk::ssh::Ssh_remote_command> &command() const {
    return m_command;
  }

 private:
  void write(const std::string &data);
  void close_stdin();
  shcore::Dictionary_t read_new(const shcore::Value &timeout);
  shcore::Dictionary_t poll();
  shcore::Value wait(const std::optional<double> &timeout);
  void signal(const std::string &name);
  void cancel();

  std::shared_ptr<mysqlshdk::ssh::Ssh_remote_command> m_command;
};

/**
 * \ingroup ShellAPI
 * $(SSHTRANSFER_BRIEF)
 */
class SHCORE_PUBLIC SshTransfer : public shcore::Cpp_object_bridge {
 public:
#if DOXYGEN_JS
  Dictionary poll();
  Dictionary wait(Float timeout);
  Undefined cancel();
#elif DOXYGEN_PY
  dict poll();
  dict wait(float timeout);
  None cancel();
#endif

  explicit SshTransfer(std::shared_ptr<mysqlshdk::ssh::Ssh_remote_transfer> t);
  std::string class_name() const override { return "SshTransfer"; }

  shcore::Value wait(const std::optional<double> &timeout);

 private:
  shcore::Dictionary_t poll();
  void cancel();

  std::shared_ptr<mysqlshdk::ssh::Ssh_remote_transfer> m_transfer;
};

/**
 * \ingroup ShellAPI
 * $(SSHSESSION_BRIEF)
 */
class SHCORE_PUBLIC SshSession : public shcore::Cpp_object_bridge {
 public:
#if DOXYGEN_JS
  String host;
  Integer port;
  String user;
  String hostKey;
  String jumpHostKey;
  SshCommand start(Object command, Dictionary options);
  Dictionary run(Object command, Dictionary options);
  Undefined writeFile(String path, Bytes data, Dictionary options);
  Bytes readFile(String path);
  SshTransfer startUpload(String localPath, String remotePath,
                          Dictionary options);
  SshTransfer startDownload(String remotePath, String localPath,
                            Dictionary options);
  Dictionary uploadFile(String localPath, String remotePath,
                        Dictionary options);
  Dictionary downloadFile(String remotePath, String localPath,
                          Dictionary options);
  Undefined rename(String from, String to, Dictionary options);
  Undefined link(String from, String to);
  Dictionary stat(String path);
  Bool exists(String path);
  Undefined remove(String path);
  Undefined makeDirectory(String path, Dictionary options);
  Undefined chmod(String path, Integer mode);
  Undefined chown(String path, Integer uid, Integer gid);
  Bool isOpen();
  Undefined close();
#elif DOXYGEN_PY
  str host;
  int port;
  str user;
  str host_key;
  str jump_host_key;
  SshCommand start(object command, dict options);
  dict run(object command, dict options);
  None write_file(str path, bytes data, dict options);
  bytes read_file(str path);
  SshTransfer start_upload(str local_path, str remote_path, dict options);
  SshTransfer start_download(str remote_path, str local_path, dict options);
  dict upload_file(str local_path, str remote_path, dict options);
  dict download_file(str remote_path, str local_path, dict options);
  None rename(str from, str to, dict options);
  None link(str from, str to);
  dict stat(str path);
  bool exists(str path);
  None remove(str path);
  None make_directory(str path, dict options);
  None chmod(str path, int mode);
  None chown(str path, int uid, int gid);
  bool is_open();
  None close();
#endif

  /** Opens a session from the options of mysqlsh.openSshSession(). */
  static std::shared_ptr<SshSession> open(const shcore::Dictionary_t &options);

  std::string class_name() const override { return "SshSession"; }
  shcore::Value get_member(const std::string &prop) const override;

 private:
  explicit SshSession(
      std::shared_ptr<mysqlshdk::ssh::Ssh_remote_session> session);

  std::shared_ptr<SshCommand> start(const shcore::Value &command,
                                    const shcore::Dictionary_t &options);
  shcore::Dictionary_t run(const shcore::Value &command,
                           const shcore::Dictionary_t &options);
  void write_file(const std::string &path, const std::string &data,
                  const shcore::Dictionary_t &options);
  shcore::Value read_file(const std::string &path);
  std::shared_ptr<SshTransfer> start_upload(
      const std::string &local_path, const std::string &remote_path,
      const shcore::Dictionary_t &options);
  std::shared_ptr<SshTransfer> start_download(
      const std::string &remote_path, const std::string &local_path,
      const shcore::Dictionary_t &options);
  shcore::Value upload_file(const std::string &local_path,
                            const std::string &remote_path,
                            const shcore::Dictionary_t &options);
  shcore::Value download_file(const std::string &remote_path,
                              const std::string &local_path,
                              const shcore::Dictionary_t &options);
  void rename(const std::string &from, const std::string &to,
              const shcore::Dictionary_t &options);
  void link(const std::string &from, const std::string &to);
  shcore::Value stat(const std::string &path);
  bool exists(const std::string &path);
  void remove(const std::string &path);
  void make_directory(const std::string &path,
                      const shcore::Dictionary_t &options);
  void chmod(const std::string &path, int64_t mode);
  void chown(const std::string &path, int64_t uid, int64_t gid);
  bool is_open() const;
  void close();

  std::shared_ptr<mysqlshdk::ssh::Ssh_remote_session> m_session;
};

}  // namespace mysqlsh

#endif  // MODULES_MOD_SSH_SESSION_H_
