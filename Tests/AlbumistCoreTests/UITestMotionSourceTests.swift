import Foundation
import Testing
import AlbumistTestSupport

/// Animations off in the UI tests (A100 1b, `-AlbumistUITestNoAnimations`), read as source: the app
/// and the UI tests build only on a Mac. The switch must never reach a release build, every launch
/// of a debug build gets it (`UITestAppEnd.launch`), and the tests that check motion or measure
/// keep the app's animations (`UITestMotion.motionTests`). `UITestMotionTests` (Linux) checks the
/// decision itself.
@Suite("Animations in the UI tests (source)")
struct UITestMotionSourceTests {
    /// The app: one switch, read in a UI run of a debug build only, and one modifier on the root view
    /// that takes every transaction's animation away, compiled in debug builds only.
    @Test func theAppTakesTheAnimationsAwayOnlyInADebugUIRun() throws {
        let switches = AppSource.code(try AppSource.read("App/Albumist/Platform/UITestSwitches.swift"), keepStrings: true)
        #expect(switches.contains("static let disablesAnimations = flag(\"-AlbumistUITestNoAnimations\")"))
        #expect(switches.contains("isRunning && ProcessInfo.processInfo.arguments.contains(name)"), "flag() asks for a UI run")
        let motion = AppSource.code(try AppSource.read("App/AlbumistUITests/UITestMotion.swift"), keepStrings: true)
        #expect(motion.contains("static let off = \"-AlbumistUITestNoAnimations\""))

        let appSource = try AppSource.read("App/Albumist/App/AlbumistApp.swift")
        let app = AppSource.code(appSource)
        // On the window's root view, before anything else the window shows.
        let body = AppSource.code(try #require(AppSource.body(of: "var body: some Scene", in: appSource)))
        let root = try #require(body.range(of: "RootView()"))
        let modifier = try #require(body.range(of: ".uiTestAnimations()"))
        let task = try #require(body.range(of: ".task {"))
        #expect(root.upperBound < modifier.lowerBound && modifier.upperBound < task.lowerBound)
        #expect(app.components(separatedBy: ".uiTestAnimations()").count == 2, "applied once")
        // The modifier: the switch, then no animation and no `.animation(_:value:)` below it.
        let function = AppSource.code(try #require(AppSource.body(of: "func uiTestAnimations()", in: appSource)))
        for needle in ["if UITestSupport.disablesAnimations {", "transaction.animation = nil", "transaction.disablesAnimations = true"] {
            #expect(function.contains(needle), "\(needle)")
        }
        // Only in debug builds: the release build gets the view as it is.
        #expect(AnalysedLibrarySourceTests.conditions(around: "transaction.animation = nil", in: appSource) == [["DEBUG"]])
        #expect(AnalysedLibrarySourceTests.conditions(around: "UITestSupport.disablesAnimations {", in: appSource) == [["DEBUG"]])
        // Nowhere else in the app.
        var users: [String] = []
        for file in AppSource.swiftFiles(under: "App/Albumist") where AppSource.code(try AppSource.read(file)).contains("disablesAnimations") {
            users.append(file)
        }
        // But the passport's moment (E30-109) opens and closes without the system's slide, for everybody: it has a way in of its own.
        // And the film from the start page's photo (A204): its album comes and goes with the page (`TravelBookStage`).
        // And the globe and the passport out of the start page's tiles (A197): the page brings its own way (`TileOpening`).
        // And the journey seen again from the settings (A195): it fades by itself, and one that runs by itself stands still in UI runs.
        #expect(users == ["App/Albumist/App/AlbumistApp.swift", "App/Albumist/Model/TimeJourneyShow.swift",
                          "App/Albumist/Platform/UITestSwitches.swift", "App/Albumist/Views/Journey/JourneyPlaces.swift",
                          "App/Albumist/Views/Start/PassportMomentGate.swift", "App/Albumist/Views/Start/Stage/TravelStageFlight.swift",
                          "App/Albumist/Views/Start/Tile/TileStill.swift"], "\(users)")
    }

    /// Every launch goes through `UITestAppEnd.launch`, which adds the switch after the watch file
    /// and before the launch record, so the record shows it.
    @Test func everyLaunchGetsTheSwitchInOnePlace() throws {
        let helper = try AppSource.read("App/AlbumistUITests/UITestAppEnd.swift")
        let launch = AppSource.code(try #require(AppSource.body(of: "static func launch(_ app: XCUIApplication", in: helper)))
        var order: [Range<String.Index>] = []
        for needle in ["end(app)", "app.launchArguments += UITestStalls.arguments(besides: app.launchArguments)",
                       "app.launchArguments += UITestMotion.arguments(besides: app.launchArguments)",
                       "UITestLaunchRecord.shared.launching(app.launchArguments)", "app.launch()"] {
            order.append(try #require(launch.range(of: needle), "\(needle)"))
        }
        #expect(zip(order, order.dropFirst()).allSatisfy { $0.upperBound <= $1.lowerBound }, "\(launch)")
        // No test file sets the switch or the marker by hand.
        for file in AppSource.swiftFiles(under: "App/AlbumistUITests") where file != "App/AlbumistUITests/UITestMotion.swift" {
            let code = AppSource.code(try AppSource.read(file), keepStrings: true)
            #expect(!code.contains("-AlbumistUITestNoAnimations") && !code.contains("-AlbumistUITestKeepAnimations"), "\(file)")
            #expect(!code.contains("UITestMotion.off") && !code.contains("UITestMotion.keep"), "\(file)")
        }
    }

    /// Each test of `motionTests` exists, and each launch of its class carries the class's marker
    /// (`UITestMotion.markers(for: name)`), so it keeps the animations from its first launch on.
    @Test func theMotionTestsKeepTheAnimationsInEveryLaunch() throws {
        let motion = AppSource.code(try AppSource.read("App/AlbumistUITests/UITestMotion.swift"), keepStrings: true)
        let list = try #require(motion.components(separatedBy: "static let motionTests: Set<String> = [").dropFirst().first?
            .components(separatedBy: "\n    ]").first)
        let entries = list.split(separator: "\"").enumerated().filter { $0.offset % 2 == 1 }.map { String($0.element) }
        #expect(entries.count >= 8, "\(entries)")
        let files = AppSource.swiftFiles(under: "App/AlbumistUITests")
        var classes = Set<String>()
        for entry in entries {
            let parts = entry.split(separator: "/").map(String.init)
            let type = parts[0]
            classes.insert(type)
            let declaring = try files.filter { AppSource.code(try AppSource.read($0)).contains("final class \(type): XCTestCase") }
            #expect(declaring.count == 1, "\(type): \(declaring)")
            if parts.count == 2 {
                let tests = try files.filter { file in
                    try file.contains(type) && AppSource.code(AppSource.read(file)).contains("func \(parts[1])(")
                }
                #expect(tests.count == 1, "\(entry): \(tests)")
            }
        }
        for type in classes.sorted() {
            let source = try files.filter { $0.hasSuffix("/\(type).swift") }.map { AppSource.code(try AppSource.read($0)) }.joined()
            let assignments = source.components(separatedBy: "app.launchArguments = ").dropFirst()
            #expect(!assignments.isEmpty, "\(type)")
            for assignment in assignments {
                let statement = assignment.components(separatedBy: "UITestAppEnd.launch(app").first ?? assignment
                #expect(statement.contains("UITestMotion.markers(for: name)"), "\(type): \(statement)")
            }
        }
    }
}
