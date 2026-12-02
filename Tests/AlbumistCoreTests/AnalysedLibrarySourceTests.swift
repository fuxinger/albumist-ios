import Foundation
import Testing
import AlbumistTestSupport

/// The analysed demo library of the UI tests (`-AlbumistUITestAnalysedLibrary`, rebuild stage S4),
/// read as source: the app and the UI tests build only on a Mac. The fixed results must never
/// reach a release build or a device, and the real analysis must stay where a test tests it
/// (AlbumistFlowUITests.test1_FullFlow, the stress test, every launch whose analysis a test
/// watches). The app unit test `AnalysedLibraryGateTests` checks the same gate on the Mac.
@Suite("Analysed demo library (source)")
struct AnalysedLibrarySourceTests {
    /// The `#if` conditions in force at every line of `source` that contains `needle` in code
    /// (not in a comment or a string): one list per such line, outermost first, an `#else`
    /// branch as "!condition".
    static func conditions(around needle: String, in source: String) -> [[String]] {
        let code = AppSource.code(source, keepStrings: true).components(separatedBy: "\n")
        var stack: [String] = []
        var found: [[String]] = []
        for line in code {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#if ") {
                stack.append(String(trimmed.dropFirst(4)))
            } else if trimmed.hasPrefix("#elseif "), !stack.isEmpty {
                stack[stack.count - 1] = String(trimmed.dropFirst(8))
            } else if trimmed == "#else", let last = stack.last {
                stack[stack.count - 1] = "!" + last
            } else if trimmed == "#endif" {
                _ = stack.popLast()
            } else if line.contains(needle) {
                found.append(stack)
            }
        }
        return found
    }

    /// Every place `needle` is used in code is compiled only in a debug build on the simulator.
    static func onlyInDebugSimulator(_ needle: String, in path: String) throws -> [String] {
        let source = try AppSource.read(path)
        let uses = conditions(around: needle, in: source)
        func guarded(_ stack: [String]) -> Bool {
            stack.contains("DEBUG && targetEnvironment(simulator)") || (stack.contains("DEBUG") && stack.contains("targetEnvironment(simulator)"))
        }
        var wrong = uses.filter { !guarded($0) }.map { "\(path): \(needle) under \($0)" }
        if uses.isEmpty { wrong.append("\(path): no use of \(needle)") }
        return wrong
    }

    @Test func theFixedResultsAreCompiledInDebugBuildsOnly() throws {
        let core = try AppSource.read("Sources/AlbumistCore/Analysis/DemoAnalysis.swift")
        let uses = Self.conditions(around: "public enum DemoAnalysis {", in: core)
        #expect(uses == [["DEBUG"]], "DemoAnalysis must be inside #if DEBUG: \(uses)")
        // The gate itself is compiled everywhere, so its release answer is built in every build.
        #expect(Self.conditions(around: "public enum AnalysedLibraryGate {", in: core) == [[]])
    }

    @Test func theAppUsesThemOnlyInDebugBuildsOnTheSimulator() throws {
        let analyzer = try AppSource.read("App/Albumist/Platform/UITestAnalysedLibrary.swift")
        let lines = analyzer.components(separatedBy: "\n").filter { !$0.isEmpty }
        #expect(lines.first == "#if DEBUG && targetEnvironment(simulator)")
        #expect(lines.last == "#endif")
        // The stamp a launch before left is checked before the first fixed result, and a refused
        // one ends the app (the UI test is red): no silent fallback to Vision or to old results.
        let checked = try #require(AppSource.body(of: "static func checked(", in: analyzer))
        #expect(checked.contains("DemoAnalysis.verify(stored:") && checked.contains("case .failure")
                && checked.contains("refuse(refusal"), "\(checked)")
        let refuse = try #require(AppSource.body(of: "static func refuse(", in: analyzer))
        #expect(refuse.contains("fatalError("), "a refusal ends the app: \(refuse)")
        let switchesSource = try AppSource.read("App/Albumist/Platform/UITestSwitches.swift")
        #expect(AppSource.code(switchesSource).contains("AnalysedLibraryAnalyzer.checked(base:"))
        // Second review round 1: a demo photo without an entry ends the app instead of going to
        // Vision; content and text both stamp; Vision's result for a demo photo takes the stamp away.
        let entry = try #require(AppSource.body(of: "private func entry(for asset:", in: analyzer))
        #expect(entry.contains("table.required(for: asset)") && entry.contains("Self.refuse("), "\(entry)")
        for function in ["func analyzeContent(", "func recognizeText("] {
            let body = try #require(AppSource.body(of: ["struct AnalysedLibraryAnalyzer", function], in: analyzer))
            #expect(body.contains("entry(for: asset)") && body.contains("noteFixed(entry)"), "\(function)")
            #expect(!body.contains("table.entry(for:"), "\(function) must not skip the refusal")
        }
    }

    /// The library is checked after a seed or in a later launch (only where a UI test asks for it,
    /// `theLibraryIsCheckedOncePerRun`), and Vision's result clears the stamp.
    @Test func theLibraryIsCheckedAfterASeedOrInALaterLaunch() throws {
        var wrong: [String] = []
        let switchesSource = try AppSource.read("App/Albumist/Platform/UITestSwitches.swift")
        let switchCode = AppSource.code(switchesSource)
        #expect(switchCode.contains("?? stampClearing(real)"))
        #expect(switchCode.contains("if rebuildsDatabase, !analysedLibrary { UserDefaults.standard.removeObject(forKey: DemoAnalysis.stampKey) }"))
        // The library is checked against the table after a seed or in a later launch.
        let demo = try AppSource.read("App/Albumist/Platform/DemoLibrary.swift")
        let seed = try #require(AppSource.body(of: "func seed(then model:", in: demo))
        #expect(seed.contains("AnalysedLibraryCheck.run(Self.analysisTable())"))
        // Z20: no await between `isDone` and the analysis' start, or a UI test finds the seed done
        // and the analysis before it at rest while the demo library is not analysed yet.
        let seedCode = AppSource.code(seed)
        let check = try #require(seedCode.range(of: "AnalysedLibraryCheck.run("))
        let done = try #require(seedCode.range(of: "isDone = true"))
        let start = try #require(seedCode.range(of: "model.startAnalysis(cause: .tap)"))
        #expect(check.upperBound < done.lowerBound && done.upperBound < start.lowerBound)
        #expect(!seedCode[done.upperBound..<start.lowerBound].contains("await"), "an await between isDone and the start")
        // The flag is written before the check, so a kill during it never seeds twice.
        let flag = try #require(seed.range(of: "UserDefaults.standard.set(true, forKey: \"demo.seeded\")"))
        let checkInSeed = try #require(seed.range(of: "await AnalysedLibraryCheck.run("))
        #expect(flag.upperBound < checkInSeed.lowerBound)
        #expect(switchCode.contains("await AnalysedLibraryCheck.run(DemoLibrary.analysisTable())"))
        wrong += try Self.onlyInDebugSimulator("AnalysedLibraryAnalyzer.checked(", in: "App/Albumist/Platform/UITestSwitches.swift")
        wrong += try Self.onlyInDebugSimulator("DemoAnalysis.", in: "App/Albumist/Platform/DemoLibrary.swift")
        // The plan is built on Linux too, never for a device; its table only in debug builds.
        let plan = try AppSource.read("App/Albumist/Platform/DemoLibraryPlan.swift")
        let planUses = Self.conditions(around: "DemoAnalysis.", in: plan)
        #expect(!planUses.isEmpty && planUses.allSatisfy { $0 == ["targetEnvironment(simulator) || !os(iOS)", "DEBUG"] }, "\(planUses)")
        #expect(Self.conditions(around: "enum DemoLibraryPlan {", in: plan) == [["targetEnvironment(simulator) || !os(iOS)"]])
        #expect(wrong.isEmpty, "\(wrong)")
    }

    /// A100 1a (2.12.2026): the library is checked against the table once per run. The check runs
    /// only in a launch that passes `-AlbumistUITestCheckDemoLibrary` beside the analysed library,
    /// and only AccessibilityUITests test6 passes it (group contrast: every full run of a pull request
    /// and both TestFlight gates; the nightly run starts only large-library), in its first launch, and
    /// fails when the check did not pass. Until then every launch with the analysed library ran it:
    /// 442 s of the contrast group's seed and 223 s in a launch of flow-full in UI run 46775196128,
    /// where flow-other's took 3 s. The other launches with the analysed library count the photos at
    /// the table's dates only (`AnalysedLibraryCheck.count`, second review of 1a-1c, K5).
    @Test func theLibraryIsCheckedOncePerRun() throws {
        // The switch: the analysed library and the argument (both only in a debug build's UI run).
        let switches = try AppSource.read("App/Albumist/Platform/UITestSwitches.swift")
        #expect(AppSource.code(switches, keepStrings: true)
            .contains("static let checksDemoLibrary = analysedLibrary && flag(\"-AlbumistUITestCheckDemoLibrary\")"))
        // Every call of the check in the app asks for the switch first.
        let calls = try Self.conditionedCalls(of: "AnalysedLibraryCheck.run(")
        let guarded = ["App/Albumist/Platform/DemoLibrary.swift: "
                       + "if UITestSupport.checksDemoLibrary { await AnalysedLibraryCheck.run(Self.analysisTable()) }",
                       "App/Albumist/Platform/UITestSwitches.swift: if checksDemoLibrary, !emptyLibrary, seededBefore {"]
        #expect(calls == guarded, "\(calls)")
        // ... and every count of the photos at the table's dates asks for the other side of it.
        let counts = try Self.conditionedCalls(of: "AnalysedLibraryCheck.count(")
        let others = ["App/Albumist/Platform/DemoLibrary.swift: if UITestSupport.analysedLibrary, !UITestSupport.checksDemoLibrary "
                      + "{ Task { await AnalysedLibraryCheck.count(Self.analysisTable()) } }",
                      "App/Albumist/Platform/UITestSwitches.swift: if analysedLibrary, !checksDemoLibrary, !emptyLibrary, seededBefore {"]
        #expect(counts == others, "\(counts)")
        // The count only reports: nothing waits for it, and after a seed it starts once the analysis runs, so
        // nothing stands between the seed and the analysis (BEFUNDE Z44; second review of 1a-1c, round 2, N1).
        var awaited: [String] = []
        for file in AppSource.swiftFiles(under: "App/Albumist") {
            let code = AppSource.code(try AppSource.read(file))
            let bare = code.components(separatedBy: "await AnalysedLibraryCheck.count(").count
                - code.components(separatedBy: "Task { await AnalysedLibraryCheck.count(").count
            if bare != 0 { awaited.append(file + " (\(bare) awaited)") }
        }
        #expect(awaited.isEmpty, "\(awaited)")
        let seed = AppSource.code(try #require(AppSource.body(of: "func seed(then model:",
                                                              in: try AppSource.read("App/Albumist/Platform/DemoLibrary.swift"))))
        let start = try #require(seed.range(of: "model.startAnalysis(cause: .tap)"))
        let count = try #require(seed.range(of: "AnalysedLibraryCheck.count("))
        #expect(start.upperBound < count.lowerBound, "the count after a seed starts before the analysis")
    }

    /// Each line of the app that calls `call`, with the condition it stands under: the line itself when it
    /// has an `if`, else the line before.
    static func conditionedCalls(of call: String) throws -> [String] {
        var calls: [String] = []
        for file in AppSource.swiftFiles(under: "App/Albumist") {
            let lines = AppSource.code(try AppSource.read(file)).components(separatedBy: "\n")
            for (index, line) in lines.enumerated() where line.contains(call) {
                let condition = line.contains("if ") || index == 0 ? line : lines[index - 1]
                calls.append(file + ": " + condition.trimmingCharacters(in: .whitespaces))
            }
        }
        return calls
    }

    /// The UI tests' side of `theLibraryIsCheckedOncePerRun`: one test asks for the check, in a group of
    /// every full run of a pull request, and waits for the app's line.
    @Test func oneUITestAsksForTheCheckAndWaitsForIt() throws {
        // The UI tests: one file passes the argument, the accessibility test of the group contrast.
        let onboarding = try AppSource.read("App/AlbumistUITests/UITestOnboarding.swift")
        #expect(AppSource.code(onboarding, keepStrings: true).contains("static let checkDemoLibrary = \"-AlbumistUITestCheckDemoLibrary\""))
        var passing: [String] = []
        for file in AppSource.swiftFiles(under: "App/AlbumistUITests") where file != "App/AlbumistUITests/UITestOnboarding.swift" {
            let code = AppSource.code(try AppSource.read(file), keepStrings: true)
            if code.contains("checkDemoLibrary") || code.contains("-AlbumistUITestCheckDemoLibrary") { passing.append(file) }
        }
        #expect(passing == ["App/AlbumistUITests/AccessibilityUITests.swift"], "\(passing)")
        let accessibility = try AppSource.read("App/AlbumistUITests/AccessibilityUITests.swift")
        // With the analysed library, only when asked.
        let launch = AppSource.code(try #require(AppSource.body(of: "private func launch(english:", in: accessibility)))
        let analysed = try #require(launch.range(of: "UITestOnboarding.analysedLibrary"))
        let asked = try #require(launch.range(of: "if checkingDemoLibrary { arguments.append(UITestOnboarding.checkDemoLibrary) }"))
        #expect(analysed.upperBound < asked.lowerBound)
        #expect(AppSource.callSites(of: "launch(", in: accessibility).filter { $0.arguments.contains("checkingDemoLibrary") }.map(\.arguments)
                    == ["checkingDemoLibrary: true"])
        // test6: its first launch asks, and the test waits for the check's end after the seed and
        // its analysis, before the second launch writes the watch file anew.
        let test = AppSource.code(try #require(AppSource.body(of: "func test6_MainScreensAuditedOnce(", in: accessibility)), keepStrings: true)
        var order: [Range<String.Index>] = []
        for needle in ["launch(checkingDemoLibrary: true)", "onboardAndSeed(checking: false)",
                       "UITestOnboarding.expectDemoLibraryChecked(in: \"audit\")", "launch(english: true"] {
            order.append(try #require(test.range(of: needle), "\(needle) in \(test)"))
        }
        #expect(zip(order, order.dropFirst()).allSatisfy { $0.upperBound <= $1.lowerBound }, "\(test)")
        // ... and that test runs in the group contrast, in every full run of a pull request: a group
        // with "pull_requests": false would take the check out of them (second review of 1a-1c, K8).
        let groups = try AppSource.read(".github/ui-groups.json")
        let table = try #require(try JSONSerialization.jsonObject(with: Data(groups.utf8)) as? [String: Any])
        let contrast = try #require((table["groups"] as? [[String: Any]])?.first { $0["group"] as? String == "contrast" })
        #expect(contrast["only"] as? String == "AccessibilityUITests/test6_MainScreensAuditedOnce")
        #expect(contrast["pull_requests"] == nil || contrast["pull_requests"] as? Bool == true, "\(contrast)")

        // The wait: the app's own line in the watch file, as long as the seed's wait, red without it.
        let expect = AppSource.code(try #require(AppSource.body(of: "static func expectDemoLibraryChecked(", in: onboarding)))
        #expect(AppSource.code(onboarding).contains("static func expectDemoLibraryChecked(in test: String, timeout: TimeInterval = 900) {"))
        // Red at once when the app refused or its watch file is gone (second review of 1a-1c, K2, K6).
        for needle in ["UITestLifecycle.demoCheckResult(", "UITestStalls.path", "FileManager.default.fileExists(atPath: UITestStalls.path)",
                       "return gone || result != nil", "XCTAssertEqual(result, true,"] {
            #expect(expect.contains(needle), "\(needle)")
        }
    }

    /// BEFUNDE Z44: since the check of the analysed library (S4) the first preparation of a group
    /// took 279 to 678 s (180 to 309 s before), and night run 46722226192 went red at the old 600 s
    /// with the seed still running, without a line on which step took the time. The seed and the check
    /// write their steps into the UI test's watch file, and the UI test prints them when it times out.
    @Test func theSeedAndItsCheckSayHowFarTheyCame() throws {
        let analyzer = try AppSource.read("App/Albumist/Platform/UITestAnalysedLibrary.swift")
        let check = try #require(AppSource.body(of: ["enum AnalysedLibraryCheck", "static func run("], in: analyzer))
        let checkCode = AppSource.code(check, keepStrings: true)
        var order: [Range<String.Index>] = []
        for needle in ["noteLoadStep(\"demo-check-begin\")", "Task.detached(", "PHAsset.fetchAssets(with: options)",
                       "noteLoadStep(\"demo-check-fetched-\\(result.count)\")", "PhotoKitLibrary.snapshot(asset, withResources: true)",
                       "noteLoadStep(\"demo-check-read-\\(snapshots.count)\")", "noteLoadStep(\"demo-check-refused\")",
                       "AnalysedLibraryAnalyzer.refuse(", "noteLoadStep(\"demo-check-ok\")"] {
            order.append(try #require(checkCode.range(of: needle), "\(needle) in \(check)"))
        }
        #expect(zip(order, order.dropFirst()).allSatisfy { $0.upperBound <= $1.lowerBound }, "\(check)")

        // The seed: the flag, then the step, then the check (the order of Z20 stays).
        let demo = try AppSource.read("App/Albumist/Platform/DemoLibrary.swift")
        let seed = AppSource.code(try #require(AppSource.body(of: "func seed(then model:", in: demo)), keepStrings: true)
        let flag = try #require(seed.range(of: "forKey: \"demo.seeded\")"))
        let written = try #require(seed.range(of: "MainThreadWatch.shared.noteLoadStep(\"demo-written\")"))
        let checked = try #require(seed.range(of: "AnalysedLibraryCheck.run("))
        #expect(flag.upperBound < written.lowerBound && written.upperBound < checked.lowerBound, "\(seed)")

        // The UI test waits as long as `prepare` does, and prints the card's line and the app's
        // steps when the seed holds it up.
        let onboarding = try AppSource.read("App/AlbumistUITests/UITestOnboarding.swift")
        #expect(AppSource.code(onboarding).contains("static func demoLibraryCreated(_ app: XCUIApplication, timeout: TimeInterval = 900) -> Bool {"))
        let created = AppSource.code(try #require(AppSource.body(of: "static func demoLibraryCreated(", in: onboarding)))
        let missing = try #require(created.range(of: "if !created {"))
        let report = try #require(created.range(of: "UITestStalls.report()"))
        #expect(missing.upperBound < report.lowerBound && created.contains("try? seeding.snapshot().label"), "\(created)")
        let flow = try AppSource.read("App/AlbumistUITests/AlbumistFlowUITests.swift")
        let prepare = try #require(AppSource.body(of: "private func prepare(_ test: String? = nil, then extra: [String]? = nil)", in: flow))
        #expect(prepare.contains("waitStable(\"demo library analysed\", timeout: 900)"), "the two waits stay the same")
    }

    @Test func theSwitchGoesThroughTheGate() throws {
        // The switch goes through the gate, which needs a debug build, the simulator and a UI run.
        let switches = try AppSource.read("App/Albumist/Platform/UITestSwitches.swift")
        let gate = try #require(switches.firstMatch(of: /static let analysedLibrary = AnalysedLibraryGate\.isOn\(([^)]*)\)/))
        let arguments = String(gate.1)
        #expect(arguments.contains("debugBuild: isDebugBuild") && arguments.contains("simulator: isSimulator")
                && arguments.contains("uiTestRun: isRunning"), "\(arguments)")
        let debug = try #require(AppSource.body(of: "static var isDebugBuild: Bool", in: switches))
        #expect(debug.contains("#if DEBUG\n        true\n        #else\n        false"), "\(debug)")
    }

    /// The seed writes the plan's photos under the plan's names (`DemoLibraryPlan.plan`), so the
    /// Linux test of the plan against the table (`DemoLibraryPlanTests`) is about what Photos gets.
    @Test func theSeedWritesThePlan() throws {
        let demo = try AppSource.read("App/Albumist/Platform/DemoLibrary.swift")
        let seed = try #require(AppSource.body(of: "func seed(then model:", in: demo))
        #expect(seed.contains("Self.currentPlan()") && seed.contains("Self.items(part, sources: sources, rng: rng)"))
        // The plan is the example library's, or the store library's for the App Store pictures (A83).
        let current = try #require(AppSource.body(of: "static func currentPlan()", in: demo))
        #expect(current.contains("DemoLibraryPlan.plan()") && current.contains("DemoLibraryPlan.storePlan("))
        let table = try #require(AppSource.body(of: "static func analysisTable()", in: demo))
        #expect(table.contains("currentPlan().photos"), "the fixed results follow the plan the seed writes")
        #expect(!AppSource.code(demo).contains("func specs("), "the specs live in the plan only")
        let images = try AppSource.read("App/Albumist/Platform/DemoLibrary+Images.swift")
        let items = try #require(AppSource.body(of: "nonisolated static func items(", in: images))
        #expect(items.contains("name = planned.name"))
        // A store photo, a crop, a screenshot, a paper document: every one takes the plan's name.
        #expect(AppSource.code(items).components(separatedBy: "name: name").count - 1 == 4, "every photo takes the plan's name")
        #expect(!AppSource.code(items, keepStrings: true).contains("IMG_"))
    }

    /// Only the launches that prepare the library ask for the fixed results: test1 and the
    /// stress test keep Vision, so do the launches whose analysis a test watches.
    @Test func theRealAnalysisStaysWhereATestTestsIt() throws {
        let flag = "UITestOnboarding.analysedLibrary"
        let flow = try AppSource.read("App/AlbumistUITests/AlbumistFlowUITests.swift")
        let fullFlow = try #require(AppSource.body(of: "func test1_FullFlow(", in: flow))
        #expect(!fullFlow.contains(flag) && !fullFlow.contains("AlbumistUITestAnalysedLibrary"))
        // test1 launches by itself, never through `prepare`.
        #expect(!fullFlow.contains("prepare("))

        let device = try AppSource.read("App/AlbumistUITests/DeviceConditionUITests.swift")
        let stress = try #require(AppSource.body(of: "func test12_StressManyPhotosICloudOnlyOffline(", in: device))
        #expect(stress.contains("prepare(vision: true)"))
        #expect(!stress.contains(flag))
        let prepare = try #require(AppSource.body(of: "private func prepare(then extra: [String]? = nil, vision: Bool = false)", in: device))
        #expect(prepare.contains("start(vision ? [] : [\(flag)])"), "\(prepare)")
        // A test's own arguments (a slowed analysis, a relaunch) never carry it. test01, 02, 04 and 06
        // left the UI tests in rebuild stage S6 (their checks are core and app tests now).
        for test in ["test03_"] {
            let body = try #require(AppSource.body(of: "func \(test)", in: device))
            #expect(!body.contains(flag), "\(test) watches its analysis with Vision")
        }

        // The speed measurement launches with `Self.arguments`, which leave it out.
        let performance = try AppSource.read("App/AlbumistUITests/PerformanceUITests.swift")
        let arguments = try #require(performance.firstMatch(of: /private static let arguments = \[([^\]]*)\]/))
        #expect(!String(arguments.1).contains("AnalysedLibrary"))
        let measured = try #require(AppSource.body(of: "func test3_AnalysisTime(", in: performance))
        #expect(!measured.contains(flag))

        // The first full analysis of ShowAndHandwritingUITests test1 runs in launches of its own.
        let show = try AppSource.read("App/AlbumistUITests/ShowAndHandwritingUITests.swift")
        let firstFinish = try #require(AppSource.body(of: "func test1_FirstFullAnalysisShowsItsHundredPercentOnce(", in: show))
        #expect(!firstFinish.contains(flag))
    }

    /// Every class that prepares the demo library for a test that does not test the analysis asks
    /// for the fixed results, so no group waits minutes for Vision there.
    @Test func everyPreparationAsksForTheAnalysedLibrary() throws {
        let flag = "UITestOnboarding.analysedLibrary"
        let files = ["AccessibilityUITests", "AlbumistFlowUITests", "AlbumistLockedUITests", "DeviceConditionUITests", "FrameUITests",
                     "PerformanceUITests", "PhotoGridUITests", "SearchUITests", "ShowAndHandwritingUITests", "WorldMapUITests"]
        var missing: [String] = []
        for file in files {
            let source = try AppSource.read("App/AlbumistUITests/\(file).swift")
            if !AppSource.code(source).contains(flag) { missing.append(file) }
        }
        #expect(missing.isEmpty, "\(missing)")
        // The argument the UI tests pass is the one the app's gate reads.
        let onboarding = try AppSource.read("App/AlbumistUITests/UITestOnboarding.swift")
        let core = try AppSource.read("Sources/AlbumistCore/Analysis/DemoAnalysis.swift")
        let passed = try #require(onboarding.firstMatch(of: /static let analysedLibrary = "([^"]+)"/))
        let read = try #require(core.firstMatch(of: /public static let argument = "([^"]+)"/))
        #expect(passed.1 == read.1)
    }
}
