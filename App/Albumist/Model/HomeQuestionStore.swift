import Foundation
import Observation
import AlbumistCore

/// The question after the first analysis on this iPhone (`HomeQuestion`, A154): kept in the user defaults, like the
/// film offer, never in the database, so "Analyse neu aufbauen" and a start error do not bring it back. The start
/// page asks what it shows (`AppModel.homeQuestionStep`); the card's answers say what happened.
@MainActor @Observable
final class HomeQuestionStore {
    static let shared = HomeQuestionStore()

    private static let key = "start.homeQuestion"
    private(set) var question: HomeQuestion
    /// The answer the card is storing now (not kept): the card stays with its question and says so, and a second tap
    /// waits (`AppModel.answeringHomeQuestion`).
    var answering: HomeQuestion.Step?
    /// The names of the places asked about (not kept): worked out once each, off the main thread
    /// (`AppModel.homeQuestionStep`), before their card shows.
    private(set) var placeNames: [AlbumistID: String] = [:]
    /// The places whose name is being worked out.
    @ObservationIgnored private var naming: Set<AlbumistID> = []
    /// The stored value is of a later version, which this one cannot read: the question counts as over here, and the
    /// value stays as the later version left it.
    @ObservationIgnored private let foreign: Bool

    private init() {
        let stored = UserDefaults.standard.data(forKey: Self.key)
        if let stored, let question = HomeQuestion.decode(stored) {
            self.question = question
            foreign = false
        } else if stored != nil {
            question = .over
            foreign = true
        } else {
            question = HomeQuestion()
            foreign = false
        }
    }

    /// UI runs only, at every launch (`UITestSupport.prepareLaunch`): the question begins afresh, so one test does not
    /// change what the next one finds. It shows only in a run that asks for it (`UITestSupport.asksHomeQuestion`).
    static func forgetForUITests() {
        guard UITestSupport.isRunning else { return }
        UserDefaults.standard.removeObject(forKey: key)
    }

    /// The home was answered on the card and the answer is stored.
    func answeredHome() { change { $0.answeredHome() } }

    /// "Später" on the home.
    func postponed() { change { $0.postponed(now: .now, calendar: .current) } }

    /// "Später" on a place.
    func endPlaces() { change { $0.endPlaces() } }

    /// After an answer was applied: no place open any more, the questions are over.
    func settle(candidates: [RecurringPlaceCandidate], answers: RecurringPlaceAnswers) {
        change { $0.settle(candidates: candidates, answers: answers) }
    }

    /// Whether the name of `place` may be worked out now: not known yet and not under way. Marks it as under way.
    func startsNaming(_ place: AlbumistID) -> Bool {
        guard placeNames[place] == nil else { return false }
        return naming.insert(place).inserted
    }

    /// The name of `place` is known; nil: it has none (no town or region near it), and a place without a name cannot
    /// be recognised, so the places are asked on their trips, as before.
    func named(_ place: AlbumistID, _ name: String?) {
        naming.remove(place)
        if let name { placeNames[place] = name } else { endPlaces() }
    }

    private func change(_ step: (inout HomeQuestion) -> Void) {
        guard !foreign else { return }
        var next = question
        step(&next)
        guard next != question else { return }
        question = next
        if let data = next.encoded() { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}
