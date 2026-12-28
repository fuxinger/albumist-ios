import Foundation
import AlbumistCore

/// Where the app shows how the analysis stands (E30-134, Fuchs 23.12.2026: "Ich finde das kann auch in die Einstellungen ganz
/// oben. Nimmt nur Platz"): on the start page only while the analysis works or needs the user, else at the top of the
/// settings, where the sorted count always is (`StatusRows`).
public enum AnalysisPlace: Equatable, Sendable {
    /// On top of the start page, with "Bescheid sagen, wenn fertig" (draft 1 of A95, "Was dich zuerst braucht"): it runs,
    /// waits, pauses, was ended by the device or iOS, or has just finished.
    case startTop
    /// At the end of the start page: a check for new photos that takes longer, and the overnight refinement seen in the app.
    /// They go on by themselves and need nothing.
    case startEnd
    /// Not on the start page: nothing runs, or a check for new photos that is over in a moment (its card would only flash).
    case settingsOnly

    /// - Parameters:
    ///   - card: what the analysis card shows (`AppModel.analysisCard`).
    ///   - refining: the run is the overnight refinement.
    ///   - ended: the last run was ended by the device, iOS or the photo access (`Report.pausedBecause`).
    public static func make(card: AnalysisCardState?, refining: Bool, ended: Bool) -> AnalysisPlace {
        switch card {
        case .running?, .waiting?, .pausing?: refining ? .startEnd : .startTop
        case .paused?, .finished?: .startTop
        case .quickCheck(let showsPause)?: showsPause ? .startEnd : .settingsOnly
        case nil: ended ? .startTop : .settingsOnly
        }
    }
}

/// The first section of the settings (E30-134): the sorted count, then the analysis in one line. Nil when neither has
/// something to say (no photo yet).
public struct StatusRows: Equatable, Sendable {
    /// The analysis' line. While the start page shows the analysis, it only says so: a second count here would run behind the
    /// one there ("dieselbe Zahl ist in allen Ansichten gleich").
    public enum Analysis: Equatable, Sendable {
        /// "Analyse läuft · Wie weit sie ist, siehst du auf der Startseite."
        case working
        /// "Sucht neue Fotos"
        case checking
        /// "Analyse pausiert · Auf der Startseite geht es weiter.": paused by the user, or ended by the device or iOS.
        case stopped
        /// What it has to say with nothing running; opens the page "Analyse".
        case done(AnalysisDoneLine)
    }

    /// The sorted count; nil while it has nothing of its own to say.
    public var count: SortedCountCard?
    public var analysis: Analysis?

    /// The count's row shows the ring, full, empty or turning. Without it both rows have a symbol only, in a narrower column (A229).
    public var hasRing: Bool {
        switch count {
        case .counting?, .recounting?, .ring?: true
        case .notCountedYet?, .recountWaiting?, .noMainAreaChosen?, .nothingToSort?, .nothingSortedYet?, nil: false
        }
    }

    public static func make(count: SortedCountCard, card: AnalysisCardState?, ended: Bool, done: AnalysisDoneLine?) -> StatusRows? {
        let analysis: Analysis? = switch card {
        case .running?, .waiting?, .pausing?: .working
        case .quickCheck?: .checking
        case .paused?: .stopped
        case .finished?: done.map(Analysis.done)
        case nil: ended ? .stopped : done.map(Analysis.done)
        }
        let rows = StatusRows(count: shows(count, beside: analysis) ? count : nil, analysis: analysis)
        return rows.count == nil && rows.analysis == nil ? nil : rows
    }

    /// Not while nothing is sorted yet: the start page shows what to do next (U-01). And no "Noch nichts sortiert" or "Noch
    /// nicht gezählt" above a line that says why (A159, point 1).
    private static func shows(_ count: SortedCountCard, beside analysis: Analysis?) -> Bool {
        switch count {
        case .nothingSortedYet: return false
        case .counting, .notCountedYet:
            switch analysis {
            case .working?, .checking?, .stopped?: return false
            case .done?, nil: return true
            }
        case .recounting, .recountWaiting, .noMainAreaChosen, .nothingToSort, .ring: return true
        }
    }
}
