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
    def test_without_rights_it_tries_sudo_and_says_why_not(self):
        folder = tempfile.mkdtemp()
        path = os.path.join(folder, "s.txt")
        calls = []

        def run(command, timeout, quiet):
            calls.append(command[:2])
            if command[0] == "sudo":
                with open(path, "w") as sample:
                    sample.write("Call graph:\n")
                return 0, ""
            return 1, "sample cannot examine process 7 because you do not have appropriate privileges"

        self.assertEqual(ui_tests.sample_app(7, path, run=run), "sudo -n sample")
        self.assertEqual(calls, [["sample", "7"], ["sudo", "-n"]])
        self.assertTrue(ui_tests.sample_app(8, os.path.join(folder, "none.txt"),
                                            run=lambda *a, **k: (1, "no\nprivileges")).startswith("failed (exit 1: privileges"))


if __name__ == "__main__":
    unittest.main()
