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

    /// The fixed results are checked after a seed and in every later launch, and Vision's result clears the stamp.
    @Test func theLibraryIsCheckedInEveryLaunch() throws {
        var wrong: [String] = []
        let switchesSource = try AppSource.read("App/Albumist/Platform/UITestSwitches.swift")
        let switchCode = AppSource.code(switchesSource)
        #expect(switchCode.contains("?? stampClearing(real)"))
        #expect(switchCode.contains("if rebuildsDatabase, !analysedLibrary { UserDefaults.standard.removeObject(forKey: DemoAnalysis.stampKey) }"))
        // The library is checked against the table after a seed and in every later launch.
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

    /// BEFUNDE Z44 (night run 46722226192): the check after a fresh seed did not end within 8 minutes
    /// at utility priority, the test ended the app, and the demo library stayed written but
    /// unanalysed for every later preparation. The check runs at the priority of the work it holds
    /// up and says how far it came; a later launch starts the analysis the seed never started.
    @Test func anInterruptedSeedIsFinishedAndItsCheckIsNotHeldBack() throws {
        let analyzer = try AppSource.read("App/Albumist/Platform/UITestAnalysedLibrary.swift")
        let check = try #require(AppSource.body(of: ["enum AnalysedLibraryCheck", "static func run("], in: analyzer))
        let checkCode = AppSource.code(check, keepStrings: true)
        #expect(checkCode.contains("Task.detached(priority: .userInitiated)"), "\(check)")
        #expect(!checkCode.contains(".utility") && !checkCode.contains(".background"), "\(check)")
        let begin = try #require(checkCode.range(of: "noteLoadStep(\"demo-check-begin\")"))
        let detached = try #require(checkCode.range(of: "Task.detached("))
        let read = try #require(checkCode.range(of: "noteLoadStep(\"demo-check-read-"))
        let end = try #require(checkCode.range(of: "noteLoadStep(\"demo-check-end\")"))
        let refused = try #require(checkCode.range(of: "AnalysedLibraryAnalyzer.refuse("))
        #expect(begin.upperBound < detached.lowerBound && detached.upperBound < read.lowerBound && read.upperBound < end.lowerBound
                && end.upperBound < refused.lowerBound, "\(check)")

        // The seed: the flag, the step, the check, then `isDone`, the marker and the analysis, no await
        // between the last three.
        let demo = try AppSource.read("App/Albumist/Platform/DemoLibrary.swift")
        let seed = AppSource.code(try #require(AppSource.body(of: "func seed(then model:", in: demo)), keepStrings: true)
        let flag = try #require(seed.range(of: "forKey: \"demo.seeded\")"))
        let written = try #require(seed.range(of: "noteLoadStep(\"demo-written\")"))
        let checked = try #require(seed.range(of: "AnalysedLibraryCheck.run("))
        let done = try #require(seed.range(of: "isDone = true"))
        let marker = try #require(seed.range(of: "UserDefaults.standard.set(true, forKey: Self.analysisStartedKey)"))
        let start = try #require(seed.range(of: "model.startAnalysis(cause: .tap)"))
        #expect(flag.upperBound < written.lowerBound && written.upperBound < checked.lowerBound && checked.upperBound < done.lowerBound
                && done.upperBound < marker.lowerBound && marker.upperBound < start.lowerBound, "\(seed)")
        #expect(!seed[done.upperBound..<start.lowerBound].contains("await"))
        #expect(AppSource.code(demo, keepStrings: true).contains("static let analysisStartedKey = \"demo.analysisStarted\""))

        // A later launch with the analysed library: the check first, then the analysis the seed never
        // started, marked so it starts once; only for a library seeded before this launch.
        let switches = try AppSource.read("App/Albumist/Platform/UITestSwitches.swift")
        let launch = AppSource.code(try #require(AppSource.body(of: "static func didLaunch(", in: switches)), keepStrings: true)
        let branch = try #require(launch.range(of: "if analysedLibrary, !emptyLibrary, seededBefore {"))
        let launchCheck = try #require(launch.range(of: "await AnalysedLibraryCheck.run(DemoLibrary.analysisTable())"))
        let unstarted = try #require(launch.range(of: "if !DemoLibrary.analysisStarted {"))
        let resumedStep = try #require(launch.range(of: "noteLoadStep(\"demo-analysis-resumed\")"))
        let resumedMark = try #require(launch.range(of: "UserDefaults.standard.set(true, forKey: DemoLibrary.analysisStartedKey)"))
        let resumed = try #require(launch.range(of: "model.startAnalysis(cause: .tap)"))
        #expect(branch.upperBound < launchCheck.lowerBound && launchCheck.upperBound < unstarted.lowerBound
                && unstarted.upperBound < resumedStep.lowerBound && resumedStep.upperBound < resumedMark.lowerBound
                && resumedMark.upperBound < resumed.lowerBound, "\(launch)")
        #expect(launch.components(separatedBy: "DemoLibrary.analysisStarted {").count == 2, "one resume only")
        #expect(try Self.onlyInDebugSimulator("DemoLibrary.analysisStarted", in: "App/Albumist/Platform/UITestSwitches.swift").isEmpty)

        // The UI test prints the card's line and the app's steps when the seed holds it up.
        let onboarding = try AppSource.read("App/AlbumistUITests/UITestOnboarding.swift")
        let created = AppSource.code(try #require(AppSource.body(of: "static func demoLibraryCreated(", in: onboarding)))
        #expect(created.contains("if !created {") && created.contains("UITestStalls.report()"), "\(created)")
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
        #expect(seed.contains("DemoLibraryPlan.plan()") && seed.contains("Self.items(part, sources: sources, rng: rng)"))
        #expect(!AppSource.code(demo).contains("func specs("), "the specs live in the plan only")
        let images = try AppSource.read("App/Albumist/Platform/DemoLibrary+Images.swift")
        let items = try #require(AppSource.body(of: "nonisolated static func items(", in: images))
        #expect(items.contains("name = planned.name"))
        #expect(AppSource.code(items).components(separatedBy: "name: name").count - 1 == 3, "every photo takes the plan's name")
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
