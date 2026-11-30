import Foundation
import Testing
import AlbumistEngine
import AlbumistTestSupport

/// App Store review 29.11.2026 (2.5.4): Apple wants `BGContinuedProcessingTaskRequest` submitted
/// "as a result of a person's action, such as tapping a button", but the app asked for every long
/// run, also the ones it started by itself (the start at launch, follow-ups, retries, changes in
/// Photos, the run that goes on when the app is opened again). Gap: no test tied the request to
/// the run's cause; `AnalysisStartCause.isUserInitiated` was used only at the start of a run, and
/// the later requests (every progress step, every return to the app) asked without it.
@Suite("Background time: only for runs the user started")
struct BackgroundTimeGateTests {
    typealias Cause = AnalysisStartCause

    private func started(_ cause: Cause) -> BackgroundTimeGate {
        var gate = BackgroundTimeGate()
        gate.runStarted(cause: cause)
        return gate
    }

    /// A tap ("Fortsetzen", the first analysis after the introduction, "Analyse neu aufbauen",
    /// another part of the library) and the user's own change (a trip split) may ask.
    @Test func runsTheUserStartedMayAsk() {
        for cause in [Cause.tap, .userChange] {
            #expect(started(cause).mayAsk(running: true, refining: false), "\(cause)")
        }
    }

    /// Everything the app starts by itself: launch, follow-up, retry, changes in Photos, the run
    /// that goes on on return, Shortcuts (an automation may start it). None may ask.
    @Test func runsTheAppStartedNeverAsk() {
        #expect(Cause.allCases.filter { !$0.isUserInitiated } == [.automatic])
        #expect(!started(.automatic).mayAsk(running: true, refining: false), "an automatic run asked for background time")
    }

    /// The cause is never stored: after the app was ended nothing is the user's, and the start at
    /// launch is automatic.
    @Test func afterARelaunchNoRunIsTheUsers() {
        let fresh = BackgroundTimeGate()
        #expect(fresh.cause == nil && fresh.ended)
        #expect(!fresh.mayAsk(running: true, refining: false))
        #expect(fresh.summary == "last run none this launch")
        var gate = fresh
        gate.runStarted(cause: .automatic)
        #expect(!gate.mayAsk(running: true, refining: false))
    }

    /// Pause ends the run: nothing asks until "Fortsetzen" (a tap) starts the next one.
    @Test func aPauseEndsTheRightToAsk() {
        var gate = started(.tap)
        gate.runEnded()
        #expect(!gate.mayAsk(running: true, refining: false), "a paused run asked")
        #expect(!gate.mayAsk(running: false, refining: false))
        gate.runStarted(cause: .tap)
        #expect(gate.mayAsk(running: true, refining: false), "Fortsetzen did not ask")
    }

    /// Leaving the app and coming back while the user's run is still going: the same run may ask
    /// again (iOS may have ended the time). A run that the app starts on return does not.
    @Test func comingBackAsksOnlyForTheUsersOwnRun() {
        var gate = started(.tap)
        let first = gate.asked()
        #expect(gate.askedForRun)
        #expect(gate.mayAsk(running: true, refining: false), "the user's run could not ask again on return")
        #expect(gate.asked() == first)
        gate.runEnded()
        gate.runStarted(cause: .automatic)
        #expect(!gate.mayAsk(running: true, refining: false), "the run that goes on on return asked")
        #expect(!gate.askedForRun)
    }

    /// A second run right after the user's (a follow-up within the task's idle gap): it may not
    /// ask, and the task iOS started for the first run does not show it.
    @Test func aSecondRunRightAfterIsNotCarriedOnTheUsersTask() {
        var gate = started(.tap)
        let taskRun = gate.asked()
        #expect(BackgroundTimeGate.taskShows(run: taskRun, current: gate.run, running: true))
        #expect(!BackgroundTimeGate.taskShows(run: taskRun, current: gate.run, running: false))
        gate.runEnded()
        gate.runStarted(cause: .automatic)
        #expect(!gate.mayAsk(running: true, refining: false))
        #expect(!BackgroundTimeGate.taskShows(run: taskRun, current: gate.run, running: true), "the follow-up rode on the user's task")
        // A second tap right after gets its own request and its own task.
        gate.runStarted(cause: .tap)
        #expect(gate.mayAsk(running: true, refining: false))
        #expect(gate.asked() == gate.run && gate.run == taskRun + 2)
    }

    /// The overnight refinement seen in the app never asks, also right after a run of the user's.
    @Test func theRefinementNeverAsks() {
        #expect(!started(.tap).mayAsk(running: true, refining: true))
        var gate = started(.tap)
        gate.runStarted(cause: .automatic)
        #expect(!gate.mayAsk(running: true, refining: true))
    }

    /// Requests queued behind a change in "Dein Zuhause" keep the user's cause.
    @Test func aQueuedStartKeepsTheUsersCause() {
        #expect(started(Cause.automatic.joined(with: .tap)).mayAsk(running: true, refining: false))
        #expect(!started(Cause.automatic.joined(with: .automatic)).mayAsk(running: true, refining: false))
    }

    /// The diagnostic report says who started the last run and whether it asked.
    @Test func theReportSaysWhoStartedTheRun() {
        var gate = started(.tap)
        #expect(gate.summary == "last run 1 tap (user), background time asked no, ended no")
        gate.asked()
        gate.runEnded()
        #expect(gate.summary == "last run 1 tap (user), background time asked yes, ended yes")
        gate.runStarted(cause: .automatic)
        #expect(gate.summary == "last run 2 automatic (app), background time asked no, ended no")
    }

    /// The App asks by this rule (it does not build on Linux, so its code is read without
    /// comments and strings). Each check goes red when that part of the fix is taken back.
    @Test func theAppAsksByThisRule() throws {
        let model = try AppSource.read("App/Albumist/Model/AppModel.swift")
        let continued = try AppSource.read("App/Albumist/Platform/ContinuedAnalysis.swift")
        func code(_ declaration: String, in source: String, file: String) throws -> String {
            AppSource.code(try #require(AppSource.body(of: declaration, in: source), "\(file): no \(declaration)"))
        }
        let start = try code("func startAnalysisNow(", in: model, file: "AppModel.swift")
        let startsWithCause = start.contains("ContinuedAnalysis.runStarted(cause: cause)")
        #expect(startsWithCause, "startAnalysisNow does not hand its cause to the gate")
        let refinement = try code("func refinePass(", in: model, file: "AppModel.swift")
        #expect(refinement.contains("ContinuedAnalysis.runStarted(cause: .automatic)"), "the refinement does not start as the app's run")
        // The only request, behind the gate as its first check.
        let begin = try code("func beginNow(", in: continued, file: "ContinuedAnalysis.swift")
        let firstGuard = begin.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.first { $0.hasPrefix("guard") }
        #expect(firstGuard == "guard gate.mayAsk(running: analysis.isRunning, refining: analysis.refining) else { return }")
        let requests = AppSource.swiftFiles(under: "App").filter { path in
            (try? AppSource.code(AppSource.read(path)).contains("BGContinuedProcessingTaskRequest(")) == true
        }
        #expect(requests == ["App/Albumist/Platform/ContinuedAnalysis.swift"], "background time is asked elsewhere: \(requests)")
        #expect(AppSource.code(continued).components(separatedBy: "BGContinuedProcessingTaskRequest(").count == 2)
        // The task shows only its own run; the end of a run ends the right to ask.
        #expect(AppSource.code(continued).components(separatedBy: "BackgroundTimeGate.taskShows(run: taskRun").count == 3)
        let publish = try code("static func publish(", in: continued, file: "ContinuedAnalysis.swift")
        #expect(publish.contains("if !analysis.isRunning { gate.runEnded() }"))
        // The diagnostic report carries the last run's start.
        let log = try AppSource.read("App/Albumist/Platform/BackgroundRunLog.swift")
        #expect(AppSource.code(log, keepStrings: true).contains("last run start"))
    }
}
