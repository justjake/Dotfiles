#!/usr/bin/python3 -I
"""Run a foreground command on a shared pool of at most two iOS simulators."""

import argparse
import contextlib
import fcntl
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
from uuid import UUID

ROOT = Path.home() / ".local/state/sim-run"
LIMIT = 2
IDLE = 600
UDID = r"[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}"


def simctl(*args):
    return subprocess.check_output(
        ["/usr/bin/xcrun", "simctl", *args], text=True, timeout=180
    )


def devices():
    inventory = json.loads(simctl("list", "devices", "-j"))["devices"]
    return {d["udid"]: d for runtime, group in inventory.items()
            if ".iOS-" in runtime for d in group}


def processes():
    # Capture the launchd_sim instance so a manual reboot invalidates ownership.
    rows = subprocess.check_output(
        ["/bin/ps", "-axww", "-o", "pid=,lstart=,command="], text=True,
        errors="replace", timeout=15, env={**os.environ, "LC_ALL": "C"}
    )
    boots, busy = {}, set()
    for row in rows.splitlines():
        fields = row.split(None, 6)
        if len(fields) < 7:
            continue
        cmd = fields[6]
        if cmd.startswith("launchd_sim "):
            match = re.search(r"/Devices/(" + UDID + r")/", cmd)
            if match:
                boots[match[1].upper()] = " ".join(fields[:6])
        elif re.match(r"^(?:/.*?/(?:MacOS|bin|usr/libexec)/)?"
                      r"(?:xcodebuild|simctl|xctest|lldb|debugserver|Simulator)(?: |$)", cmd) or (
            "/Devices/" in cmd and "-Runner.app/" in cmd
        ):
            targets = re.findall(UDID, cmd.upper())
            busy.update(targets or ["*"])
    return boots, busy


def interactive():
    bundle = subprocess.check_output([
        "/usr/bin/osascript", "-l", "JavaScript", "-e",
        'ObjC.import("AppKit"); $.NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier.js'
    ], text=True, timeout=10).strip().lower()
    return bundle in ("", "undefined", "com.apple.dt.devices", "com.apple.iphonesimulator",
                      "com.apple.dt.xcode")


@contextlib.contextmanager
def lock(name):
    with (ROOT / (name + ".lock")).open("a") as file:
        try:
            fcntl.flock(file, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            yield None
        else:
            yield file


def record(path, boot, since=None):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps({"boot": boot, "since": since}))
    tmp.replace(path)


def owned(path, boots, *, prune=True):
    if not path.exists():
        return None
    lease = json.loads(path.read_text())
    if lease["boot"] != boots.get(path.stem):
        if prune:
            path.unlink()
        return None
    return lease


def finish(path, immediate=False):
    boots, busy = processes()
    lease = owned(path, boots)
    if not lease:
        return
    uid = path.stem
    now = time.monotonic()
    if "*" in busy or uid in busy or interactive():
        record(path, lease["boot"])
        return
    since = lease["since"]
    if not immediate and (since is None or since > now):
        # The wrapper died. Start a fresh grace period after the lock cleared.
        record(path, lease["boot"], now)
        return
    if immediate or now - since >= IDLE:
        boots, busy = processes()
        if owned(path, boots):
            if "*" in busy or uid in busy:
                record(path, lease["boot"])
                return
            simctl("shutdown", uid)
            path.unlink()
            print("sim-run shut down", uid, file=sys.stderr)


def sweep():
    for path in ROOT.glob("*.json"):
        if re.fullmatch(UDID, path.stem):
            with lock(path.stem) as device:
                if device:
                    finish(path)


def acquire(path):
    uid = path.stem
    with lock("boot") as gate:
        if not gate:
            return False
        current = devices()
        if uid not in current or not current[uid]["isAvailable"]:
            sys.exit("Choose an available iOS simulator UDID with xcrun simctl list devices.")
        boots, busy = processes()
        lease = owned(path, boots)
        if current[uid]["state"] == "Shutdown" and uid not in boots:
            if uid in busy or sum(d["state"] != "Shutdown" for d in current.values()) >= LIMIT:
                return False
            simctl("boot", uid)
            for _ in range(30):
                boots, _ = processes()
                if uid in boots:
                    break
                time.sleep(1)
            else:
                sys.exit(f"Cannot verify boot of {uid}. Check simctl before retrying.")
        elif not lease:
            sys.exit(f"{uid} is already in use outside sim-run. Choose a shutdown device.")
        elif "*" in busy or uid in busy or current[uid]["state"] != "Booted":
            return False
        record(path, boots[uid])
        return True


def run(uid, command, keep):
    path = ROOT / (uid + ".json")
    waiting = False
    while True:
        with lock(uid) as device:
            if device and acquire(path):
                try:
                    simctl("bootstatus", uid)
                    # A child that outlives this wrapper keeps its device lock.
                    result = subprocess.run(command, env={**os.environ, "SIM_UDID": uid},
                                            pass_fds=(device.fileno(),))
                    return result.returncode if result.returncode >= 0 else 128 - result.returncode
                finally:
                    if keep:
                        lease = json.loads(path.read_text())
                        record(path, lease["boot"], time.monotonic())
                    else:
                        finish(path, immediate=True)
        if not waiting:
            print("sim-run waiting for a free simulator slot", file=sys.stderr)
            waiting = True
        time.sleep(10)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--keep", action="store_true", help="keep warm for 10 idle minutes")
    modes.add_argument("--sweep", action="store_true", help="collect abandoned and idle boots")
    modes.add_argument("--status", action="store_true", help="show active iOS devices")
    parser.add_argument("udid", nargs="?", type=UUID)
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    ROOT.mkdir(mode=0o700, parents=True, exist_ok=True)
    if args.sweep:
        sweep()
    elif args.status:
        boots, _ = processes()
        for uid, d in devices().items():
            if d["state"] != "Shutdown":
                path = ROOT / (uid + ".json")
                with lock(uid) as device:
                    state = "in use"
                    if device:
                        state = "managed" if owned(path, boots, prune=False) else "external"
                print(uid, d["name"], d["state"], state)
    elif args.udid and args.command:
        return run(str(args.udid).upper(), args.command, args.keep)
    else:
        parser.error("expected [--keep] UDID COMMAND [ARGS...]")


if __name__ == "__main__":
    sys.exit(main())
