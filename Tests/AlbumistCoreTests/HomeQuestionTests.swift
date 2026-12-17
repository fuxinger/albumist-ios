import Foundation
import Testing
@testable import AlbumistCore

/// The question after the first analysis (A154, Fuchs 16.12.2026): "Dein Zuhause?" with since when, asked until
/// it is answered, then the places the user keeps coming back to, which can be skipped. When the start page asks it and
/// what an answer leaves behind; how the app wires it (the card, `choosing` instead of `confirming`, places only with a
/// town's name, UI runs only on a switch) is `HomeQuestionSourceTests`.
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

    /// "Stimmt" on the card: the home Albumist found, since March 2019.
    static let stimmt = HomeSettings().choosing(HomePlace(center: munich, components: nil), from: day(2019, 3, 1), date: now)

    /// The step for a question with nothing set in "Dein Zuhause" and the home known by name, unless said otherwise.
    static func step(_ question: HomeQuestion, settings: HomeSettings = HomeSettings(), homeNamed: Bool = true,
                     candidates: [RecurringPlaceCandidate] = [parents, lake],
                     answers: RecurringPlaceAnswers = RecurringPlaceAnswers()) -> HomeQuestion.Step? {
        question.step(settings: settings, homeNamed: homeNamed, candidates: candidates, answers: answers)
    }

    // MARK: The home

    @Test func theHomeComesFirst() {
        let question = HomeQuestion()
        #expect(Self.step(question) == .home)
        #expect(question.mayAskHome(settings: HomeSettings()))
    }

    /// An unnamed place cannot be recognised: the card waits for the name.
    @Test func notWithoutTheHomesName() {
        #expect(Self.step(HomeQuestion(), homeNamed: false) == nil)
    }

    /// Asked until it is answered („zwingen“): there is no way to put it off, and skipping a place leaves it standing.
    @Test func theHomeStaysUntilItIsAnswered() {
        var question = HomeQuestion()
        question.skip(Self.parents.id)
        question.settle(settings: HomeSettings(), candidates: [], answers: RecurringPlaceAnswers())
        #expect(Self.step(question) == .home)
        #expect(!question.placesOver)
    }

    /// What the user set in "Dein Zuhause" is their answer (a home of their own, also "Stimmt" there, which holds from
    /// the tap; "Kein Zuhause"; a former home; "Automatisch erkennen" chosen there, `changedAt`): the home is not asked,
    /// the places come.
    @Test func whatTheUserSetInTheSettingsIsTheirAnswer() {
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
            #expect(Self.step(HomeQuestion(), settings: settings) == .place(Self.parents))
            #expect(Self.step(HomeQuestion(), settings: settings, candidates: []) == nil)
            #expect(!HomeQuestion().mayAskHome(settings: settings))
        }
    }

    // MARK: The places after the home

    /// After the home: the places the user keeps coming back to, the most stays first, each until it is answered.
    /// A "Nein" makes no new analysis, so its place is still a candidate: the answers decide.
    @Test func thePlacesComeOneByOneAfterTheHome() {
        var question = HomeQuestion()
        question.answeredHome()
        #expect(question.phase == .answered)
        #expect(Self.step(question, settings: Self.stimmt) == .place(Self.parents))
        let yes = RecurringPlaceAnswers().answering(true, at: Self.augsburg, name: "Augsburg", date: Self.now)
        #expect(Self.step(question, settings: Self.stimmt, answers: yes) == .place(Self.lake))
        let both = yes.answering(false, at: Self.garmisch, name: "Garmisch-Partenkirchen", date: Self.now)
        #expect(Self.step(question, settings: Self.stimmt, answers: both) == nil)
    }

    @Test func equalStaysTheLatestVisitFirst() {
        let newer = Self.candidate("b", Self.garmisch, stays: 9, last: Self.day(2026, 12, 1))
        #expect(HomeQuestion().nextPlace([Self.parents, newer], answers: RecurringPlaceAnswers()) == newer)
        let sameDay = Self.candidate("a", Self.garmisch, stays: 9, last: Self.day(2026, 11, 2))
        #expect(HomeQuestion().nextPlace([Self.parents, sameDay], answers: RecurringPlaceAnswers()) == sameDay)
    }

    /// "Überspringen" on a place: the next one comes; a skipped place is asked on its trips only, also after a new
    /// analysis.
    @Test func aSkippedPlaceIsAskedOnItsTripsOnly() {
        var question = HomeQuestion()
        question.answeredHome()
        question.skip(Self.parents.id)
        #expect(Self.step(question, settings: Self.stimmt) == .place(Self.lake))
        question.skip(Self.lake.id)
        #expect(Self.step(question, settings: Self.stimmt) == nil)
        question.skip(Self.lake.id)
        #expect(question.skipped == [Self.parents.id, Self.lake.id])
    }

    /// The places belong to the start: once none is open after an answer, a place a later analysis brings (new photos,
    /// weeks later) is asked on its trip, not on the start page.
    @Test func theQuestionsSettleWhenNoPlaceIsLeft() {
        var question = HomeQuestion()
        question.answeredHome()
        question.settle(settings: Self.stimmt, candidates: [], answers: RecurringPlaceAnswers())
        #expect(question.placesOver)
        #expect(Self.step(question, settings: Self.stimmt) == nil)

        var asking = HomeQuestion()
        asking.answeredHome()
        asking.settle(settings: Self.stimmt, candidates: [Self.parents], answers: RecurringPlaceAnswers())
        #expect(!asking.placesOver)
        #expect(Self.step(asking, settings: Self.stimmt) == .place(Self.parents))

        // Set in the settings: the places settle as after "Stimmt".
        var settings = HomeQuestion()
        settings.settle(settings: Self.stimmt, candidates: [], answers: RecurringPlaceAnswers())
        #expect(settings.placesOver && settings.phase == .open)
    }

    /// The home is answered once, and a value this version cannot read stays over.
    @Test func anAnsweredHomeStaysAnswered() {
        var question = HomeQuestion()
        question.answeredHome()
        question.answeredHome()
        #expect(question.phase == .answered)
        var over = HomeQuestion.over
        over.answeredHome()
        over.skip(Self.parents.id)
        #expect(over.phase == .over && over.skipped.isEmpty)
        #expect(Self.step(over, settings: Self.stimmt) == nil)
    }

    // MARK: Stored form

    @Test func storedAndReadBack() throws {
        var question = HomeQuestion()
        question.answeredHome()
        question.skip(Self.parents.id)
        let data = try #require(question.encoded())
        #expect(HomeQuestion.decode(data) == question)
        var settled = question
        settled.settle(settings: Self.stimmt, candidates: [], answers: RecurringPlaceAnswers())
        #expect(HomeQuestion.decode(try #require(settled.encoded())) == settled)
    }

    /// "Seit September 2023", the year turnable on the card (Fuchs 17.12.2026: „Seit September 2023 aber man kann die Jahre
    /// direkt dort scrollen“): "Stimmt" stores the day proposed from the photos in its own year, also when the wheel was
    /// turned away and back; in another year the first of the same month at midnight, in the calendar of the iPhone.
    @Test func theTurnedYearHoldsFromTheFirstOfTheProposedMonth() {
        let proposed = Self.day(2023, 9, 14, hour: 9)
        #expect(HomeQuestion.sinceDay(proposed: proposed, year: nil, calendar: Self.calendar) == proposed)
        #expect(HomeQuestion.sinceDay(proposed: proposed, year: 2023, calendar: Self.calendar) == proposed)
        #expect(HomeQuestion.sinceDay(proposed: proposed, year: 2019, calendar: Self.calendar) == Self.day(2019, 9, 1, hour: 0))
        #expect(HomeQuestion.sinceDay(proposed: proposed, year: 2025, calendar: Self.calendar) == Self.day(2025, 9, 1, hour: 0))
        let newYearsEve = Self.day(2020, 12, 31, hour: 23)
        #expect(HomeQuestion.sinceDay(proposed: newYearsEve, year: 2016, calendar: Self.calendar) == Self.day(2016, 12, 1, hour: 0))
    }

    /// The wheel ends at the last year whose proposed month has begun: September 2026 can be chosen on 16 December 2026,
    /// December 2026 too, but not a month still ahead (a home from the future would plan the trips wrongly). It starts
    /// in 1900, or at a proposal before it.
    @Test func theWheelOffersNoMonthAhead() {
        #expect(HomeQuestion.sinceYears(proposed: Self.day(2023, 9, 14), now: Self.now, calendar: Self.calendar) == 1900...2026)
        #expect(HomeQuestion.sinceYears(proposed: Self.day(2025, 12, 20), now: Self.now, calendar: Self.calendar) == 1900...2026)
        let march = Self.day(2026, 3, 2)
        #expect(HomeQuestion.sinceYears(proposed: Self.day(2021, 9, 14), now: march, calendar: Self.calendar) == 1900...2025)
        #expect(HomeQuestion.sinceYears(proposed: Self.day(2026, 3, 1), now: march, calendar: Self.calendar) == 1900...2026)
        #expect(HomeQuestion.sinceYears(proposed: Self.day(1890, 2, 1), now: march, calendar: Self.calendar) == 1890...2026)
        // A proposal ahead of today (a clock set back) is read as today: its own year stays on the wheel.
        #expect(HomeQuestion.sinceYears(proposed: Self.day(2026, 11, 1), now: march, calendar: Self.calendar) == 1900...2026)
    }

    /// A later version's value and a damaged one are not read (the store counts the question as over and leaves the
    /// value as it is).
    @Test func valuesThisVersionCannotReadAreNotRead() {
        let later = #"{"phase":"open","skipped":[],"placesOver":false,"formatVersion":2}"#
        #expect(HomeQuestion.decode(Data(later.utf8)) == nil)
        let unknownPhase = #"{"phase":"postponed","skipped":[],"placesOver":false,"formatVersion":1}"#
        #expect(HomeQuestion.decode(Data(unknownPhase.utf8)) == nil)
        #expect(HomeQuestion.decode(Data("damaged".utf8)) == nil)
        let first = #"{"phase":"open","skipped":[],"placesOver":false,"formatVersion":1}"#
        #expect(HomeQuestion.decode(Data(first.utf8)) == HomeQuestion())
    }
}
