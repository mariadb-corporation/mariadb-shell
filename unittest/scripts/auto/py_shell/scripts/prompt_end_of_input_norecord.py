# A question that the command-line shell asks once its input has ended, from a
# stdin that is not a terminal: no more input can come, so the answer is the
# default, as Enter would give, and without one, no answer for a yes/no
# question and a cancellation for a choice. It used to ask again, forever.
#
# Child shells with an empty stdin, in subprocesses with a timeout, so that a
# regression fails here instead of stopping the run.

#@<> setup
import os
import subprocess

def ask(question, options):
    return subprocess.run(
        [os.path.join(__bin_dir, "mariadb-shell"), "--py", "-e",
         f"print('answer:', repr(shell.prompt({question!r}, {options!r})))"],
        stdin=subprocess.DEVNULL, text=True, stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT, timeout=60,
        env=dict(os.environ, MARIADB_SHELL_TERM_COLOR_MODE="nocolor"))

#@<> a yes/no question takes its default
r = ask("Go on?", {"type": "confirm", "defaultValue": "&No"})
EXPECT_EQ(0, r.returncode, r.stdout)
EXPECT_TRUE("answer: '&No'" in r.stdout, r.stdout)

#@<> a yes/no question without a default has no answer
r = ask("Go on?", {"type": "confirm"})
EXPECT_EQ(0, r.returncode, r.stdout)
EXPECT_TRUE("answer: ''" in r.stdout, r.stdout)

#@<> a choice takes its default
r = ask("Pick one", {"type": "select", "options": ["first", "second"], "defaultValue": 2})
EXPECT_EQ(0, r.returncode, r.stdout)
EXPECT_TRUE("answer: 'second'" in r.stdout, r.stdout)

#@<> a choice without a default is cancelled
r = ask("Pick one", {"type": "select", "options": ["first", "second"]})
EXPECT_NE(0, r.returncode, r.stdout)
EXPECT_TRUE("Cancelled" in r.stdout, r.stdout)
