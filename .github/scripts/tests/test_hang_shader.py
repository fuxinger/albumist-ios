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
CARD = "SwiftUICore static SwiftUI.Layout._makeLayoutView | Albumist.debug.dylib Albumist.CardTextLayout"


def without(text: str, *parts: str) -> str:
    return "\n".join(line for line in text.splitlines() if not any(part in line for part in parts))


def with_reading(after: str, stack: str) -> str:
    """The real output with another stack in the reading at `after` s of the long stall."""
    head = f"UI_FACT main stack after {after} {WAITS}: "
    assert head in REAL
    return "\n".join(head + stack if line.startswith(head) else line for line in REAL.splitlines())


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
                               r"from 15:12:37\.5 UTC; its first reading saw: SwiftUICore .*CardTextLayout")
        self.assertRegex(text, r"(?m)^::warning title=UI undo hangs::a hang of 18221 ms was not Albumist's code")
        self.assertRegex(text, r"(?m)^UI_HANG_COUNT undo app 15 \(longest 1144 ms")
        self.assertRegex(text, r"(?m)^UI_HANG_COUNT undo system 1 \(longest 18221 ms")
        self.assertIn("UI_HANG_GATE undo mode fail, counts from 10000 ms: 0 new, 0 known, 1 in Metal's shader compiler (longest app "
                      "hang 1144 ms)", text)
        self.assertIn("starved 0, system 1, unknown 0, 1 in Metal's shader compiler\n", self.summary)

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
        def wait(ms: int) -> str:
            stacks = [f"UI_FACT main stack after {t:.1f} {WAITS}: {SHADER_STACK}" for t in (2, *range(5, ms // 1000 + 1, 5))]
            return "\n".join([*stacks, f"UI_FACT main stall {ms / 1000:.1f} s from {START} UTC"])
        self.assertEqual(self.report([self.hang(30000)], wait(30000))[0], 0)
        self.assertEqual(self.report([self.hang(30100)], wait(30100))[0], 1)
        self.assertEqual(self.report([self.hang(10000)], wait(10000))[0], 0)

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
        two = "\n".join([f"UI_FACT main stack after {t} {WAITS}: {SHADER_STACK}" for t in ("2.0", "5.0")]
                        + [f"UI_FACT main stall 10.5 s from {START} UTC"])
        self.assertEqual(self.report([self.hang(10500)], two)[0], 1)
        three = two + f"\nUI_FACT main stack after 10.0 {WAITS}: {SHADER_STACK}"
        self.assertEqual(self.report([self.hang(10500)], three)[0], 0)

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
        for after in ("5.0", "10.0", "15.0"):
            alone = without(REAL, f"main stack after {after} {WAITS}")
            # 2 s to 10 s and 5 s to 15 s are too long to say nothing about; so is 10 s to the end at 18.2 s.
            self.assertEqual(self.real(alone)[0], 1, after)

    def test_readings_that_end_before_the_hang_does_keep_it_red(self):
        """The app reads at most 14 stacks of one stall."""
        long = without(REAL, f"main stall 18.2 s from {START}") + f"\nUI_FACT main stall 28.0 s from {START} UTC\n"
        self.assertEqual(self.report([self.hang(28000)], long)[0], 1)

    def test_two_hangs_of_one_length_need_two_proven_stalls(self):
        self.assertEqual(self.report([self.hang(18221), self.hang(18190)], REAL)[0], 2)
        second = "\n".join(line.replace(START, "15:40:00.0") for line in REAL.splitlines() if START in line)
        self.assertEqual(self.report([self.hang(18221), self.hang(18190)], REAL + "\n" + second)[0], 0)
        unproven = second.replace(SHADER_STACK, OWN_STACK)
        self.assertEqual(self.report([self.hang(18221), self.hang(18190)], REAL + "\n" + unproven)[0], 2)
        self.assertEqual(self.report([self.hang(18221)], REAL + "\n" + unproven)[0], 1)

    def test_a_hang_of_another_length_is_another_hang(self):
        for ms in (12000, 18000, 18400):
            self.assertEqual(self.report([self.hang(ms)], REAL)[0], 1, ms)

    def test_two_launches_that_stalled_at_one_time_of_day_prove_nothing(self):
        other = f"\nUI_FACT main stack after 5.0 {WAITS}: {OWN_STACK}"
        self.assertEqual(self.real(REAL + other)[0], 1)
        self.assertEqual(self.real(other + "\n" + REAL)[0], 1)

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
            self.assertIn(" 0 new, 1 known (", text)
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


if __name__ == "__main__":
    with contextlib.redirect_stdout(io.StringIO()):
        unittest.main()
