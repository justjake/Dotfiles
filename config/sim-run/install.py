"""Install the per-user command and once-a-minute cleanup job on macOS."""

import os
from pathlib import Path
import plistlib
import subprocess

home = Path.home()
source = Path(__file__).resolve().with_name("sim_run.py")
command = home / ".local/bin/sim-run"
label = "local.sim-run"
domain = f"gui/{os.getuid()}"
plist = home / "Library/LaunchAgents" / (label + ".plist")
state = home / ".local/state/sim-run"

command.parent.mkdir(parents=True, exist_ok=True)
state.mkdir(parents=True, exist_ok=True, mode=0o700)
plist.parent.mkdir(parents=True, exist_ok=True)
if command.resolve() != source:
    command.symlink_to(source)

job = {
    "Label": label,
    "ProgramArguments": [str(command), "--sweep"],
    "RunAtLoad": True,
    "StartInterval": 60,
    "ProcessType": "Background",
    "StandardErrorPath": str(state / "cleanup.log"),
}
if plist.exists() and plistlib.loads(plist.read_bytes()).get("ProgramArguments") != job["ProgramArguments"]:
    raise SystemExit(f"Another job owns {plist}")
plist.write_bytes(plistlib.dumps(job))
service = domain + "/" + label
if subprocess.run(["launchctl", "print", service], capture_output=True).returncode == 0:
    subprocess.run(["launchctl", "bootout", service], check=True)
subprocess.run(["launchctl", "bootstrap", domain, str(plist)], check=True)
