import Foundation
import Observation
import UIKit
import AlbumistCore
import AlbumistEngine

/// Whether „Deine Zeitreise“ is still owed on this installation (`JourneyOccasion`), kept in `UserDefaults` beside the moment of the
/// first 100 % and for the same reasons (`FirstAnalysisMomentStore`): a rebuilt database does not bring it back.
@MainActor @Observable
final class TimeJourneyStore {
    /// The tests put one of their own here.
    static var shared = TimeJourneyStore()
    private static let key = "analysis.timeJourney", lineKeys = (first: "analysis.timeJourney.line", again: "analysis.timeJourney.line.again")

    private(set) var occasion: JourneyOccasion
    /// The one of the first analysis and the last one from the settings in numbers, for the diagnostic report: no photo, no place, no year.
    private(set) var lines: (first: String, again: String)

    /// Never in UI runs, whose steps, screenshots and audits it would cover, but where one asks for it.
    let isAllowed: Bool
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, isAllowed: Bool = UITestSupport.isRunning ? UITestSupport.showsJourney : !Purchases.hostsUnitTests) {
        (self.defaults, self.isAllowed) = (defaults, isAllowed)
        // A UI test that asks for the journey begins as a fresh installation.
        let kept = UITestSupport.showsJourney ? nil : defaults.string(forKey: Self.key)
        occasion = JourneyOccasion(kept: kept, analysedBefore: !UITestSupport.showsJourney && AnalysisMarker.completedOnce)
        lines = (defaults.string(forKey: Self.lineKeys.first) ?? "none", defaults.string(forKey: Self.lineKeys.again) ?? "none")
        defaults.set(occasion.rawValue, forKey: Self.key)
    }

    /// At launch, before the marker of an earlier analysis may be reset (`AppModel.load`).
    func launched() {}

    func becomes(_ occasion: JourneyOccasion) {
        guard occasion != self.occasion else { return }
        self.occasion = occasion
        defaults.set(occasion.rawValue, forKey: Self.key)
    }

    func keep(line: String, of occasion: TimeJourneyShow.Occasion) {
        switch occasion {
        case .firstAnalysis:
            lines.first = line
            defaults.set(line, forKey: Self.lineKeys.first)
        case .again:
            lines.again = line
            defaults.set(line, forKey: Self.lineKeys.again)
        }
    }
}

extension AppModel {
    /// A run starts: the journey comes over the start page when it is due, and the run is asked for its photos.
    func journeyForRun(scope: OrganizationScope?, mode: AnalysisPipeline.Mode) -> JourneyRequest? {
        guard TimeJourneyStore.shared.isAllowed, phase == .ready, mode == .incremental else { return nil }
        // One is still in flight, or the user just left it: the run needs no other. One that only stopped with the run before (Albumist
        // was in the background meanwhile) makes room for the new one.
        if let timeJourney, !timeJourney.wasStopped { return nil }
        guard TimeJourneyStore.shared.occasion.comes(firstAnalysis: !AnalysisMarker.completedOnce, wholeLibrary: (scope ?? analysisScope) == .all,
                                                     subjects: AnalysisPipeline.wantsLabels(settings), onScreen: isOnScreen) else { return nil }
        let show = TimeJourneyShow(.firstAnalysis)
        show.onFlight = { TimeJourneyStore.shared.becomes(.shown) }
        show.onEnd = { [weak self, weak show] in
            guard let self, let show else { return }
            // Left before the flight, or none to show: it does not come over the start page another time, but from the settings. After a
            // Pause, in the heat or without an answer of Photos the next run of the first analysis brings it.
            if TimeJourneyStore.shared.occasion == .owed, !show.wasStopped { TimeJourneyStore.shared.becomes(.spent) }
            keepJourneyLine(of: show)
            if timeJourney === show { timeJourney = nil }
        }
        timeJourney = show
        return show.request
    }

    /// What the analysis card's tick took: the same numbers in the show.
    func tellJourney(_ progress: AnalysisPipeline.Progress) {
        guard let timeJourney, timeJourney.occasion == .firstAnalysis else { return }
        switch progress.stage {
        case .inventory: timeJourney.report(read: progress.completed, of: progress.total)
        case .content: timeJourney.report(looked: progress.completed)
        default: if let photos = analysis.libraryPhotos { timeJourney.report(read: photos, of: photos) }
        }
    }

    /// The run ended, however it did: a show that still waits for its photos goes, one that has them plays to its end.
    func journeyRunEnded(_ report: AnalysisPipeline.Report?) {
        guard let timeJourney, timeJourney.occasion == .firstAnalysis else { return }
        journeyReport = report?.journey
        timeJourney.stop()
    }

    /// The overview shows the run's end: the same number in the show, also where a photo could not be read.
    func journeyRunSettled() {
        guard let timeJourney, timeJourney.occasion == .firstAnalysis else { return }
        timeJourney.report(looked: analysisCounts.analyzed)
    }

    /// How it went, for the diagnostic report: also when it was played from the settings, the only way for whoever has analysed before.
    func keepJourneyLine(of show: TimeJourneyShow) {
        let years = show.journey.map { "\($0.stops.count) years" } ?? "no years"
        TimeJourneyStore.shared.keep(line: "\(years)\(show.isStill ? " in place" : ""), \(show.pace.line); \(show.tilt.line)", of: show.occasion)
    }

    /// For the diagnostic report.
    var journeyLines: [String] {
        let store = TimeJourneyStore.shared
        var lines = ["time journey \(store.occasion.rawValue), first analysis: \(store.lines.first)", "time journey from the settings: \(store.lines.again)"]
        if let found = journeyReport ?? analysis.lastReport?.journey {
            let began = found.beganAfterSeconds.map { String(format: "%.1f s", $0) } ?? "never"
            lines.append("time journey search: years \(found.years), candidates \(found.candidates), looked at \(found.looked), may be shown \(found.shown), "
                         + "of these only in iCloud \(found.onlyInCloud), not readable \(found.failed), stops \(found.stops), photos \(found.photos), "
                         + String(format: "choice %.1f s, ", found.planSeconds) + "could begin after \(began), " + String(format: "all %.1f s", found.seconds))
        }
        return lines
    }

    // MARK: From the settings

    /// „Noch einmal ansehen“: whether there is one, from what the analysis stored. Asked when the settings open.
    func findJourneyAgain() async {
        guard analysedOnce, !UITestSupport.isRunning || UITestSupport.showsJourney, let pipeline else { return }
        let found = LockedBox(false)
        await pipeline.journeyFromStoredResults(JourneyRequest(isSharp: { _ in true }, onNews: { news in
            if news.journey != nil { found.value = true }
        }))
        if hasJourney != found.value { hasJourney = found.value }
    }

    /// Fills a show made for the settings.
    func fillJourney(_ show: TimeJourneyShow) async {
        await pipeline?.journeyFromStoredResults(show.request)
    }
}
