#@ {"SSH_URI" in __import__("os").environ}

# mysqlsh.open_ssh_session(): commands, streaming, stdin, signals, SFTP,
# transfers, bastions and errors, against the SSH test target
# (unittest/data/docker/sshd_pw_login/Dockerfile).

import hashlib
import os
import socket
import threading
import time

import mysqlsh

#@<> setup
SSH = shell.parse_uri(os.environ["SSH_URI"])
SSH_USER = shell.parse_uri(os.environ["SSH_USER_URI"])
HOST = "{}:{}".format(SSH.host, SSH.port)

keys = os.path.join(__test_data_path, "docker", "keys")
os.chmod(keys, 0o700)
KEY = os.path.join(keys, "no_password")
KEY_PW = os.path.join(keys, "with_password")
os.chmod(KEY, 0o600)
os.chmod(KEY_PW, 0o600)

shell.options["credentialStore.helper"] = "plaintext"
shell.delete_all_credentials()

TMP = os.environ.get("TMPDIR", "/tmp")
REMOTE = "/tmp/ssh_remote_test"

def expect_code(code, func, text=None):
    try:
        func()
        testutil.fail("<red>No error, expected {}</red>".format(code))
    except mysqlsh.Error as e:
        EXPECT_EQ(code, e.code, str(e))
        if text:
            EXPECT_CONTAINS(text, str(e))
        return e

def opts(**extra):
    o = {"host": HOST, "user": "root", "keyFile": KEY, "acceptNewHostKey": True}
    o.update(extra)
    return o

s = mysqlsh.open_ssh_session(opts())
HOST_KEY = s.host_key
EXPECT_TRUE(HOST_KEY.startswith("SHA256:"))
s.run(["rm", "-rf", REMOTE])
s.make_directory(REMOTE)

#@<> connect: status callback and strict host key
states = []
s2 = mysqlsh.open_ssh_session(opts(acceptNewHostKey=False, hostKey=HOST_KEY,
                                   onStatus=lambda st, d: states.append(st)))
EXPECT_EQ(["connecting", "verifying_host_key", "authenticating", "connected"],
          states)
EXPECT_EQ(HOST_KEY, s2.host_key)
EXPECT_TRUE(s2.is_open())
s2.close()
EXPECT_FALSE(s2.is_open())
s2.close()
expect_code(54606, lambda: s2.run(["true"]))

#@<> connect: the host key without its prefix and padding matches too
s2 = mysqlsh.open_ssh_session(opts(acceptNewHostKey=False,
                                   hostKey=HOST_KEY[len("SHA256:"):] + "="))
s2.close()

#@<> connect: a changed host key names both keys
bad = "SHA256:" + "A" * 43
e = expect_code(54603, lambda: mysqlsh.open_ssh_session(
    opts(acceptNewHostKey=False, hostKey=bad)))
EXPECT_CONTAINS(bad, str(e))
EXPECT_CONTAINS(HOST_KEY, str(e))

#@<> connect: a host key or acceptNewHostKey is required
EXPECT_THROWS(lambda: mysqlsh.open_ssh_session(opts(acceptNewHostKey=False)),
              "Either option 'hostKey' or 'acceptNewHostKey': true is required")
EXPECT_THROWS(lambda: mysqlsh.open_ssh_session(opts(bogus=1)), "bogus")

#@<> connect: unreachable
sock = socket.socket()
sock.bind(("127.0.0.1", 0))
free_port = sock.getsockname()[1]
sock.close()
start = time.time()
expect_code(54600, lambda: mysqlsh.open_ssh_session(
    opts(host="127.0.0.1", port=free_port, connectTimeout=20)),
    "127.0.0.1:{}".format(free_port))
# Refused at once, not after the connect timeout.
EXPECT_LT(time.time() - start, 5)
expect_code(54600, lambda: mysqlsh.open_ssh_session(
    opts(host="no-such-host.invalid")), "Unable to resolve")

#@<> connect: timeout, against a port that never says hello
silent = socket.socket()
silent.bind(("127.0.0.1", 0))
silent.listen(5)
start = time.time()
expect_code(54601, lambda: mysqlsh.open_ssh_session(
    opts(host="127.0.0.1", port=silent.getsockname()[1], connectTimeout=1)))
EXPECT_LT(time.time() - start, 5)

#@<> connect: retries are told about
states = []
expect_code(54601, lambda: mysqlsh.open_ssh_session(
    opts(host="127.0.0.1", port=silent.getsockname()[1], connectTimeout=0.5,
         connectAttempts=3, retryDelay=0.1,
         onStatus=lambda st, d: states.append((st, d)))))
EXPECT_EQ(2, len([x for x in states if x[0] == "retrying"]))
EXPECT_CONTAINS("attempt 3 of 3", states[-1][1] if states[-1][0] == "retrying"
                else [x for x in states if x[0] == "retrying"][-1][1])
silent.close()

#@<> auth: an encrypted key without a passphrase
expect_code(54602, lambda: mysqlsh.open_ssh_session(opts(keyFile=KEY_PW)),
            "needs a passphrase")

#@<> auth: a wrong passphrase
expect_code(54602, lambda: mysqlsh.open_ssh_session(
    opts(keyFile=KEY_PW, passphrase="wrong")), "passphrase is wrong")

#@<> auth: the passphrase from a callback, asked for once
asked = []
def give_passphrase():
    asked.append(1)
    return "password"
mysqlsh.open_ssh_session(opts(keyFile=KEY_PW, passphrase=give_passphrase)).close()
EXPECT_EQ(1, len(asked))

#@<> auth: the passphrase from the secret store, where the shell keeps it
url = "file:/" + KEY_PW.lstrip("/")
shell.store_credential(url, "password")
mysqlsh.open_ssh_session(opts(keyFile=KEY_PW)).close()
shell.delete_credential(url)
shell.store_credential("key@ssh-test:1", "password")
mysqlsh.open_ssh_session(opts(keyFile=KEY_PW,
                              passphraseSecretUrl="key@ssh-test:1")).close()
shell.delete_credential("key@ssh-test:1")

#@<> auth: a password from a callback, and a wrong one
user_opts = {"host": HOST, "user": SSH_USER.user, "acceptNewHostKey": True}
s2 = mysqlsh.open_ssh_session(dict(user_opts, password=lambda: SSH_USER.password))
EXPECT_EQ(b"testuser\n", s2.run(["whoami"]).stdout)
s2.close()
expect_code(54602, lambda: mysqlsh.open_ssh_session(
    dict(user_opts, password=lambda: "wrong")), "testuser@")

#@<> auth: the password from the secret store
shell.store_credential("pw@ssh-test:2", SSH_USER.password)
mysqlsh.open_ssh_session(dict(user_opts,
                              passwordSecretUrl="pw@ssh-test:2")).close()
shell.delete_credential("pw@ssh-test:2")

#@<> auth: a key the server does not take
expect_code(54602, lambda: mysqlsh.open_ssh_session(
    dict(user_opts, keyFile=KEY)), "refused")

#@<> run: exit status, output, quoting, env
r = s.run(["sh", "-c", "echo out; echo err >&2; exit 3"])
EXPECT_EQ(3, r.exitCode)
EXPECT_EQ(None, r.exitSignal)
EXPECT_EQ(b"out\n", r.stdout)
EXPECT_EQ(b"err\n", r.stderr)

args = ["a b", "$HOME", "it's", "*", "", "x;y", "\"q\""]
r = s.run(["printf", "[%s]\\n"] + args)
EXPECT_EQ("".join("[{}]\n".format(a) for a in args).encode(), r.stdout)

r = s.run("echo $((1+2)) | tr 3 4")
EXPECT_EQ(b"4\n", r.stdout)

r = s.run(["sh", "-c", "echo $A-$B"], {"env": {"A": "1", "B": "two words"}})
EXPECT_EQ(b"1-two words\n", r.stdout)
r = s.run("echo $A", {"env": {"A": "x y"}})
EXPECT_EQ(b"x y\n", r.stdout)
EXPECT_THROWS(lambda: s.run(["true"], {"env": {"A-B": "1"}}),
              "Invalid environment variable name")

#@<> run: large stdin and stdout without deadlock
data = os.urandom(8 * 1024 * 1024)
r = s.run(["cat"], {"stdin": data})
EXPECT_EQ(len(data), len(r.stdout))
EXPECT_TRUE(data == r.stdout)

#@<> run: timeout kills the command
start = time.time()
expect_code(54605, lambda: s.run(["sh", "-c", "sleep 30 # ssh-remote-timeout"],
                                 {"timeout": 1}))
EXPECT_LT(time.time() - start, 5)
time.sleep(0.5)
r = s.run(["sh", "-c", "pgrep -f '[s]leep 30 # ssh-remote-timeout' || true"])
EXPECT_EQ(b"", r.stdout)

#@<> run: a quiet command is not ended by ioTimeout
s2 = mysqlsh.open_ssh_session(opts(ioTimeout=1))
EXPECT_EQ(0, s2.run(["sleep", "3"]).exitCode)
s2.close()

#@<> streaming: chunks arrive while the command runs
seen = []
start = time.time()
r = s.run(["sh", "-c", "for i in 1 2 3 4; do echo $i; sleep 0.4; done"],
          {"onOutput": lambda st, d: seen.append((time.time() - start, st, d))})
EXPECT_EQ(b"1\n2\n3\n4\n", b"".join(d for _, _, d in seen))
EXPECT_EQ(b"", r.stdout)
EXPECT_LT(seen[0][0], 1.0, "the first line came at once")
EXPECT_GT(seen[-1][0], 1.0)

#@<> streaming: tens of MB through a callback, counted only
count = [0]
def counter(stream, data):
    count[0] += len(data)
r = s.run(["head", "-c", "30000000", "/dev/zero"], {"onOutput": counter})
EXPECT_EQ(0, r.exitCode)
EXPECT_EQ(30000000, count[0])

#@<> streaming: read_new and poll
c = s.start(["sh", "-c", "echo a; sleep 1; echo b >&2; sleep 1; exit 7"])
got = c.read_new(5)
EXPECT_EQ(b"a\n", got.stdout)
EXPECT_FALSE(got.eof)
p = c.poll()
EXPECT_TRUE(p.running)
EXPECT_EQ(2, p.stdoutBytes)
EXPECT_EQ(1, p.stdoutLines)
EXPECT_EQ(None, p.exitCode)
time.sleep(0.5)
EXPECT_GE(c.poll().lastOutputAt, 0.4)
got = c.read_new(5)
EXPECT_EQ(b"b\n", got.stderr)
st = c.wait(10)
EXPECT_FALSE(st.running)
EXPECT_EQ(7, st.exitCode)
EXPECT_EQ(2, st.stderrBytes)
EXPECT_TRUE(c.read_new().eof)

#@<> stdin: a prompt answered after it appears
c = s.start(["sh", "-c", "printf 'Password: '; read pw; echo \"got ${#pw}\""])
out = b""
while b"Password:" not in out:
    out += c.read_new(5).stdout
c.write(b"s3cret\n")
c.close_stdin()
EXPECT_EQ(0, c.wait(10).exitCode)
EXPECT_EQ(b"got 6\n", c.read_new().stdout)

#@<> stdin: answered from the output callback
def answer(stream, data):
    if b"Name:" in data:
        c.write(b"maria\n")
        c.close_stdin()
c = s.start(["sh", "-c", "printf 'Name: '; read n; echo \"hi $n\""],
            {"onOutput": answer})
EXPECT_EQ(0, c.wait(10).exitCode)

#@<> pty: a terminal-only prompt, with echo off and output merged
c = s.start(["bash", "-c", "[ -t 0 ] && echo tty; read -s -p 'PW: ' pw; echo; echo len ${#pw}; echo e >&2"],
            {"pty": True})
out = b""
while b"PW:" not in out:
    out += c.read_new(5).stdout
c.write(b"topsecret\n")
c.wait(10)
out += c.read_new().stdout
EXPECT_TRUE(b"tty" in out, out)
EXPECT_TRUE(b"len 9" in out, out)
EXPECT_TRUE(b"\ne\r\n" in out, out)
EXPECT_FALSE(b"topsecret" in out, out)
EXPECT_FALSE(b"mysqlsh-pid" in out, out)

#@<> signals: TERM and KILL report the signal
c = s.start(["sleep", "30"])
time.sleep(0.5)
c.signal("TERM")
st = c.wait(10)
EXPECT_EQ("TERM", st.exitSignal)
EXPECT_EQ(None, st.exitCode)
EXPECT_THROWS(lambda: c.signal("BOGUS"), "Unknown signal")

c = s.start("sleep 30 | cat; echo never")
c.signal("INT")
st = c.wait(10)
EXPECT_FALSE(st.running)
EXPECT_EQ(b"", c.read_new().stdout)

#@<> login shell: tcsh, which takes none of sh's redirections
sc = mysqlsh.open_ssh_session(opts(user="cshuser"))
sc.run(["rm", "-f", "/home/cshuser/2"])
# a command line is still run by the login shell
EXPECT_EQ(b"1\n", sc.run("setenv X 1; echo $X").stdout)

# stderr streams as it comes, and the process id is known
c = sc.start(["sh", "-c", "echo early >&2; sleep 30"])
err = b""
deadline = time.time() + 5
while b"early" not in err and time.time() < deadline:
    err += c.read_new(1).stderr
EXPECT_EQ(b"early\n", err)
EXPECT_NE(None, c.poll().pid)

# signal() and cancel() kill the process group
c.signal("TERM")
EXPECT_EQ("TERM", c.wait(10).exitSignal)
c = sc.start("sleep 31 | cat")
time.sleep(0.5)
c.cancel()
# the container's init does not reap orphans: a killed one stays a zombie
EXPECT_EQ(b"", sc.run(["sh", "-c", "ps -u cshuser -o stat=,comm= | "
                       "grep -v '^Z' | grep -w sleep; true"]).stdout)

# and nothing is left in the home directory
EXPECT_FALSE(sc.exists("/home/cshuser/2"))
sc.close()

#@<> signals: delivered once, also where the server takes SSH signal requests
# OpenSSH refuses signal requests in a root login and takes them in any other,
# so this runs as the unprivileged user. The script counts the INTs it gets;
# a background sleep ignores INT, and an interrupted wait goes on to the next.
su = mysqlsh.open_ssh_session(dict(user_opts, password=SSH_USER.password))
c = su.start(["bash", "-c", "n=0; trap 'n=$((n+1))' INT; echo ready; "
              "for i in 1 2 3 4 5 6; do sleep 0.5 & wait $!; done; echo n=$n"])
out = b""
while b"ready" not in out:
    out += c.read_new(5).stdout
c.signal("INT")
st = c.wait(10)
out += c.read_new().stdout
EXPECT_EQ(0, st.exitCode)
EXPECT_TRUE(b"n=1\n" in out, out.decode())
su.close()

#@<> cancel from another thread wakes the waiter promptly
c = s.start(["sleep", "30"])
threading.Timer(0.5, c.cancel).start()
start = time.time()
st = c.wait()
EXPECT_TRUE(st.cancelled)
EXPECT_LT(time.time() - start, 1.6)

c = s.start(["sleep", "30"])
threading.Timer(0.5, c.cancel).start()
start = time.time()
got = c.read_new(None)
EXPECT_TRUE(got.eof)
EXPECT_LT(time.time() - start, 1.6)

#@<> concurrency: a quiet command does not hold back an upload
big = os.path.join(TMP, "ssh_remote_big.bin")
with open(big, "wb") as f:
    for _ in range(64):
        f.write(os.urandom(1024 * 1024))
local_sha = hashlib.sha256(open(big, "rb").read()).hexdigest()

quiet = s.start(["sleep", "30"])
waiter_result = []
def wait_quiet():
    try:
        waiter_result.append(quiet.wait())
    except Exception as e:
        waiter_result.append(e)
waiter = threading.Thread(target=wait_quiet)
waiter.start()
other = s.start(["sh", "-c", "for i in 1 2 3; do echo x; sleep 0.2; done"])
reader = threading.Thread(target=lambda: other.wait())
reader.start()
start = time.time()
st = s.upload_file(big, REMOTE + "/big.bin")
EXPECT_EQ("done", st.state)
EXPECT_LT(time.time() - start, 25, "the upload was not held back")
reader.join()
EXPECT_TRUE(quiet.poll().running)
quiet.cancel()
waiter.join()

#@<> sftp: upload with progress, checked on the host
progress = []
st = s.upload_file(big, REMOTE + "/big2.bin",
                   {"mode": 0o640, "onProgress": lambda d, t: progress.append((d, t))})
EXPECT_EQ(64 * 1024 * 1024, st.bytesTotal)
EXPECT_EQ(st.bytesTotal, st.bytesDone)
EXPECT_EQ((st.bytesTotal, st.bytesTotal), progress[-1])
EXPECT_TRUE(all(a[0] <= b[0] for a, b in zip(progress, progress[1:])))
EXPECT_EQ(local_sha.encode(), s.run(["sha256sum", REMOTE + "/big2.bin"]).stdout[:64])
EXPECT_EQ(0o640, s.stat(REMOTE + "/big2.bin").mode)
EXPECT_EQ(b"", s.run("ls -a " + REMOTE + " | grep part || true").stdout)

#@<> sftp: onProgress may cancel the transfer it reports on
transfer = {}
def cancel_on_progress(done, total):
    if done > 0:
        transfer["t"].cancel()
transfer["t"] = s.start_upload(big, REMOTE + "/cancelled_cb.bin",
                               {"onProgress": cancel_on_progress})
st = transfer["t"].wait(30)
EXPECT_EQ("cancelled", st.state)
EXPECT_LT(st.bytesDone, st.bytesTotal)
EXPECT_FALSE(s.exists(REMOTE + "/cancelled_cb.bin"))
EXPECT_EQ(b"", s.run("ls -a " + REMOTE + " | grep part || true").stdout)

#@<> sftp: download, checked locally
back = os.path.join(TMP, "ssh_remote_back.bin")
if os.path.exists(back):
    os.remove(back)
st = s.download_file(REMOTE + "/big2.bin", back)
EXPECT_EQ("done", st.state)
EXPECT_EQ(local_sha, hashlib.sha256(open(back, "rb").read()).hexdigest())
os.remove(back)

#@<> sftp: an upload cancelled from another thread leaves nothing behind
t = s.start_upload(big, REMOTE + "/cancelled.bin")
def cancel_when_moving():
    while t.poll().bytesDone == 0:
        time.sleep(0.01)
    t.cancel()
threading.Thread(target=cancel_when_moving).start()
st = t.wait()
EXPECT_EQ("cancelled", st.state)
EXPECT_LT(st.bytesDone, st.bytesTotal)
EXPECT_FALSE(s.exists(REMOTE + "/cancelled.bin"))
EXPECT_EQ(b"", s.run("ls -a " + REMOTE + " | grep part || true").stdout)

#@<> sftp: a cancel during a timed wait is not lost when the wait times out
# wait(0) makes one step and times out, so the waiter is inside a step almost
# all the time: that is when cancel() leaves the cleanup to it.
t = s.start_upload(big, REMOTE + "/cancelled_timed.bin")
stop = threading.Event()
def poll_with_timed_waits():
    while not stop.is_set():
        if t.wait(0) is not None:
            break
waiter = threading.Thread(target=poll_with_timed_waits)
waiter.start()
while t.poll().bytesDone == 0:
    time.sleep(0.01)
t.cancel()
stop.set()
waiter.join()
st = t.poll()
EXPECT_EQ("cancelled", st.state)
EXPECT_FALSE(s.exists(REMOTE + "/cancelled_timed.bin"))
EXPECT_EQ(b"", s.run("ls -a " + REMOTE + " | grep part || true").stdout)

#@<> sftp: a cancelled download leaves nothing behind
t = s.start_download(REMOTE + "/big2.bin", back)
threading.Thread(target=lambda: (time.sleep(0.05), t.cancel())).start()
st = t.wait()
EXPECT_IN(st.state, ["cancelled", "done"])
if st.state == "cancelled":
    EXPECT_FALSE(os.path.exists(back))
EXPECT_EQ([], [f for f in os.listdir(TMP) if f.startswith(".ssh_remote_back.bin.part")])
if os.path.exists(back):
    os.remove(back)

#@<> sftp: a transfer cancelled while nobody waits on it cleans up at once
t = s.start_upload(big, REMOTE + "/unwaited.bin", {"atomic": True})
EXPECT_EQ(None, t.wait(0))
EXPECT_NE(b"", s.run("ls -a " + REMOTE + " | grep unwaited || true").stdout)
t.cancel()
st = t.poll()
EXPECT_EQ("cancelled", st.state)
EXPECT_EQ(54611, st.errorCode)
EXPECT_EQ(b"", s.run("ls -a " + REMOTE + " | grep unwaited || true").stdout)
EXPECT_EQ("cancelled", t.wait().state)

#@<> sftp: downloads onto an existing local file
back = os.path.join(TMP, "ssh_remote_back.bin")
with open(back, "wb") as f:
    f.write(b"keep")
s.write_file(REMOTE + "/new.txt", b"new")
expect_code(54607, lambda: s.download_file(REMOTE + "/new.txt", back,
                                           {"exclusive": True}), "exists")
EXPECT_EQ(b"keep", open(back, "rb").read())
# Atomic alone replaces it.
s.download_file(REMOTE + "/new.txt", back, {"atomic": True})
EXPECT_EQ(b"new", open(back, "rb").read())
# Atomic and exclusive: a file that appears during the download is kept.
os.remove(back)
t = s.start_download(REMOTE + "/big2.bin", back,
                     {"atomic": True, "exclusive": True})
EXPECT_EQ(None, t.wait(0))
with open(back, "wb") as f:
    f.write(b"first")
expect_code(54607, lambda: t.wait(), "exists")
EXPECT_EQ(b"first", open(back, "rb").read())
EXPECT_EQ([], [f for f in os.listdir(TMP)
               if f.startswith(".ssh_remote_back.bin.part")])
os.remove(back)

#@<> sftp: an SFTP server that ends is replaced on the next call
s2 = mysqlsh.open_ssh_session(opts())
s2.write_file(REMOTE + "/before.txt", b"x")
pid = s2.run("echo $PPID").stdout.decode().strip()
t = s2.start_upload(big, REMOTE + "/ended.bin", {"atomic": True})
t2 = s2.start_upload(big, REMOTE + "/ended2.bin", {"atomic": True})
for x in (t, t2):
    while x.poll().bytesDone < (1 << 20):
        EXPECT_EQ(None, x.wait(0))
s.run(["pkill", "-KILL", "-P", pid, "-x", "sftp-server"])
expect_code(54610, lambda: t.wait(30), "the SFTP server ended")
# The second one fails on the server that ended, not on its replacement.
expect_code(54610, lambda: t2.wait(30), "the SFTP server ended")
# Removed through the new SFTP server.
EXPECT_EQ(b"", s.run("ls -a " + REMOTE + " | grep ended || true").stdout)
s2.write_file(REMOTE + "/after.txt", b"y")
EXPECT_EQ(b"y", s.read_file(REMOTE + "/after.txt"))
EXPECT_EQ(b"ok\n", s2.run(["echo", "ok"]).stdout)
s2.close()

#@<> sftp: exclusive upload onto an existing file
s.write_file(REMOTE + "/keep.txt", b"keep")
e = expect_code(54607, lambda: s.upload_file(big, REMOTE + "/keep.txt",
                                             {"exclusive": True}))
EXPECT_EQ(b"keep", s.read_file(REMOTE + "/keep.txt"))
EXPECT_EQ(b"", s.run("ls -a " + REMOTE + " | grep part || true").stdout)

#@<> sftp: write and read, mode, exclusive, atomic
s.write_file(REMOTE + "/f.txt", b"hello", {"mode": 0o640})
EXPECT_EQ(b"hello", s.read_file(REMOTE + "/f.txt"))
EXPECT_EQ(0o640, s.stat(REMOTE + "/f.txt").mode)
expect_code(54607, lambda: s.write_file(REMOTE + "/f.txt", b"x", {"exclusive": True}))
s.write_file(REMOTE + "/f.txt", "text", {"atomic": True})
EXPECT_EQ(b"text", s.read_file(REMOTE + "/f.txt"))
expect_code(54607, lambda: s.write_file(REMOTE + "/f.txt", b"x",
                                        {"exclusive": True, "atomic": True}))
blob = os.urandom(3 * 1024 * 1024 + 17)
s.write_file(REMOTE + "/blob", blob)
EXPECT_TRUE(blob == s.read_file(REMOTE + "/blob"))
EXPECT_EQ(b"", s.read_file("/dev/null"))

#@<> sftp: exclusive create race, two writers
results = []
def writer(n):
    s_n = mysqlsh.open_ssh_session(opts())
    try:
        s_n.write_file(REMOTE + "/lock", "owner {}".format(n).encode(),
                       {"exclusive": True})
        results.append("ok")
    except mysqlsh.Error as e:
        results.append(e.code)
    s_n.close()
for round in range(5):
    s.run(["rm", "-f", REMOTE + "/lock"])
    results = []
    threads = [threading.Thread(target=writer, args=(n,)) for n in range(2)]
    [t_.start() for t_ in threads]
    [t_.join() for t_ in threads]
    EXPECT_EQ([54607, "ok"], sorted(results, key=str))

#@<> sftp: lock renewal in place, and a takeover by rename aside
s.write_file(REMOTE + "/lock", b"AAAAAAAA")
s.write_file(REMOTE + "/lock", b"BB", {"mustExist": True, "truncate": False})
EXPECT_EQ(b"BBAAAAAA", s.read_file(REMOTE + "/lock"))
s.write_file(REMOTE + "/lock", b"CC", {"mustExist": True})
EXPECT_EQ(b"CC", s.read_file(REMOTE + "/lock"))
expect_code(54608, lambda: s.write_file(REMOTE + "/nolock", b"x", {"mustExist": True}))
EXPECT_FALSE(s.exists(REMOTE + "/nolock"))
EXPECT_THROWS(lambda: s.write_file(REMOTE + "/x", b"x", {"truncate": False}),
              "needs option 'mustExist'")

s.rename(REMOTE + "/lock", REMOTE + "/lock.aside", {"overwrite": False})
EXPECT_FALSE(s.exists(REMOTE + "/lock"))
expect_code(54608, lambda: s.write_file(REMOTE + "/lock", b"R", {"mustExist": True}))
s.link(REMOTE + "/lock.aside", REMOTE + "/lock")
expect_code(54607, lambda: s.link(REMOTE + "/lock.aside", REMOTE + "/lock"))
EXPECT_EQ(b"CC", s.read_file(REMOTE + "/lock"))

#@<> sftp: rename with and without overwrite
s.write_file(REMOTE + "/r1", b"1")
s.write_file(REMOTE + "/r2", b"2")
expect_code(54607, lambda: s.rename(REMOTE + "/r1", REMOTE + "/r2", {"overwrite": False}))
EXPECT_EQ(b"1", s.read_file(REMOTE + "/r1"))
s.rename(REMOTE + "/r1", REMOTE + "/r2")
EXPECT_EQ(b"1", s.read_file(REMOTE + "/r2"))
EXPECT_FALSE(s.exists(REMOTE + "/r1"))
expect_code(54608, lambda: s.rename(REMOTE + "/r1", REMOTE + "/r3"))

#@<> sftp: stat, exists, remove, mkdir -p, chmod, chown
st_ = s.stat(REMOTE + "/r2")
EXPECT_EQ("file", st_.type)
EXPECT_EQ(1, st_.size)
EXPECT_EQ(0, st_.uid)
EXPECT_EQ("directory", s.stat(REMOTE).type)
EXPECT_EQ(None, s.stat(REMOTE + "/none"))
s.remove(REMOTE + "/r2")
EXPECT_FALSE(s.exists(REMOTE + "/r2"))
expect_code(54608, lambda: s.remove(REMOTE + "/r2"))

s.make_directory(REMOTE + "/a/b/c", {"parents": True, "mode": 0o750})
EXPECT_EQ("directory", s.stat(REMOTE + "/a/b/c").type)
s.make_directory(REMOTE + "/a/b/c", {"parents": True})
expect_code(54607, lambda: s.make_directory(REMOTE + "/a"))
expect_code(54608, lambda: s.make_directory(REMOTE + "/x/y"))

s.chmod(REMOTE + "/f.txt", 0o604)
EXPECT_EQ(0o604, s.stat(REMOTE + "/f.txt").mode)
uid = int(s.run(["id", "-u", "testuser"]).stdout)
s.chown(REMOTE + "/f.txt", uid, uid)
EXPECT_EQ(uid, s.stat(REMOTE + "/f.txt").uid)

#@<> sftp: permission denied and not found
su = mysqlsh.open_ssh_session(dict(user_opts, password=SSH_USER.password))
expect_code(54609, lambda: su.write_file("/root/denied", b"x"))
expect_code(54609, lambda: su.read_file("/etc/shadow"))
expect_code(54608, lambda: su.read_file("/no/such/file"))
su.close()

#@<> bastion: the target through a jump host, the same path on every platform
inner = {"host": "127.0.0.1", "port": 2222, "user": "root", "keyFile": KEY,
         "acceptNewHostKey": True}
states = []
sj = mysqlsh.open_ssh_session(dict(inner, jump=opts(),
                                   onStatus=lambda st, d: states.append(st)))
EXPECT_EQ(HOST_KEY, sj.jump_host_key)
EXPECT_TRUE(sj.host_key.startswith("SHA256:"))
EXPECT_IN("bastion_connected", states)
r = sj.run(["cat"], {"stdin": data})
EXPECT_TRUE(data == r.stdout)
sj.write_file(REMOTE + "/via_jump", b"j")
EXPECT_EQ(b"j", s.read_file(REMOTE + "/via_jump"))
sj.close()

#@<> bastion: its own errors name it
e = expect_code(54603, lambda: mysqlsh.open_ssh_session(
    dict(inner, jump=opts(acceptNewHostKey=False, hostKey=bad))), "Bastion host")
expect_code(54603, lambda: mysqlsh.open_ssh_session(
    dict(inner, acceptNewHostKey=False, hostKey=bad, jump=opts())))
expect_code(54600, lambda: mysqlsh.open_ssh_session(
    dict(inner, port=1, jump=opts())), "could not reach")

#@<> extra servers: further sshd instances in the target, reached through it
# Each is set up to show one behaviour. Scripts that sshd runs must sit in a
# directory only root can write to, so they go to /usr/local/bin.
EXTRA = "/tmp/ssh_remote_extra"
BIN = "/usr/local/bin/ssh-remote-test-"
s.run(["mkdir", "-p", EXTRA])

def start_sshd(port, *config, log=False):
    cfg = "{}/sshd_{}".format(EXTRA, port)
    if not any(l.startswith("Subsystem") for l in config):
        config += ("Subsystem sftp /usr/lib/openssh/sftp-server",)
    # Put first, as the first value of an option wins; the stock config
    # keeps everything else but its sftp subsystem, which may not repeat.
    s.write_file(cfg, "".join(l + "\n" for l in config).encode())
    s.run(["sh", "-c", 'grep -v "^Subsystem" /etc/ssh/sshd_config >> "$1"',
           "sh", cfg])
    cmd = ["/usr/sbin/sshd", "-f", cfg, "-p", str(port),
           "-o", "PidFile={}/sshd_{}.pid".format(EXTRA, port)]
    if log:
        cmd += ["-E", "{}/sshd_{}.log".format(EXTRA, port)]
    r = s.run(cmd)
    EXPECT_EQ(0, r["exitCode"], r["stderr"])
    r = s.run(["bash", "-c", "for i in $(seq 50); do "
               "(exec 3<>/dev/tcp/127.0.0.1/{}) 2>/dev/null && exit 0; "
               "sleep 0.1; done; exit 1".format(port)])
    EXPECT_EQ(0, r["exitCode"], "sshd on port {} did not start".format(port))

def stop_sshd(port):
    s.run(["sh", "-c", 'kill $(cat "$1") 2>/dev/null; true', "sh",
           "{}/sshd_{}.pid".format(EXTRA, port)])

def via(port, **extra):
    o = {"host": "127.0.0.1", "port": port, "user": "root", "keyFile": KEY,
         "hostKey": HOST_KEY, "jump": opts()}
    o.update(extra)
    return o

#@<> auth: a login step the server does not answer in time is a timeout
s.write_file(BIN + "slow-keys", b"#!/bin/sh\nsleep 30\n", {"mode": 0o755})
start_sshd(2231, "AuthorizedKeysFile none",
           "AuthorizedKeysCommand {}slow-keys %u".format(BIN),
           "AuthorizedKeysCommandUser root")
start = time.time()
expect_code(54601, lambda: mysqlsh.open_ssh_session(via(2231, connectTimeout=3)),
            "Timed out logging in")
EXPECT_LT(time.time() - start, 15)
stop_sshd(2231)

#@<> auth: a key, then a password, for a server that wants both
start_sshd(2232, "AuthenticationMethods publickey,password")
s2 = mysqlsh.open_ssh_session(via(2232, password="root"))
EXPECT_EQ(b"ok\n", s2.run(["echo", "ok"])["stdout"])
s2.close()
expect_code(54602, lambda: mysqlsh.open_ssh_session(via(2232)))
stop_sshd(2232)

#@<> keepalive: sent while a call waits on a quiet command
start_sshd(2233, "LogLevel DEBUG3", log=True)
s2 = mysqlsh.open_ssh_session(via(2233, keepaliveInterval=1))
s2.run(["sleep", "5"])
s2.close()
stop_sshd(2233)
n = s.run(["grep", "-c", "Received SSH2_MSG_IGNORE",
           EXTRA + "/sshd_2233.log"])["stdout"]
EXPECT_LE(2, int(n), "keepalives received by the target")

#@<> bastion: connectTimeout covers the bastion reaching the target
# A listener whose queue is full: further connects to it hang.
listener = s.start(["perl", "-MSocket", "-e",
                    "socket(S, PF_INET, SOCK_STREAM, 0) or die;"
                    "setsockopt(S, SOL_SOCKET, SO_REUSEADDR, 1);"
                    "bind(S, sockaddr_in(2239, INADDR_LOOPBACK)) or die;"
                    "listen(S, 0) or die; $| = 1; print qq(ready\\n);"
                    "sleep 120"])
out = b""
err = b""
deadline = time.time() + 15
while b"ready" not in out and time.time() < deadline:
    o = listener.read_new(1)
    out += o["stdout"]
    err += o["stderr"]
    if not (o["stdout"] or o["stderr"] or listener.poll()["running"]):
        break
EXPECT_TRUE(b"ready" in out, "the listener did not start: {}".format(err))
fillers = [s.start(["bash", "-c", "exec 3<>/dev/tcp/127.0.0.1/2239; sleep 120"])
           for i in range(2)]
time.sleep(1)
start = time.time()
expect_code(54601, lambda: mysqlsh.open_ssh_session(
    dict(inner, port=2239, connectTimeout=2, jump=opts())), "could not reach")
EXPECT_LT(time.time() - start, 15)
for c in [listener] + fillers:
    c.cancel()

#@<> cancel: a kill helper that is slow to end is not sent another one
# In this user's shell, kill takes 8 s: longer than the 5 s a helper is
# waited for.
s.write_file(BIN + "slow-kill-sh",
             b"#!/bin/sh\n"
             b"exec /bin/bash -c 'kill() { sleep 8; command kill \"$@\"; }; '\"$2\"\n",
             {"mode": 0o755})
s.run(["sh", "-c", "useradd -m -s {}slow-kill-sh slowkill && "
       "mkdir -m 700 ~slowkill/.ssh && "
       "cp /root/.ssh/authorized_keys ~slowkill/.ssh/ && "
       "chown -R slowkill: ~slowkill/.ssh".format(BIN)])
s2 = mysqlsh.open_ssh_session(opts(user="slowkill"))
c = s2.start("sleep 300 # ssh-remote-slow-kill")
for i in range(50):
    if c.poll()["pid"]:
        break
    c.read_new(0.1)
EXPECT_TRUE(c.poll()["pid"])
canceller = threading.Thread(target=c.cancel)
start = time.time()
canceller.start()
canceller.join(15)
EXPECT_FALSE(canceller.is_alive(), "cancel() still running after 15 s")
EXPECT_TRUE(c.poll()["cancelled"])
# The one helper's kill still lands, once its 8 s are up.
time.sleep(max(0, 10 - (time.time() - start)))
EXPECT_EQ(b"", s.run("pgrep -f '[s]sh-remote-slow-kill' || true")["stdout"])
s2.close()
s.run(["sh", "-c", "pkill -KILL -u slowkill; sleep 0.5; userdel -r -f slowkill "
       "2>/dev/null; true"])

#@<> sftp: rename with overwrite on a server without posix-rename
# sftp-server with the extensions taken out of its first answer.
s.write_file(BIN + "sftp-no-extensions", br"""#!/bin/sh
/usr/lib/openssh/sftp-server | perl -e '
sub rd { my ($n) = @_; my $s = "";
  while (length($s) < $n) {
    my $r = sysread(STDIN, $s, $n - length($s), length($s)); exit 0 unless $r;
  } $s }
my $len = unpack("N", rd(4)); my $body = rd($len);
syswrite(STDOUT, pack("N", 5) . substr($body, 0, 5));
while ((my $r = sysread(STDIN, my $buf, 65536)) > 0) {
  my $o = 0;
  while ($o < $r) { my $w = syswrite(STDOUT, $buf, $r - $o, $o);
                    exit 1 unless defined $w; $o += $w; }
}'
""", {"mode": 0o755})
start_sshd(2234, "Subsystem sftp {}sftp-no-extensions".format(BIN))
s2 = mysqlsh.open_ssh_session(via(2234))
d = REMOTE + "/no_extensions"
s.make_directory(d)
s.write_file(d + "/config", b"keep")
# A missing source does not cost the target.
expect_code(54608, lambda: s2.rename(d + "/missing", d + "/config",
                                     {"overwrite": True}))
EXPECT_EQ(b"keep", s.read_file(d + "/config"))
s.write_file(d + "/new", b"new")
s2.rename(d + "/new", d + "/config", {"overwrite": True})
EXPECT_EQ(b"new", s.read_file(d + "/config"))
EXPECT_FALSE(s.exists(d + "/new"))
# Without hardlink either, a rename that must not overwrite checks first.
s.write_file(d + "/other", b"other")
expect_code(54607, lambda: s2.rename(d + "/other", d + "/config",
                                     {"overwrite": False}))
EXPECT_EQ(b"new", s.read_file(d + "/config"))
s2.rename(d + "/other", d + "/moved", {"overwrite": False})
EXPECT_EQ(b"other", s.read_file(d + "/moved"))
expect_code(54608, lambda: s2.rename(d + "/other", d + "/again",
                                     {"overwrite": False}))
expect_code(54610, lambda: s2.link(d + "/moved", d + "/linked"),
            "does not support hard links")
s2.close()
stop_sshd(2234)

#@<> sftp: a file whose mode cannot be set is not left behind
start_sshd(2235, "Subsystem sftp /usr/lib/openssh/sftp-server -P setstat,fsetstat")
s2 = mysqlsh.open_ssh_session(via(2235))
d = REMOTE + "/no_chmod"
s.make_directory(d)
small = os.path.join(TMP, "ssh_remote_small.bin")
with open(small, "wb") as f:
    f.write(b"small")
expect_code(54609, lambda: s2.upload_file(small, d + "/atomic", {"atomic": True}))
expect_code(54609, lambda: s2.upload_file(small, d + "/exclusive",
                                          {"exclusive": True}))
expect_code(54609, lambda: s2.write_file(d + "/written", b"x",
                                         {"exclusive": True}))
EXPECT_EQ(b"", s.run(["ls", "-A", d])["stdout"])
os.remove(small)
s2.close()
stop_sshd(2235)

#@<> sftp: an exclusively created file that cannot be written is removed
start_sshd(2236, "Subsystem sftp /usr/lib/openssh/sftp-server -P write")
s2 = mysqlsh.open_ssh_session(via(2236))
d = REMOTE + "/no_write"
s.make_directory(d)
expect_code(54609, lambda: s2.write_file(d + "/job.lock", b"owner",
                                         {"exclusive": True}))
EXPECT_FALSE(s.exists(d + "/job.lock"))
s2.close()
stop_sshd(2236)

#@<> sftp: a server without the sftp subsystem is an SFTP error, not a lost connection
start_sshd(2238, "Subsystem not-sftp /bin/true")
s2 = mysqlsh.open_ssh_session(via(2238))
expect_code(54610, lambda: s2.write_file(REMOTE + "/no_sftp", b"x"),
            "Check that the server has the sftp subsystem")
expect_code(54610, lambda: s2.exists(REMOTE))
EXPECT_EQ(b"ok\n", s2.run(["echo", "ok"]).stdout)
EXPECT_TRUE(s2.is_open())
s2.close()
stop_sshd(2238)

#@<> run: stdin the command does not read is waited for without spinning
start = time.process_time()
s.run(["sleep", "6"], {"stdin": b"x" * (8 << 20)})
EXPECT_LT(time.process_time() - start, 0.6, "CPU seconds used while waiting")

#@<> bastion: the bridge waits while the target holds data back
start_sshd(2237, "MaxSessions 32")
sj = mysqlsh.open_ssh_session(via(2237))
cmds = [sj.start(["sh", "-c", "cat > /dev/null"]) for i in range(16)]
# Stop the target's sshd processes for this connection: what the commands
# are sent piles up at the bastion and in the bridge.
stop = ('for p in $(pgrep -P $(cat "$1")); do kill -{} $p $(pgrep -P $p); done')
pidfile = EXTRA + "/sshd_2237.pid"
# What the same waiting calls use with nothing held back, on this machine.
waiters = [threading.Thread(target=c.wait, args=(3,)) for c in cmds]
for w in waiters:
    w.start()
time.sleep(0.5)
start = time.process_time()
time.sleep(2)
idle = time.process_time() - start
for w in waiters:
    w.join()
s.run(["sh", "-c", stop.format("STOP"), "sh", pidfile])
for c in cmds:
    c.write(b"x" * (4 << 20))
waiters = [threading.Thread(target=c.wait, args=(5,)) for c in cmds]
for w in waiters:
    w.start()
time.sleep(1.5)
start = time.process_time()
time.sleep(2)
held = time.process_time() - start
EXPECT_LT(held, 2 * idle + 0.1,
          "CPU seconds used while held back, against {} when idle".format(idle))
s.run(["sh", "-c", stop.format("CONT"), "sh", pidfile])
for w in waiters:
    w.join()
for c in cmds:
    c.close_stdin()
for c in cmds:
    EXPECT_EQ(0, c.wait(30)["exitCode"])
sj.close()
stop_sshd(2237)

#@<> extra servers: cleanup
s.run(["sh", "-c", 'for f in {0}/*.pid; do kill $(cat "$f") 2>/dev/null; done; '
       'rm -rf {0} {1}*'.format(EXTRA, BIN)])

#@<> keepalive: an idle session stays usable
s2 = mysqlsh.open_ssh_session(opts(keepaliveInterval=1))
time.sleep(3)
EXPECT_EQ(b"ok\n", s2.run(["echo", "ok"]).stdout)
s2.close()

#@<> arguments and options are checked before anything is sent
EXPECT_EQ(("root", SSH.port), (s.user, s.port))
EXPECT_EQ(None, s.jump_host_key)
EXPECT_THROWS(lambda: s.run([]), "Argument #1 must not be empty.")
EXPECT_THROWS(lambda: s.run("  "), "Argument #1 must not be empty.")
EXPECT_THROWS(lambda: s.run(["echo", 1]), "Argument #1 must hold strings only.")
EXPECT_THROWS(lambda: s.run(5), "Argument #1 must be a list of arguments or a command line.")
EXPECT_THROWS(lambda: s.run(["true"], {"timeout": -1}), "Option 'timeout' must be a positive number of seconds.")
EXPECT_THROWS(lambda: s.run(["true"], {"timeout": 86400 * 25}), "Option 'timeout' must be at most 24 days.")
EXPECT_THROWS(lambda: s.run(["true"], {"pty": 5}), "Option 'pty' must be a bool or a dictionary.")
EXPECT_THROWS(lambda: s.run(["true"], {"pty": {"cols": 0}}), "The terminal size in option 'pty' must be positive.")
EXPECT_THROWS(lambda: s.run(["true"], {"pty": {"bogus": 1}}), "bogus")
c = s.start(["true"])
EXPECT_THROWS(lambda: c.wait(-1), "The timeout must be a number of seconds, 0 or more, or None.")
c.wait()
EXPECT_THROWS(lambda: s.write_file(REMOTE + "/v", b"x", {"mode": 0o10000}), "0o7777")
EXPECT_THROWS(lambda: s.chmod(REMOTE + "/v", -1), "0o7777")
EXPECT_THROWS(lambda: s.write_file(REMOTE + "/v", b"x", {"mustExist": True, "exclusive": True}),
              "Option 'mustExist' cannot be combined with 'exclusive' or 'atomic'.")
EXPECT_FALSE(s.exists(REMOTE + "/v"))
for call in [lambda: s.stat(""), lambda: s.link("", "x"), lambda: s.chmod("", 0o600),
             lambda: s.chown("", 0, 0), lambda: s.start_upload("", "x"),
             lambda: s.start_download("x", "")]:
    EXPECT_THROWS(call, "must not be empty")
EXPECT_THROWS(lambda: s.start_upload(os.path.join(TMP, "ssh_remote_none"), REMOTE + "/x"),
              "does not exist")

EXPECT_THROWS(lambda: mysqlsh.open_ssh_session(opts(connectAttempts=0)),
              "Option 'connectAttempts' must be between 1 and 100.")
EXPECT_THROWS(lambda: mysqlsh.open_ssh_session(opts(host="[::1")), "Invalid host '[::1'.")
EXPECT_THROWS(lambda: mysqlsh.open_ssh_session(opts(host="[::1]x")), "Invalid host '[::1]x'.")
EXPECT_THROWS(lambda: mysqlsh.open_ssh_session(opts(host="[::1]:0")), "Invalid port in host '[::1]:0'.")
EXPECT_THROWS(lambda: mysqlsh.open_ssh_session(opts(host="h:99999")), "Invalid port in host 'h:99999'.")
EXPECT_THROWS(lambda: mysqlsh.open_ssh_session(opts(port=SSH.port + 1)),
              "The SSH host gives port {} and option 'port' gives {}.".format(SSH.port, SSH.port + 1))
EXPECT_THROWS(lambda: mysqlsh.open_ssh_session(opts(host="")), "Option 'host' must not be empty.")
EXPECT_THROWS(lambda: mysqlsh.open_ssh_session(dict(user_opts, passphrase="x")),
              "Options 'passphrase' and 'passphraseSecretUrl' need option 'keyFile'.")
EXPECT_THROWS(lambda: mysqlsh.open_ssh_session(opts(password=5)),
              "Option 'password' must be a string or a function returning one.")
EXPECT_THROWS(lambda: mysqlsh.open_ssh_session(opts(keyFile="/no/such/key")),
              "The key file /no/such/key does not exist.")
EXPECT_THROWS(lambda: mysqlsh.open_ssh_session(opts(acceptNewHostKey=False, hostKey="SHA256:")),
              "The expected host key of the SSH host is empty.")
EXPECT_THROWS(lambda: mysqlsh.open_ssh_session(
    dict(user_opts, password=lambda: 5)), "A secret callback must return a string or None.")

#@<> auth: no key file, no password and no ssh-agent says so
agent = os.environ.pop("SSH_AUTH_SOCK", None)
try:
    expect_code(54602, lambda: mysqlsh.open_ssh_session(user_opts),
                "no key file was given and SSH_AUTH_SOCK is not set")
finally:
    if agent is not None:
        os.environ["SSH_AUTH_SOCK"] = agent

#@<> bastion: an IPv6 target, as "[v6]:port" and as a bare address with a port
# Files in /proc have no size: look for a line instead.
if s.run("grep -q . /proc/net/if_inet6").exitCode == 0:
    sj = mysqlsh.open_ssh_session(dict(inner, host="[::1]:2222", jump=opts()))
    EXPECT_EQ(b"v6\n", sj.run(["echo", "v6"]).stdout)
    sj.close()
    sj = mysqlsh.open_ssh_session(dict(inner, host="::1", port=2222, jump=opts()))
    sj.close()
    expect_code(54600, lambda: mysqlsh.open_ssh_session(
        dict(inner, host="[::1]", port=1, jump=opts())), "[::1]:1")

#@<> pty: the terminal's size and type, and echo
r = s.run(["sh", "-c", "stty size; echo $TERM"],
          {"pty": {"term": "vt100", "cols": 132, "rows": 40}})
EXPECT_EQ(b"40 132\r\nvt100\r\n", r.stdout)
r = s.run(["head", "-n1"], {"pty": {"echo": False}, "stdin": "hello\n", "timeout": 10})
EXPECT_EQ(1, r.stdout.count(b"hello"))
r = s.run(["head", "-n1"], {"pty": {"echo": True}, "stdin": "hello\n", "timeout": 10})
EXPECT_EQ(2, r.stdout.count(b"hello"))

#@<> commands: stdin after closing it, after the end, and output that has not come yet
c = s.start(["sleep", "5"])
EXPECT_EQ({"stdout": b"", "stderr": b"", "eof": False}, dict(c.read_new(0.2)))
c.close_stdin()
EXPECT_THROWS(lambda: c.write(b"x"), "Standard input has already been closed.")
c.cancel()
c = s.start(["true"])
c.wait()
c.write(b"ignored, like writing to a closed pipe")
c.close_stdin()

#@<> close kills a command whose output nobody read yet
s3 = mysqlsh.open_ssh_session(opts())
c = s3.start(["sleep", "30 # ssh-remote-unread"])
s3.close()
EXPECT_EQ(b"", s.run("pgrep -f '[s]sh-remote-unread' || true").stdout)

#@<> sftp: other file types, a directory renamed without overwrite, and failures
EXPECT_EQ("other", s.stat("/dev/null").type)
s.make_directory(REMOTE + "/d1")
s.rename(REMOTE + "/d1", REMOTE + "/d2", {"overwrite": False})
EXPECT_EQ("directory", s.stat(REMOTE + "/d2").type)
EXPECT_FALSE(s.exists(REMOTE + "/d1"))
expect_code(54608, lambda: s.link(REMOTE + "/missing", REMOTE + "/l"))
expect_code(54608, lambda: s.chmod(REMOTE + "/missing", 0o600))
s.write_file(REMOTE + "/plain", b"x")
expect_code(54607, lambda: s.make_directory(REMOTE + "/plain/sub", {"parents": True}),
            "plain exists and is not a directory")
expect_code(54610, lambda: s.read_file(REMOTE + "/d2"))
local = os.path.join(TMP, "ssh_remote_local")
expect_code(54610, lambda: s.download_file(REMOTE + "/d2", local))
EXPECT_FALSE(os.path.exists(local))
su = mysqlsh.open_ssh_session(dict(user_opts, password=SSH_USER.password))
expect_code(54609, lambda: su.stat("/root/.ssh/none"))
expect_code(54609, lambda: su.chown(REMOTE + "/plain", 1, 1))
su.close()

#@<> transfers: local paths outside ASCII, for files and the key
# Windows takes these narrow UTF-8 paths as UTF-8 only because the shell sets
# a UTF-8 locale at startup; its ANSI code page cannot hold the names.
uni = os.path.join(TMP, "ssh_remote_\u00f1and\u00fa_\u65e5\u672c")
os.makedirs(uni, exist_ok=True)
src = os.path.join(uni, "d\u00e9j\u00e0 vu.txt")
with open(src, "wb") as f:
    f.write(b"utf8 path")
EXPECT_EQ("done", s.upload_file(src, REMOTE + "/utf8").state)
for atomic in (True, False):
    back = os.path.join(uni, "r\u00e9sum\u00e9 {}.txt".format(atomic))
    EXPECT_EQ("done", s.download_file(REMOTE + "/utf8", back, {"atomic": atomic}).state)
    with open(back, "rb") as f:
        EXPECT_EQ(b"utf8 path", f.read())
uni_key = os.path.join(uni, "cl\u00e9")
with open(KEY, "rb") as f, open(uni_key, "wb") as k:
    k.write(f.read())
os.chmod(uni_key, 0o600)
sk = mysqlsh.open_ssh_session(opts(keyFile=uni_key))
EXPECT_EQ(b"ok\n", sk.run(["echo", "ok"]).stdout)
sk.close()
for name in os.listdir(uni):
    os.remove(os.path.join(uni, name))
os.rmdir(uni)

#@<> transfers: local files that cannot be read or written
s.write_file(REMOTE + "/small", b"small")
s.download_file(REMOTE + "/small", local, {"atomic": False})
EXPECT_EQ(b"small", open(local, "rb").read())
os.remove(local)
EXPECT_THROWS(lambda: s.download_file(REMOTE + "/small", os.path.join(TMP, "no_dir", "f")),
              "Unable to write the local file")
local_dir = os.path.join(TMP, "ssh_remote_local_dir")
os.makedirs(local_dir, exist_ok=True)
EXPECT_THROWS(lambda: s.download_file(REMOTE + "/small", local_dir, {"atomic": True}),
              "Unable to move the download to " + local_dir)
EXPECT_EQ([], [f for f in os.listdir(TMP) if f.startswith(".ssh_remote_local_dir.part")])
os.rmdir(local_dir)
# chmod cannot take read access away on Windows, nor from root
if hasattr(os, "geteuid") and os.geteuid() != 0:
    unreadable = os.path.join(TMP, "ssh_remote_unreadable")
    open(unreadable, "wb").write(b"x")
    os.chmod(unreadable, 0)
    EXPECT_THROWS(lambda: s.upload_file(unreadable, REMOTE + "/u"),
                  "Unable to read the local file")
    os.remove(unreadable)

#@<> close from another thread kills what runs and ends a waiting call
s2 = mysqlsh.open_ssh_session(opts())
c = s2.start(["sleep", "30 # ssh-remote-close"])
threading.Timer(0.5, s2.close).start()
start = time.time()
try:
    st = c.wait()
    EXPECT_FALSE(st.running)
except mysqlsh.Error as e:
    EXPECT_EQ(54606, e.code)
EXPECT_LT(time.time() - start, 3)
EXPECT_EQ(b"", s.run("pgrep -f '[s]sh-remote-close' || true").stdout)

#@<> dropped connection: distinct from a non-zero exit
victim = mysqlsh.open_ssh_session(opts())
c = victim.start(["sleep", "30"])
EXPECT_EQ(None, c.wait(0.5))
# Kill the sshd processes of root's sessions, the victim's among them.
killer = mysqlsh.open_ssh_session(opts())
try:
    killer.run(["sh", "-c", "pkill -KILL -f 'sshd.*root@notty' || true"],
               {"timeout": 5})
except mysqlsh.Error as e:
    EXPECT_IN(e.code, [54604, 54606])
e = expect_code(54604, lambda: c.wait(10))
EXPECT_CONTAINS("was lost", str(e))
expect_code(54604, lambda: victim.run(["true"]))
killer.close()
victim.close()

#@<> secrets stay out of the log, even at the most verbose level
old_level = shell.options["logLevel"]
shell.options["logLevel"] = 8
s = mysqlsh.open_ssh_session(opts(keyFile=KEY_PW, passphrase="password"))
s.run(["cat"], {"stdin": b"stdin-secret-4711"})
c = s.start(["cat"])
c.write(b"write-secret-4712")
c.close_stdin()
c.wait(10)
log = open(testutil.get_shell_log_path()).read()
EXPECT_FALSE("stdin-secret-4711" in log)
EXPECT_FALSE("write-secret-4712" in log)
shell.options["logLevel"] = old_level

#@<> cleanup
s.run(["rm", "-rf", REMOTE])
s.close()
os.remove(big)
