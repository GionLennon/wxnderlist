#!/usr/bin/env python3
"""simctl with a time limit: a simulator (or Xcode's simulator service) that doesn't
answer stops a check with a message saying what didn't, instead of holding it for hours.

    bin/simctl_limits.py list devices available    # any simctl command
    bin/simctl_limits.py booted "Wx Test iPhone"   # boots it if it isn't; once it's up, its UDID

bin/ios-check and bin/drop-stale-apps import it; bin/test-server and bin/ios-touch run it.
WX_SIMCTL_LIMIT (seconds) overrides every limit. Tests: bin/simctl_limits_test.py.
"""
import json, os, signal, subprocess, sys

# Seconds, generous for a busy Mac: these normally take one or two. bootstatus waits for the whole
# boot, which after an Xcode update first moves the simulator's data to the new iOS (minutes).
LIMITS = {"bootstatus": 600, "install": 300}
LIMIT = 120


def simctl(*args, env=None, limit=None):
    """Runs `xcrun simctl <args>` and returns it done (returncode, stdout, stderr: failing is the
    caller's to judge). Not answering within its limit ends the program, saying which command."""
    limit = float(os.environ.get("WX_SIMCTL_LIMIT") or limit or LIMITS.get(args[0], LIMIT))
    # Its own process group, so what it started goes too.
    p = subprocess.Popen(["xcrun", "simctl", *args], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                         env={**os.environ, **(env or {})}, start_new_session=True)
    try:
        out, err = p.communicate(timeout=limit)
    except subprocess.TimeoutExpired:
        os.killpg(p.pid, signal.SIGKILL)
        stop(f"simctl {' '.join(args)} didn't answer within {limit:g}s")
    return subprocess.CompletedProcess(p.args, p.returncode, out, err)


def stop(problem):
    # "✗ ": bin/full-run lists it as the step's failure.
    raise SystemExit(f"✗ the simulator: {problem}")


def boot(simulator):
    """Boots the simulator (a name or UDID) unless it's booted, and waits until it's up."""
    simctl("boot", simulator)  # fails when it's booted already
    up = simctl("bootstatus", simulator, "-b")
    if up.returncode != 0:
        stop(f"{simulator} didn't boot: {(up.stderr or up.stdout).strip()}")


def udid(simulator):
    """The simulator's UDID, by its name (or its UDID itself)."""
    for devices in json.loads(simctl("list", "devices", "available", "--json").stdout or "{}").get("devices", {}).values():
        for d in devices:
            if simulator in (d["name"], d["udid"]):
                return d["udid"]
    stop(f"there's no {simulator}")


def settle_notifications(install, ask):
    """Whether iOS's notification service takes a notification from the app. `install()` puts the
    app on the simulator afresh; `ask()` launches it and says what the service answered: True (it
    took one), False (it refused), None (no answer in time).

    After a boot the service can be stuck for 10 minutes or more while everything else runs
    (SpringBoard waits on iOS's scheduler, dasd, which waits on itself; restarting dasd doesn't
    help). An app installed meanwhile is one it never heard of: it refuses the app's
    notifications until it's installed again."""
    answer = ask()
    if answer is False:
        install()
        answer = ask()
    return answer


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__.strip())
    if sys.argv[1] == "booted":
        boot(sys.argv[2])
        print(udid(sys.argv[2]))
    else:
        done = simctl(*sys.argv[1:])
        sys.stdout.write(done.stdout)
        sys.stderr.write(done.stderr)
        sys.exit(done.returncode)
