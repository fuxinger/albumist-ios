"""A long hang whose first reading saw only iOS counts when a later one ties it to Albumist (Z798, 30.12.2026): ui_tests.py
late_hangs, place_of_ours, waited_in and what hang_report and quality_gates make of them. Checked against the five hangs of 10 s
or more that the gate had not counted in 213 Mac jobs from 14. to 30.12.2026 (fixtures/hang_gate/late-*.txt and wait-*.txt): two
were Albumist's (Z798, and Z797 two days before a night run showed it), three were the simulator's.
Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import io
import os
import re
import sys
import unittest
import unittest.mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import test_hang_gate as gates  # noqa: E402
import ui_tests  # noqa: E402

FIRST = "UIKitCore -[UIView layoutBelowIfNeeded] | QuartzCore CALayerLayoutIfNeeded"
SHADER = "shader-undo-51352477410.txt"


def real(name: str) -> str:
    with open(os.path.join(gates.FIXTURES, name), encoding="utf-8") as fixture:
        return fixture.read()


SCROLL, DATES = real("late-speed-52650679563.txt"), real("late-undo-52297111376.txt")
START_UP = real("late-slow-52650679563.txt")  # Z797 in the night, whose first reading saw our code
KEYBOARD, COMPILER, SCHEDULED = (real(f"wait-{name}.txt") for name in ("keyboard-51367907259", "shader-51720226588", "shader-52339072263"))
SCROLL_START, DATES_START = "01:58:27.6", "13:18:47.8"
XCTEST = "libsystem_kernel.dylib mach_msg2_trap + 8 | UIAccessibility -[NSObject x] + 1 | XCTAutomationSupport y + 2"


def hang(ms: int, kind: str = "system", stack: str = FIRST) -> str:
    return gates.PREFIX + f"UI_MAIN_HANG {ms} ms {kind} in [unmarked]: {stack}"


def longest(output: str) -> int:
    """The hang the job log counted as `system`: its line itself is no part of a job log, only its length is."""
    return int(re.search(r"(?m)^UI_HANG_COUNT \S+ system \d+ \(longest (\d+) ms", output)[1])


def without(text: str, *parts: str) -> str:
    return "\n".join(line for line in text.splitlines() if not any(part in line for part in parts))


def only_ios(text: str) -> str:
    """The real output as if no reading had seen our code."""
    lines = []
    for line in text.splitlines():
        head, found, stack = line.partition(" UTC: ")
        if found and "main stack after" in head:
            frames = stack.split(" | ")
            stack = " | ".join(f for f in frames if "Albumist" not in f or ui_tests.is_entry_frame(f)) or "UIKitCore x + 1"
        lines.append(head + found + stack)
    return "\n".join(lines)


class LateHangTests(unittest.TestCase):
    def report(self, lines: list[str], output: str, settings: dict | None = None) -> tuple[int, str]:
        settings = settings or gates.shipped_gate()
        report = gates.Report(lines)
        self.addCleanup(report.close)
        (new, _), text, self.summary = report.hangs("g", settings, output=output)
        red, _ = report.red("g", settings, output=output)
        self.assertEqual(red, new > 0)
        return new, text

    # MARK: The real ones

    def test_the_photo_grid_that_stood_153_seconds_is_red(self):
        new, text = self.report([hang(longest(SCROLL))], SCROLL)
        self.assertEqual(new, 1)
        self.assertRegex(text, r"(?m)^UI_HANG_LATE g 153608 ms counts as app: our code was read 15\.0 s into the stall from 01:58:27\.6 UTC; "
                               r"its first reading saw \(system\): UIKitCore -\[UIView layoutBelowIfNeeded\]")
        self.assertRegex(text, r"(?m)^UI_HANG_APP g 1x longest 153608 ms \(new, 1x 10000 ms or more\) in \[unmarked\]: "
                               r"SwiftUI .*onScrollGeometryChange.* \| Albumist\.debug\.dylib Albumist\.\(PhotoGridScrollHost in ")
        self.assertRegex(text, r"(?m)^::error title=UI g hangs::1 hang\(s\) .*\(longest 153608 ms in \[unmarked\]: SwiftUI .*onScrollGeometryChange")
        self.assertIn("UI_HANG_GATE g mode fail, counts from 10000 ms: 1 new, 0 known, 1 counted at a second look (longest app hang 153608 ms)", text)
        self.assertIn("UI_HANG_COUNT g app 1 (longest 153608 ms", text)
        self.assertIn("UI_HANG_COUNT g system 0", text)
        self.assertIn("1 counted at a second look", self.summary)

    def test_the_date_that_waited_for_the_clean_up_is_red(self):
        """Z797 on 28 December, two days before a night run read it 0.2 s into the hang too."""
        new, text = self.report([hang(longest(DATES))], DATES)
        self.assertEqual(new, 1)
        self.assertRegex(text, r"(?m)^UI_HANG_LATE g 15030 ms counts as app: our code was read 2\.0, 5\.0, 10\.0 s into the stall from 13:18:47\.8 UTC")
        self.assertRegex(text, r"(?m)^UI_HANG_APP g 1x longest 15030 ms .*: Foundation Foundation\.Date\.formatted.* \| Albumist\.debug\.dylib "
                               r"static AlbumistMap\.TripTime\.")

    def test_rounding_the_stall_start_cannot_hide_our_stack(self):
        for start, printed in ((DATES_START, "13:18:47.9"), ("23:59:59.9", "00:00:00.0"), ("13:18:60.0", "13:19:00.0")):
            with self.subTest(start=start):
                output = DATES.replace(DATES_START, start).replace("main stall 15.0 s from " + start, "main stall 15.0 s from " + printed)
                new, text = self.report([hang(longest(DATES))], output)
                self.assertEqual(new, 1)
                self.assertIn(f"our code was read 2.0, 5.0, 10.0 s into the stall from {start} UTC", text)

    def test_one_stall_cannot_excuse_another_of_the_same_length(self):
        first = only_ios(START_UP)
        for start in ("04:23:54.2", "04:23:54.3"):
            with self.subTest(start=start):
                other = without(COMPILER, "main stack after 15.0").replace("main stall 18.5 s from 04:23:54.2", "main stall 11.6 s from " + start)
                new, text = self.report([hang(11618), hang(11620)], first + "\n" + other)
                self.assertGreaterEqual(new, 1)
                self.assertIn("the main thread itself computed (cpu 75.8 %)", text)

    def test_the_waits_of_the_simulator_stay_green_and_are_said_loudly(self):
        for output, ms, seen in ((KEYBOARD, 13625, "2.0 s UIKitCore -[UIKeyboardTaskQueue _lockWhenReadyForMainThread]; 5.0 s "),
                                 (COMPILER, 18458, "2.0 s Metal's shader compiler; 5.0 s Metal's shader compiler; "),
                                 (SCHEDULED, 16493, "10.0 s Metal's shader compiler; 15.0 s Metal -[_MTLCommandBuffer waitUntilScheduled]")):
            self.assertEqual(longest(output), ms)
            new, text = self.report([hang(ms)], output)
            self.assertEqual(new, 0)
            self.assertNotIn("UI_HANG_LATE", text)
            line = next(line for line in text.splitlines() if line.startswith(f"UI_HANG_LONG g {ms} ms system, not counted: "))
            self.assertIn(seen, line)
            self.assertIn(f"::warning title=UI g hangs::a hang of {ms} ms (system) was not seen in Albumist's code and does not count", text)
            self.assertIn("0 new, 0 known, 1 long not counted (no app hang)", text)

    # MARK: The main thread itself computes

    def test_a_main_thread_that_computes_counts_without_our_code_on_it(self):
        """14 readings of the 153.6 s saw our view once: a shorter stall of this kind would show it in none."""
        output = only_ios(SCROLL).replace(f"main stall 153.6 s from {SCROLL_START}", f"main stall 12.0 s from {SCROLL_START}")
        self.assertNotIn("PhotoGridScrollHost", "".join(line for line in output.splitlines() if "main stack" in line))
        new, text = self.report([hang(12000)], output)
        self.assertEqual(new, 1)
        self.assertRegex(text, r"(?m)^UI_HANG_LATE g 12000 ms counts as app: the main thread itself computed \(cpu 100\.0 %\)")
        for cpu, count in (("50.0", 1), ("49.9", 0), ("0.0", 0)):
            self.assertEqual(self.report([hang(12000)], output.replace("running cpu 100.0 %", f"running cpu {cpu} %"))[0], count, cpu)
        # Another thread that computes says nothing: the main thread may wait for the simulator meanwhile.
        beside = output.replace("'main' qos user-interactive running cpu 100.0 %", "'main' qos user-interactive waiting cpu 0.0 %")
        beside = beside.replace("UI_STALL_THREAD 2/21 - qos utility running cpu 0.0 %", "UI_STALL_THREAD 2/21 - qos utility running cpu 100.0 %")
        self.assertIn("2/21 - qos utility running cpu 100.0 %", beside)
        self.assertEqual(self.report([hang(12000)], beside)[0], 0)

    def test_it_computes_whatever_state_mach_names(self):
        """Real: 75.8 % of a core in the state "uninterruptible" (Z797 in the night run 52650679563)."""
        self.assertIn("'main' qos user-interactive uninterruptible cpu 75.8 %: ", START_UP)
        for kind in ("system", "unknown"):
            new, text = self.report([hang(11618, kind)], only_ios(START_UP))
            self.assertEqual(new, 1, kind)
            self.assertIn("the main thread itself computed (cpu 75.8 %)", text)
        self.assertEqual(self.report([hang(11618)], only_ios(START_UP).replace("uninterruptible cpu 75.8", "state 9 cpu 75.8"))[0], 1)

    def test_a_main_thread_that_computes_for_xctest_or_in_the_compiler_does_not_count(self):
        output = only_ios(SCROLL).replace(f"main stall 153.6 s from {SCROLL_START}", f"main stall 12.0 s from {SCROLL_START}")
        compiler = next(line for line in COMPILER.splitlines() if "main stack after 5.0" in line).split(" UTC: ")[1]
        for stack in ("UIAccessibility -[NSObject x] + 1 | XCTAutomationSupport y + 2", compiler):
            head = f"UI_FACT main stack after 5.0 s of the stall from {SCROLL_START} UTC: "
            changed = "\n".join(head + stack if line.startswith(head) else line for line in output.splitlines())
            self.assertEqual(self.report([hang(12000)], changed)[0], 0)
        # What the main thread does after the reading of every thread says nothing about it: XCTest often asks at a stall's end.
        for after, count in (("15.0", 1), ("10.0", 0)):
            head = f"UI_FACT main stack after {after} s of the stall from {SCROLL_START} UTC: "
            changed = "\n".join(head + XCTEST if line.startswith(head) else line for line in only_ios(SCROLL).splitlines())
            changed = changed.replace("main stall 153.6 s", "main stall 17.0 s")
            self.assertEqual(self.report([hang(17000)], changed)[0], count, after)
        # And a hang whose first reading saw XCTest is not ours for computing: XCTest computes on the main thread itself.
        self.assertEqual(self.report([hang(12000, "test")], output)[0], 0)

    def test_the_second_reading_of_every_thread_changes_nothing(self):
        """From 150 s into a stall there is a second one (StallThreads.againAfter), with the same numbers of threads."""
        again = SCROLL.replace("UI_STALL_THREADS after 10.0 s", "UI_STALL_THREADS after 150.0 s").replace("running cpu 100.0 %", "waiting cpu 0.0 %")
        settings = gates.shipped_gate()
        settings["hangs"]["system_up_to_ms"] = 10 ** 9
        output = only_ios(SCROLL + "\n" + without(again, "main stack", "main stall"))
        new, text = self.report([hang(153608)], output, settings)
        self.assertEqual(new, 1)
        self.assertIn("the main thread itself computed (cpu 100.0 %)", text)

    # MARK: However long it waited

    def test_longer_than_any_wait_of_the_simulator_counts_whatever_it_was(self):
        self.assertEqual(gates.shipped_gate()["hangs"]["system_up_to_ms"], 30000)
        for kind in ("system", "unknown"):
            self.assertEqual(self.report([hang(30000, kind)], "")[0], 0, kind)
            new, text = self.report([hang(30001, kind)], "")
            self.assertEqual(new, 1, kind)
            self.assertIn("UI_HANG_LATE g 30001 ms counts as app: longer than 30000 ms, whatever it waited for (no later reading of it)", text)
        long = COMPILER.replace("main stall 18.5 s", "main stall 40.0 s")
        self.assertEqual(self.report([hang(40000)], long)[0], 1)

    def test_without_a_whole_number_of_ms_every_long_hang_of_ios_counts(self):
        for value in (None, 0, -1, True, "30000", 30000.0):
            settings = gates.shipped_gate()
            settings["hangs"]["system_up_to_ms"] = value
            new, text = self.report([hang(18458)], COMPILER, settings)
            self.assertEqual(new, 1, value)
            self.assertIn("system_up_to_ms", text)
            # Only asked when there is a long one: no warning in every group.
            self.assertNotIn("system_up_to_ms", self.report([hang(9949)], "", settings)[1])

    # MARK: The other kinds

    def test_a_hang_xctest_began_counts_only_for_our_own_work(self):
        whole = "\n".join(line + " | Albumist main + 12" if "main stack after" in line else line for line in DATES.splitlines())
        self.assertEqual(self.report([hang(15030, "test", "XCTAutomationSupport x")], whole)[0], 1)
        # A reading holds the 64 deepest frames: cut above the entry point, XCTest may stand below what is left (as in this real one).
        self.assertFalse(any(ui_tests.is_entry_frame(f) for f in DATES.splitlines()[0].split(" | ")))
        self.assertEqual(self.report([hang(15030, "test", "XCTAutomationSupport x")], DATES)[0], 0)
        asked = "\n".join(line + " | XCTAutomationSupport snapshot + 4" if "main stack after" in line else line for line in DATES.splitlines())
        self.assertEqual(self.report([hang(15030, "test", "XCTAutomationSupport x")], asked)[0], 0)
        self.assertEqual(self.report([hang(15030)], asked)[0], 0)
        # Its own reading of a large screen may take as long as it likes, as before.
        self.assertEqual(self.report([hang(90000, "test", "XCTAutomationSupport x")], "")[0], 0)

    def test_the_start_the_background_and_a_starved_app_are_said_but_never_count(self):
        for kind in ("start", "inactive", "starved"):
            new, text = self.report([hang(15030, kind)], DATES)
            self.assertEqual(new, 0, kind)
            self.assertIn(f"UI_HANG_LONG g 15030 ms {kind}, not counted: 2.0 s libicucore.A.dylib ", text)
            self.assertEqual(self.report([hang(90000, kind)], "")[0], 0, kind)

    # MARK: What stays as it was

    def test_shorter_hangs_of_ios_are_not_looked_at(self):
        output = DATES.replace("main stall 15.0 s", "main stall 9.9 s")
        new, text = self.report([hang(9949)], output)
        self.assertEqual(new, 0)
        self.assertNotIn("UI_HANG_L", text)
        self.assertEqual(self.report([hang(9950)], output)[0], 1)

    def test_a_hang_of_another_length_is_another_hang(self):
        for ms in (14960, 15050):  # the app's file says 15.0 for both
            self.assertIn("1 new, 0 known, 1 counted at a second look (", self.report([hang(ms)], DATES)[1], ms)
        for ms in (14900, 15100):
            new, text = self.report([hang(ms)], DATES)
            self.assertIn(f"UI_HANG_LONG g {ms} ms system, not counted: no later reading of it", text)
            self.assertIn("UI_HANG_LATE g 15000 ms counts as app: our code was read", text)  # the stall itself, without a line
            self.assertEqual(new, 1)

    def test_two_stalls_of_one_length_are_both_looked_at(self):
        other = without(DATES, "THREAD").replace(DATES_START, "13:00:00.0")
        for output in (only_ios(other) + "\n" + DATES, DATES + "\n" + only_ios(other)):
            self.assertGreaterEqual(self.report([hang(15030), hang(15010)], output)[0], 1)

    # MARK: Lost lines

    def test_a_stall_whose_own_line_was_lost_is_found_by_its_readings(self):
        """A reading's line can be cut by another program's output (1 of 134 in the nights to 30.12.2026)."""
        cut = without(DATES, "main stall")
        self.assertEqual(self.report([hang(15030)], cut)[0], 1)
        for ms, count in ((20900, 1), (21200, 0), (14600, 0)):  # the last reading came 15.0 s into it
            self.assertEqual(self.report([hang(ms)], cut)[0], count, ms)
        # Only without a stall of that length.
        text = self.report([hang(15030)], cut + "\n" + "UI_FACT main stall 15.0 s from 10:00:00.0 UTC")[1]
        self.assertIn("UI_HANG_LONG g 15030 ms system, not counted: no later reading of it", text)

    def test_a_stall_the_system_log_does_not_tell_of_is_a_hang_too(self):
        """The system log lost the line of a hang in 1 of 26 launches (Z107): then only the app's own file knows of it."""
        new, text = self.report([hang(700)], SCROLL)
        self.assertEqual(new, 1)
        self.assertRegex(text, r"(?m)^UI_HANG_LATE g 153600 ms counts as app: our code was read 15\.0 s .*its first reading saw \(unknown\): "
                               r"no line in the system log for the stall from 01:58:27\.6 UTC")
        new, text = self.report([hang(700)], COMPILER)
        self.assertEqual(new, 0)
        self.assertIn("UI_HANG_LONG g 18500 ms unknown, not counted: 2.0 s Metal's shader compiler", text)
        # One line for two stalls of one length: the other one is looked at as well.
        other = without(DATES, "THREAD").replace(DATES_START, "13:00:00.0")
        self.assertEqual(self.report([hang(15030)], DATES + "\n" + other)[0], 2)
        # A line of any kind tells of it, and a shorter stall is no matter.
        for kind in ("app", "start", "test"):
            self.assertNotIn("no line in the system log", self.report([hang(15030, kind)], DATES)[1])
        self.assertNotIn("no line in the system log", self.report([hang(700)], DATES.replace("stall 15.0 s", "stall 9.9 s"))[1])

    def test_a_build_without_a_watch_has_no_lost_lines(self):
        report = gates.Report([])
        self.addCleanup(report.close)
        self.assertEqual(report.hangs("g", gates.shipped_gate(), output=SCROLL, watch=False)[0], (0, 0))

    def test_a_hang_line_without_a_stack_is_read(self):
        for end in (" ", ""):
            self.assertEqual(self.report([gates.PREFIX + "UI_MAIN_HANG 31000 ms unknown in [unmarked]:" + end], "")[0], 1)

    def test_a_hang_without_readings_is_said(self):
        new, text = self.report([hang(15030)], without(DATES, "main stall", "main stack", "THREAD"))
        self.assertEqual(new, 0)
        self.assertIn("UI_HANG_LONG g 15030 ms system, not counted: no later reading of it; its first reading saw: UIKitCore", text)

    def test_a_thread_of_ours_beside_a_wait_is_named(self):
        """It may hold what the main thread waits for (here Z797's clean-up) or only wait for Vision: said, not counted."""
        new, text = self.report([hang(15030)], only_ios(DATES))
        self.assertEqual(new, 0)
        self.assertRegex(text, r"(?m)^UI_HANG_LONG g 15030 ms system, not counted: .*; a thread of ours beside it: - qos background running "
                               r"cpu 0\.0 %: Albumist\.debug\.dylib @nonobjc __C\.NSISO8601DateFormatter")
        for output in (KEYBOARD, COMPILER, SCHEDULED):
            self.assertNotIn("a thread of ours", self.report([hang(longest(output))], output)[1])

    def test_one_reading_of_our_code_beside_the_compiler_counts(self):
        """As for a hang whose first reading saw our code (test_hang_shader.py): one reading of ours keeps it red."""
        ours = next(line for line in DATES.splitlines() if "main stack after 5.0" in line).split(" UTC: ")[1]
        head = "UI_FACT main stack after 5.0 s of the stall from 04:23:54.2 UTC: "
        mixed = "\n".join(head + ours if line.startswith(head) else line for line in COMPILER.splitlines())
        self.assertEqual(self.report([hang(18458)], mixed)[0], 1)

    def test_the_known_list_holds_for_them_too(self):
        settings = gates.shipped_gate()
        settings["hangs"]["known"] = [{"stack": "static AlbumistMap.TripTime.", "up_to_ms": 16000, "why": "Z999"}]
        new, text = self.report([hang(15030)], DATES, settings)
        self.assertEqual(new, 0)
        self.assertIn("0 new, 1 known, 1 counted at a second look", text)

    def test_a_hang_proven_to_be_the_compilers_is_not_counted_again(self):
        """Its first reading saw our card, the four later ones the compiler (Z168): `system` before this rule and after it."""
        lines = gates.real_groups(SHADER)["undo"]
        new, text = self.report(lines, real(SHADER))
        self.assertEqual(new, 0)
        self.assertIn("UI_HANG_SHADER g 18221 ms", text)
        self.assertNotIn("UI_HANG_LATE", text)
        self.assertNotIn("UI_HANG_LONG", text)

    def test_report_mode_stays_green(self):
        settings = gates.shipped_gate()
        settings["hangs"]["mode"] = "report"
        report = gates.Report([hang(153608)])
        self.addCleanup(report.close)
        self.assertFalse(report.red("g", settings, output=SCROLL)[0])

    def test_an_error_in_the_check_never_opens_the_gate(self):
        """quality_gates turns an exception into 'not red' for the whole group."""
        for name in ("system_up_to", "place_of_ours", "is_test_frame", "what_was_read"):
            with unittest.mock.patch.object(ui_tests, name, side_effect=ValueError("broken")):
                new, text = self.report([hang(13625)], KEYBOARD)
            self.assertEqual(new, 1, name)
            self.assertIn("::warning::the later readings of the main thread could not be checked", text)
        with unittest.mock.patch.object(ui_tests, "late_hangs", side_effect=ValueError("broken")):
            new, text = self.report([hang(18458, "start")], COMPILER)
            self.assertEqual(new, 0)
            self.assertIn("UI_HANG_LONG g 18458 ms start, not counted: its later readings could not be checked", text)
            for kind in ("system", "unknown", "test"):
                self.assertEqual(self.report([hang(9950, kind)], "")[0], 1, kind)
        with unittest.mock.patch.object(ui_tests, "hangs_without_a_line", side_effect=ValueError("broken")):
            new, text = self.report([hang(longest(DATES))], DATES)
            self.assertEqual(new, 1)
            self.assertIn("::warning::the app's own list of its stalls could not be read", text)

    # MARK: The parts

    def test_our_place_is_written_as_the_hangs_own_line_writes_it(self):
        entry = "Albumist main + 12"
        place = ui_tests.place_of_ours
        self.assertEqual(place(f"Foundation a + 1 | Albumist.debug.dylib B.c() + 22 | SwiftUI d + 3 | Albumist.debug.dylib E.f + 4 | {entry}"),
                         "Foundation a | Albumist.debug.dylib B.c() | Albumist.debug.dylib E.f")
        self.assertEqual(place(f"Albumist.debug.dylib B.c() + 22 | {entry}"), "Albumist.debug.dylib B.c()")
        for stack in ("", f"UIKitCore a + 1 | {entry}", "Albumist.debug.dylib static Albumist.AlbumistApp.$main() -> () + 40",
                      "Albumist.debug.dylib Albumist.MainThreadWatch.answered() -> () + 4", "SwiftUI closure in Albumist.Card + 4",
                      f"Albumist.debug.dylib B.body + 1 | UIAccessibility x + 2 | {entry}"):
            self.assertEqual(place(stack), "", stack)
        # Our code that calls into the accessibility runtime itself stays ours (HangKind).
        self.assertTrue(place(f"UIAccessibility post + 2 | Albumist.debug.dylib B.tell() + 1 | {entry}"))
        many = " | ".join(f"Albumist.debug.dylib F{i} + 1" for i in range(9))
        self.assertEqual(place(many).count("Albumist"), 6)

    def test_xctests_images_are_those_of_the_app(self):
        """The list stands twice: HangKind.isTestFrame decides in the app, is_test_frame here."""
        with open(os.path.join(gates.ROOT, "Sources/AlbumistCore/Diagnostics/HangKind.swift"), encoding="utf-8") as f:
            source = f.read().split("static func isTestFrame", 1)[1].split("\n    }", 1)[0]
        self.assertEqual(tuple(re.findall(r'hasPrefix\("(\w+)"\)', source)), ui_tests.TEST_IMAGES)
        self.assertEqual(re.findall(r'contains\("(\w+)"\)', source), ["Accessibility"])
        for image in (*ui_tests.TEST_IMAGES, "UIAccessibility"):
            self.assertTrue(ui_tests.is_test_frame(f" {image}Core x + 1"), image)

    def test_what_a_wait_was_for_is_named_not_how_it_waits(self):
        self.assertEqual(ui_tests.waited_in("libsystem_kernel.dylib a + 1 | libdispatch.dylib b + 2 | UIKitCore c + 3"), "UIKitCore c")
        self.assertEqual(ui_tests.waited_in("libsystem_kernel.dylib a + 1"), "libsystem_kernel.dylib a")


if __name__ == "__main__":
    with contextlib.redirect_stdout(io.StringIO()):
        unittest.main()
