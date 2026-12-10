"""Z158: the app's hang watch reads every thread once its main thread has not answered for 10 s; `ui_tests.py`
prints those lines of the pass after it (`stall_thread_lines`)."""
import contextlib
import io
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import ui_tests  # noqa: E402

# The compact style of the pass's live system log (<name>-swiftui.txt), as the fixtures of test_quality_gates.py,
# with the lines of MainThreadWatch.reportThreads (StallThreads.head and StallThreads.line).
PREFIX = "2026-12-10 00:25:04.701 F  Albumist[10273:9441] [app.albumist.ios:uitest] "
HEAD = "UI_STALL_THREADS after 10.0 s of the stall from 00:24:54.7 UTC: 2 threads besides the watch"
MAIN = ("UI_STALL_THREAD 1/2 'main' qos user-interactive waiting cpu 0.0 %: libsystem_kernel.dylib __psynch_mutexwait"
        " | libsystem_pthread.dylib _pthread_mutex_firstfit_lock_slow | …"
        " | Albumist.debug.dylib static Albumist.MainThreadStallProbe.(stall in _547E1DD4C18617A8FC6BC8963AB71CCF)()")
OTHER = ("UI_STALL_THREAD 2/2 'Albumist stall proof' qos default waiting cpu 0.0 %: libsystem_kernel.dylib __semwait_signal"
         " | Foundation +[NSThread sleepForTimeInterval:]")


class StallThreadLines(unittest.TestCase):
    def setUp(self):
        self.path = os.path.join(tempfile.mkdtemp(), "proof-swiftui.txt")

    def write(self, *lines, mode="w"):
        with open(self.path, mode, encoding="utf-8") as log:
            log.write("\n".join(lines) + "\n")

    def test_the_pass_gets_the_apps_thread_lines_in_their_order(self):
        self.write("Filtering the log data using \"process == 'Albumist'\"",
                   PREFIX + "UI_MAIN_STALL the main thread has not answered for 10.0 s, since 00:24:54.7 UTC, in unmarked",
                   PREFIX + HEAD, PREFIX + MAIN, PREFIX + OTHER)
        self.assertEqual(ui_tests.stall_thread_lines(self.path), [HEAD, MAIN, OTHER])

    def test_only_this_pass_and_only_the_apps_own_category(self):
        self.write(PREFIX + HEAD)  # an earlier pass of the same group
        offset = os.path.getsize(self.path)
        self.write(PREFIX.replace("uitest", "other") + MAIN,
                   "2026-12-10 00:25:04.701 F  OtherApp[1:2] [com.example:x] " + OTHER,
                   PREFIX + MAIN, mode="a")
        self.assertEqual(ui_tests.stall_thread_lines(self.path, offset), [MAIN])
        self.assertEqual(ui_tests.stall_thread_lines(self.path + ".missing"), [])

    def test_at_most_three_readings_of_a_few_dozen_threads(self):
        self.write(*[PREFIX + MAIN.replace("1/2", f"{n}/250") for n in range(1, 251)])
        lines = ui_tests.stall_thread_lines(self.path)
        self.assertEqual(len(lines), ui_tests.STALL_THREAD_LINES + 1)
        self.assertEqual(lines[-1], "UI_STALL_THREAD ... 50 more in proof-swiftui.txt")

    def test_the_lines_are_no_runtime_warnings(self):
        # 40 warnings at most are printed, the most frequent first: lines that come once would be cut off there.
        self.write(PREFIX + HEAD, PREFIX + MAIN, PREFIX + "UI_FACT something else")
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            ui_tests.swiftui_warnings(self.path)
        self.assertIn("UI_FACT something else", out.getvalue())
        self.assertNotIn("UI_STALL_THREAD", out.getvalue())


if __name__ == "__main__":
    unittest.main()
