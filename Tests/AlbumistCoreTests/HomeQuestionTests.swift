import Foundation
import Testing
@testable import AlbumistCore

/// The question after the first analysis (A154, Fuchs 16.12.2026): "Ist das dein Zuhause?" with since when, then the
/// places the user keeps coming back to, never forced. When the start page asks it and what an answer leaves behind;
/// how the app wires it (the card, `choosing` instead of `confirming`, UI runs only on a switch) is
/// `HomeQuestionSourceTests`.
@Suite("Home question after the first analysis")
struct HomeQuestionTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    static func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    static let now = day(2026, 12, 16, hour: 19)
    static let munich = GeoCoordinate(latitude: 48.137, longitude: 11.575)
    static let augsburg = GeoCoordinate(latitude: 48.371, longitude: 10.898)
    static let garmisch = GeoCoordinate(latitude: 47.492, longitude: 11.095)

    static func candidate(_ id: String, _ center: GeoCoordinate, stays: Int, last: Date) -> RecurringPlaceCandidate {
        RecurringPlaceCandidate(id: AlbumistID(id), center: center, stayCount: stays, firstVisit: day(2024, 1, 5),
                                lastVisit: last, tripIDs: [AlbumistID("trip-" + id)])
    }

    static let parents = candidate("augsburg", augsburg, stays: 9, last: day(2026, 11, 2))
    static let lake = candidate("garmisch", garmisch, stays: 5, last: day(2026, 8, 20))

    /// The step for a question with nothing set in "Dein Zuhause" and the home known by name, unless said otherwise.
    static func step(_ question: HomeQuestion, analysedOnce: Bool = true, settings: HomeSettings = HomeSettings(),
                     homeNamed: Bool = true, candidates: [RecurringPlaceCandidate] = [parents, lake],
                     answers: RecurringPlaceAnswers = RecurringPlaceAnswers(), now: Date = now) -> HomeQuestion.Step? {
        question.step(analysedOnce: analysedOnce, settings: settings, homeNamed: homeNamed, candidates: candidates,
                      answers: answers, now: now, calendar: calendar)
    }

    // MARK: When the home is asked

    @Test func theHomeIsAskedOnceTheFirstAnalysisWentThrough() {
        let question = HomeQuestion()
        #expect(Self.step(question, analysedOnce: false) == nil)
        #expect(Self.step(question) == .home)
        #expect(question.mayAskHome(settings: HomeSettings(), now: Self.now, calendar: Self.calendar))
    }

    /// An unnamed place cannot be recognised: the card waits for the name (offline: the region).
    @Test func notWithoutTheHomesName() {
        #expect(Self.step(HomeQuestion(), homeNamed: false) == nil)
    }

    /// What the user set in "Dein Zuhause" is their answer: a home of their own (also "Stimmt" there, which holds from
    /// the tap), "Kein Zuhause", a former home, or "Automatisch erkennen" chosen there (`changedAt`).
    @Test func notOnceTheUserSetSomethingInTheSettings() {
        let place = HomePlace(center: Self.munich, components: nil)
        let base = HomeSettings()
        let set: [HomeSettings] = [
            base.confirming(place, date: Self.now),
            base.choosing(place, from: Self.day(2019, 3, 1), date: Self.now),
            base.withoutHome(date: Self.now),
            base.addingFormer(FormerHome(place: place, until: Self.day(2018, 12, 31)), date: Self.now),
            base.choosing(place, from: nil, date: Self.now).automatic(date: Self.now),
        ]
        for settings in set {
            #expect(Self.step(HomeQuestion(), settings: settings) == nil)
            #expect(!HomeQuestion().mayAskHome(settings: settings, now: Self.now, calendar: Self.calendar))
        }
    }

    // MARK: "Später"

    /// The first "Später": not again today (also not late in the evening), again the next morning; the second: never.
    @Test func laterHidesItUntilALaterDayThenForGood() {
        var question = HomeQuestion()
        question.postponed(now: Self.now, calendar: Self.calendar)
        #expect(question.phase == .postponed)
        #expect(Self.step(question) == nil)
        #expect(Self.step(question, now: Self.day(2026, 12, 16, hour: 23)) == nil)
        #expect(Self.step(question, now: Self.day(2026, 12, 17, hour: 7)) == .home)
        question.postponed(now: Self.day(2026, 12, 17, hour: 7), calendar: Self.calendar)
        #expect(question.phase == .over)
        #expect(Self.step(question, now: Self.day(2027, 6, 1)) == nil)
        #expect(!question.mayAskHome(settings: HomeSettings(), now: Self.day(2027, 6, 1), calendar: Self.calendar))
    }

    /// Postponed and then answered in the settings: the settings are the answer, the card never comes back.
    @Test func postponedThenSetInTheSettings() {
        var question = HomeQuestion()
        question.postponed(now: Self.now, calendar: Self.calendar)
        let settings = HomeSettings().withoutHome(date: Self.now)
        #expect(Self.step(question, settings: settings, now: Self.day(2026, 12, 20)) == nil)
    }

    // MARK: The places after the home

    /// After the home: the places the user keeps coming back to, the most stays first, each until it is answered.
    /// A "Nein" makes no new analysis, so its place is still a candidate: the answers decide.
    @Test func thePlacesComeOneByOneAfterTheHome() {
        var question = HomeQuestion()
        question.answeredHome()
        #expect(question.phase == .answered)
        // Answered "Stimmt": the settings are no longer untouched, the places are asked all the same.
        let settings = HomeSettings().choosing(HomePlace(center: Self.munich, components: nil), from: Self.day(2019, 3, 1), date: Self.now)
        #expect(Self.step(question, settings: settings) == .place(Self.parents))
        let yes = RecurringPlaceAnswers().answering(true, at: Self.augsburg, name: "Augsburg", date: Self.now)
        #expect(Self.step(question, settings: settings, answers: yes) == .place(Self.lake))
        let both = yes.answering(false, at: Self.garmisch, name: "Garmisch-Partenkirchen", date: Self.now)
        #expect(Self.step(question, settings: settings, answers: both) == nil)
    }

    @Test func equalStaysTheLatestVisitFirst() {
        let newer = Self.candidate("b", Self.garmisch, stays: 9, last: Self.day(2026, 12, 1))
        #expect(HomeQuestion.nextPlace([Self.parents, newer], answers: RecurringPlaceAnswers()) == newer)
        let sameDay = Self.candidate("a", Self.garmisch, stays: 9, last: Self.day(2026, 11, 2))
        #expect(HomeQuestion.nextPlace([Self.parents, sameDay], answers: RecurringPlaceAnswers()) == sameDay)
    }

    /// "Später" on a place ends the places: they stay on their trips, as before.
    @Test func laterOnAPlaceEndsThePlaces() {
        var question = HomeQuestion()
        question.answeredHome()
        question.endPlaces()
        #expect(Self.step(question) == nil)
    }

    /// The places belong to the start: once none is open after an answer, a place a later analysis brings (new photos,
    /// weeks later) is asked on its trip, not on the start page.
    @Test func theQuestionsSettleWhenNoPlaceIsLeft() {
        var question = HomeQuestion()
        question.answeredHome()
        question.settle(candidates: [], answers: RecurringPlaceAnswers())
        #expect(question.placesOver)
        #expect(Self.step(question) == nil)

        var asking = HomeQuestion()
        asking.answeredHome()
        asking.settle(candidates: [Self.parents], answers: RecurringPlaceAnswers())
        #expect(!asking.placesOver)
        #expect(Self.step(asking) == .place(Self.parents))
        // Settling before the home was answered changes nothing.
        var open = HomeQuestion()
        open.settle(candidates: [], answers: RecurringPlaceAnswers())
        #expect(!open.placesOver)
        #expect(Self.step(open) == .home)
    }

    /// The home is answered once: a late "Später" (a second tap while the change was stored) does not take it back.
    @Test func anAnsweredHomeStaysAnswered() {
        var question = HomeQuestion()
        question.answeredHome()
        question.postponed(now: Self.now, calendar: Self.calendar)
        #expect(question.phase == .answered)
        var over = HomeQuestion.over
        over.answeredHome()
        #expect(over.phase == .over)
    }

    // MARK: Stored form

    @Test func storedAndReadBack() throws {
        var question = HomeQuestion()
        question.postponed(now: Self.now, calendar: Self.calendar)
        let data = try #require(question.encoded())
        #expect(HomeQuestion.decode(data) == question)
        var answered = HomeQuestion()
        answered.answeredHome()
        answered.endPlaces()
        #expect(HomeQuestion.decode(try #require(answered.encoded())) == answered)
    }

    /// A later version's value and one this version could never have written are not read (the store counts the
    /// question as over and leaves the value as it is).
    @Test func valuesThisVersionCannotReadAreNotRead() {
        let later = #"{"phase":"open","placesOver":false,"formatVersion":2}"#
        #expect(HomeQuestion.decode(Data(later.utf8)) == nil)
        let postponedWithoutDay = #"{"phase":"postponed","placesOver":false,"formatVersion":1}"#
        #expect(HomeQuestion.decode(Data(postponedWithoutDay.utf8)) == nil)
        let unknownPhase = #"{"phase":"asked","placesOver":false,"formatVersion":1}"#
        #expect(HomeQuestion.decode(Data(unknownPhase.utf8)) == nil)
        #expect(HomeQuestion.decode(Data("damaged".utf8)) == nil)
        let first = #"{"phase":"open","placesOver":false,"formatVersion":1}"#
        #expect(HomeQuestion.decode(Data(first.utf8)) == HomeQuestion())
    }
}
