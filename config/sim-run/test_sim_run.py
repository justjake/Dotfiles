import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import sim_run as sim


A, B, C = [letter * 8 + "-1111-2222-3333-444444444444" for letter in "ABC"]


class PoolTest(unittest.TestCase):
    def setUp(self):
        root = tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.boots = {}
        self.busy = set()
        self.calls = []
        self.now = 100
        self.path = Path(root.name) / (A + ".json")
        for mock in (
            patch.object(sim, "ROOT", Path(root.name)),
            patch.object(sim, "processes", lambda: (self.boots, self.busy)),
            patch.object(sim, "interactive", lambda: False),
            patch.object(sim, "devices", self.devices),
            patch.object(sim, "simctl", self.simctl),
            patch.object(sim.time, "monotonic", lambda: self.now),
        ):
            mock.start()
            self.addCleanup(mock.stop)

    def devices(self):
        return {uid: {"state": "Booted" if uid in self.boots else "Shutdown",
                      "isAvailable": True} for uid in (A, B, C)}

    def simctl(self, action, uid):
        self.calls.append((action, uid))
        if action == "boot":
            self.boots[uid] = "pid and start time"
        elif action == "shutdown":
            del self.boots[uid]

    def test_external_boot_counts_but_cannot_be_claimed(self):
        self.boots[B] = "external"
        self.assertTrue(sim.acquire(self.path))
        self.assertFalse(sim.acquire(sim.ROOT / (C + ".json")))
        with self.assertRaises(SystemExit):
            sim.acquire(sim.ROOT / (B + ".json"))
        self.assertEqual(self.calls, [("boot", A)])

    def test_two_slots_and_waiting_third(self):
        self.assertTrue(sim.acquire(self.path))
        self.assertTrue(sim.acquire(sim.ROOT / (B + ".json")))
        with patch.object(sim.time, "sleep", side_effect=lambda _: sim.finish(self.path, True)):
            self.assertEqual(sim.run(C, ["/usr/bin/true"], True), 0)
        self.assertEqual(set(self.boots), {B, C})
        self.assertLess(self.calls.index(("shutdown", A)), self.calls.index(("boot", C)))

    def test_unmanaged_command_starting_on_same_target(self):
        self.busy.add(A)
        self.assertFalse(sim.acquire(self.path))
        self.assertFalse(self.calls)

    def test_concurrent_boot_and_device_locks(self):
        with sim.lock("boot"):
            self.assertFalse(sim.acquire(self.path))
        with sim.lock(A):
            self.assertTrue(sim.acquire(self.path))
            self.now += 1200
            sim.sweep()
            self.assertIn(A, self.boots)
        sim.sweep()
        self.now += 600
        sim.sweep()
        self.assertNotIn(A, self.boots)

    def test_returns_command_status_and_releases_on_failure(self):
        self.assertEqual(sim.run(A, ["/bin/sh", "-c", f'test "$SIM_UDID" = {A} && exit 42'], False), 42)
        self.assertEqual(self.calls, [("boot", A), ("bootstatus", A), ("shutdown", A)])

    def test_reuse_resets_ten_minutes(self):
        sim.run(A, ["/usr/bin/true"], True)
        self.now += 500
        sim.run(A, ["/usr/bin/true"], True)
        self.now += 599
        sim.sweep()
        self.assertEqual(self.calls.count(("boot", A)), 1)
        self.assertIn(A, self.boots)
        self.now += 1
        sim.sweep()
        self.assertFalse(self.boots)

    def test_external_activity_and_frontmost_app_extend_grace(self):
        sim.run(A, ["/usr/bin/true"], True)
        for target in (A, "*"):
            self.now += 700
            self.busy = {target}
            sim.sweep()
            self.assertIn(A, self.boots)
        self.busy.clear()
        self.now += 700
        with patch.object(sim, "interactive", lambda: True):
            sim.sweep()
        sim.sweep()
        self.now += 599
        sim.sweep()
        self.assertIn(A, self.boots)

    def test_new_boot_is_never_shutdown(self):
        sim.run(A, ["/usr/bin/true"], True)
        self.boots[A] = "other pid"
        self.now += 601
        sim.sweep()
        self.assertFalse(self.path.exists())
        self.assertIn(A, self.boots)

    def test_last_second_activity(self):
        sim.run(A, ["/usr/bin/true"], True)
        self.now += 700
        with patch.object(sim, "processes", side_effect=[(self.boots, set()), (self.boots, {A})]):
            sim.sweep()
        self.assertIn(A, self.boots)


class ActivityTest(unittest.TestCase):
    def test_xcode_simctl_and_unknown_debug_target(self):
        rows = [f"launchd_sim /Users/test/Library/Developer/CoreSimulator/Devices/{A}/data/",
                f"/Applications/Xcode Beta.app/Contents/Developer/usr/bin/xcodebuild test -destination id={A}",
                f"/Library/Developer/CoreSimulator/Resources/bin/simctl io {B} recordVideo",
                f"/Users/test/Library/Developer/CoreSimulator/Devices/{C}/UITests-Runner.app/UITests-Runner"]
        for extra in ("", "/usr/bin/lldb"):
            output = "\n".join("42 Fri Dec 25 10:21:07 2026  " + r for r in rows + [extra])
            with patch.object(sim.subprocess, "check_output", return_value=output):
                boots, busy = sim.processes()
            self.assertEqual(boots, {A: "42 Fri Dec 25 10:21:07 2026"})
            self.assertEqual(busy, {A, B, C} | ({"*"} if extra else set()))
