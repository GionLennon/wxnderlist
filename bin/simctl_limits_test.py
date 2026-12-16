#!/usr/bin/env python3
"""bin/simctl_limits.py, and the scripts that use it, against a stand-in xcrun that never
answers one command: each must stop at once, saying which. No simulator, no server; seconds."""
import os, plistlib, subprocess, sys, tempfile, time, unittest

sys.dont_write_bytecode = True
BIN = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, BIN)
from simctl_limits import settle_notifications

# Answers as simctl does for one simulator, shut down; HANGS names the command that never answers.
XCRUN = """#!/bin/sh
shift
echo "$*" >> "$CALLS"
[ "$1" = "$HANGS" ] && exec sleep 60
case "$*" in
  "list devices booted") ;;
  listapps*) echo '<plist version="1.0"><dict/></plist>' ;;
  *--json) echo '{"devices": {"iOS-27-2": [{"name": "Wx Test iPhone", "udid": "11111111-2222-3333-4444-555555555555"}]}}' ;;
  list*) echo "    Wx Test iPhone (11111111-2222-3333-4444-555555555555) (Shutdown)" ;;
esac
exit 0
"""


class Hanging(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        d = self.dir.name
        with open(f"{d}/xcrun", "w") as f:
            f.write(XCRUN)
        os.chmod(f"{d}/xcrun", 0o755)
        os.mkdir(f"{d}/app")
        with open(f"{d}/app/Info.plist", "wb") as f:
            plistlib.dump({"CFBundleIdentifier": "com.example.wx", "WXAppGroup": "group.com.example.wx"}, f)
        self.env = {**os.environ, "PATH": f"{d}:{os.environ['PATH']}", "CALLS": f"{d}/calls", "WX_SIMCTL_LIMIT": "4",
                    # No lock on the real simulator, no test server: nothing real is touched.
                    "WX_SIMULATOR_LOCKED": "1", "WX_SERVER_URL": "http://localhost:1", "WX_DEV_DB": "none",
                    "WX_TEST_SERVER_HOME": f"{d}/server", "WX_IOS_APP": f"{d}/app"}
        self.env.pop("WX_IOS_SIM", None)

    def stops(self, hangs, *command):
        start = time.time()
        r = subprocess.run(command, env={**self.env, "HANGS": hangs}, capture_output=True, text=True, timeout=30)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn(f"✗ the simulator: simctl {hangs}", r.stderr)
        self.assertIn("didn't answer within 4s", r.stderr)
        self.assertLess(time.time() - start, 15)

    def test_any_command(self):
        self.stops("io", f"{BIN}/simctl_limits.py", "io", "x", "screenshot", "y.png")

    def test_an_answer_comes_through(self):
        r = subprocess.run([f"{BIN}/simctl_limits.py", "list", "devices"], env={**self.env, "HANGS": ""}, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0)
        self.assertIn("Wx Test iPhone (", r.stdout)

    def test_booted_says_its_udid(self):
        r = subprocess.run([f"{BIN}/simctl_limits.py", "booted", "Wx Test iPhone"], env={**self.env, "HANGS": ""}, capture_output=True, text=True)
        self.assertEqual((r.returncode, r.stdout.strip()), (0, "11111111-2222-3333-4444-555555555555"))

    def test_ios_check(self):
        for hangs in ["list", "boot", "bootstatus", "listapps", "install"]:
            with self.subTest(hangs):
                self.stops(hangs, f"{BIN}/ios-check", "sign_in_and_inbox")

    def test_ios_touch(self):
        for hangs in ["list", "boot", "bootstatus", "listapps"]:
            with self.subTest(hangs):
                self.stops(hangs, f"{BIN}/ios-touch", "TouchTests/none")


class Notifications(unittest.TestCase):
    def settle(self, *answers):
        answers, did = list(answers), []
        def ask():
            did.append("ask")
            return answers.pop(0)
        return settle_notifications(lambda: did.append("install"), ask), did

    def test_taken(self):
        self.assertEqual(self.settle(True), (True, ["ask"]))

    def test_refused_installs_again_once(self):
        self.assertEqual(self.settle(False, True), (True, ["ask", "install", "ask"]))
        self.assertEqual(self.settle(False, False), (False, ["ask", "install", "ask"]))

    def test_no_answer(self):
        self.assertEqual(self.settle(None), (None, ["ask"]))


if __name__ == "__main__":
    unittest.main()
