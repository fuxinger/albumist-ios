"""A hang whose later readings all stood in Metal's shader compiler is no hang of Albumist's code (Z168, 23.12.2026):
ui_tests.py shader_waits, in_shader_compiler and what hang_report and quality_gates make of them. Checked against the real
lines of full UI run 51352477410 (fixtures/hang_gate/shader-undo-51352477410.txt) and against what must stay red.
Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import contextlib
import inspect
import io
import os
import re
import sys
import unittest
import unittest.mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import test_hang_gate as gates  # noqa: E402
import ui_tests  # noqa: E402

NAME = "shader-undo-51352477410.txt"
START = "15:12:37.5"
with open(os.path.join(gates.FIXTURES, NAME), encoding="utf-8") as fixture:
    REAL = fixture.read()
WAITS = f"s of the stall from {START} UTC"
OWN_STACK = next(line for line in REAL.splitlines() if "main stack after 2.0 s of the stall from 15:12:19.5" in line).split(" UTC: ")[1]
SHADER_STACK = next(line for line in REAL.splitlines() if f"main stack after 5.0 {WAITS}" in line).split(" UTC: ")[1]
HEAD = f"UI_FACT UI_STALL_THREADS after 10.0 {WAITS}: 10 threads besides the watch"
THREADS = [HEAD, *(line for line in REAL.splitlines() if line.startswith("UI_FACT UI_STALL_THREAD "))]
# A thread of ours that makes a pipeline off the main thread, in the form of StallThreads.line: what the main thread would wait for.
OURS = ("UI_FACT UI_STALL_THREAD 2/10 - qos user-initiated waiting cpu 0.0 %: libsystem_kernel.dylib mach_msg2_trap | libxpc.dylib "
        "xpc_connection_send_message_with_reply_sync | Metal _ZN24MTLXPCCompilerConnection20checkConnectionAliveEv | … | "
        "Albumist.debug.dylib static Albumist.EarthRenderer.pipeline(Albumist.EarthDevice)")
CARD = "SwiftUICore static SwiftUI.Layout._makeLayoutView | Albumist.debug.dylib Albumist.CardTextLayout"


def without(text: str, *parts: str) -> str:
    return "\n".join(line for line in text.splitlines() if not any(part in line for part in parts))


def with_reading(after: str, stack: str) -> str:
    """The real output with another stack in the reading at `after` s of the long stall."""
    head = f"UI_FACT main stack after {after} {WAITS}: "
    assert head in REAL
    return "\n".join(head + stack if line.startswith(head) else line for line in REAL.splitlines())


def with_thread(line: str) -> str:
    """The real output with another second thread in the reading of every thread."""
    old = next(entry for entry in THREADS if entry.startswith("UI_FACT UI_STALL_THREAD 2/10 "))
    return REAL.replace(old, line)


def wait(length: float, *after: float) -> str:
    """A stall of `length` s with a reading in the compiler at each of `after` s and the real one of every thread."""
    stacks = [f"UI_FACT main stack after {t:.1f} {WAITS}: {SHADER_STACK}" for t in after]
    return "\n".join([*stacks, *THREADS, f"UI_FACT main stall {length:.1f} s from {START} UTC"])


class ShaderCompilerTests(unittest.TestCase):
    def report(self, lines: list[str], output: str, settings: dict | None = None):
        report = gates.Report(lines)
        self.addCleanup(report.close)
        (new, _), text, self.summary = report.hangs("undo", settings or gates.shipped_gate(), output=output)
        red, _ = report.red("undo", settings or gates.shipped_gate(), output=output)
        self.assertEqual(red, new > 0)
        return new, text

    def real(self, output: str) -> tuple[int, str]:
        return self.report(gates.real_groups(NAME)["undo"], output)

    def hang(self, ms: int) -> str:
        return gates.PREFIX + f"UI_MAIN_HANG {ms} ms app in [unmarked]: {CARD}"

    # MARK: The real run

    def test_the_real_wait_is_no_hang_of_ours_and_said_loudly(self):
        new, text = self.real(REAL)
        self.assertEqual(new, 0)
        self.assertRegex(text, r"(?m)^UI_HANG_SHADER undo 18221 ms counts as system: .*read 2\.0, 5\.0, 10\.0, 15\.0 s into the stall "
                               r"from 15:12:37\.5 UTC, 10 threads read; its first reading saw: SwiftUICore .*CardTextLayout")
        self.assertRegex(text, r"(?m)^::warning title=UI undo hangs::a hang of 18221 ms was not Albumist's code")
        self.assertRegex(text, r"(?m)^UI_HANG_COUNT undo app 15 \(longest 1144 ms")
        self.assertRegex(text, r"(?m)^UI_HANG_COUNT undo system 1 \(longest 18221 ms")
        self.assertIn("UI_HANG_GATE undo mode fail, counts from 10000 ms: 0 new, 0 known, 1 in Metal's shader compiler (longest app "
                      "hang 1144 ms)", text)
        self.assertIn("starved 0, system 1, unknown 0, 1 in Metal's shader compiler\n", self.summary)

    def test_only_unique_rounded_starts_can_prove_a_shader_wait(self):
        def shifted(text, start):
            return text.replace("main stall 18.2 s from " + START, "main stall 18.2 s from " + start)

        later = "15:12:37.6"
        other = f"\nUI_FACT main stack after 2.0 s of the stall from 15:12:37.7 UTC: {OWN_STACK}"
        self.assertEqual(self.real(shifted(REAL, later) + other)[0], 1)
        self.assertEqual(self.real(shifted(REAL, later) + f"\nUI_FACT main stall 7.0 s from {START} UTC")[0], 1)
        self.assertEqual(self.real(shifted(REAL, "15:12:37.7"))[0], 1)
        self.assertEqual(self.real(shifted(without(REAL, f"main stack after 5.0 {WAITS}"), later))[0], 1)
        self.assertEqual(self.real(shifted(REAL, later))[0], 0)

    def test_without_the_readings_it_is_red_as_in_the_run(self):
        for output in ("", without(REAL, "UI_FACT main stack"), without(REAL, "UI_FACT main stall")):
            new, text = self.real(output)
            self.assertEqual(new, 1)
            self.assertNotIn("UI_HANG_SHADER", text)

    def test_the_wait_of_10_december_stays_system_as_it_was(self):
        """Its last reading at 15 s saw Apple's drawing after the compiler: had the first one seen our code, it would be red."""
        with open(os.path.join(gates.FIXTURES, "shader-flow-full-148986315018.txt"), encoding="utf-8") as f:
            output = f.read()
        self.assertIn("UI_HANG_COUNT flow-full system 113 (longest 15559 ms", output)
        line = self.hang(15559)
        new, text = self.report([line.replace(" app in ", " system in ")], output)
        self.assertEqual(new, 0)
        self.assertNotIn("UI_HANG_SHADER", text)
        self.assertEqual(self.report([line], output)[0], 1)

    # MARK: What must stay red

    def test_the_shipped_limit_and_nothing_above_it(self):
        self.assertEqual(gates.shipped_gate()["hangs"]["shader_up_to_ms"], 30000)
        due = (2, 5, 10, 15, 20, 25, 30)
        self.assertEqual(self.report([self.hang(30000)], wait(30, *due))[0], 0)
        self.assertEqual(self.report([self.hang(30001)], wait(30, *due))[0], 1)
        self.assertEqual(self.report([self.hang(10000)], wait(10, *due[:3]))[0], 0)
        # From 9,950 ms on a hang counts, and before 10 s only two readings are there: red, as the rule says.
        self.assertEqual(self.report([self.hang(9950)], wait(10, *due[:2]))[0], 1)

    def test_without_a_whole_number_of_ms_every_hang_counts(self):
        for value in (None, 0, -1, True, "30000", 30000.0):
            settings = gates.shipped_gate()
            settings["hangs"]["shader_up_to_ms"] = value
            new, text = self.report(gates.real_groups(NAME)["undo"], REAL, settings)
            self.assertEqual(new, 1, value)
            self.assertEqual("shader_up_to_ms" in text, value is not None, value)
        settings = gates.shipped_gate()
        del settings["hangs"]["shader_up_to_ms"]
        self.assertEqual(self.report(gates.real_groups(NAME)["undo"], REAL, settings)[0], 1)

    def test_fewer_than_three_readings_keep_it_red(self):
        """2 s and 5 s into a hang of 10.5 s leave no gap too long, but say too little."""
        self.assertEqual(self.report([self.hang(10200)], wait(10.2, 2, 5))[0], 1)
        self.assertEqual(self.report([self.hang(10200)], wait(10.2, 2, 5, 10))[0], 0)

    def test_one_reading_in_our_code_keeps_it_red(self):
        self.assertIn("Albumist.debug.dylib", OWN_STACK)
        for after in ("2.0", "5.0", "10.0", "15.0"):
            self.assertEqual(self.real(with_reading(after, OWN_STACK))[0], 1, after)

    def test_a_reading_in_other_code_of_apple_keeps_it_red(self):
        elsewhere = SHADER_STACK.replace("MTLCompiler", "MTLOther")
        self.assertNotEqual(elsewhere, SHADER_STACK)
        self.assertEqual(self.real(with_reading("10.0", elsewhere))[0], 1)

    def test_our_code_that_asks_for_a_shader_itself_keeps_it_red(self):
        frames = SHADER_STACK.split(" | ")
        frames.insert(12, "Albumist.debug.dylib Albumist.FilmDepth.makePipeline() -> () + 40")
        for after in ("2.0", "15.0"):
            self.assertEqual(self.real(with_reading(after, " | ".join(frames)))[0], 1, after)

    def test_a_cut_stack_keeps_it_red(self):
        """Without the entry point nobody knows who called Metal."""
        cut = " | ".join(f for f in SHADER_STACK.split(" | ") if not f.strip().startswith("Albumist"))
        self.assertEqual(self.real(with_reading("5.0", cut))[0], 1)

    def test_an_unreadable_reading_keeps_it_red(self):
        for stack in ("", "?? 0x1009b172c | ?? 0x100a30640"):
            self.assertEqual(self.real(with_reading("10.0", stack))[0], 1, stack)

    def test_a_missing_reading_keeps_it_red(self):
        for after in ("2.0", "5.0", "10.0", "15.0"):
            self.assertEqual(self.real(without(REAL, f"main stack after {after} {WAITS}"))[0], 1, after)
            torn = "\n".join(line.split(" UTC")[0] if f"main stack after {after} {WAITS}" in line else line for line in REAL.splitlines())
            self.assertEqual(self.real(torn)[0], 1, after)

    def test_every_reading_that_was_due_is_asked_for(self):
        """The wait of 10 December ended 0.6 s after its reading at 15 s, which saw something else: without it nothing is proven."""
        for length, due in ((10.4, (2, 5, 10)), (15.6, (2, 5, 10, 15)), (20.4, (2, 5, 10, 15, 20)), (25.9, (2, 5, 10, 15, 20, 25))):
            ms = round(length * 1000)
            self.assertEqual(self.report([self.hang(ms)], wait(length, *due))[0], 0, length)
            self.assertEqual(self.report([self.hang(ms)], wait(length, *due[:-1]))[0], 1, length)
        # A reading due less than 0.3 s before the end may be missing: the others cover it.
        self.assertEqual(self.report([self.hang(15200)], wait(15.2, 2, 5, 10))[0], 0)

    def test_late_readings_prove_as_much_but_no_long_gap(self):
        self.assertEqual(self.report([self.hang(18200)], wait(18.2, 2.4, 5.6, 11.2, 15.9))[0], 0)
        self.assertEqual(self.report([self.hang(18200)], wait(18.2, 6.5, 8, 10, 15))[0], 1)
        self.assertEqual(self.report([self.hang(18200)], wait(18.2, 2, 5, 8.5, 15))[0], 1)
        self.assertEqual(self.report([self.hang(18200)], wait(18.2, 2, 5, 10, 12))[0], 1)

    # MARK: The other threads

    def test_a_thread_of_ours_that_may_hold_the_compiler_keeps_it_red(self):
        """The globe and the film make their pipelines off the main thread: then the main thread waits for us."""
        self.assertEqual(self.real(with_thread(OURS))[0], 1)
        self.assertEqual(self.real(with_thread(OURS.replace(" waiting ", " running ")))[0], 1)
        # Whatever it waits in: the line shows only the 8 deepest frames.
        self.assertEqual(self.real(with_thread(OURS.replace("Metal _ZN24MTLXPCCompilerConnection", "libxpc.dylib _xpc")))[0], 1)

    def test_a_thread_of_ours_that_only_works_is_no_reason(self):
        busy = "UI_FACT UI_STALL_THREAD 2/10 - qos utility running cpu 90.0 %: Albumist.debug.dylib static AlbumistCore.TripDetector.analyse()"
        self.assertEqual(self.real(with_thread(busy))[0], 0)

    def test_without_the_whole_reading_of_every_thread_it_stays_red(self):
        self.assertEqual(self.real(without(REAL, "UI_STALL_THREADS after"))[0], 1)
        self.assertEqual(self.real(without(REAL, "UI_FACT UI_STALL_THREAD "))[0], 1)
        for index in (1, 7, 10):
            self.assertEqual(self.real(without(REAL, f"UI_STALL_THREAD {index}/10 "))[0], 1, index)
        cut = "UI_FACT " + ("UI_STALL_THREAD 2/10 - qos utility running cpu 1.0 %: " + "x" * 1000)[:999] + "…"
        self.assertEqual(self.real(with_thread(cut))[0], 1)
        self.assertEqual(self.real(with_thread("UI_FACT UI_STALL_THREAD 2/10 torn"))[0], 1)

    def test_the_threads_of_another_reading_do_not_count(self):
        step = HEAD.replace("of the stall from", "of the start step after derived from")
        self.assertEqual(self.real(REAL.replace(HEAD, step))[0], 1)
        self.assertEqual(self.real(REAL.replace(HEAD, HEAD.replace(START, "15:13:00.0")))[0], 1)

    # MARK: Which hang

    def test_readings_that_end_before_the_hang_does_keep_it_red(self):
        """The app reads at most 14 stacks of one stall."""
        long = without(REAL, f"main stall 18.2 s from {START}") + f"\nUI_FACT main stall 28.0 s from {START} UTC\n"
        self.assertEqual(self.report([self.hang(28000)], long)[0], 1)

    def test_two_hangs_of_one_length_need_two_proven_stalls(self):
        self.assertEqual(self.report([self.hang(18221), self.hang(18190)], REAL)[0], 2)
        second = "\n".join([line.replace(START, "15:40:00.0") for line in REAL.splitlines() if START in line and "THREAD" not in line]
                           + [line.replace(START, "15:40:00.0") for line in THREADS])
        self.assertEqual(self.report([self.hang(18221), self.hang(18190)], REAL + "\n" + second)[0], 0)
        unproven = second.replace(SHADER_STACK, OWN_STACK)
        self.assertEqual(self.report([self.hang(18221), self.hang(18190)], REAL + "\n" + unproven)[0], 2)
        self.assertEqual(self.report([self.hang(18221)], REAL + "\n" + unproven)[0], 1)

        self.assertEqual(self.report([self.hang(18221), self.hang(18321)], REAL)[0], 2)

    def test_a_hang_of_ours_is_not_hidden_by_a_wait_of_the_same_length(self):
        """A stall that ran past the end of a test has no line: the line of the same length belongs to another hang."""
        for kind in ("system", "test", "inactive"):
            other = self.hang(18230).replace(" app in ", f" {kind} in ")
            self.assertEqual(self.report([self.hang(18221), other], REAL)[0], 1, kind)

    def test_a_hang_of_another_length_is_another_hang(self):
        for ms in (12000, 18000, 18400):
            self.assertEqual(self.report([self.hang(ms)], REAL)[0], 1, ms)
        for ms in (18150, 18250):  # the app's file says 18.2 for both
            self.assertEqual(self.report([self.hang(ms)], REAL)[0], 0, ms)
        longer = REAL + f"\nUI_FACT main stall 25.0 s from {START} UTC"
        self.assertEqual(self.real(longer)[0], 1)

    def test_two_launches_that_stalled_at_one_time_of_day_prove_nothing(self):
        other = f"\nUI_FACT main stack after 5.0 {WAITS}: {OWN_STACK}"
        self.assertEqual(self.real(REAL + other)[0], 1)
        self.assertEqual(self.real(other + "\n" + REAL)[0], 1)

    def test_an_error_in_the_check_never_opens_the_gate(self):
        """quality_gates turns an exception into 'not red' for the whole group."""
        for name in ("shader_up_to", "shader_waits", "in_shader_compiler", "may_hold_the_compiler"):
            with unittest.mock.patch.object(ui_tests, name, side_effect=ValueError("broken")):
                new, text = self.real(REAL)
            self.assertEqual(new, 1, name)
            self.assertIn("::warning::the later readings of the main thread could not be checked", text)

    def test_the_same_lines_printed_twice_prove_as_much_as_once(self):
        self.assertEqual(self.real(REAL + "\n" + REAL)[0], 0)

    def test_the_other_red_runs_stay_red_with_their_own_output(self):
        for name, group in (("red-z158-device-148428345360.txt", None), ("red-stall-proof-48447656250.txt", None),
                            ("red-gate-proof-48641979696.txt", None)):
            with open(os.path.join(gates.FIXTURES, name), encoding="utf-8") as f:
                output = f.read()
            for group, lines in gates.real_groups(name).items():
                if any(int(re.search(r"UI_MAIN_HANG (\d+)", line)[1]) >= 10000 for line in lines):
                    self.assertGreater(self.report(lines, output + "\n" + REAL)[0], 0, f"{name} {group}")

    def test_the_overloaded_mac_of_z395_is_known_as_before(self):
        with open(os.path.join(gates.FIXTURES, "red-z395-device-157589944545.txt"), encoding="utf-8") as f:
            output = f.read()
        for group, lines in gates.real_groups("red-z395-device-157589944545.txt").items():
            new, text = self.report(lines, output + "\n" + REAL)
            self.assertEqual(new, 0, group)
            # The other real output beside it has a stall of its own, with no line in this system log (hangs_without_a_line).
            self.assertIn(" 0 new, 1 known, 1 long not counted (", text)
            self.assertNotIn("UI_HANG_SHADER", text)

    # MARK: The rest of the report

    def test_shorter_hangs_are_reported_as_before(self):
        """Only a hang that would count is looked at again: the numbers of the shorter ones stay comparable."""
        short = f"UI_FACT main stack after 2.0 s of the stall from 16:00:00.0 UTC: {SHADER_STACK}\nUI_FACT main stall 3.0 s from 16:00:00.0 UTC"
        new, text = self.report([self.hang(3000)], short)
        self.assertEqual(new, 0)
        self.assertNotIn("UI_HANG_SHADER", text)
        self.assertIn("UI_HANG_COUNT undo app 1 ", text)

    def test_a_hang_of_another_kind_keeps_its_kind(self):
        line = self.hang(18221).replace(" app in ", " test in ")
        _, text = self.report([line], REAL)
        self.assertIn("UI_HANG_COUNT undo test 1 ", text)
        self.assertNotIn("UI_HANG_SHADER", text)

    def test_the_run_hands_over_the_output_of_every_pass(self):
        source = inspect.getsource(ui_tests)
        call = source[source.index("if quality_gates(args.name"):][:300]
        self.assertIn('output="\\n".join(p[4] for p in passes)', call)

    def test_the_entry_point_alone_is_not_our_code(self):
        self.assertTrue(ui_tests.in_shader_compiler(SHADER_STACK))
        self.assertFalse(ui_tests.in_shader_compiler(OWN_STACK))
        self.assertFalse(ui_tests.in_shader_compiler(""))
        entry = "Albumist main + 12"
        self.assertTrue(ui_tests.in_shader_compiler(f"Metal MTLCompilerScheduler + 1 | {entry}"))
        self.assertFalse(ui_tests.in_shader_compiler(f"Metal MTLCompilerScheduler + 1 | Albumist mainWork() + 3 | {entry}"))
        self.assertFalse(ui_tests.in_shader_compiler(f"Metal newBuffer + 1 | {entry}"))
        self.assertFalse(ui_tests.in_shader_compiler(f"MetalKit MTLCompilerScheduler + 1 | {entry}"))
        # A frame of ours whose image is damaged is still ours.
        self.assertFalse(ui_tests.in_shader_compiler(f"Metal MTLCompilerScheduler + 1 | lbumist.dylib Albumist.Card.body | {entry}"))


if __name__ == "__main__":
    with contextlib.redirect_stdout(io.StringIO()):
        unittest.main()
