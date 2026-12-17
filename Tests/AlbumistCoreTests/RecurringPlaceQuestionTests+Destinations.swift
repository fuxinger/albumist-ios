import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A place that is one of two destinations of one trip (Z266; Fuchs 16.12.2026, E30-73: „Jeder eigenständige
/// Zielaufenthalt zählt für die Frage ‚Bist du hier öfter?‘ einmal, auch wenn er Teil einer gemeinsamen Reise ist“).
/// Five days in Tokyo and five in Barcelona with up to two days at home between and no photo there are one trip
/// „Japan & Spanien“ (E30-69, random library seed 16314); its main place is Tokyo, and its days in Barcelona were not
/// counted, so the fourth arrival in Barcelona within a year was not asked about. Sollwerte: Research
/// `kampagnen/linux/referenz-v1/z266_soll.py` @55ff24f (six neighbour cases with both groupings, fragments once,
/// 365/366 days, answered, the main place alone fails). Here New York and Barcelona from Munich: Munich lies on the way
/// from Tokyo to Barcelona (10 km longer), so over ten hours between them are a way home unseen and two trips.
extension RecurringPlaceQuestionTests {
    static let newYork = GeoCoordinate(latitude: 40.7128, longitude: -74.0060)
    static let barcelona = GeoCoordinate(latitude: 41.3874, longitude: 2.1686)
    static let lisbon = GeoCoordinate(latitude: 38.7223, longitude: -9.1393)

    /// Days at one place: from day `start` on, `days` days, `perDay` photos a day 37 minutes apart from `hour` on (UTC).
    struct Away {
        var place: GeoCoordinate
        var start: Int
        var days: Int
        var hour = 9
        var perDay = 12
    }

    /// At home in Munich three photos at 18:00 every day from June 2024 to July 2026, but not on the days away, nor on
    /// `noPhotoAtHome`; one photo at home at the hours `extraAtHome` (hours after day 0). Day 0 is 10 January 2025.
    static func world(_ away: [Away], noPhotoAtHome: [Int] = [], extraAtHome: [Int] = []) -> (assets: [AssetSnapshot], stays: [[AssetID]]) {
        let base = Fixture.date("2025-01-10")
        func at(_ day: Int, minutes: Int) -> Date { base.addingTimeInterval(Double(day) * 86_400 + Double(minutes) * 60) }
        let skip = Set(away.flatMap { $0.start..<($0.start + $0.days) } + noPhotoAtHome)
        var lib = LibraryBuilder()
        for day in -220...540 where !skip.contains(day) {
            for photo in 0..<3 { _ = lib.photo(at: at(day, minutes: 18 * 60 + photo * 37), Fixture.Places.munichHome) }
        }
        for hour in extraAtHome { _ = lib.photo(at: at(0, minutes: hour * 60), Fixture.Places.munichHome) }
        let stays = away.map { stay in
            (stay.start..<(stay.start + stay.days)).flatMap { day in
                (0..<stay.perDay).map { lib.photo(at: at(day, minutes: stay.hour * 60 + $0 * 37), stay.place) }
            }
        }
        return (lib.assets, stays)
    }

    /// Three holidays in Barcelona (days 0, 100 and 200), then five days in New York (photos from midnight to 7:00 UTC)
    /// and, after `homeDays` days at home, the fourth holiday in Barcelona from day 308 (R1 Sollwerte: B at 0, 100, 200,
    /// 308; A at 303 minus the days at home).
    static func newYorkThenBarcelona(homeDays: Int, fourthAt fourth: Int = 308, earlier: [Int] = [0, 100, 200]) -> [Away] {
        earlier.map { Away(place: barcelona, start: $0, days: 5) }
            + [Away(place: newYork, start: fourth - 5 - homeDays, days: 5, hour: 0), Away(place: barcelona, start: fourth, days: 5)]
    }

    /// The analysis and its questions, with the user's joins and answers.
    func analysed(_ assets: [AssetSnapshot], joins: [DateInterval] = [], answers: RecurringPlaceAnswers = .init())
        -> (analysis: TripAnalysis, report: RecurringPlaceReport) {
        let analysis = detector.analyse(in: assets, corrections: TripCorrections(forcedJoins: joins), places: answers)
        return (analysis, RecurringPlaceReport(analysis, trips: analysis.trips, answers: answers))
    }

    /// The six neighbour cases of the Sollwerte: zero, one or two days at home between New York and Barcelona, with no
    /// photo at home (one trip „USA & Spanien“, red before Z266: three stays, no question) or with one the user can have
    /// taken (two trips, and the same two joined by hand into one). Every time Barcelona has four stays within a year and
    /// is asked about, New York is not; the question shows on the three holidays in Barcelona, not on the trip whose main
    /// place is New York.
    @Test(arguments: [0, 1, 2], [false, true])
    func theFourthArrivalCountsAlsoAsPartOfATripToTwoPlaces(homeDays: Int, photoAtHome: Bool) throws {
        let between = Array((308 - homeDays)..<308)
        // A photo at home at 20:00 on the last day in New York, or at noon on the first day at home: the flight home fits.
        let photo = homeDays == 0 ? [303 * 24 + 4 * 24 + 20] : [(308 - homeDays) * 24 + 12]
        let world = Self.world(Self.newYorkThenBarcelona(homeDays: homeDays), noPhotoAtHome: between, extraAtHome: photoAtHome ? photo : [])
        let newYork = Set(world.stays[3]), barcelona = Set(world.stays[4])
        let both = DateInterval(start: Fixture.date("2025-01-10").addingTimeInterval(Double(303 - homeDays) * 86_400),
                                end: Fixture.date("2025-01-10").addingTimeInterval(313 * 86_400))
        for joins in photoAtHome ? [[], [both]] : [[]] {
            let (analysis, report) = analysed(world.assets, joins: joins)
            let label = "\(homeDays) days at home, photo \(photoAtHome), joined \(!joins.isEmpty)"
            let together = !photoAtHome || !joins.isEmpty
            let usaAndSpain = analysis.trips.first { newYork.isSubset(of: Set($0.geotaggedAssetIDs)) }
            #expect(usaAndSpain.map { barcelona.isSubset(of: Set($0.geotaggedAssetIDs)) } == together, "\(label)")
            if together, let trip = usaAndSpain {
                #expect(report.tripPlaces[trip.id].map { GeoMath.distance($0, Self.newYork) < 1_000 } == true, "\(label): its main place")
                #expect(report.question(forTrip: trip.id) == nil, "\(label): „hier“ on that card is New York")
            }
            let question = try #require(report.candidates.first, "\(label)")
            #expect(report.candidates.count == 1, "\(label): New York once is not asked about")
            #expect(GeoMath.distance(question.center, Self.barcelona) < 1_000, "\(label)")
            #expect(question.stayCount == 4, "\(label)")
            #expect(question.tripIDs.count == (together ? 3 : 4), "\(label)")
            for stay in world.stays.prefix(3) {
                let trip = try #require(analysis.trips.first { Set($0.geotaggedAssetIDs) == Set(stay) }, "\(label)")
                #expect(report.question(forTrip: trip.id) == question, "\(label)")
            }
        }
    }

    /// The negative cases of the Sollwerte: three stays in Barcelona, one of them on the trip with New York, are not asked
    /// about; neither is a fourth arrival 366 days after the first (365 still is); an answer ends the question, and „Ja“
    /// takes the days in Barcelona out of the trip with New York, which stays a trip.
    @Test func threeStaysAWindowOverAYearOrAnAnswerAreNotAskedAbout() throws {
        let three = Self.world(Self.newYorkThenBarcelona(homeDays: 2, earlier: [0, 200]), noPhotoAtHome: [306, 307])
        #expect(analysed(three.assets).report.candidates.isEmpty)
        for (fourth, asked) in [(365, true), (366, false)] {
            let world = Self.world(Self.newYorkThenBarcelona(homeDays: 2, fourthAt: fourth), noPhotoAtHome: [fourth - 2, fourth - 1])
            #expect(analysed(world.assets).report.candidates.map(\.stayCount) == (asked ? [4] : []), "fourth arrival on day \(fourth)")
        }
        let world = Self.world(Self.newYorkThenBarcelona(homeDays: 2), noPhotoAtHome: [306, 307])
        let question = try #require(analysed(world.assets).report.candidates.first)
        for oftenHere in [true, false] {
            let answers = RecurringPlaceAnswers().answering(oftenHere, at: question.center, name: nil, date: Fixture.date("2026-07-01"))
            let (analysis, report) = analysed(world.assets, answers: answers)
            #expect(report.candidates.isEmpty, "oftenHere \(oftenHere)")
            let inTrips = Set(analysis.trips.flatMap(\.geotaggedAssetIDs))
            #expect(Set(world.stays[3]).isSubset(of: inTrips), "oftenHere \(oftenHere): New York stays a trip")
            #expect(Set(world.stays[4]).isDisjoint(with: inTrips) == oftenHere, "oftenHere \(oftenHere)")
        }
    }

    /// A place a trip comes back to counts once (no fragments counted up): one day in Barcelona, three in Lisbon, one in
    /// Barcelona and three in Lisbon are one trip and one stay in each; with two holidays in Barcelona before, three
    /// stays, no question; with a third, four.
    @Test func aPlaceATripComesBackToCountsOnce() throws {
        let back = [Away(place: Self.barcelona, start: 300, days: 1), Away(place: Self.lisbon, start: 301, days: 3),
                    Away(place: Self.barcelona, start: 304, days: 1), Away(place: Self.lisbon, start: 305, days: 3)]
        let holidays = [0, 100, 200].map { Away(place: Self.barcelona, start: $0, days: 5) }
        let three = analysed(Self.world(Array(holidays.dropFirst()) + back).assets)
        #expect(three.analysis.trips.count == 3)
        #expect(three.report.candidates.isEmpty)
        let four = analysed(Self.world(holidays + back).assets).report.candidates
        #expect(four.map(\.stayCount) == [4])
        #expect(four.first.map { GeoMath.distance($0.center, Self.barcelona) < 1_000 } == true)
    }

    /// Three short stays in Barcelona, too small for a trip each, and its days on the trip with New York: four stays and a
    /// trip there, asked about on the start page once the home is answered (A154), on no trip card, since that trip was
    /// mostly in New York.
    @Test func aPlaceOnlyPartOfATripIsAskedAboutOnTheStartPage() throws {
        let short = [0, 100, 200].map { Away(place: Self.barcelona, start: $0, days: 1, perDay: 2) }
        let world = Self.world(short + Self.newYorkThenBarcelona(homeDays: 2, earlier: []), noPhotoAtHome: [306, 307])
        let (analysis, report) = analysed(world.assets)
        #expect(analysis.trips.count == 1)
        let question = try #require(report.candidates.first)
        #expect(question.stayCount == 4)
        #expect(question.tripIDs.isEmpty)
        var start = HomeQuestion()
        start.answeredHome()
        #expect(start.step(settings: HomeSettings(), homeNamed: true, candidates: report.candidates, answers: .init()) == .place(question))
    }

    /// The destinations of a stay (`RecurringPlaces.places`): the main place as before, then each place of a day or more
    /// at least 150 km from every destination before it; a day 90 km away is part of the holiday, like a day trip.
    @Test func theDestinationsOfAStay() throws {
        let girona = GeoCoordinate(latitude: 41.9794, longitude: 2.8214)
        let valencia = GeoCoordinate(latitude: 39.4699, longitude: -0.3763)
        let base = Fixture.date("2025-01-10")
        func days(_ place: GeoCoordinate, _ range: Range<Int>) -> [(date: Date, coordinate: GeoCoordinate)] {
            range.flatMap { day in (0..<6).map { (base.addingTimeInterval(Double(day) * 86_400 + Double(9 * 60 + $0 * 37) * 60), place) } }
        }
        func places(_ photos: [(date: Date, coordinate: GeoCoordinate)]) -> [StayPlace] {
            RecurringPlaces.places(of: photos, calendar: Fixture.calendar, apart: TripDetector.Configuration().farApartMeters)
        }
        let excursion = days(Self.barcelona, 0..<3) + days(girona, 3..<4) + days(Self.barcelona, 4..<6)
        #expect(GeoMath.distance(Self.barcelona, girona) < 100_000)
        #expect(places(excursion).count == 1)
        let onward = days(Self.barcelona, 0..<3) + days(valencia, 3..<4) + days(Self.barcelona, 4..<6)
        let two = places(onward)
        #expect(two.count == 2)
        #expect(two.map { GeoMath.distance($0.center, Self.barcelona) < 1_000 } == [true, false])
        #expect(two.last.map { ($0.start, $0.end) == (onward[18].date, onward[23].date) } == true)
        for photos in [excursion, onward] {
            let main = try #require(RecurringPlaces.mainPlace(of: photos, calendar: Fixture.calendar))
            #expect(places(photos).first?.center == main)
        }
    }
}
