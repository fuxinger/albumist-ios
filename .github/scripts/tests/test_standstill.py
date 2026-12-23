"""standstill.py: what the app does while XCTest waits for it (A176)."""
import os
import sys
import tempfile
import time
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import standstill  # noqa: E402

SAMPLE = """Analysis of sampling Albumist (pid 5) every 5 milliseconds
Call graph:
    100 Thread_11   DispatchQueue_1: com.apple.main-thread  (serial)
    + 100 start  (in dyld) + 1  [0x1]
    +   90 -[UIApplication _run]  (in UIKitCore) + 8  [0x2]
    +   ! 85 mach_msg2_trap  (in libsystem_kernel.dylib) + 8  [0x3]
    +   3 rare  (in Albumist) + 8  [0x4]
    100 Thread_12
    + 100 other  (in Albumist) + 8  [0x5]

Total number in stack
"""


class StandstillTests(unittest.TestCase):
    def watch(self, text, quiet=0.05, seconds=0.4, **more):
        lines = []
        with tempfile.NamedTemporaryFile("w", delete=False) as log:
            log.write(text)
        self.addCleanup(os.unlink, log.name)
        thread = standstill.Standstill(log.name, out=lines.append, quiet=quiet, every=0.02, **more)
        thread.start()
        time.sleep(seconds)
        thread.stop()
        return lines

    def test_the_main_thread_without_rare_frames_addresses_and_other_threads(self):
        self.assertEqual(standstill.main_thread(SAMPLE), ["100/100 start [dyld]", "90/100 -[UIApplication _run] [UIKitCore]",
                                                          "85/100 mach_msg2_trap [libsystem_kernel.dylib]"])

    def test_the_layers_and_an_error_are_kept_and_lldbs_own_lines_are_not(self):
        text = "(lldb) process attach\nANIMATED <CALayer> | opacity | V\nLAYERS SEEN\nerror: x\n"
        self.assertEqual(len(standstill.layers(text)), 3)

    def test_the_newest_process_of_the_app_on_the_simulator(self):
        text = "  11 /x/CoreSimulator/Devices/A/Albumist.app/Albumist\n  12 /usr/bin/log\n  13 /y/CoreSimulator/Devices/A/Albumist.app/Albumist\n"
        self.assertEqual(standstill.app_pid(text), "13")
        self.assertIsNone(standstill.app_pid("1 /sbin/launchd\n"))

    def test_one_look_per_standstill_of_a_running_test(self):
        lines = self.watch("Test Case '-[AlbumistUITests.A test1]' started.\n    t = 3.0s Tap\n", look_at=lambda: ["seen"])
        self.assertEqual(len(lines), 2, lines)
        self.assertIn("in A test1, last line: t = 3.0s Tap", lines[0])

    def test_no_look_before_a_test_after_it_or_while_the_log_goes_on(self):
        self.assertEqual(self.watch("building\n", look_at=lambda: ["seen"]), [])
        self.assertEqual(self.watch("Test Case '-[A.A t]' started.\nTest Case '-[A.A t]' passed (1 seconds).\n", look_at=lambda: ["seen"]), [])
        self.assertEqual(self.watch("Test Case '-[A.A t]' started.\n", quiet=60, look_at=lambda: ["seen"]), [])

    def test_a_look_that_fails_is_said_and_stops_nothing(self):
        lines = self.watch("Test Case '-[A.A t]' started.\n", look_at=lambda: 1 / 0)
        self.assertIn("UI_STANDSTILL failed: ZeroDivisionError", lines[-1])

    def test_the_expression_is_one_line_with_every_statement_ended(self):
        body = " ".join(line.strip() for line in standstill.LAYERS.strip().splitlines())
        self.assertNotIn("\n", body)
        self.assertNotIn("//", body)
        self.assertEqual(body.count("{"), body.count("}"))
        self.assertEqual(body.count("["), body.count("]"))
        self.assertEqual(body.count("("), body.count(")"))


if __name__ == "__main__":
    unittest.main()
