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
    /// is asked about, New York is not; the question shows on the three holidays in Barcelona and on the trip with the
    /// fourth arrival, there by Barcelona's name where the trip was mostly in New York (Fable review of Z266, M2: else it
    /// is asked nowhere once the holidays' albums are made). An album of the photos in New York does not ask about
    /// Barcelona.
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
            let usaAndSpain = try #require(analysis.trips.first { newYork.isSubset(of: Set($0.geotaggedAssetIDs)) }, "\(label)")
            #expect(barcelona.isSubset(of: Set(usaAndSpain.geotaggedAssetIDs)) == together, "\(label)")
            #expect(report.tripPlaces[usaAndSpain.id].map { GeoMath.distance($0, Self.newYork) < 1_000 } == true, "\(label): its main place")
            let question = try #require(report.candidates.first, "\(label)")
            #expect(report.candidates.count == 1, "\(label): New York once is not asked about")
            #expect(GeoMath.distance(question.center, Self.barcelona) < 1_000, "\(label)")
            #expect(question.stayCount == 4, "\(label)")
            #expect(question.tripIDs.count == 4, "\(label)")
            for stay in world.stays.prefix(3) {
                let trip = try #require(analysis.trips.first { Set($0.geotaggedAssetIDs) == Set(stay) }, "\(label)")
                #expect(report.question(forTrip: trip.id) == question, "\(label)")
                #expect(report.isMainPlace(question, ofTrip: trip.id), "\(label): „hier“")
            }
            let fourth = try #require(analysis.trips.first { barcelona.isSubset(of: Set($0.geotaggedAssetIDs)) }, "\(label)")
            #expect(report.question(forTrip: fourth.id) == question, "\(label): asked on the trip with the fourth arrival")
            #expect(report.isMainPlace(question, ofTrip: fourth.id) == !together, "\(label): „hier“ would be New York")
            if !together { #expect(report.question(forTrip: usaAndSpain.id) == nil, "\(label): New York alone") }
            var tripOf: [AssetID: AlbumistID] = [:]
            for trip in analysis.trips { for id in trip.geotaggedAssetIDs { tripOf[id] = trip.id } }
            let inNewYork = AlbumProposal(id: AlbumistID("place-new-york"), kind: .placeCollection(.locality), title: "New York", assetIDs: newYork)
            #expect(report.question(for: inNewYork) { tripOf[$0] } == nil, "\(label): the album of New York")
            let inBarcelona = AlbumProposal(id: AlbumistID("place-barcelona"), kind: .placeCollection(.locality), title: "Barcelona",
                                            assetIDs: Set(world.stays.prefix(3).joined()).union(barcelona))
            #expect(report.question(for: inBarcelona) { tripOf[$0] } == question, "\(label): the album of Barcelona")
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

    /// Three short stays in Barcelona, too small for a trip each, and its days on the trip with New York: four stays, a
    /// trip there and stays mostly there. Asked about on that trip by Barcelona's name and on the start page once the home
    /// is answered (A154).
    @Test func aPlaceOnlyPartOfATripIsAskedAboutOnThatTripAndTheStartPage() throws {
        let short = [0, 100, 200].map { Away(place: Self.barcelona, start: $0, days: 1, perDay: 2) }
        let world = Self.world(short + Self.newYorkThenBarcelona(homeDays: 2, earlier: []), noPhotoAtHome: [306, 307])
        let (analysis, report) = analysed(world.assets)
        let trip = try #require(analysis.trips.first)
        #expect(analysis.trips.count == 1)
        let question = try #require(report.candidates.first)
        #expect(question.stayCount == 4)
        #expect(question.tripIDs == [trip.id])
        #expect(report.question(forTrip: trip.id) == question)
        #expect(!report.isMainPlace(question, ofTrip: trip.id))
        var start = HomeQuestion()
        start.answeredHome()
        #expect(start.step(settings: HomeSettings(), homeNamed: true, candidates: report.candidates, answers: .init()) == .place(question))
    }

    /// „Keine Reise, hier bin ich öfter“ on the trip „USA & Spanien“ marks New York, where it mostly was, also while its
    /// card asks about Barcelona and after „Nein“ there (Fable review of Z266, S1: it marked Barcelona, and the holidays
    /// there were trips no more); on a holiday in Barcelona and on the album of Barcelona it marks Barcelona.
    @Test func notATripOnATripToTwoPlacesMarksItsOwnPlace() throws {
        let world = Self.world(Self.newYorkThenBarcelona(homeDays: 2), noPhotoAtHome: [306, 307])
        let (analysis, report) = analysed(world.assets)
        var tripOf: [AssetID: AlbumistID] = [:]
        for trip in analysis.trips { for id in trip.geotaggedAssetIDs { tripOf[id] = trip.id } }
        func suggestion(_ trip: Trip) -> AlbumProposal { AlbumProposal(id: trip.id, kind: .trip, title: "", assetIDs: Set(trip.geotaggedAssetIDs)) }
        let question = try #require(report.candidates.first)
        let both = try #require(analysis.trips.first { Set(world.stays[3]).isSubset(of: Set($0.geotaggedAssetIDs)) })
        #expect(report.question(forTrip: both.id) == question, "its card asks about Barcelona")
        #expect(report.questionHere(for: suggestion(both)) { tripOf[$0] } == nil)
        let mark = try #require(report.placeToMark(for: suggestion(both)) { tripOf[$0] })
        #expect(GeoMath.distance(mark, Self.newYork) < 1_000)
        for stay in world.stays.prefix(3) {
            let holiday = try #require(analysis.trips.first { Set($0.geotaggedAssetIDs) == Set(stay) })
            #expect(report.questionHere(for: suggestion(holiday)) { tripOf[$0] } == question)
            #expect(report.placeToMark(for: suggestion(holiday)) { tripOf[$0] } == question.center)
        }
        let album = AlbumProposal(id: AlbumistID("place-barcelona"), kind: .placeCollection(.locality), title: "Barcelona",
                                  assetIDs: Set(world.stays.prefix(3).joined()))
        #expect(report.placeToMark(for: album) { tripOf[$0] } == question.center)
        // „Nein“ to Barcelona, then „Keine Reise“ on the trip: New York is no trip, the holidays in Barcelona stay trips.
        let answers = RecurringPlaceAnswers().answering(false, at: question.center, name: nil, date: Fixture.date("2026-07-01"))
            .answering(true, at: mark, name: nil, date: Fixture.date("2026-07-02"))
        let inTrips = Set(analysed(world.assets, answers: answers).analysis.trips.flatMap(\.geotaggedAssetIDs))
        #expect(Set(world.stays[3]).isDisjoint(with: inTrips), "New York")
        for stay in world.stays.prefix(3) { #expect(Set(stay).isSubset(of: inTrips), "a holiday in Barcelona") }
    }

    /// A trip mostly in Barcelona that ends in Lisbon, when both places are asked about: its card asks about Barcelona,
    /// „hier“, though Lisbon has more stays and comes first; Lisbon counts the trip all the same.
    @Test func aTripAsksAboutTheMainPlaceFirst() throws {
        let lisbonHolidays = [0, 60, 120, 180].map { Away(place: Self.lisbon, start: $0, days: 5) }
        let barcelonaHolidays = [30, 90, 150].map { Away(place: Self.barcelona, start: $0, days: 5) }
        let both = [Away(place: Self.barcelona, start: 240, days: 5), Away(place: Self.lisbon, start: 245, days: 3)]
        let world = Self.world(lisbonHolidays + barcelonaHolidays + both)
        let (analysis, report) = analysed(world.assets)
        let trip = try #require(analysis.trips.first { Set(world.stays[7] + world.stays[8]).isSubset(of: Set($0.geotaggedAssetIDs)) })
        #expect(report.candidates.map(\.stayCount) == [5, 4])
        let lisbon = try #require(report.candidates.first), barcelona = try #require(report.candidates.last)
        #expect(GeoMath.distance(barcelona.center, Self.barcelona) < 1_000)
        #expect(lisbon.tripIDs.contains(trip.id))
        #expect(report.question(forTrip: trip.id) == barcelona)
        #expect(report.isMainPlace(barcelona, ofTrip: trip.id))
        #expect(!report.isMainPlace(lisbon, ofTrip: trip.id))
    }

    /// A place that is only ever on the way, an evening at the same hub before each of four holidays at four places, is
    /// not asked about: no stay was mostly there (Fable review of Z266, M1: „4 stays, 0 trips“ on the start page).
    @Test func anEveningOnTheWayIsNotAskedAbout() {
        let madrid = GeoCoordinate(latitude: 40.4168, longitude: -3.7038)
        let valencia = GeoCoordinate(latitude: 39.4699, longitude: -0.3763)
        let seville = GeoCoordinate(latitude: 37.3891, longitude: -5.9845)
        let away = [Self.barcelona, madrid, valencia, seville].enumerated().flatMap { index, place in
            [Away(place: Self.lisbon, start: index * 80, days: 1, hour: 20, perDay: 2), Away(place: place, start: index * 80 + 1, days: 5)]
        }
        let (analysis, report) = analysed(Self.world(away).assets)
        #expect(analysis.trips.count == 4)
        #expect(analysis.stays.map(\.otherPlaces.count) == [1, 1, 1, 1], "the evening at the hub is a destination of each trip")
        #expect(report.candidates.isEmpty)
    }

    /// The fourth arrival in Barcelona at 20:00 on day 364, on a day mostly in New York, counts from that evening: 364 days
    /// and 11 hours after the first, within a year (Fable review of Z266, K1: counted from the next day, it was not).
    @Test func anArrivalInTheEveningCountsFromThatEvening() {
        let holidays = [0, 100, 200].map { Away(place: Self.barcelona, start: $0, days: 5) }
        let late = Away(place: Self.barcelona, start: 364, days: 5, hour: 20, perDay: 2)
        let both = analysed(Self.world(holidays + [Away(place: Self.newYork, start: 360, days: 5, hour: 0), late]).assets)
        #expect(both.analysis.stays.last?.otherPlaces.count == 1)
        #expect(both.report.candidates.map(\.stayCount) == [4])
        #expect(analysed(Self.world(holidays + [late]).assets).report.candidates.map(\.stayCount) == [4], "the same holiday alone")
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

    /// On random stays the main place is what it was before Z266 (`before`: the place of the most days, the earliest of
    /// equals), the destinations lie `farApartMeters` apart, and the order of the photos does not matter.
    @Test func theMainPlaceIsWhatItWas() {
        func before(_ photos: [(date: Date, coordinate: GeoCoordinate)]) -> GeoCoordinate? {
            let days = Dictionary(grouping: photos) { Fixture.calendar.startOfDay(for: $0.date) }
            let points = days.keys.sorted().map { day in
                let inOrder = days[day]!.sorted {
                    ($0.date, $0.coordinate.latitude, $0.coordinate.longitude) < ($1.date, $1.coordinate.latitude, $1.coordinate.longitude)
                }
                return GeoMath.dayPoint(inOrder.map(\.coordinate)) ?? inOrder[0].coordinate
            }
            var best: [GeoCoordinate] = []
            for point in points {
                let near = points.filter { GeoMath.distance($0, point) <= RecurringPlaceAnswers.matchRadiusMeters }
                if near.count > best.count { best = near }
            }
            return points.isEmpty ? nil : GeoMath.centroid(best) ?? points[0]
        }
        var seed: UInt64 = 42
        func next() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 11) / Double(UInt64(1) << 53)
        }
        let base = Fixture.date("2025-01-10"), apart = TripDetector.Configuration().farApartMeters
        var withDestinations = 0
        for round in 0..<400 {
            let spots = (0..<(1 + Int(next() * 5))).map { _ in GeoCoordinate(latitude: 30 + next() * 20, longitude: -10 + next() * 30) }
            let photos = (0..<Int(next() * 120)).map { _ -> (date: Date, coordinate: GeoCoordinate) in
                let spot = spots[min(spots.count - 1, Int(next() * Double(spots.count)))]
                let date = base.addingTimeInterval(next() * 20 * 86_400)
                return (date, GeoCoordinate(latitude: spot.latitude + (next() - 0.5) * 0.3, longitude: spot.longitude + (next() - 0.5) * 0.3))
            }
            let places = RecurringPlaces.places(of: photos, calendar: Fixture.calendar, apart: apart)
            #expect(places.first?.center == before(photos), "round \(round)")
            #expect(RecurringPlaces.mainPlace(of: photos, calendar: Fixture.calendar) == before(photos), "round \(round)")
            #expect(RecurringPlaces.places(of: photos.reversed(), calendar: Fixture.calendar, apart: apart) == places, "round \(round)")
            for (index, place) in places.enumerated() {
                #expect(place.start <= place.end, "round \(round)")
                for other in places[(index + 1)...] { #expect(GeoMath.distance(place.center, other.center) >= apart, "round \(round)") }
            }
            if places.count > 1 { withDestinations += 1 }
        }
        #expect(withDestinations > 100, "the random stays have destinations")
    }
}
