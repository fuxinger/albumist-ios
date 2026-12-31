import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// The workshop in everyday use, from the code check of 31.12.2026 (BEFUNDE Z828). Each was red before its fix.
extension TripWorkshopTests {
    /// Three days away in May, each from home again: Salzburg, Innsbruck, Nuremberg.
    private func threeTrips() throws -> (library: LibraryBuilder, trips: [Trip]) {
        var lib = LibraryBuilder()
        let away = ["2025-05-01", "2025-05-05", "2025-05-09"]
        lib.daily(from: "2025-02-01", to: "2025-07-31", at: Fixture.Places.munichHome, perDay: 2, hour: 9, skipping: away.map { ($0, $0) })
        let places = [(47.8095, 13.0550, 6), (47.2692, 11.4041, 10), (49.4521, 11.0767, 6)]
        for (day, place) in zip(away, places) {
            lib.daily(from: day, to: day, at: GeoCoordinate(latitude: place.0, longitude: place.1), perDay: place.2, hour: 9)
        }
        let trips = detector.detect(in: lib.assets)
        try #require(trips.map(\.geotaggedAssetIDs.count) == [6, 10, 6])
        return (lib, trips)
    }

    /// With the middle trip's album made, or put away with „Nicht jetzt“, the outer two are no neighbours: joined, they swallowed it, and 22
    /// photos stood where „12 Fotos“ had been asked. Free to change, the middle one is the neighbour of both, as before.
    @Test func aTripThatStaysIsNeverJoinedOver() throws {
        let (lib, trips) = try threeTrips()
        let spans = trips.map { DateInterval(start: $0.start, end: $0.end) }
        for (index, wanted) in [(0, (nil, 1)), (1, (0, 2)), (2, (1, nil))] as [(Int, (Int?, Int?))] {
            let free = TripWorkshop.partners(of: spans[index], among: spans, apart: []) { _ in true }
            #expect(free.before == wanted.0 && free.after == wanted.1)
        }
        let made = TripWorkshop.partners(of: spans[0], among: spans, apart: []) { $0 != 1 }
        #expect(made.before == nil && made.after == nil)
        let aside = TripWorkshop.partners(of: spans[0], among: [spans[0], spans[2]], apart: [spans[1]]) { _ in true }
        #expect(aside.before == nil && aside.after == nil)
        // Beyond both it changes nothing.
        let beyond = TripWorkshop.partners(of: spans[0], among: [spans[0], spans[1]], apart: [spans[2]]) { _ in true }
        #expect(beyond.after == 1)
        // What joining the outer two would do.
        let interval = TripWorkshop.mergeInterval(spans[0], spans[2], members: trips[0].geotaggedAssetIDs + trips[2].geotaggedAssetIDs, dates: dates(lib))
        #expect(detector.detect(in: lib.assets, corrections: TripCorrections().merging(interval)).map(\.geotaggedAssetIDs.count) == [22])
    }

    /// Joined from the 1st to the 13th, split on the 13th, and that taken back: both parts are one trip again, also the first, twelve days
    /// before the split. A trip outside the join is as it was.
    @Test func aSplitTakenBackInsideAJoinChangesBothParts() {
        func trip(_ first: String, _ last: String) -> AlbumProposal {
            var proposal = AlbumProposal(id: AlbumistID(first), kind: .trip, title: first, assetIDs: [])
            proposal.dateRange = DateInterval(start: Fixture.date(first), end: Fixture.date(last))
            return proposal
        }
        let joined = TripCorrections().merging(DateInterval(start: Fixture.date("2025-05-01 10:00"), end: Fixture.date("2025-05-13 18:00")))
        let split = joined.splitting(at: Fixture.date("2025-05-13"))
        let undone = split.removing(.split(Fixture.date("2025-05-13")))
        let first = trip("2025-05-01 10:00", "2025-05-01 18:00"), second = trip("2025-05-13 10:00", "2025-05-13 18:00")
        for (before, after) in [(split, undone), (joined, split)] {
            #expect(first.isChanged(from: before, to: after) && second.isChanged(from: before, to: after))
        }
        let elsewhere = trip("2025-04-10 10:00", "2025-04-12 18:00")
        #expect(!elsewhere.isChanged(from: split, to: undone) && !first.isChanged(from: split, to: split))
    }

    /// Five photos at the airport near home the evening before Rome belong to the trip but make none of their own: the workshop counts them
    /// at home, and after the split it does not say that one trip is two.
    @Test func aPartWithPhotosAtHomeOnlyIsNoTripOfItsOwn() throws {
        typealias Air = TripHomeAirportTests
        var world = Air.World()
        let air = world.add(["2025-05-09 17:10", "2025-05-09 17:20", "2025-05-09 17:30", "2025-05-09 17:45", "2025-05-09 18:00"], at: Air.airport)
        let rome = world.add(Air.threeDays, at: Air.rome)
        let whole = try #require(world.trips().first)
        #expect(whole.albumAssetIDs == air + rome)
        let all = dates(world.lib), atHome = Set(air)
        let days = TripWorkshop.days(of: whole.albumAssetIDs, dates: all, calendar: Fixture.calendar)
        #expect(TripWorkshop.smallerPart(of: whole.albumAssetIDs, splitBefore: days[1], dates: all) { atHome.contains($0) } == 0)
        #expect(TripWorkshop.smallerPart(of: whole.albumAssetIDs, splitBefore: days[2], dates: all) { atHome.contains($0) } == 2)
        let span = DateInterval(start: whole.start, end: whole.end)
        func made(_ day: Int) -> Bool {
            let after = world.trips(TripCorrections().splitting(at: TripWorkshop.splitInstant(before: days[day])))
            return TripWorkshop.madeTwo(of: span, trips: after.map { DateInterval(start: $0.start, end: $0.end) })
        }
        #expect(!made(1) && made(2))
    }
}
