import Foundation
import Testing
@testable import AlbumistUITestLogic

/// The app's lifecycle lines in the watch file (`UITestLifecycle`): written by the app, printed by
/// the UI test next to its Home press, so a lost first press shows whether it reached the app.
@Suite("UI test lifecycle lines")
struct UITestLifecycleTests {
    // 2026-11-21 03:43:07.4 UTC
    let seconds = 1_795_232_587.4

    @Test func aWrittenLineIsReadBack() throws {
        for event in UITestLifecycle.events.sorted() {
            let line = UITestLifecycle.line(event, at: seconds)
            #expect(line.hasSuffix("\n"))
            let fact = try #require(UITestLifecycle.fact(Substring(line.dropLast())))
            #expect(fact == "UI_FACT app lifecycle \(event) at 03:43:07.4 UTC")
        }
    }

    /// Device test03, UI run 46194213066: the start after the relaunch took about 80 s with the
    /// main thread free; each load step the app writes is printed with its clock.
    @Test func theAppsLoadStepsAreReadBack() throws {
        for step in UITestLifecycle.loadSteps.sorted() {
            let fact = try #require(UITestLifecycle.loadFact(Substring("~ 1795232587.4 \(step)")))
            #expect(fact == "UI_FACT app load \(step) at 03:43:07.4 UTC")
            // Not a lifecycle line, and a lifecycle line is not a load step.
            #expect(UITestLifecycle.fact(Substring("~ 1795232587.4 \(step)")) == nil)
        }
        for line in ["^ 1795232587.4 active", "~ 1795232587.4 unknown", "~ soon ready", "~ 1795232587.4", "@ 1 2 3", ""] {
            #expect(UITestLifecycle.loadFact(Substring(line)) == nil, "\(line)")
        }
    }

    /// Z12 (PR #103, job 148277308090): 45 s in the step "derived" after a relaunch. Each step comes
    /// with the CPU seconds of the app's process so far, so the log says whether the app worked or
    /// waited between two steps; the parts of "derived" are steps of their own.
    @Test func theStartsStepsCarryTheCPUSeconds() throws {
        for step in ["derived-albums", "derived-matches", "derived-plans", "derived", "begin", "failed"] {
            #expect(UITestLifecycle.loadSteps.contains(step), "\(step)")
            let fact = try #require(UITestLifecycle.loadFact(Substring("~ 1795232587.4 \(step) 3.42")), "\(step)")
            #expect(fact == "UI_FACT app load \(step) at 03:43:07.4 UTC, cpu 3.42 s")
        }
        #expect(UITestLifecycle.loadFact("~ 1795232587.4 finalize 1234.05") == "UI_FACT app load finalize at 03:43:07.4 UTC, cpu 1234.05 s")
        #expect(UITestLifecycle.loadFact("~ 1795232587.4 finalize 0.00") == "UI_FACT app load finalize at 03:43:07.4 UTC, cpu 0.00 s")
        // Only the app's own "%.2f"; anything else is no fact rather than a wrong number in the log.
        for cpu in ["3.4", "3", ".42", "3.420", "-1.00", "+1.00", "nan", "inf", "1e3", "3,42", "3.4x", "3..42", "\u{0663}.42", "3.42.1"] {
            #expect(UITestLifecycle.loadFact(Substring("~ 1795232587.4 derived \(cpu)")) == nil, "\(cpu)")
        }
        // A demo step never carries them (`noteLoadStep`), nor does a line with more parts.
        #expect(UITestLifecycle.loadFact("~ 1795232587.4 demo-written 3.42") == nil)
        #expect(UITestLifecycle.loadFact("~ 1795232587.4 derived 3.42 1.00") == nil)
        #expect(UITestLifecycle.loadFact("~ 1795232587.4 unknown 3.42") == nil)
        #expect(UITestLifecycle.loadFact("~ 1795232587.4 demo-written") == "UI_FACT app demo-written at 03:43:07.4 UTC")
    }

    /// BEFUNDE Z44 (night run 46722226192): the seed's steps are printed with their clock, so a seed
    /// that holds up the UI test shows whether the writing, the fetch or the reading took the time.
    @Test func theDemoLibrarysStepsAreReadBack() throws {
        let steps = UITestLifecycle.demoSteps.sorted()
            + ["demo-check-fetched-0", "demo-check-fetched-747", "demo-check-read-100", "demo-check-read-700",
               "demo-count-240-of-240", "demo-count-0-of-240", "demo-count-480-of-240"]
        for step in steps {
            let fact = try #require(UITestLifecycle.loadFact(Substring("~ 1795232587.4 \(step)")), "\(step)")
            #expect(fact == "UI_FACT app \(step) at 03:43:07.4 UTC")
            #expect(UITestLifecycle.fact(Substring("~ 1795232587.4 \(step)")) == nil)
        }
        // The app's start keeps its wording; a broken count or another demo word is no fact.
        #expect(UITestLifecycle.loadFact("~ 1795232587.4 ready") == "UI_FACT app load ready at 03:43:07.4 UTC")
        let broken = ["demo-check-read-", "demo-check-read-0", "demo-check-read--5", "demo-check-read-+5", "demo-check-read-x",
                      "demo-check-fetched-", "demo-check-fetched--1", "demo-check-fetched-+5", "demo-check-fetched-\u{0663}",
                      "demo-check", "demo-written-2", "demo", "demo-analysis-resumed", "demo-check-end",
                      "demo-count-", "demo-count-240", "demo-count-240-of-", "demo-count-240-of-0", "demo-count--1-of-240",
                      "demo-count-240-of-240-of-240", "demo-count-x-of-240", "demo-count-240-of-+240"]
        for step in broken {
            #expect(UITestLifecycle.loadFact(Substring("~ 1795232587.4 \(step)")) == nil, "\(step)")
        }
        #expect(UITestLifecycle.loadFact("demo-written") == nil)
        #expect(UITestLifecycle.loadFact("~ soon demo-written") == nil)
    }

    /// A100 1a: the check of the demo library runs once per run, in the contrast group's first
    /// launch, and that test fails without "demo-check-ok" in the watch file. Its begin, its steps,
    /// an old end line or a broken line are no result; "demo-check-refused", which the app writes
    /// just before the refusal ends it, fails the test at once (second review of 1a-1c, K2).
    @Test func theDemoCheckPassedOnlyWithItsOkLine() {
        let begun = "~ 1795232587.4 demo-written\n~ 1795232587.5 demo-check-begin\n~ 1795232588.0 demo-check-fetched-246\n"
            + "~ 1795232589.1 demo-check-read-100\n~ 1795232590.0 demo-check-read-200\n1795232590.200 2300\n"
        #expect(UITestLifecycle.demoCheckResult("") == nil)
        #expect(UITestLifecycle.demoCheckResult(begun) == nil)
        #expect(UITestLifecycle.demoCheckResult(begun + "~ 1795232590.4 demo-check-ok\n") == true)
        #expect(UITestLifecycle.demoCheckResult(begun + "~ 1795232590.4 demo-check-refused\n") == false)
        // The last line of a file the app is still writing has no line break yet.
        #expect(UITestLifecycle.demoCheckResult(begun + "~ 1795232590.4 demo-check-ok") == true)
        #expect(UITestLifecycle.demoCheckResult(begun + "~ 1795232590.4 demo-check-refused") == false)
        for line in ["~ 1795232590.4 demo-check-end", "^ 1795232590.4 demo-check-ok", "~ soon demo-check-ok", "~ 1795232590.4 demo-check-ok-2",
                     "~ 1795232590.4 demo-check-okay", "~ 1795232590.4", "demo-check-ok", "~ 1795232590.4 demo-check-ok x",
                     "~ soon demo-check-refused", "demo-check-refused", "~ 1795232590.4 demo-check-refused x",
                     "~ 1795232590.4 demo-count-240-of-240"] {
            #expect(UITestLifecycle.demoCheckResult(begun + line + "\n") == nil, "\(line)")
        }
    }

    @Test func otherLinesOfTheFileAreNotLifecycleLines() {
        // A stall, the process line, a stack, the marked work, an unknown event, a broken time.
        for line in ["1795232587.400 2200", "@ 27835 1795232544.5 1795232551.4", "# after 2.0 s of the stall: a | b",
                     "% in the stall of 2.2 s from 03:43:07.4 UTC: atlas map paths 1x", "^ 1795232587.4 suspended",
                     "^ soon background", "^ 1795232587.4", ""] {
            #expect(UITestLifecycle.fact(Substring(line)) == nil, "\(line)")
        }
    }

    /// UI run 44880878362, device test03: Home press at 08:53:15.1, the app resigned active at
    /// 15.5 and was in the background at 16.2, while XCTest still read state 4 eight seconds later
    /// and pressed Home a second time. The app's own line answers the question first.
    @Test func theAppsBackgroundLineAfterThePressCounts() throws {
        let press = 1_795_251_195.1 // 08:53:15.1
        let file = UITestLifecycle.line("foreground", at: press - 28) + UITestLifecycle.line("active", at: press - 22)
            + "1795251190.000 2600\n" + UITestLifecycle.line("resign-active", at: press + 0.4)
            + UITestLifecycle.line("background", at: press + 1.1)
        let since = try #require(UITestLifecycle.inBackground(file, since: press))
        #expect(UITestLifecycle.clock(since) == "08:53:16.2")
    }

    @Test func noBackgroundLineAfterThePressMeansNotYet() {
        let press = 1_795_251_195.1
        // Only a resign-active (a gesture iOS cancelled), or a background from before the press.
        #expect(UITestLifecycle.inBackground(UITestLifecycle.line("resign-active", at: press + 0.4), since: press) == nil)
        #expect(UITestLifecycle.inBackground(UITestLifecycle.line("background", at: press - 30)
            + UITestLifecycle.line("foreground", at: press - 20), since: press) == nil)
        // Back in the foreground after the background: not in the background now.
        #expect(UITestLifecycle.inBackground(UITestLifecycle.line("background", at: press + 1)
            + UITestLifecycle.line("foreground", at: press + 3), since: press) == nil)
        #expect(UITestLifecycle.inBackground("", since: press) == nil)
    }

    /// UI run 45552393361, device test03 (25.11.): brought to the front at about 05:53:48, the app
    /// wrote foreground at 05:53:49.0 and active at 49.5, while XCTest read state 3 for 15 s more
    /// and the test brought it to the front once more (a counted flaky retry, 67 s in all).
    @Test func theAppsActiveLineAfterTheActivationCounts() throws {
        let activated = 1_795_586_028.0 // 05:53:48.0
        let file = UITestLifecycle.line("resign-active", at: activated - 6.1) + UITestLifecycle.line("background", at: activated - 5.2)
            + "1795586022.700 2800\n" + UITestLifecycle.line("foreground", at: activated + 1.0)
            + UITestLifecycle.line("active", at: activated + 1.5)
        let since = try #require(UITestLifecycle.inForeground(file, since: activated))
        #expect(UITestLifecycle.clock(since) == "05:53:49.5")
    }

    @Test func noActiveLineAfterTheActivationMeansNotYet() {
        let activated = 1_795_586_028.0
        // Only willEnterForeground (not active yet), an active from before, or gone again since.
        #expect(UITestLifecycle.inForeground(UITestLifecycle.line("foreground", at: activated + 1), since: activated) == nil)
        #expect(UITestLifecycle.inForeground(UITestLifecycle.line("active", at: activated - 30)
            + UITestLifecycle.line("background", at: activated - 20), since: activated) == nil)
        #expect(UITestLifecycle.inForeground(UITestLifecycle.line("active", at: activated + 1)
            + UITestLifecycle.line("resign-active", at: activated + 2), since: activated) == nil)
        #expect(UITestLifecycle.inForeground("", since: activated) == nil)
    }

    @Test func theClockIsTheOneOfTheTestsClockLines() {
        #expect(UITestLifecycle.clock(seconds) == "03:43:07.4")
        #expect(UITestLifecycle.clock(86_400 * 3 + 5) == "00:00:05.0")
    }
}
