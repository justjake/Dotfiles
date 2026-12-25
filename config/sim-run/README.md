# Shared iOS simulators

Run `/usr/bin/python3 -I install.py` here to link `~/.local/bin/sim-run`
and load the per-user macOS LaunchAgent. Keep this checkout in place.
Use `sim-run --status` to see which devices are booted.

Choose a shutdown iOS device from `xcrun simctl list devices available`.
Pass its UDID to both the wrapper and the command. For example, with
`udid` set to that device:

```sh
sim-run "$udid" xcodebuild test -scheme MyApp -destination "id=$udid" -parallel-testing-enabled NO
```

The wrapper waits until fewer than two iOS devices are up, boots that
UDID, and exports it as `SIM_UDID`. Keep the whole job in the foreground.
Use `--keep` before the UDID for intermediate commands and omit it for
the last command to shut down on exit.

The limit coordinates callers of this wrapper on one macOS account.
Direct Xcode and simctl boots count toward capacity but can exceed it.
Only devices booted by the wrapper qualify for cleanup. If an external
device occupies a slot, its owner must release it.

The LaunchAgent checks every minute. It skips locked devices and
checks the simulator process identity before shutdown. A kept or
abandoned boot gets ten idle minutes. Observed test, recording, debugger
or interactive use defers cleanup. See `~/.local/state/sim-run/cleanup.log`
for shutdowns and errors.

Run `/usr/bin/python3 -B -m unittest test_sim_run` here for isolated tests.
To stop the timer, run `launchctl bootout gui/$(id -u)/local.sim-run`.
Remove `~/Library/LaunchAgents/local.sim-run.plist` to prevent loading
at the next login.
