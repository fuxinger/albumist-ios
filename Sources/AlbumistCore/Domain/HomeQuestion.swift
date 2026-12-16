import Foundation

/// The question after the first analysis (A154, Fuchs 16.12.2026: „gleich am Anfang bei der Analyse … das Zuhause
/// vorschlagen und abfragen ob das zuhause stimmt und auch gleich zum Beispiel Eltern als zweites abfragen falls
/// sinnvoll. Mit dem Hinweis das es in den Einstellungen eingetragen werden kann.“, then „Soll Design machen ohne
/// Entwurf.“).
///
/// Once the first analysis went through, the start page "Reisen" asks on a card whether the home Albumist found is
/// the user's home, and since when: the date is on the card and can be changed, because too early a date would make
/// the time in an old town a trip. The answer holds for the past too (`HomeSettings.choosing(_:from:date:)`, not
/// `confirming`, which holds only from the tap: measured 16.12.2026, only a home that also holds for the past makes
/// the trips right, `sortly-review/bau-z223/zuhause-frage-messung.md`). Then, while the new analysis of the trips shows
/// places the user keeps coming back to (the open questions "Bist du hier öfter?", from the fourth arrival within a
/// year, Z232), it asks about them one by one, with the answers of the trip card.
///
/// Never forced: a question one must answer is confirmed blindly, and a wrong home confirmed blindly is worse than a
/// detected one, which corrects itself. "Später" hides the card until the app is opened on a later day, a second
/// "Später" for good; "Dein Zuhause" in the settings keeps every answer changeable (the card says so). Asked only while
/// the user has set nothing there (`HomeSettings.changedAt` nil): what they set there is their answer.
///
/// The app keeps it in the user defaults (`HomeQuestionStore`), like the film offer: not in the database, so
/// "Analyse neu aufbauen" does not bring the question back.
public struct HomeQuestion: Codable, Hashable, Sendable {
    public enum Phase: String, Codable, Sendable {
        /// Not answered yet.
        case open
        /// "Später" once: asked again from the day after `postponedDay` on.
        case postponed
        /// The home was answered on the card ("Stimmt", or a home or "Kein Zuhause" under "Ändern"): the places come.
        case answered
        /// Over for good: "Später" a second time.
        case over
    }

    /// What the card asks.
    public enum Step: Hashable, Sendable {
        /// "Ist das dein Zuhause?" about the home Albumist found.
        case home
        /// "Bist du öfter in …?" about this place.
        case place(RecurringPlaceCandidate)
    }

    /// The stored form. A value of a later version is never read: the app counts the question as over then and leaves
    /// the value as it is (`HomeQuestionStore`), so it is never asked twice.
    public static let version = 1

    public private(set) var phase: Phase
    /// The day of the first "Später" (the start of the day in the calendar the app passes).
    public private(set) var postponedDay: Date?
    /// The questions about places are over: "Später" on one, or none was open once the home was answered.
    public private(set) var placesOver: Bool
    public private(set) var formatVersion: Int

    public init() {
        phase = .open
        postponedDay = nil
        placesOver = false
        formatVersion = Self.version
    }

    /// What the start page asks now, nil for nothing.
    /// - `analysedOnce`: the first analysis went through once (`AppModel.analysedOnce`).
    /// - `settings`: "Dein Zuhause". The home is asked only while the user has set nothing there.
    /// - `homeNamed`: the home Albumist found is known by its name; a place without one cannot be recognised.
    /// - `candidates`: the open questions "Bist du hier öfter?" of the last analysis (`RecurringPlaceReport`).
    /// - `answers`: the user's answers to them. A "Nein" makes no new analysis, so its place is still a candidate
    ///   until the next one: the answers decide.
    public func step(analysedOnce: Bool, settings: HomeSettings, homeNamed: Bool, candidates: [RecurringPlaceCandidate],
                     answers: RecurringPlaceAnswers, now: Date, calendar: Calendar) -> Step? {
        guard analysedOnce else { return nil }
        switch phase {
        case .open, .postponed:
            guard isDue(now: now, calendar: calendar), Self.homeUntouched(settings), homeNamed else { return nil }
            return .home
        case .answered:
            guard !placesOver, let next = Self.nextPlace(candidates, answers: answers) else { return nil }
            return .place(next)
        case .over:
            return nil
        }
    }

    /// Asking about the home may need the home's name, which takes a pass over the photos: only worth it while the
    /// home could be asked at all (the phase and the settings allow it).
    public func mayAskHome(settings: HomeSettings, now: Date, calendar: Calendar) -> Bool {
        (phase == .open || phase == .postponed) && isDue(now: now, calendar: calendar) && Self.homeUntouched(settings)
    }

    /// The user has set nothing in "Dein Zuhause": no change there ever (`changedAt`), the detection decides.
    static func homeUntouched(_ settings: HomeSettings) -> Bool {
        settings.changedAt == nil && settings.isAutomatic
    }

    /// Open, or postponed on an earlier day than today.
    private func isDue(now: Date, calendar: Calendar) -> Bool {
        switch phase {
        case .open: return true
        case .postponed: return postponedDay.map { calendar.startOfDay(for: now) > $0 } ?? true
        case .answered, .over: return false
        }
    }

    /// The next place to ask about: not answered yet, the one with the most stays first, then the one visited last,
    /// then by id (always the same order).
    public static func nextPlace(_ candidates: [RecurringPlaceCandidate], answers: RecurringPlaceAnswers) -> RecurringPlaceCandidate? {
        candidates
            .filter { answers.answer(near: $0.center) == nil }
            .min { a, b in
                (-a.stayCount, -a.lastVisit.timeIntervalSince1970, a.id.rawValue)
                    < (-b.stayCount, -b.lastVisit.timeIntervalSince1970, b.id.rawValue)
            }
    }

    // MARK: Answers

    /// The home was answered on the card and the answer is stored: the places come next.
    public mutating func answeredHome() {
        guard phase == .open || phase == .postponed else { return }
        phase = .answered
        postponedDay = nil
    }

    /// "Später" on the home: the first time asked again on a later day, the second time never again.
    public mutating func postponed(now: Date, calendar: Calendar) {
        switch phase {
        case .open:
            phase = .postponed
            postponedDay = calendar.startOfDay(for: now)
        case .postponed:
            phase = .over
            postponedDay = nil
        case .answered, .over:
            break
        }
    }

    /// "Später" on a place: the other places are asked on their trips, as before.
    public mutating func endPlaces() {
        placesOver = true
    }

    /// After an answer was applied and the suggestions are made anew: no place open any more, the questions are over.
    /// So a place that only a later analysis brings (new photos, weeks later) is asked on its trip, not on the start
    /// page: the questions belong to the start.
    public mutating func settle(candidates: [RecurringPlaceCandidate], answers: RecurringPlaceAnswers) {
        guard phase == .answered, !placesOver, Self.nextPlace(candidates, answers: answers) == nil else { return }
        placesOver = true
    }

    // MARK: Stored form

    /// A stored value: nil for a later version, which this one does not know, and for a value this version could
    /// never have written (postponed without its day).
    public static func decode(_ data: Data) -> HomeQuestion? {
        guard let question = try? JSONDecoder().decode(HomeQuestion.self, from: data), question.formatVersion <= version,
              question.phase != .postponed || question.postponedDay != nil else { return nil }
        return question
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }

    /// Over for good: for a stored value this version cannot read (`HomeQuestionStore`).
    public static var over: HomeQuestion {
        var question = HomeQuestion()
        question.phase = .over
        return question
    }
}
