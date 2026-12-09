import Foundation
import Testing
import AlbumistTestSupport

/// The steps of the app's start in the UI test's watch file (`AppModel.load`,
/// `MainThreadWatch.noteStartStep`), read as source: the app builds only on a Mac. The UI test prints
/// them with their clock (`UITestLifecycle.loadFact`), so a slow start shows which step took the time.
@Suite("Start steps in the UI test log (source)")
struct StartStepsSourceTests {
    /// BEFUNDE Z12 (PR #103, job 148277308090): after a relaunch the start's step "derived" took 45 s
    /// with the main thread free, and which await waited was not in the log. Every step the start
    /// writes, with the parts of "derived" (`refreshDerived`: the album check, the matches, the plans),
    /// is one the UI test prints (`UITestLifecycle.loadSteps`), each with the CPU seconds of the
    /// process (`noteStartStep`), and the parts are written only while the app starts.
    @Test func theStartSaysWhichPartTookTheTime() throws {
        let model = try AppSource.read("App/Albumist/Model/AppModel.swift")
        let load = AppSource.code(try #require(AppSource.body(of: "private func load() async", in: model)), keepStrings: true)
        #expect(load.contains("let step = MainThreadWatch.shared.noteStartStep"), "\(load)")
        let refresh = AppSource.code(try #require(AppSource.body(of: "func refreshDerived(afterFailure: Bool = false) async", in: model)),
                                     keepStrings: true)
        #expect(refresh.contains("let starting = phase == .loading")
                && refresh.contains("if starting { MainThreadWatch.shared.noteStartStep(name) }"), "\(refresh)")
        func names(_ call: String, in code: String) -> [String] {
            code.components(separatedBy: call + "(\"").dropFirst().compactMap { $0.components(separatedBy: "\")").first }
        }
        let steps = names("step", in: load)
        let parts = names("part", in: refresh)
        #expect(parts == ["derived-albums", "derived-matches", "derived-plans"], "in the order refreshDerived reaches them")
        // The album check, then the matches (`once.reopened`), then the plans (`once.undone`).
        for (earlier, later) in [("await reconcileManagedAlbums(quiet: true)", "part(\"derived-albums\")"),
                                 ("part(\"derived-albums\")", "part(\"derived-matches\")"),
                                 ("part(\"derived-matches\")", "await self?.reopenAfterRecheck(reopened)"),
                                 ("part(\"derived-plans\")", "await Purchases.shared.settleUndone(undone)"),
                                 ("part(\"derived-plans\")", "try await pipeline.derivedRefresh(")] {
            let first = try #require(refresh.range(of: earlier), "\(earlier)")
            let second = try #require(refresh.range(of: later), "\(later)")
            #expect(first.upperBound <= second.lowerBound, "\(earlier) before \(later)")
        }
        // The UI test prints exactly these steps (a step it does not know would be left out of the log).
        let lifecycle = try AppSource.read("App/AlbumistUITests/UITestLifecycle.swift")
        let list = try #require(lifecycle.firstMatch(of: /static let loadSteps: Set<String> = \[([^\]]*)\]/))
        let known = Set(String(list.1).components(separatedBy: "\"").enumerated().filter { $0.offset % 2 == 1 }.map(\.element))
        #expect(Set(steps + parts) == known, "written \(Set(steps + parts).sorted()), printed \(known.sorted())")
        #expect(steps.count == Set(steps).count && steps.first == "begin" && steps.contains("failed"), "\(steps)")
    }
}
