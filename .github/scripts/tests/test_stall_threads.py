"""Z158: the app's hang watch reads every thread once its main thread has not answered for 10 s; `ui_tests.py`
prints those lines of the pass after it (`stall_thread_lines`)."""
import contextlib
import io
import os
import sys
import tempfile
import threading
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


class EchoWhileThePassRuns(unittest.TestCase):
    """Z67 (10.12.2026): a pass whose Mac is lost never ends; what it echoed before stays in the job log."""

    def setUp(self):
        self.path = os.path.join(tempfile.mkdtemp(), "device-swiftui.txt")
        self.seen: list[str] = []
        self.echo = ui_tests.StallThreadEcho(self.path, out=self.seen.append)

    def append(self, text: str):
        with open(self.path, "a", encoding="utf-8") as log:
            log.write(text)

    def test_complete_lines_are_echoed_at_once_and_only_once(self):
        self.echo.check()  # no log yet
        self.append(PREFIX + HEAD + "\n" + PREFIX + MAIN + "\n" + PREFIX + OTHER)
        self.echo.check()
        self.assertEqual(self.seen, [HEAD, MAIN])  # the third line has no end yet
        self.append("\n" + PREFIX + "UI_FACT something else\n")
        self.echo.check()
        self.echo.check()
        self.assertEqual(self.seen, [HEAD, MAIN, OTHER])

    def test_the_last_look_takes_a_line_without_its_end_and_counts_what_is_over(self):
        self.append("".join(PREFIX + MAIN.replace("1/2", f"{n}/201") + "\n" for n in range(1, 202)))
        self.echo.check()
        self.assertEqual(len(self.seen), ui_tests.STALL_THREAD_LINES)
        self.append(PREFIX + OTHER)
        self.echo.check(last=True)
        self.assertEqual(self.seen[-1], "UI_STALL_THREAD ... 2 more in device-swiftui.txt")
        self.assertEqual(len(self.seen), ui_tests.STALL_THREAD_LINES + 1)

    def test_the_thread_echoes_until_it_is_stopped(self):
        echo = ui_tests.StallThreadEcho(self.path, interval=0.01, out=self.seen.append)
        echo.start()
        self.append(PREFIX + HEAD + "\n")
        for _ in range(500):
            if self.seen:
                break
            threading.Event().wait(0.01)
        self.assertEqual(self.seen, [HEAD])
        self.append(PREFIX + MAIN)  # the pass ends before the line does
        echo.stop()
        self.assertFalse(echo.is_alive())
        self.assertEqual(self.seen, [HEAD, MAIN])


# Mac proof 48447656250 (10.12.2026, PR #114, products of UI run 48444519357): with stall_proof the main thread waited
# 12 s for a lock that the thread 'Albumist stall proof' held while asleep. The proof's job log printed these 18 lines
# (its own timestamps taken off); the proof kept no artifact, so the pass's raw system log is rebuilt here with the
# prefix the same app (pid 13745) wrote in that pass (`UI_RUNTIME_WARNING ... F  Albumist[13745:bd77]
# [app.albumist.ios:uitest] UI_MAIN_STALL the main thread has not answered for 10.1 s ...`).
REAL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "z158", "proof-48447656250-threads.txt")
REAL_PREFIX = "2026-12-10 01:40:11.{:03d} F  Albumist[13745:bd77] [app.albumist.ios:uitest] "
# Lines of the same pass that are no thread readings: hangs under 10 s, the proof's own fact, the stall's end.
REAL_OTHERS = ["UI_MAIN_STALL 1-2 s in unmarked",
               "UI_MAIN_STALL 4.5 s from 01:39:52.9 UTC in unmarked",
               "UI_FACT stall proof: the main thread waits 12 s for the lock of 'Albumist stall proof'",
               "UI_MAIN_STALL the main thread has not answered for 10.1 s, since 01:40:01.0 UTC, in unmarked (now no marked section)",
               "UI_MAIN_STALL 12.5 s from 01:40:01.0 UTC in unmarked"]


def real_lines() -> list[str]:
    with open(REAL, encoding="utf-8") as fixture:
        return fixture.read().splitlines()


class RealMacProof(unittest.TestCase):
    def setUp(self):
        self.path = os.path.join(tempfile.mkdtemp(), "proof-swiftui.txt")

    def write(self, lines):
        with open(self.path, "w", encoding="utf-8") as log:
            log.write("Filtering the log data using \"process == 'Albumist'\"\n")
            log.write("\n".join(REAL_PREFIX.format(n) + line for n, line in enumerate(lines)) + "\n")

    def test_the_proofs_lines_come_back_whole_and_in_order(self):
        real = real_lines()
        self.write(REAL_OTHERS[:4] + real + REAL_OTHERS[4:])
        self.assertEqual(ui_tests.stall_thread_lines(self.path), real)

    def test_without_a_reading_nothing_is_printed(self):
        # The same pass without the reading: hangs under 10 s and the stall lines themselves are no thread lines.
        self.write(REAL_OTHERS)
        self.assertEqual(ui_tests.stall_thread_lines(self.path), [])

    def test_the_reading_names_the_waiting_main_thread_and_the_thread_it_waits_for(self):
        real = real_lines()
        self.assertTrue(real[0].startswith("UI_STALL_THREADS after 10.1 s of the stall from 01:40:01.0 UTC: 17 threads"))
        self.assertEqual([line.split()[1] for line in real[1:]], [f"{n}/17" for n in range(1, 18)])
        main = real[1]
        self.assertIn("'main' qos user-interactive waiting", main)
        self.assertIn("_pthread_mutex_firstfit_lock_slow", main)
        self.assertIn("MainThreadStallP", main)
        holder = [line for line in real if "'Albumist stall proof'" in line]
        self.assertEqual(len(holder), 1)
        self.assertIn("+[NSThread sleepForTimeInterval:]", holder[0])
        self.assertTrue(all(len(line) <= 1000 for line in real))

    def test_the_proofs_lines_are_no_runtime_warnings(self):
        self.write(REAL_OTHERS + real_lines())
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            ui_tests.swiftui_warnings(self.path)
        self.assertIn("UI_MAIN_STALL 12.5 s from 01:40:01.0 UTC in unmarked", out.getvalue())
        self.assertNotIn("UI_STALL_THREAD", out.getvalue())


ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))


def swift(*parts: str) -> str:
    with open(os.path.join(ROOT, *parts), encoding="utf-8") as source:
        return source.read()


def body(text: str, start: str) -> str:
    """The body of the function that begins with `start` (up to its closing brace at four spaces)."""
    return text.split(start, 1)[1].split("\n    }\n", 1)[0]


class ReadingsThroughTheRunnersFile(unittest.TestCase):
    """Z107 (UI run 48946434811, job 150543733968, 12.12.2026): a start step ran 28 s and its reading of every thread
    never came. It went to the system log only, from the queue that names hangs, and in that launch the naming of a
    hang never ended (no UI_MAIN_HANG line after its 2.7 s stall, 1 of 26 launches); the lines through the runner's file
    came. The reading goes into that file first now, its head at once from the watch thread."""

    def test_the_head_is_written_at_once_and_each_thread_before_the_system_log(self):
        threads = swift("App", "Albumist", "Platform", "MainThreadWatch+Threads.swift")
        report = body(threads, "private func reportReadings(")
        self.assertNotIn("hangNaming", report)
        head = report.index('writeLine("! " + head')
        queue = report.index("Self.threadNaming.async")
        self.assertLess(head, queue)
        inside = report[queue:]
        self.assertLess(inside.index('writeLine("! " + line'), inside.index("report(head)"))
        self.assertIn('static let threadNaming = DispatchQueue(label: "app.albumist.uitest.thread-naming"', threads)

    def test_the_watch_reads_before_it_writes_into_the_system_log(self):
        support = swift("App", "Albumist", "Platform", "UITestSupport.swift")
        watch = body(support, "private func watch() {")
        self.assertEqual(watch.count("watchStart(now:"), 1)
        self.assertLess(watch.index("watchStart(now:"), watch.index("note("))
        self.assertLess(watch.index("reportThreads(waited:"), watch.index('note("UI_MAIN_STALL the main thread has not answered'))

    def test_the_test_prints_the_readings_of_the_file(self):
        stalls = swift("App", "AlbumistUITests", "UITestStalls.swift")
        printed = body(stalls, "static func report(")
        self.assertIn('if line.hasPrefix("! ") {\n                print("UI_FACT \\(line.dropFirst(2))")', printed)
        # Before the lines of the start's steps: a reading is no step.
        self.assertLess(printed.index('line.hasPrefix("! ")'), printed.index("UITestLifecycle.fact(line)"))


if __name__ == "__main__":
    unittest.main()
