import Foundation
import Synchronization
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistWorldMap
import AlbumistTestSupport

/// What the analysis card shows while the device makes the run wait, here instead of on the
/// simulator (rebuild stage S6, plan of 26.11.2026 section 4: DeviceConditionUITests test01 and
/// test02 moved down). Those tests played the same scripts (`-AlbumistUITestPace`) on the demo
/// library and read the card: about 4 and 5 simulator minutes each. Here the pipeline runs the
/// scripts, its reports and waits go through the app's `ProgressMailbox` and are applied as
/// `AppModel`'s tick applies them (`CardFeed`), and every card state comes from
/// `AnalysisCardState.resolve` with the inputs `AppModel.updateCard` gives it. How each run
/// ends with every photo is `DeviceConditionRunTests`; the card's words for each state are
/// `DeviceConditionCardWordsTests` below.
/// One card as a tick of `CardFeed` showed it, with the photos analysed by then.
struct CardFeedShown: Sendable {
    var card: AnalysisCardState?
    var analysed: Int
}

private struct CardFeedState {
    var stage: AnalysisPipeline.Stage?
    var completed = 0
    var total = 0
    var waiting: PauseReason?
    var shown: [CardFeedShown] = []
}

@Suite("Device conditions: what the analysis card shows")
struct DeviceConditionCardTests {
    /// The card as `AppModel` feeds it from one run: each report and each word about a wait goes
    /// into the mailbox, and a tick right after it takes the newest and resolves the card
    /// (`AppModel.tickNow`, `receive`, `updateCard`; the app ticks every 250 ms).
    final class CardFeed: Sendable {

        let mailbox = ProgressMailbox()
        /// What the device says beside the script (Low Power Mode on the real device): the card's
        /// "slower" line (`AppModel.updateCard`, `DeviceState.slowerReason`).
        let device: DeviceState?
        private let state = Locked(CardFeedState())

        init(device: DeviceState? = nil) { self.device = device }

        var onProgress: @Sendable (AnalysisPipeline.Progress) -> Void {
            { progress in
                self.mailbox.post(progress)
                self.tick()
            }
        }

        var onWaiting: @Sendable (PauseReason?) -> Void {
            { reason in
                self.mailbox.wait(reason)
                self.tick()
            }
        }

        var shown: [CardFeedShown] { state.withLock { $0.shown } }

        private func tick() {
            state.withLock { s in
                let taken = mailbox.take()
                if let p = taken.progress {
                    // `receive`: a count never goes back within a stage, nor a stage.
                    let back = s.stage.map { p.stage.number < $0.number || (p.stage == $0 && p.completed < s.completed) } ?? false
                    if !back {
                        s.stage = p.stage
                        s.completed = p.completed
                        s.total = p.total
                    }
                }
                s.waiting = taken.waiting
                var i = AnalysisCardState.Inputs()
                i.isRunning = true
                i.position = s.stage.map { AnalysisCardState.Position(step: AnalysisStep($0), completed: s.completed, total: s.total) }
                i.waiting = s.waiting
                i.slower = device?.slowerReason
                let analysed = s.stage == .content ? s.completed : (s.stage.map { $0.number > AnalysisPipeline.Stage.content.number } == true
                                                                       ? Int.max : 0)
                s.shown.append(CardFeedShown(card: AnalysisCardState.resolve(i), analysed: analysed))
            }
        }
    }

    static func isWaiting(_ card: AnalysisCardState?, _ wait: AnalysisCardState.Wait) -> Bool {
        if case .waiting(wait, _)? = card { return true }
        return false
    }

    static func isRunning(_ card: AnalysisCardState?) -> Bool {
        if case .running? = card { return true }
        return false
    }

    /// The card once the run has ended, as `AppModel` leaves it (`AnalysisRunEnd`, `updateCard`
    /// with the run no longer running): never the paused card with "Fortsetzen".
    static func endedCard(_ report: AnalysisPipeline.Report, settings: OrganizationSettings) -> (card: AnalysisCardState?, end: AnalysisRunEnd) {
        let end = AnalysisRunEnd(report: report, settings: settings, pauseTapped: false, catchUpRequested: false, mayStart: true)
        var i = AnalysisCardState.Inputs()
        i.isRunning = false
        i.pausedByUser = end.keepsPause || report.pausedBecause == .userPaused
        return (AnalysisCardState.resolve(i), end)
    }

    static func isPaused(_ card: AnalysisCardState?) -> Bool {
        switch card {
        case .paused?, .pausing?: true
        default: false
        }
    }

    // MARK: 01 Heat

    /// DeviceConditionUITests.test01 asserted: a hot iPhone shows "Wartet, bis dein iPhone
    /// abkühlt" while the analysis still runs (no "Fortsetzen"), the wait goes once the phone
    /// cooled down, the count then moves, nothing says "Analyse pausiert", and at the end the
    /// analysis runs or is complete. Script `normal:40,gentle:40,hot:10,normal`.
    @Test func aHotPhoneShowsTheWaitAndGoesOnByItself() async throws {
        let s = try DeviceConditionRunTests().setup()
        s.conditions.paces.withLock {
            $0 = Array(repeating: .normal, count: 40) + Array(repeating: .gentle, count: 40)
                + Array(repeating: .wait(.thermal), count: 10) + [.normal]
        }
        let feed = CardFeed()
        let report = try await s.pipeline().run(onProgress: feed.onProgress, onWaiting: feed.onWaiting)
        let shown = feed.shown
        let cooling = shown.indices.filter { Self.isWaiting(shown[$0].card, .cooling) }
        let firstWait = try #require(cooling.first, "A hot iPhone did not show that the analysis waits")
        let lastWait = try #require(cooling.last)
        // While it waits the run goes on: the run had not ended, and nothing paused it.
        #expect(!shown.contains { Self.isPaused($0.card) }, "The analysis stopped for heat")
        #expect(!shown.contains { Self.isWaiting($0.card, .charging) }, "Heat was worded as the battery")
        // The wait goes once the phone has cooled down, and the count moves after it.
        let after = shown[(lastWait + 1)...]
        #expect(after.contains { Self.isRunning($0.card) }, "The analysis kept waiting after the iPhone cooled down")
        #expect(!Self.isWaiting(shown.last?.card, .cooling), "The card still says it waits at the end of the run")
        let atWait = shown[firstWait].analysed
        #expect(after.contains { Self.isRunning($0.card) && $0.analysed > atWait }, "The count did not move after the heat")
        // The end: complete, nothing waits for a tap.
        #expect(report.pausedBecause == nil)
        let (card, end) = Self.endedCard(report, settings: s.settings)
        #expect(end.isFinished)
        #expect(!end.needsResume && !end.keepsPause)
        #expect(!Self.isPaused(card), "A hot iPhone ended the analysis as paused (\"Fortsetzen\")")
    }

    // MARK: 02 Low battery, Low Power Mode

    /// DeviceConditionUITests.test02 asserted: a nearly empty battery shows "Wartet aufs Laden"
    /// (never the words for heat) while the analysis runs, the wait goes once it charges, then in
    /// Low Power Mode the count moves on by 20 photos and the card never says "pausiert", and
    /// nothing waits for "Fortsetzen". Script `normal:30,battery:8,lowpower`; the phone itself
    /// in Low Power Mode makes the card say "slower", never paused.
    @Test(arguments: [false, true])
    func aNearlyEmptyBatteryShowsItsOwnWaitAndLowPowerModeGoesOn(phoneInLowPowerMode: Bool) async throws {
        let s = try DeviceConditionRunTests().setup()
        s.conditions.paces.withLock { $0 = Array(repeating: .normal, count: 30) + Array(repeating: .wait(.batteryLow), count: 8) + [.normal] }
        let device = phoneInLowPowerMode ? DeviceState(thermal: .nominal, batteryLevel: 0.6, isLowPowerMode: true) : nil
        let feed = CardFeed(device: device)
        let report = try await s.pipeline().run(onProgress: feed.onProgress, onWaiting: feed.onWaiting)
        let shown = feed.shown
        let charging = shown.indices.filter { Self.isWaiting(shown[$0].card, .charging) }
        let firstWait = try #require(charging.first, "A nearly empty battery did not show that the analysis waits")
        let lastWait = try #require(charging.last)
        #expect(!shown.contains { Self.isWaiting($0.card, .cooling) }, "Low battery was worded as heat")
        #expect(!shown.contains { Self.isPaused($0.card) }, "Low battery or Low Power Mode paused the analysis in the app")
        let after = Array(shown[(lastWait + 1)...])
        #expect(after.contains { Self.isRunning($0.card) }, "The analysis kept waiting for the charger")
        // Low Power Mode for the rest: the count moves on by 20 photos, the card says it runs.
        let atWait = shown[firstWait].analysed
        #expect(after.contains { Self.isRunning($0.card) && $0.analysed >= atWait + 20 }, "The analysis did not go on in Low Power Mode")
        if phoneInLowPowerMode {
            #expect(after.allSatisfy { card in
                guard case .running(_, let slower, _, _)? = card.card else { return true }
                return slower == .lowPower
            }, "Low Power Mode on the phone is not said as slower")
            // The device's own rule: Low Power Mode never makes a run in the app wait or stop.
            #expect(device?.appPace == .normal)
        }
        #expect(report.pausedBecause == nil, "The run ended paused (\(String(describing: report.pausedBecause)))")
        let (card, end) = Self.endedCard(report, settings: s.settings)
        #expect(end.isFinished)
        #expect(!end.needsResume && !end.keepsPause)
        #expect(!Self.isPaused(card), "The analysis waits for a tap after low battery")
    }
}

/// The card's words for each state, as the App's card says them (`AnalysisProgressCard.title`):
/// what DeviceConditionUITests test01 and test02 read on the simulator ("Wartet, bis dein iPhone
/// abkühlt", "Wartet aufs Laden", "Analyse pausiert"), read from the App's code here (`AppSource`).
@Suite("Device conditions: the card's words")
struct DeviceConditionCardWordsTests {
    static let card = "App/Albumist/Views/AnalysisProgressCard.swift"

    /// The `title` of the card, its code with the strings kept.
    static func title() throws -> String {
        let code = AppSource.code(try AppSource.read(card), keepStrings: true)
        let start = try #require(code.range(of: "private var title: String {"), "AnalysisProgressCard has no title")
        let rest = code[start.upperBound...]
        let end = try #require(rest.range(of: "private var announcement"), "AnalysisProgressCard's title has no end")
        return String(rest[..<end.lowerBound])
    }

    @Test(arguments: [
        ("case .waiting(.cooling, _):", "Wartet, bis dein iPhone abkühlt"),
        ("case .waiting(.charging, _):", "Wartet aufs Laden"),
        ("case .paused:", "Analyse pausiert"),
    ])
    func eachStateSaysItsOwnWords(state: String, words: String) throws {
        let title = try Self.title()
        let line = try #require(title.split(separator: "\n").first { $0.contains(state) }, "The card's title has no \(state)")
        #expect(line.contains("String(localized: \"\(words)\")"), "\(state) does not say \"\(words)\": \(line)")
    }
}
