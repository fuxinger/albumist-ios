import Foundation

/// What VoiceOver says when the result of a run shows (senior review 4, V-03): the words a seeing
/// user reads at the top of the result, in their order. Before, VoiceOver said only the start
/// ("Fotos werden einsortiert"), and the end of a run that changed the library came with a
/// vibration alone. The App turns each phrase into the result's own words (`ResultText`), so the
/// spoken and the shown words are the same catalog entries.
public enum ResultAnnouncement {
    /// One phrase of the result, as the screen shows it.
    public enum Phrase: Equatable, Sendable {
        /// "Teilweise fertig", above a count when steps did not happen.
        case partlyDone
        /// The big count with what it counts: "10 neue Alben".
        case count(ResultHeadline.Lead, Int)
        /// The heading of a result without a count: "Rückgängig gemacht", "Teilweise fertig".
        case heading(ResultHeadline.Lead, partly: Bool)
        /// The line below: "mit 342 Fotos".
        case detail(ResultHeadline.Detail)
        /// Steps that did not happen, with what that means for the kind of plan.
        case failed(Int, PlanReceipt.Kind)
    }

    /// The phrases of a result, in the screen's order (`ResultLead`, then the note on steps that
    /// did not happen).
    public static func phrases(_ headline: ResultHeadline, failedSteps: Int) -> [Phrase] {
        let partly = failedSteps > 0
        var phrases: [Phrase] = []
        if let count = headline.lead.count {
            if partly { phrases.append(.partlyDone) }
            phrases.append(.count(headline.lead, count))
        } else {
            phrases.append(.heading(headline.lead, partly: partly))
        }
        if let detail = headline.detail { phrases.append(.detail(detail)) }
        if partly { phrases.append(.failed(failedSteps, headline.kind)) }
        return phrases
    }

    /// Whether a preview says the result of the plan now `shown` (it was `old`): only when it
    /// changed to a result, and only while the preview is on screen (second check by Fable,
    /// round 1, M1: the run's state is the app's, and a preview covered by another one, by the
    /// receipt or on another tab spoke over the screen that the user sees).
    public static func saysResult<ID: Equatable>(old: ID?, new: ID?, onScreen: Bool) -> Bool {
        guard onScreen, let new else { return false }
        return new != old
    }

    /// The phrases said as one announcement: each ends with a full stop (a pause for VoiceOver)
    /// unless it already ends a sentence; empty phrases are left out.
    public static func sentence(_ phrases: [String]) -> String {
        phrases.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { phrase in phrase.last.map { ".!?…:".contains($0) } == true ? phrase : phrase + "." }
            .joined(separator: " ")
    }
}

extension ResultHeadline.Lead {
    /// The big count; nil when the headline has none ("Rückgängig gemacht", "Fertig").
    public var count: Int? {
        switch self {
        case .newAlbums(let count), .addedPhotos(let count), .extendedAlbums(let count), .sortedPhotos(let count),
             .removedAlbums(let count), .takenOutPhotos(let count):
            count
        case .undone, .plain:
            nil
        }
    }
}
