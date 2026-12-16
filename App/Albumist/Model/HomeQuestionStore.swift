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
    /// The names of the places asked about (not kept): their town, worked out once each, off the main thread
    /// (`AppModel.homeQuestionPlaceName`), before their card shows.
    private(set) var placeNames: [AlbumistID: String] = [:]
    /// The places without a town's name near them (not kept: the towns may come with the next start, after the place
    /// names were looked up online): left out of the card ("Bist du öfter in Bayern?" would ask about a whole region),
    /// asked on their trips with their photos.
    private(set) var unnamed: Set<AlbumistID> = []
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

    /// "Überspringen" on a place.
    func skip(_ place: AlbumistID) { change { $0.skip(place) } }

    /// After an answer was stored or a place skipped: no place open any more, the questions are over.
    func settle(settings: HomeSettings, candidates: [RecurringPlaceCandidate], answers: RecurringPlaceAnswers) {
        change { $0.settle(settings: settings, candidates: candidates, answers: answers) }
    }

    /// Whether the name of `place` may be worked out now: not known, not without one and not under way. Marks it as
    /// under way.
    func startsNaming(_ place: AlbumistID) -> Bool {
        guard placeNames[place] == nil, !unnamed.contains(place) else { return false }
        return naming.insert(place).inserted
    }

    /// The town near `place`; nil: no town's name near it (`unnamed`).
    func named(_ place: AlbumistID, _ town: String?) {
        naming.remove(place)
        if let town { placeNames[place] = town } else { unnamed.insert(place) }
    }

    /// The diagnostic report's line (`AppModel.diagnosticReport`): where the question stands, no places, no names.
    var diagnosticLine: String {
        "home question \(question.phase.rawValue), places skipped \(question.skipped.count), places over \(question.placesOver)"
            + (foreign ? ", stored by a later version" : "")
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
