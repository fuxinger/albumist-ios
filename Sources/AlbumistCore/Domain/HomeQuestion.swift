import Foundation

/// The question after the first analysis (A154, Fuchs 16.12.2026: „gleich am Anfang bei der Analyse … das Zuhause
/// vorschlagen und abfragen ob das zuhause stimmt und auch gleich zum Beispiel Eltern als zweites abfragen falls
/// sinnvoll. Mit dem Hinweis das es in den Einstellungen eingetragen werden kann.“, then „Soll Design machen ohne
/// Entwurf.“).
///
/// Once the first analysis went through, the start page "Reisen" asks on a card whether the home Albumist found is the
/// user's home, and since when: since the first move there, also after up to a year elsewhere (E30-77, Fuchs
/// 16.12.2026; `HomeCandidates.stayStart`), proposed from the photos, on the card and changeable, because too early a
/// month would make the time in an old town a trip. The answer holds for the past too
/// (`HomeSettings.choosing(_:from:date:)`, not `confirming`, which holds only from the tap: measured 16.12.2026, only a
/// home that also holds for the past makes the trips right, `sortly-review/bau-z223/zuhause-frage-messung.md`). Then it
/// asks about the places the user keeps coming back to (the open questions "Bist du hier öfter?" of the analysis, from
/// the fourth arrival within a year, Z232), one by one, with the answers of the trip card.
///
/// The home is asked until it is answered („zwingen“): the card stays at the top of the start page, without blocking
/// anything else, and says that "Dein Zuhause" in the settings keeps every answer changeable. What the user sets there
/// themselves is their answer (`HomeSettings.changedAt`), and the places come next. A place can be skipped: it is
/// asked on its trips then, as before.
///
/// The app keeps it in the user defaults (`HomeQuestionStore`), like the film offer: not in the database, so
/// "Analyse neu aufbauen" does not bring the question back.
public struct HomeQuestion: Codable, Hashable, Sendable {
    public enum Phase: String, Codable, Sendable {
        /// The home is not answered on the card yet.
        case open
        /// The home was answered on the card ("Stimmt", or a home or "Kein Zuhause" under "Ändern"): the places come.
        case answered
        /// Over: a stored value this version cannot read (`HomeQuestionStore`).
        case over
    }

    /// What the card asks.
    public enum Step: Hashable, Sendable {
        /// "Dein Zuhause?" about the home Albumist found.
        case home
        /// "Bist du öfter in …?" about this place.
        case place(RecurringPlaceCandidate)
    }

    /// The stored form. A value of a later version is never read: the app counts the question as over then and leaves
    /// the value as it is (`HomeQuestionStore`), so it is never asked twice.
    public static let version = 1

    public private(set) var phase: Phase
    /// The places skipped on the card ("Überspringen"), by their id (`RecurringPlaceCandidate.id`, a check value of
    /// their position, no coordinates): asked on their trips only.
    public private(set) var skipped: [AlbumistID]
    /// The questions about places are over: none was open any more after an answer.
    public private(set) var placesOver: Bool
    public private(set) var formatVersion: Int

    public init() {
        phase = .open
        skipped = []
        placesOver = false
        formatVersion = Self.version
    }

    /// What the start page asks now, nil for nothing. The app asks only once the first analysis went through
    /// (`AppModel.homeQuestionStep`).
    /// - `settings`: "Dein Zuhause". The home is asked only while the user has set nothing there; what they set there
    ///   is their answer, and the places come.
    /// - `homeNamed`: the home Albumist found is known by its name; a place without one cannot be recognised.
    /// - `candidates`: the open questions "Bist du hier öfter?" of the last analysis (`RecurringPlaceReport`) that the
    ///   card can name (the app leaves out places without a town's name: "Bist du öfter in Bayern?" would ask about a
    ///   whole region).
    /// - `answers`: the user's answers to them. A "Nein" makes no new analysis, so its place is still a candidate
    ///   until the next one: the answers decide.
    public func step(settings: HomeSettings, homeNamed: Bool, candidates: [RecurringPlaceCandidate],
                     answers: RecurringPlaceAnswers) -> Step? {
        switch phase {
        case .open where Self.homeUntouched(settings):
            return homeNamed ? .home : nil
        case .open, .answered:
            guard !placesOver, let next = nextPlace(candidates, answers: answers) else { return nil }
            return .place(next)
        case .over:
            return nil
        }
    }

    /// Asking about the home needs the home's name, which takes a pass over the photos: only worth it while the home
    /// can be asked.
    public func mayAskHome(settings: HomeSettings) -> Bool {
        phase == .open && Self.homeUntouched(settings)
    }

    /// The user has set nothing in "Dein Zuhause": no change there ever (`changedAt`), the detection decides.
    static func homeUntouched(_ settings: HomeSettings) -> Bool {
        settings.changedAt == nil && settings.isAutomatic
    }

    /// The next place to ask about: not answered, not skipped, the one with the most stays first, then the one visited
    /// last, then by id (always the same order).
    public func nextPlace(_ candidates: [RecurringPlaceCandidate], answers: RecurringPlaceAnswers) -> RecurringPlaceCandidate? {
        candidates
            .filter { answers.answer(near: $0.center) == nil && !skipped.contains($0.id) }
            .min { a, b in
                (-a.stayCount, -a.lastVisit.timeIntervalSince1970, a.id.rawValue)
                    < (-b.stayCount, -b.lastVisit.timeIntervalSince1970, b.id.rawValue)
            }
    }

    // MARK: Answers

    /// The home was answered on the card and the answer is stored: the places come next.
    public mutating func answeredHome() {
        guard phase == .open else { return }
        phase = .answered
    }

    /// "Überspringen" on a place: it is asked on its trips, the next place comes.
    public mutating func skip(_ place: AlbumistID) {
        guard phase != .over, !skipped.contains(place) else { return }
        skipped.append(place)
    }

    /// After an answer was stored and the suggestions are made anew, or a place was skipped: no place open any more,
    /// the questions are over. So a place that only a later analysis brings (new photos, weeks later) is asked on its
    /// trip, not on the start page: the questions belong to the start. Before the home is answered (on the card or in
    /// the settings) nothing settles.
    public mutating func settle(settings: HomeSettings, candidates: [RecurringPlaceCandidate], answers: RecurringPlaceAnswers) {
        let asksPlaces = phase == .answered || (phase == .open && !Self.homeUntouched(settings))
        guard asksPlaces, !placesOver, nextPlace(candidates, answers: answers) == nil else { return }
        placesOver = true
    }

    // MARK: Stored form

    /// A stored value: nil for a later version, which this one does not know, and for a damaged one.
    public static func decode(_ data: Data) -> HomeQuestion? {
        guard let question = try? JSONDecoder().decode(HomeQuestion.self, from: data), question.formatVersion <= version else {
            return nil
        }
        return question
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }

    /// Over for good: for a stored value this version cannot read (`HomeQuestionStore`).
    public static var over: HomeQuestion {
        var question = HomeQuestion()
        question.phase = .over
        return question
    }

    /// The years the card's wheel offers for "Seit September 2023" (Fuchs 17.12.2026: „Seit September 2023 aber man kann
    /// die Jahre direkt dort scrollen“): the month stays the one proposed from the photos, the year turns, from 1900 (or
    /// the proposed year, were it earlier) to the last year in which that month has begun, so no day lies ahead.
    public static func sinceYears(proposed: Date, now: Date, calendar: Calendar) -> ClosedRange<Int> {
        let month: Set<Calendar.Component> = [.year, .month]
        let photos = calendar.dateComponents(month, from: min(proposed, now))
        let today = calendar.dateComponents(month, from: now)
        let proposedYear = photos.year ?? 2000
        var latest = today.year ?? proposedYear
        if (photos.month ?? 1) > (today.month ?? 12) { latest -= 1 }
        return min(1900, proposedYear)...max(latest, proposedYear)
    }

    /// The day "Stimmt" stores as the start of the home with the year on the card's wheel: the day proposed from the
    /// photos in its own year (`proposed`, worked out to the day), in another year the first day of the same month there.
    public static func sinceDay(proposed: Date, year: Int?, calendar: Calendar) -> Date {
        let photos = calendar.dateComponents([.year, .month], from: proposed)
        guard let year, year != photos.year else { return proposed }
        return calendar.date(from: DateComponents(year: year, month: photos.month, day: 1)) ?? proposed
    }
}
