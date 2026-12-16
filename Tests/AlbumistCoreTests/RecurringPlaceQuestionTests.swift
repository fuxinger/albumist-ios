import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// When Albumist asks „Bist du hier öfter?“ (Z232, R1): from four separate stays at one place within a year on, however
/// close together they are (Fuchs 15.12.2026, E30-58: „R1 – 28-Tage-Grenze streichen“). The stays stay trips meanwhile
/// (E30-53). Sollwerte: Research `kampagnen/linux/referenz-v1/A137-R1-R2-SOLL.md` @240bf93 and the H5 case
/// `h5-four-close` (`h5_z223_z228.py`, four stays of four days within 15 days, home photographed every day between).
@Suite("Recurring place question")
struct RecurringPlaceQuestionTests {
    static let paris = GeoCoordinate(latitude: 48.8566, longitude: 2.3522)
    let detector = TripDetector(calendar: Fixture.calendar)

    /// A photo at home at 10:00 every day of 2024 the user is not away; eight photos a day (10:00 to 17:00) at Paris on
    /// the `days` days from each start on. Day 0 is 1 January 2024 (UTC, like the H5 fixtures).
    /// With `perStay`, only the first that many of a stay's photos, two a day.
    static func library(starts: [Int], days: Int, perStay: Int? = nil) -> (assets: [AssetSnapshot], stays: [[AssetID]]) {
        let base = Fixture.date("2024-01-01")
        func at(_ day: Int, hour: Int) -> Date { base.addingTimeInterval(Double(day) * 86_400 + Double(hour) * 3_600) }
        let away = Set(starts.flatMap { $0..<($0 + days) })
        var lib = LibraryBuilder()
        for day in 0...365 where !away.contains(day) { _ = lib.photo(at: at(day, hour: 10), Fixture.Places.munichHome) }
        let stays = starts.map { start in
            let times = (start..<(start + days)).flatMap { day in (0..<(perStay == nil ? 8 : 2)).map { (day, 10 + $0) } }
            return times.prefix(perStay ?? times.count).map { lib.photo(at: at($0.0, hour: $0.1), paris) }
        }
        return (lib.assets, stays)
    }

    func questions(_ assets: [AssetSnapshot], answers: RecurringPlaceAnswers = .init(),
                   splitBefore days: [Int] = []) -> (trips: [Trip], asked: [RecurringPlaceCandidate]) {
        let base = Fixture.date("2024-01-01")
        let corrections = days.reduce(TripCorrections()) { $0.splitting(at: base.addingTimeInterval(Double($1) * 86_400)) }
        let analysis = detector.analyse(in: assets, corrections: corrections, places: answers)
        let report = RecurringPlaceReport(analysis, trips: analysis.trips, answers: answers)
        return (analysis.trips, report.candidates)
    }

    /// The table of R1 (Research `A137-R1-R2-SOLL.md` @240bf93): four stays spread over 15, 27, 28 or 29 days are asked
    /// about; over exactly 365 days too, over 366 not (the year of `RecurringPlaces.window` includes its last instant);
    /// of five stays, the four youngest within a year are enough; three are never enough.
    @Test(arguments: [15, 27, 28, 29, 365])
    func fourStaysWithinAYearAreAskedAboutHoweverCloseTogether(span: Int) {
        let first = Fixture.date("2024-01-01")
        let starts = [0, span / 3, (2 * span) / 3, span].map { first.addingTimeInterval(Double($0) * 86_400) }
        #expect(RecurringPlaces.isRecurring(starts))
        #expect(!RecurringPlaces.isRecurring(Array(starts.dropLast())))
    }

    /// Four stays over more than a year are not asked about; with a fifth, the four youngest lie within one.
    @Test func fourStaysOverMoreThanAYearAreNotAskedAbout() {
        let first = Fixture.date("2024-01-01")
        let starts = [0, 100, 200, 366].map { first.addingTimeInterval(Double($0) * 86_400) }
        #expect(!RecurringPlaces.isRecurring(starts))
        // A fifth stay: the four youngest lie within a year.
        #expect(RecurringPlaces.isRecurring(starts + [first.addingTimeInterval(400 * 86_400)]))
    }

    /// Four stays of four days with a day at home between each: four trips, and the question about the place, whether
    /// the four arrivals lie 15, 27, 28 or 29 days apart (before E30-58, only from 28 days on).
    @Test(arguments: [15, 27, 28, 29])
    func fourStaysCloseTogetherAreFourTripsAndAskedAbout(span: Int) throws {
        let starts = [15: [10, 15, 20, 25], 27: [10, 19, 28, 37], 28: [10, 19, 28, 38], 29: [10, 19, 29, 39]][span]!
        let library = Self.library(starts: starts, days: 4)
        let (trips, asked) = questions(library.assets)
        #expect(Set(trips.map { Set($0.geotaggedAssetIDs) }) == Set(library.stays.map(Set.init)), "starts \(starts)")
        let question = try #require(asked.first, "starts \(starts)")
        #expect(asked.count == 1)
        #expect(question.stayCount == 4)
        #expect(question.tripIDs.count == 4)
        #expect(GeoMath.distance(question.center, Self.paris) < 1_000)
    }

    /// Three stays are not asked about, however close; an answer ends the question, „Ja“ and „Nein“ alike.
    @Test func threeStaysOrAnAnswerAreNotAskedAbout() throws {
        #expect(questions(Self.library(starts: [10, 15, 20], days: 4).assets).asked.isEmpty)
        let four = Self.library(starts: [10, 15, 20, 25], days: 4)
        let question = try #require(questions(four.assets).asked.first)
        for oftenHere in [true, false] {
            let answers = RecurringPlaceAnswers().answering(oftenHere, at: question.center, name: nil, date: Fixture.date("2025-01-01"))
            #expect(questions(four.assets, answers: answers).asked.isEmpty, "oftenHere \(oftenHere)")
        }
    }

    /// A holiday the user split in the Reise-Werkstatt is one stay, however many parts it has (R1 Sollwerte: one stay in
    /// parts is not counted up; Fable M1 on e5a54d4): twelve days split three times are four trips and no question; three
    /// holidays, one of them split, are asked about only with a fourth, as four stays.
    @Test func aHolidaySplitByHandIsOneStay() throws {
        let parts = questions(Self.library(starts: [100], days: 12).assets, splitBefore: [103, 106, 109])
        #expect(parts.trips.count == 4)
        #expect(parts.asked.isEmpty)
        #expect(questions(Self.library(starts: [10, 40, 100], days: 12).assets, splitBefore: [103, 106]).asked.isEmpty)
        let four = questions(Self.library(starts: [10, 40, 100, 200], days: 12).assets, splitBefore: [103, 106])
        let question = try #require(four.asked.first)
        #expect(four.asked.count == 1)
        #expect(question.stayCount == 4)
        #expect(question.tripIDs.count == 6)
    }

    /// With R2 (five shots make an own trip album): four holidays of five photos each are four trip suggestions and one
    /// question; „Nein, das sind Reisen“ keeps the four, „Ja“ takes them out of the trips.
    @Test func fourSmallHolidaysAreFourTripAlbumsUntilTheAnswerYes() throws {
        let library = Self.library(starts: [10, 40, 70, 100], days: 4, perStay: 5)
        func tripAlbums(_ answers: RecurringPlaceAnswers) -> [AlbumProposal] {
            let analysis = detector.analyse(in: library.assets, places: answers)
            let report = RecurringPlaceReport(analysis, trips: analysis.trips, answers: answers)
            var tripOf: [AssetID: AlbumistID] = [:]
            for trip in analysis.trips { for id in trip.geotaggedAssetIDs { tripOf[id] = trip.id } }
            let facts = library.assets.map { asset -> AssetFacts in
                var f = AssetFacts(asset: asset)
                f.tripID = tripOf[asset.id]
                return f
            }
            return ProposalEngine(settings: OrganizationSettings(), calendar: Fixture.calendar)
                .proposals(for: AnalysisSnapshot(facts: facts, trips: analysis.trips, recurringPlaces: report.places))
                .filter { $0.kind == .trip }
        }
        let open = tripAlbums(.init())
        #expect(Set(open.map(\.assetIDs)) == Set(library.stays.map(Set.init)))
        let question = try #require(questions(library.assets).asked.first)
        let date = Fixture.date("2025-01-01")
        #expect(tripAlbums(RecurringPlaceAnswers().answering(false, at: question.center, name: nil, date: date)).count == 4)
        #expect(tripAlbums(RecurringPlaceAnswers().answering(true, at: question.center, name: nil, date: date)).isEmpty)
    }
}
