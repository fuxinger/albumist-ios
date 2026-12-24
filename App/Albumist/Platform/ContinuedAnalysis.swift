import BackgroundTasks
import Foundation
import os
import AlbumistCore
import AlbumistEngine
import UIKit
import UserNotifications

/// iOS 26 continued processing: a long analysis keeps running after the user leaves the app,
/// and the system shows its progress on the Lock Screen and in the Dynamic Island. When it
/// ends while Albumist is in the background, a local notification says so.
///
/// Device tests 15.11.:
/// - The bar appeared only for the first analysis of an app session. Every request used the
///   same identifier, and iOS never runs an identifier a second time (Apple DTS); `submit`
///   does not report that. Now every request has its own identifier under the prefix that
///   Info.plist permits (`app.albumist.ios.analysis.*`) and its own handler.
/// - "Vorgang fehlgeschlagen": iOS takes a task whose progress stands still for an
///   unresponsive app and ends it as failed. The progress now moves at least every ten
///   seconds (`ContinuedTaskHeartbeat`), also during a break for heat or battery, and it is
///   reported off the main thread, so a busy main thread cannot stop it either. If iOS still
///   ends the time, the task is not reported as failed (the analysis is not lost) and a
///   notification says that it goes on in the app.
/// The analysis as the task sees it: written on the main actor whenever it changes, read by
/// the task's own loop off the main thread. At file scope, so it is not tied to the main actor.
private struct ContinuedTaskShared: Sendable {
    var running = false
    var fraction = 0.0
    var subtitle = ""
    /// What the Lock Screen says once the run has ended: iOS keeps showing the task's last
    /// title after it is completed, and "analysiert deine Fotos" stayed there although the
    /// analysis had stopped (device test 15.11. 22:57).
    var endTitle = ""
    var endSubtitle = ""
    var endedComplete = false
    /// Albumist is on screen (set with every scene change, read when iOS ends the time).
    var onScreen = true
    /// Where the run stands, for "Öffne Albumist, dann geht es bei 2.431 von 5.683 Fotos
    /// weiter." (M4, T10) when iOS ends the time.
    var waitBody = ""
    /// The latest run's number (`BackgroundTimeGate.run`): a task shows only the run it was asked for.
    var run = 0
}

/// Completes the system task exactly once (the loop and the expiration may race).
private final class ContinuedTaskBox: @unchecked Sendable {
    let task: BGContinuedProcessingTask
    private let done = OSAllocatedUnfairLock(initialState: false)

    init(task: BGContinuedProcessingTask) { self.task = task }

    func complete(success: Bool) -> Bool {
        let first = done.withLock { isDone -> Bool in
            if isDone { return false }
            isDone = true
            return true
        }
        if first { task.setTaskCompleted(success: success) }
        return first
    }
}

@MainActor
enum ContinuedAnalysis {
    /// Whether iOS lets the analysis go on in the background, for the analysis card (S8, P3-08):
    /// its Details say "Läuft im Hintergrund weiter, dort aber langsamer" only while the task
    /// really runs (a successful `submit` is not enough: with `strategy = .fail` iOS can still
    /// refuse it). After iOS refused, the card itself says "Läuft, solange Albumist offen ist"
    /// in place of the finish time.
    enum Status: Equatable { case idle, running, refused }

    /// Mirrored into `AppModel.analysisBackground` by the card's tick (this is not observable).
    private(set) static var status: Status = .idle

    /// The system runs one of our tasks right now (progress is on the Lock Screen).
    static var isActive: Bool { status == .running }
    /// The last request, so a refused or pending one is not repeated with every progress step.
    private static var lastRequest: Date?
    /// Why the latest run started, and whether it may ask (only a run the user started: App
    /// Store review 29.11.2026, 2.5.4; `BackgroundTimeGate`).
    private(set) static var gate = BackgroundTimeGate()

    /// A new identifier for every request, under the prefix Info.plist permits.
    nonisolated static func makeIdentifier() -> String {
        AppInfo.continuedAnalysisTaskPrefix + "." + UUID().uuidString
    }

    nonisolated static var title: String { String(localized: "Albumist analysiert deine Fotos") }

    nonisolated private static let shared = OSAllocatedUnfairLock(initialState: ContinuedTaskShared())

    /// Called whenever the analysis state or its finish time changes (`AppModel`).
    static func publish(_ analysis: AppModel.AnalysisState, finish: FinishEstimate?) {
        // Every run counts for the battery use, the overnight refinement too.
        BatteryLog.analysisChanged(analysis)
        if !analysis.isRunning { gate.runEnded() }
        // The overnight refinement seen in the app is not the run a task shows: a task of a run
        // in the app that has not seen its end yet must not take over its bar (review of d744b74).
        guard !analysis.refining else { return }
        // The text only while a task shows it (the state changes several times a second).
        let running = analysis.isRunning, fraction = analysis.shownOverall
        let text = isActive && running ? subtitle(analysis, finish: finish) : ""
        let ending = running ? nil : ending(analysis)
        let waitBody = running ? Self.waitBody(analysis.position) : ""
        shared.withLock {
            if running { $0.waitBody = waitBody }
            $0.running = running
            // The bar keeps where the run got to (a run that ended has no stage, so 0).
            if running { $0.fraction = fraction }
            if !text.isEmpty { $0.subtitle = text }
            if let ending {
                $0.endTitle = ending.title
                $0.endSubtitle = ending.subtitle
                $0.endedComplete = ending.complete
            }
        }
    }

    /// A run starts (`AppModel.startAnalysisNow`; the overnight refinement with `.automatic`),
    /// right after `isRunning` is set: its cause decides whether it may ask for background time.
    static func runStarted(cause: AnalysisStartCause) {
        let run = gate.runStarted(cause: cause)
        shared.withLock { $0.run = run }
        logRunStart()
    }

    /// The diagnostic report's "last run start" (kept across launches).
    private static func logRunStart() {
        let stamp = ISO8601DateFormatter().string(from: Date())
        BackgroundRunLog.update { $0.lastRunStart = "\(stamp) \(gate.summary)" }
    }

    /// Called with every scene change (`AlbumistApp`).
    static func sceneChanged(onScreen: Bool) {
        shared.withLock { $0.onScreen = onScreen }
        BatteryLog.sceneChanged(onScreen: onScreen)
    }

    /// Asks for background time for the running analysis. Only for a run the user started
    /// (`BackgroundTimeGate`: Apple asks for a person's action) and only while the app is on
    /// screen (iOS starts these tasks from the foreground); repeated calls do nothing while a
    /// task runs or a request was made less than a minute ago.
    static func begin() {
        MainThreadWatch.shared.section("background time request") { beginNow() }
    }

    private static func beginNow() {
        let analysis = AppModel.shared.analysis
        guard gate.mayAsk(running: analysis.isRunning, refining: analysis.refining) else { return }
        guard !isActive, UIApplication.shared.applicationState == .active else { return }
        if let lastRequest, Date().timeIntervalSince(lastRequest) < 60 { return }
        lastRequest = Date()
        let run = gate.asked()
        logRunStart()
        // A new request: what iOS said to an earlier one no longer holds for the card.
        if status == .refused { status = .idle }
        let identifier = makeIdentifier()
        BackgroundRunLog.update { $0.requested += 1 }
        guard registerHandler(for: identifier, run: run) else {
            BackgroundRunLog.update { $0.refused += 1; $0.lastRefusal = "not registered" }
            status = .refused
            return
        }
        let request = BGContinuedProcessingTaskRequest(
            identifier: identifier,
            title: title,
            // The card's words (its Details): iOS gives work in the background less computing
            // power, and the text says so (P4-13, `ContinuedAnalysisTextTests`).
            subtitle: String(localized: "Läuft im Hintergrund weiter, dort aber langsamer")
        )
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Not supported (simulator, older device) or refused right now: the analysis is
            // held while the app is in the background and goes on when it is opened.
            let code = (error as NSError).code
            BackgroundRunLog.update { $0.refused += 1; $0.lastRefusal = "submit error \(code)" }
            status = .refused
        }
    }

    /// One handler per identifier, registered right before the request (a handler can be
    /// registered only once per identifier, and only a registered one is started).
    /// Nonisolated on purpose: iOS calls the handler on a background queue, and a closure
    /// made on the main actor would be checked for the main thread there and stop the app.
    nonisolated private static func registerHandler(for identifier: String, run taskRun: Int) -> Bool {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            run(task, for: taskRun)
        }
    }

    private static func started() {
        status = .running
        lastRequest = nil
        let analysis = AppModel.shared.analysis
        BackgroundRunLog.update {
            $0.started += 1
            $0.lastStart = Date()
            $0.lastStartProgress = analysis.shownOverall
        }
        publish(analysis, finish: AppModel.shared.analysisFinish)
    }

    /// `fraction`: the real progress of the analysis at that moment (not the bar's heartbeat).
    private static func ended(_ how: String, fraction: Double) {
        status = .idle
        lastRequest = nil
        // iOS may hold the app right after: the battery stretch ends at its last reading.
        if how == "expired" { BatteryLog.backgroundTimeEnded() }
        let state = BackgroundRunLog.deviceState()
        BackgroundRunLog.update {
            $0.lastEnd = Date()
            $0.lastEndReason = how
            $0.lastEndProgress = fraction
            $0.lastEndState = state
        }
    }

    /// Nonisolated: the system calls the handler on a background queue. `taskRun`: the run the
    /// request was for; a run that starts after it is not shown on this task.
    nonisolated private static func run(_ task: BGTask, for taskRun: Int) {
        guard let continued = task as? BGContinuedProcessingTask else {
            task.setTaskCompleted(success: false)
            return
        }
        let box = ContinuedTaskBox(task: continued)
        Task { @MainActor in started() }
        let monitor = Task.detached(priority: .userInitiated) {
            box.task.progress.totalUnitCount = ContinuedTaskHeartbeat.units
            var heartbeat = ContinuedTaskHeartbeat(start: Date())
            var shownSubtitle = ""
            while !Task.isCancelled {
                let state = shared.withLock { $0 }
                let shows = BackgroundTimeGate.taskShows(run: taskRun, current: state.run, running: state.running)
                switch heartbeat.step(now: Date(), running: shows, fraction: state.fraction) {
                case .report(let units):
                    box.task.progress.completedUnitCount = units
                    if shows, !state.subtitle.isEmpty, state.subtitle != shownSubtitle {
                        shownSubtitle = state.subtitle
                        box.task.updateTitle(title, subtitle: state.subtitle)
                    }
                case .finish:
                    // Finished, paused by the user, or stopped: done, no failure. The text says
                    // which, and only a finished analysis shows a full circle.
                    if !state.endTitle.isEmpty {
                        box.task.updateTitle(state.endTitle, subtitle: state.endSubtitle)
                    }
                    if state.endedComplete {
                        box.task.progress.completedUnitCount = ContinuedTaskHeartbeat.units
                    }
                    if box.complete(success: true) {
                        let fraction = state.fraction
                        await MainActor.run { ended("finished", fraction: fraction) }
                    }
                    return
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        // iOS ended the background time anyway (heavy load, very hot, the user stopped it).
        // `success` tells iOS what to do with the task, not whether the work succeeded
        // (Apple DTS): the analysis is not lost, so no failure is asked for. iOS holds the app,
        // and the run goes on where it was when Albumist is opened; a notification says so.
        continued.expirationHandler = {
            monitor.cancel()
            // Posted here, before the task is handed back: right after it, iOS may hold the
            // app, and work queued for the main thread would wait until Albumist is opened.
            let state = shared.withLock { $0 }
            let shows = BackgroundTimeGate.taskShows(run: taskRun, current: state.run, running: state.running)
            if shows, !state.onScreen { postPausedNotification(body: state.waitBody) }
            if box.complete(success: true) {
                Task { @MainActor in ended("expired", fraction: state.fraction) }
            }
        }
    }

    /// The Lock Screen text once a run has ended, by how it ended.
    static func ending(_ analysis: AppModel.AnalysisState) -> (title: String, subtitle: String, complete: Bool) {
        let report = analysis.lastReport
        if !analysis.needsResume, let report, report.isComplete {
            // Point 5: "Analyse fertig" / "216 Vorschläge" (the suggestions of this run).
            let subtitle = report.proposals > 0
                ? String(localized: "\(report.proposals) Vorschläge")
                : String(localized: "Öffne Albumist, um die Vorschläge zu prüfen.")
            return (String(localized: "Analyse fertig"), subtitle, true)
        }
        if !analysis.needsResume, report?.pausedBecause == .userPaused {
            return (String(localized: "Analyse pausiert"), String(localized: "Öffne Albumist, um sie fortzusetzen."), false)
        }
        return (String(localized: "Analyse wartet auf dich"), waitBody(analysis.stoppedAt), false)
    }

    /// "Öffne Albumist, dann geht es bei 2.431 von 5.683 Fotos weiter." (M4); without a count
    /// "… genau dort weiter."
    static func waitBody(_ position: AnalysisCardState.Position?) -> String {
        guard let position, position.hasCount else { return String(localized: "Öffne Albumist, dann geht es genau dort weiter.") }
        return String(localized: "Öffne Albumist, dann geht es bei \(AnalysisText.count(position)) weiter.")
    }

    /// "46 % · fertig gegen 23:40": the share of the whole analysis the ring shows (`publish` hands it
    /// `shownOverall`), so the line and the ring tell the same (Fuchs' iPhone 16.12., Z244: "1.208 von 1.341
    /// Screenshots · gleich fertig", the running step at 90 %, beside a ring that looked full); without a time to
    /// trust "Analyse zu 46 % fertig". Also in a step without a count and while a run that goes on catches up,
    /// where the line said "Schritt 6 von 6" or "Macht da weiter, wo sie aufgehört hat" beside the ring.
    static func subtitle(_ analysis: AppModel.AnalysisState, finish: FinishEstimate?) -> String {
        if let waiting = analysis.waiting {
            return waiting == .batteryLow
                ? String(localized: "Wartet aufs Laden")
                : String(localized: "Wartet, bis dein iPhone abkühlt")
        }
        // A first run still reading the library (no step reported yet): its first step, the ring at its start.
        guard analysis.position != nil || analysis.resumeFrom != nil else {
            return String(localized: "Schritt \(1) von \(AnalysisStep.count)")
        }
        // Never 100 % while it runs, as the ring is never full then (`ContinuedTaskHeartbeat`).
        let percent = AnalysisPercent.percent(analysis.shownOverall, isComplete: false)
        return AnalysisText.lockScreen(percent: percent, finish: finish)
    }

    // MARK: Notification

    /// iOS ended the background time while the analysis was busy and Albumist was not on
    /// screen: says that nothing is lost and how it goes on.
    nonisolated private static func postPausedNotification(body: String) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Analyse wartet auf dich")
        content.body = body.isEmpty ? String(localized: "Öffne Albumist, dann geht es genau dort weiter.") : body
        let request = UNNotificationRequest(identifier: "analysis.paused", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// Only when the app is not on screen; inside the app the overview shows the result.
    /// With suggestions it carries the button "Vorschläge prüfen" (point 4), which opens them
    /// directly, like a tap on the notification itself (`NotificationRouter`).
    static func notifyFinished(openSuggestions: Int) {
        guard UIApplication.shared.applicationState != .active else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Analyse fertig")
        content.body = openSuggestions > 0
            ? String(localized: "\(openSuggestions) Vorschläge warten auf dich.")
            : String(localized: "Deine Fotos sind analysiert.")
        content.sound = .default
        if openSuggestions > 0 { content.categoryIdentifier = NotificationRouter.finishedCategory }
        let request = UNNotificationRequest(identifier: NotificationRouter.finishedIdentifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

/// Answers taps on Albumist's notifications: "Analyse fertig" and the reminders of trips (`TripReminderNotifications`). Set as the
/// notification center's delegate at launch (`AlbumistApp.init`), before iOS hands over the tap that opened the app.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = NotificationRouter()
    static let finishedIdentifier = "analysis.finished"
    static let finishedCategory = "analysis.finished"
    static let reviewAction = "analysis.review"

    /// The category with "Vorschläge prüfen", which opens the app (foreground), and the reminders'. All in one call: a second one would
    /// take the first ones' buttons away.
    static func register() {
        let center = UNUserNotificationCenter.current()
        let review = UNNotificationAction(identifier: reviewAction, title: String(localized: "Vorschläge prüfen"), options: [.foreground])
        let finished = UNNotificationCategory(identifier: finishedCategory, actions: [review], intentIdentifiers: [], options: [])
        center.setNotificationCategories([finished, TripReminderNotifications.notificationCategory])
        center.delegate = shared
    }

    /// The button and a tap on the notification itself both open the suggestions.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let category = response.notification.request.content.categoryIdentifier
        let action = response.actionIdentifier
        if category == TripReminderNotifications.category {
            guard let target = TripReminderNotifications.target(of: response.notification.request.content) else { return }
            return await Self.reminderTapped(target, action: action)
        }
        guard category == Self.finishedCategory,
              action == Self.reviewAction || action == UNNotificationDefaultActionIdentifier else { return }
        await MainActor.run { AppModel.shared.arrival = .page(.proposals) }
    }

    /// A trip's reminder: a tap opens the trip; "Nicht an diese Reise erinnern" leaves it out without opening Albumist.
    nonisolated private static func reminderTapped(_ target: TripReminderTarget, action: String) async {
        switch action {
        case UNNotificationDefaultActionIdentifier:
            await MainActor.run { AppModel.shared.arrival = .trip(target) }
        case TripReminderNotifications.muteAction:
            await MainActor.run { AppModel.shared.leaveOut(target) }
            await TripReminderNotifications.remove(of: target.trip)
        default:
            break
        }
    }

    /// While Albumist is open nothing is shown (the card says it); `notifyFinished` posts only
    /// outside the app anyway.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        []
    }
}
