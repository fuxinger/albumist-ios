"""Z158: the Mac samples every thread of the app once its main thread has not answered for 10 s (`StallSampler`)."""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import ui_tests  # noqa: E402

# The compact style of the pass's live system log, as the fixtures of test_quality_gates.py (real lines of
# <name>-swiftui.txt), with the watch's stall line (UITestSupport.swift, MainThreadWatch.watch).
PREFIX = "2026-12-09 16:11:25.301 F  Albumist[20146:9f3c1] [app.albumist.ios:uitest] "
STALL = PREFIX + "UI_MAIN_STALL the main thread has not answered for {} s, since 16:11:15.2 UTC, in unmarked (now no marked section)"


class StallRequests(unittest.TestCase):
    def test_reads_the_process_and_the_seconds(self):
        text = "\n".join([STALL.format("10.0"), PREFIX + "UI_MAIN_STALL 12.3 s from 16:11:15.2 UTC in unmarked",
                          STALL.format("20.1").replace("20146", "20200")])
        self.assertEqual(ui_tests.stall_requests(text), [(20146, 10.0), (20200, 20.1)])

    def test_other_lines_ask_nothing(self):
        for line in [PREFIX + "UI_MAIN_HANG 3196980 ms app in [unmarked]: frames",
                     "2026-12-09 16:11:25.301 F  OtherApp[1:2] [app.albumist.ios:uitest] UI_MAIN_STALL the main thread "
                     "has not answered for 10.0 s",
                     PREFIX.replace("uitest", "other") + "UI_MAIN_STALL the main thread has not answered for 10.0 s"]:
            self.assertEqual(ui_tests.stall_requests(line), [], line)


class Sampler(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.mkdtemp()
        self.stream = os.path.join(self.folder, "device-swiftui.txt")
        with open(self.stream, "w") as stream:
            stream.write(STALL.format("10.0").replace("20146", "111") + "\n")  # an earlier pass: never sampled
        self.calls = []

    def sample(self, pid, path):
        self.calls.append((pid, os.path.basename(path)))
        return "sample"

    def append(self, *lines, end="\n"):
        with open(self.stream, "a") as stream:
            stream.write("\n".join(lines) + end)

    def test_once_at_10_s_again_150_s_later_and_for_a_new_stall(self):
        sampler = ui_tests.StallSampler(self.stream, self.folder, "device", sample=self.sample)
        sampler.check()
        self.assertEqual(self.calls, [], "lines from before the pass")
        self.append(*[STALL.format(s) for s in ("10.0", "20.0", "40.0", "80.0")])
        sampler.check()
        self.assertEqual(self.calls, [(20146, "device-stall-sample-20146-10s.txt")])
        self.append(STALL.format("160.0"))
        sampler.check()
        self.assertEqual(self.calls[-1], (20146, "device-stall-sample-20146-160s.txt"), "the same stall 150 s on")
        self.append(STALL.format("10.0"), STALL.format("10.0").replace("20146", "20300"))
        sampler.check()
        self.assertEqual(len(self.calls), 3, "at most three a pass")
        self.assertEqual([seconds for _, seconds, _, _ in sampler.taken], [10.0, 160.0, 10.0])

    def test_a_new_stall_of_the_same_app_and_a_line_cut_in_two(self):
        sampler = ui_tests.StallSampler(self.stream, self.folder, "device", sample=self.sample)
        line = STALL.format("10.0")
        self.append(line[:40], end="")
        sampler.check()
        self.assertEqual(self.calls, [], "half a line")
        self.append(line[40:])
        sampler.check()
        self.assertEqual(len(self.calls), 1)
        self.append(STALL.format("10.0"))
        sampler.check()
        self.assertEqual(len(self.calls), 2, "a later stall of the same app says 10 s again")


class SampleApp(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.mkdtemp()
        self.path = os.path.join(self.folder, "s.txt")
        self.calls = []
        self.now = 0.0

    def clock(self):
        return self.now

    def test_refused_at_once_it_tries_sudo_and_says_how_long_each_took(self):
        def run(command, timeout, quiet):
            self.calls.append(command[:2])
            self.assertEqual(timeout, ui_tests.STALL_SAMPLE_TIMEOUT)
            if command[0] == "sudo":
                self.now += 98.4
                with open(self.path, "w") as sample:
                    sample.write("Call graph:\n")
                return 0, ""
            self.now += 0.3
            return 1, "sample cannot examine process 7 because you do not have appropriate privileges"

        self.assertEqual(ui_tests.sample_app(7, self.path, run=run, clock=self.clock),
                         "sample failed after 0 s (exit 1: sample cannot examine process 7 because you do not have "
                         "appropriate privileges); sudo -n sample in 98 s")
        self.assertEqual(self.calls, [["sample", "7"], ["sudo", "-n"]])

    def test_a_slow_sample_is_not_tried_again_with_sudo(self):
        # 9.12. (mac-proof 48411928218): `sample` still symbolized at the old limit of 120 s and was stopped.
        def run(command, timeout, quiet):
            self.calls.append(command[0])
            self.now += timeout
            return 124, f"timed out after {int(timeout)} s: sample 7 2 -mayDie"

        self.assertEqual(ui_tests.sample_app(7, self.path, run=run, clock=self.clock),
                         "sample failed after 300 s (exit 124: timed out after 300 s: sample 7 2 -mayDie)")
        self.assertEqual(self.calls, ["sample"])

    def test_in_time_it_says_so(self):
        def run(command, timeout, quiet):
            self.now += 95
            with open(self.path, "w") as sample:
                sample.write("Call graph:\n")
            return 0, ""

        self.assertEqual(ui_tests.sample_app(7, self.path, run=run, clock=self.clock), "sample in 95 s")
        self.assertEqual(ui_tests.sample_app(8, os.path.join(self.folder, "none.txt"), run=lambda *a, **k: (1, "no\nrights"),
                                             clock=self.clock),
                         "sample failed after 0 s (exit 1: rights); sudo -n sample failed after 0 s (exit 1: rights)")


class SampleLines(unittest.TestCase):
    def setUp(self):
        self.path = os.path.join(tempfile.mkdtemp(), "s.txt")
        os.environ.pop("UI_STALL_SAMPLE_RAW", None)

    def tearDown(self):
        os.environ.pop("UI_STALL_SAMPLE_RAW", None)

    def test_a_sample_it_cannot_read_shows_its_call_graph_start_and_the_whole_text(self):
        with open(self.path, "w") as sample:
            sample.write("Analysis of sampling Albumist (pid 7)\n\nCall graph:\n  9 Something new\n  + 9 frame\n")
        lines = ui_tests.stall_sample_lines(7, 10.0, self.path, "sample in 95 s")
        self.assertEqual(lines[0], "UI_STALL_SAMPLE app 7 after 10 s: no thread in the sample (sample in 95 s, 81 characters): "
                                   "Call graph: / 9 Something new / + 9 frame")
        self.assertEqual(lines[1:], ["UI_STALL_SAMPLE_RAW Analysis of sampling Albumist (pid 7)", "UI_STALL_SAMPLE_RAW ",
                                     "UI_STALL_SAMPLE_RAW Call graph:", "UI_STALL_SAMPLE_RAW   9 Something new",
                                     "UI_STALL_SAMPLE_RAW   + 9 frame"])

    def test_a_readable_sample_is_printed_whole_only_when_asked(self):
        with open(self.path, "w") as sample:
            sample.write("Call graph:\n    9 Thread_1   DispatchQueue_1: com.apple.main-thread  (serial)\n"
                         "    + 9 start  (in dyld) + 1  [0x1]\n")
        self.assertFalse([line for line in ui_tests.stall_sample_lines(7, 10.0, self.path, "x") if "_RAW" in line])
        os.environ["UI_STALL_SAMPLE_RAW"] = "1"
        self.assertEqual(len([line for line in ui_tests.stall_sample_lines(7, 10.0, self.path, "x") if "_RAW" in line]), 3)


if __name__ == "__main__":
    unittest.main()
