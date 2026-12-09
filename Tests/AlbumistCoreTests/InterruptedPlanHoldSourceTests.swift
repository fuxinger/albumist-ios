import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Flow test 5 ends the app while a plan runs and expects the card "Anlegen wurde unterbrochen".
/// The UI test hook lets a launch's first change in Photos through at once and makes every later
/// one wait. With the 30 s of `-AlbumistUITestSlowPlan` the app was ended 43 s after the plan
/// started on a Mac at load 333–494, the plan was done and no card came (UI run 48398130511).
/// Test 5 now holds every later change until the app is ended (`-AlbumistUITestHoldPlan`, 900 s);
/// the sorting show test keeps the 30 s, it waits for its album to land. The App does not build on
/// Linux, so these tests read its code (`AppSource`).
@Suite("Interrupted plan in UI runs: held until the app is ended (flow test 5)")
struct InterruptedPlanHoldSourceTests {
    static let switches = "App/Albumist/Platform/UITestSwitches.swift"
    static let services = "App/Albumist/Platform/UITestServices.swift"
    static let flowTest = "App/AlbumistUITests/AlbumistFlowUITests.swift"

    static func code(_ path: String) throws -> String {
        AppSource.code(try AppSource.read(path), keepStrings: true)
    }

    /// The hook: a switch inert outside UI runs (`flag`), read only by the photo library of UI
    /// runs, which waits 900 s with it and 30 s with the slow plan alone, never on a first change.
    @Test func theHookHoldsLaterChangesUntilTheAppIsEnded() throws {
        let switches = try Self.code(Self.switches)
        #expect(switches.contains("static let holdsPlan = flag(\"-AlbumistUITestHoldPlan\")"), "no switch that holds the plan")
        #expect(switches.contains("static let slowsPlan = flag(\"-AlbumistUITestSlowPlan\")"), "the slow plan of the other tests is gone")
        let services = try Self.code(Self.services)
        let wait = try #require(AppSource.body(of: ["struct UITestPhotoLibrary", "private static func beforeChange() async throws"],
                                               in: services), "no wait before a change")
        #expect(wait.contains("guard UITestSupport.slowsPlan || UITestSupport.holdsPlan, changes.next() > 1 else { return }"), "\(wait)")
        #expect(wait.contains("try await Task.sleep(for: .seconds(UITestSupport.holdsPlan ? 900 : 30))"), "\(wait)")
        var readers: [String: Int] = [:]
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            let count = try Self.code(path).components(separatedBy: "UITestSupport.holdsPlan").count - 1
            if count > 0 { readers[path] = count }
        }
        #expect(readers == [Self.services: 2], "\(readers)")
    }

    /// Test 5 starts its plan with the hold and opens the app again without it, so "Fehlendes
    /// erneut versuchen" runs at full speed. Read as text: the UI test file has regex literals,
    /// which `AppSource.code` does not tell apart.
    @Test func flowTestFiveEndsTheAppDuringAHeldPlan() throws {
        let file = try AppSource.read(Self.flowTest)
        let start = try #require(file.range(of: "func test5_InterruptedPlanCanBeLeftAndRetried() {"), "flow test 5 is gone")
        let next = file.range(of: "\n    func ", range: start.upperBound..<file.endIndex)?.lowerBound ?? file.endIndex
        let test = String(file[start.upperBound..<next])
        #expect(test.contains("prepare(\"test5\", then: [\"-AlbumistUITestHoldPlan\"])"), "\(test)")
        #expect(!test.contains("prepare(\"test5\", then: [\"-AlbumistUITestSlowPlan\"])"), "\(test)")
        let end = try #require(test.range(of: "UITestAppEnd.end(app, \"during the plan\")"), "test 5 does not end the app during the plan")
        let card = try #require(test.range(of: "anything(\"Anlegen wurde unterbrochen\")"), "test 5 does not look for the card")
        let relaunch = String(test[end.upperBound..<card.lowerBound])
        #expect(relaunch.contains("\n        launch()\n"), "the relaunch is not a plain launch: \(relaunch)")
    }
}
