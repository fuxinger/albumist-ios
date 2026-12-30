import Foundation
import Testing
import AlbumistTestSupport

/// The check of 28.12.2026 "Pause, Sperren, Neustart, Hintergrund" (findings Z633 to Z640, Z602): what only the app's own code does, read here,
/// as iOS starts no night and no notification in a test. The rules behind it have their own tests (`AnalysisRunEndTests`,
/// `PauseStopsWorkTests`, `DataSafetyTests`).
@Suite struct NightAndPauseSourceTests {
    private static let model = "App/Albumist/Model/AppModel.swift"

    private static func body(_ declaration: String, in file: String = model) throws -> String {
        try #require(AppSource.body(of: declaration, in: AppSource.code(try AppSource.read(file))), "\(declaration)")
    }

    private static func order(_ text: String, _ parts: String...) -> Bool {
        var from = text.startIndex
        for part in parts {
            guard let found = text.range(of: part, range: from..<text.endIndex) else { return false }
            from = found.upperBound
        }
        return true
    }

    /// Z633: asked for only at the end of a run, no night came for a first analysis that never ends before iOS closes the app, and none
    /// after a night iOS broke off.
    @Test func theNextNightIsAskedForFirst() throws {
        #expect(Self.order(try Self.body("private func startAnalysisNow("), "startTicks(run: generation)", "BackgroundWork.scheduleRefinement()",
                           "analysisTask = Task {", "BackgroundWork.scheduleRefinement()"))
        #expect(Self.order(try Self.body("static func register()", in: "App/Albumist/Platform/BackgroundWork.swift"),
                           "submitRefinement()", "AppModel.shared.runBackgroundRefinement()", "submitRefinement()", "setTaskCompleted"))
    }

    /// Z634: opened during the refinement, the app goes on once that ends unfinished.
    @Test func theAppGoesOnAfterTheRefinement() throws {
        #expect(Self.order(try Self.body("private func startAnalysisNow("),
                           "if analysis.refining, cause.startsRun(pausedByUser: analysis.pausedByUser) { startHeldByRefinement = true }",
                           "guard !analysis.isRunning"))
        #expect(try Self.body("func sceneBecameActive()").contains("if analysis.refining { startHeldByRefinement = true }"))
        let pass = try Self.body("private func refinePass(")
        #expect(Self.order(pass, "end.goesOnInApp(startHeld: startHeldByRefinement)", "startHeldByRefinement = false",
                           "analysis.needsResume = goesOn || end.needsResume(afterRefinement: analysis.needsResume)",
                           "analysis.isRunning = false", "if goesOn { goOnAfterRefinement(generation) }", "await refreshDerived()",
                           "if goesOn { goOnAfterRefinement(generation) }"))
        let goesOn = try Self.body("private func goOnAfterRefinement(")
        #expect(goesOn.contains("applicationState == .active") && goesOn.contains("runMayStartNow") && goesOn.contains("startAnalysis()"))
    }

    /// Z636: most of what stops a start passes (a full iPhone); "Neu aufbauen" alone threw hours of analysis away.
    @Test func aFailedStartIsTriedAgain() throws {
        #expect(Self.order(try Self.body("func sceneBecameActive()"), "if case .failed(_, isDamaged: false) = phase {", "await startAgain()", "return"))
        #expect(try !Self.body("func startAgain(").contains("quarantine"))
        let view = try Self.body("struct StartFailedView: View", in: "App/Albumist/Views/RootView.swift")
        #expect(Self.order(view, "if isDamaged {", "rebuild()", "} else {", "startAgain()", ".borderedProminent", "rebuild()"))
    }

    /// Z792: the night tries a failed start again too, without a run of the app's; and only a database that is gone takes the mark of the
    /// unfinished analysis with it.
    @Test func theNightTriesAFailedStartAgain() throws {
        #expect(Self.order(try Self.body("private func refine() async"), "if case .failed(_, isDamaged: false) = phase { await startAgain(analyses: false) }",
                           "if phase == .loading { await bootstrap() }"))
        #expect(Self.order(try Self.body("private func startOver("), "LibraryChangeWatcher.shared.start()", "if analyses { startAnalysis() }"))
        #expect(Self.order(try Self.body("func rebuildAfterFailure()"), "AlbumistStore.quarantineDatabase(at: url)",
                           "if !FileManager.default.fileExists(atPath: url.path) { AnalysisMarker.reset() }", "await startOver()"))
    }

    /// Z637: the paused card after a restart stands where it stood.
    @Test func thePausedCardKeepsItsNumbers() throws {
        #expect(Self.order(try Self.body("private func restorePause()"), "analysis.widths = point.widths ?? .standard",
                           "analysis.resumed = Self.resumed(from: point)", "analysis.stoppedAt = ", "analysisBar = analysis.shownOverall", "updateCard()"))
    }

    /// Z638: a short look for new photos leaves no mark of an unfinished analysis.
    @Test func aQuickCheckLeavesNoMark() throws {
        #expect(Self.order(try Self.body("private func receive("),
                           "if analysis.kind != .check || runShowedBar || !isQuickCheck {", "AnalysisMarker.unfinished = .init("))
    }

    /// Z639, Z640: finished in the night it is said without a sound, and "wartet auf dich" never stands beside "fertig".
    @Test func theNotificationsSayWhatIs() throws {
        #expect(Self.order(try Self.body("private func refinePass("),
                           "let finishedAway = end.isFinished && (AnalysisMarker.unfinished != nil || !AnalysisMarker.completedOnce)",
                           "AnalysisMarker.finished()",
                           "if finishedAway { ContinuedAnalysis.notifyFinished(openSuggestions: openProposals.count, quietly: true) }"))
        // Also of a run begun in the app that gets done only in that window (Z792).
        #expect(Self.order(try Self.body("private func refinePass("), "isAwaitedByRefinement = true", "await runsEnded()", "isAwaitedByRefinement = false"))
        #expect(try AppSource.code(AppSource.read(Self.model)).contains("openSuggestions: openProposals.count, quietly: isAwaitedByRefinement)"))
        let file = "App/Albumist/Platform/ContinuedAnalysis.swift"
        #expect(Self.order(try Self.body("static func notifyFinished(", in: file), "applicationState != .active", "forgetPausedNotification()",
                           "if quietly { content.interruptionLevel = .passive } else { content.sound = .default }"))
        #expect(try Self.body("static func sceneChanged(", in: file).contains("if onScreen { forgetPausedNotification() }"))
        #expect(try Self.body("private static func forgetPausedNotification()", in: file).contains("withIdentifiers: [pausedIdentifier]"))
    }

    /// Z602: "Analyse neu aufbauen" deletes the databases set aside as well, and the start those older than a month.
    @Test func whatWasSetAsideGoes() throws {
        #expect(try Self.body("func resetAnalysis() async -> Bool").contains("AlbumistStore.forgetQuarantined(at: url)"))
        #expect(Self.order(try Self.body("private func load()"), "self.store = store",
                           "AlbumistStore.forgetQuarantined(at: real, olderThan: AlbumistStore.quarantineStays)"))
    }

    /// Z797: work of the lowest priority must not hold what the main thread waits for. The start's tidying up built a date formatter in the
    /// background, the first of the process: it held the system's time zones, and the start page stood still for 11.6 s.
    @Test func workInTheBackgroundHoldsNothingTheStartWaitsFor() throws {
        let store = AppSource.code(try AppSource.read("Sources/AlbumistStore/Quarantine.swift"), keepStrings: true)
        for formatter in ["DateFormatter", "Calendar", "TimeZone"] { #expect(!store.contains(formatter), "\(formatter) sets up the time zones") }
        let forget = try #require(AppSource.body(of: "public static func forgetQuarantined(", in: store))
        #expect(Self.order(forget, "!aside.isEmpty else { return }", "quarantineStamp("), "nothing set aside, nothing to work out: \(forget)")
        // New work of this priority: look whether it formats a date, a number or a text, then add its file here.
        let background = try AppSource.swiftFiles(under: "App/Albumist").flatMap { file in
            AppSource.code(try AppSource.read(file)).components(separatedBy: "detached(priority: .background)").dropFirst().map { _ in
                (file as NSString).lastPathComponent
            }
        }
        #expect(background == ["AppModel.swift", "AppModel.swift"], "\(background)")
    }
}
