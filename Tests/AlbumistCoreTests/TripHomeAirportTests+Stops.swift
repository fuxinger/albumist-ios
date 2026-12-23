import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A change of planes is measured from the trip's last photo before the airport to its first one after it (second checks of Z391,
/// 23.12.2026).
extension TripHomeAirportTests {
    /// Photos at one place; `isInAlbum`: they belong to the trip's album.
    struct Leg {
        var dates: [String], place: GeoCoordinate, isInAlbum: Bool
        init(_ dates: [String], _ place: GeoCoordinate, _ isInAlbum: Bool) { (self.dates, self.place, self.isInAlbum) = (dates, place, isInAlbum) }
    }
    static let nuremberg = GeoCoordinate(latitude: 49.4521, longitude: 11.0767), vienna = GeoCoordinate(latitude: 48.2082, longitude: 16.3738)
    static let berlin = GeoCoordinate(latitude: 52.5200, longitude: 13.4050), zurich = GeoCoordinate(latitude: 47.3769, longitude: 8.5417)
    /// 14 km from Salzburg and 7 km from Nuremberg.
    static let hallein = GeoCoordinate(latitude: 47.6833, longitude: 13.0970), fuerth = GeoCoordinate(latitude: 49.4774, longitude: 10.9890)
    /// The end of Munich's airport beyond the home radius, 2.5 km from `airport`.
    static let airportEast = GeoCoordinate(latitude: 48.3538, longitude: 11.8200)
    /// 60 km south and 45 km north of Munich's airport.
    static let window = GeoCoordinate(latitude: 47.80, longitude: 11.65), windowNorth = GeoCoordinate(latitude: 48.75, longitude: 11.90)
    static let osloAfter = ["2025-05-12 23:30", "2025-05-13 10:00", "2025-05-13 15:00", "2025-05-14 11:00", "2025-05-14 16:00"]

    /// The world with `legs`, and the photos of theirs that belong in an album, in time order.
    private func world(_ legs: [Leg]) -> (world: World, inAlbum: [AssetID]) {
        var world = World()
        var expected: [(date: String, id: AssetID)] = []
        for leg in legs {
            let ids = world.add(leg.dates, at: leg.place)
            if leg.isInAlbum { expected += zip(leg.dates, ids).map { ($0, $1) } }
        }
        return (world, expected.sorted { $0.date < $1.date }.map(\.id))
    }

    /// S1: during a day in a town a drive from the airport (Nuremberg 137 km, Salzburg 115 km) a photo sent from there is in no
    /// album, however near in time the town's photos are.
    @Test(arguments: [
        ("Nuremberg, ten minutes on each side", berlin, nuremberg, zurich, ["2025-05-11 11:00", "2025-05-11 13:50", "2025-05-11 14:10", "2025-05-11 19:00"]),
        ("Salzburg, two minutes before and after", rome, salzburg, vienna, ["2025-05-11 11:00", "2025-05-11 13:58", "2025-05-11 14:02", "2025-05-11 18:00"]),
        ("Salzburg, twenty minutes before and after, nothing else", rome, salzburg, vienna, ["2025-05-11 13:40", "2025-05-11 14:20"]),
        ("Salzburg, hours before and after", rome, salzburg, vienna, ["2025-05-11 11:30", "2025-05-11 17:00"]),
        ("Salzburg, hours before and minutes after", rome, salzburg, vienna, ["2025-05-11 10:00", "2025-05-11 14:30", "2025-05-11 17:00"]),
    ])
    func aPhotoSentDuringADayNearHomeIsInNoAlbum(name: String, first: GeoCoordinate, town: GeoCoordinate, last: GeoCoordinate, there: [String]) {
        let (world, inAlbum) = world([Leg(["2025-05-09 10:00", "2025-05-10 10:00", "2025-05-10 18:00"], first, true), Leg(there, town, true),
                                      Leg(["2025-05-11 14:00"], Self.airport, false), Leg(["2025-05-12 12:00", "2025-05-12 15:00"], last, true)])
        #expect(world.trips().map(\.albumAssetIDs) == [inAlbum], "\(name)")
    }

    /// The same on a day's drive past the airport, with photos in two towns near each other right before and after (S1 again).
    @Test(arguments: [
        ("Salzburg and Hallein", [rome, salzburg, hallein, vienna]), ("Nuremberg and Fürth", [berlin, nuremberg, fuerth, zurich]),
        ("only Hallein before", [salzburg, hallein, salzburg, vienna]),
    ])
    func aPhotoSentDuringADriveIsInNoAlbum(name: String, towns: [GeoCoordinate]) {
        let (world, inAlbum) = world([
            Leg(["2025-05-09 10:00", "2025-05-10 10:00", "2025-05-10 18:00"], towns[0], true), Leg(["2025-05-11 13:10"], towns[1], true),
            Leg(["2025-05-11 14:00"], Self.airport, false), Leg(["2025-05-11 14:50"], towns[2], true),
            Leg(["2025-05-11 20:00", "2025-05-12 12:00", "2025-05-12 15:00"], towns[3], true)])
        #expect(world.trips().map(\.albumAssetIDs) == [inAlbum], "\(name)")
    }

    /// On by car is as good as by plane, a trip may come back to its first stop later (M3), planes can be changed at home more than
    /// once, and photos at the same airport beyond the home radius are no stay (M4). A photo out of the window counts as a place: one
    /// is far from the other side, with one on each side the photos at the airport are in no album (docs/KNOWN_LIMITATIONS.md).
    @Test(arguments: [
        ("window before", [Leg(["2025-05-12 18:45"], window, true), Leg(["2025-05-12 19:05", "2025-05-12 20:10"], airport, true), Leg(osloAfter, oslo, true)]),
        ("window on both sides", [
            Leg(["2025-05-12 18:45"], window, true), Leg(["2025-05-12 19:05", "2025-05-12 20:10"], airport, false),
            Leg(["2025-05-12 20:30"], windowNorth, true),
            Leg(osloAfter, oslo, true)]),
        ("the airport's other end before and after", [
            Leg(["2025-05-12 19:10", "2025-05-12 20:40"], airportEast, true), Leg(["2025-05-12 19:30", "2025-05-12 20:10"], airport, true),
            Leg(osloAfter, oslo, true)]),
        ("on by car", [Leg(["2025-05-12 19:30", "2025-05-12 20:10"], airport, true), Leg(osloAfter, salzburg, true)]),
        ("on by car, soon back in Rome", [
            Leg(["2025-05-12 19:30", "2025-05-12 20:10"], airport, true), Leg(["2025-05-12 23:00", "2025-05-13 10:00", "2025-05-13 15:00"], salzburg, true),
            Leg(["2025-05-14 11:00", "2025-05-14 16:00"], rome, true)]),
        ("changed there again two days later", [
            Leg(["2025-05-12 19:30", "2025-05-12 20:10", "2025-05-14 19:30"], airport, true), Leg(osloAfter, oslo, true),
            Leg(["2025-05-14 23:30", "2025-05-15 10:00", "2025-05-15 15:00"], rome, true)]),
        ("sent while in Oslo", [
            Leg(["2025-05-12 19:30"], airport, true), Leg(osloAfter, oslo, true), Leg(["2025-05-13 12:00"], airport, false)]),
    ] as [(String, [Leg])])
    func aChangeOfPlanesIsMeasuredFromStopToStop(name: String, legs: [Leg]) {
        let (world, inAlbum) = world([Leg(Self.threeDays, Self.rome, true)] + legs)
        #expect(world.trips().map(\.albumAssetIDs) == [inAlbum], "\(name)")
    }

    /// S2 and M1: two trips joined by the user. A photo sent during the first is in no album, as before; the photos on the way back
    /// from the first and out to the second are in it, also when the second begins with one out of the window.
    @Test func joiningTwoTripsBringsNoPhotoSentDuringOne() {
        let (world, inAlbum) = world([
            Leg(Self.threeDays, Self.rome, true), Leg(["2025-05-11 15:30"], Self.airport, false), Leg(["2025-05-12 21:30"], Self.airport, true),
            Leg(["2025-05-13 12:00", "2025-05-14 12:00"], Self.home, false), Leg(["2025-05-15 17:10"], Self.airport, true),
            Leg(["2025-05-15 17:20"], Self.window, true),
            Leg(["2025-05-16 10:00", "2025-05-16 15:00", "2025-05-17 11:00", "2025-05-17 20:00", "2025-05-18 09:00"], Self.rome, true)])
        let joined = TripCorrections(forcedJoins: [DateInterval(start: Fixture.date("2025-05-10 10:00"), end: Fixture.date("2025-05-18 09:00"))])
        #expect(world.trips().flatMap(\.albumAssetIDs) == inAlbum && world.trips().count == 2)
        #expect(world.trips(joined).map(\.albumAssetIDs) == [inAlbum])
    }

    /// M5: the photos at the airport on the way back from the first of two joined trips stay in the album, also when both have a place a
    /// drive from the airport next to the days at home.
    @Test func joiningTwoTripsKeepsThePhotosOnTheWayBack() {
        let (world, inAlbum) = world([
            Leg(Self.threeDays, Self.rome, true), Leg(["2025-05-13 12:00"], Self.salzburg, true), Leg(["2025-05-13 15:00"], Self.airport, true),
            Leg(["2025-05-13 20:00", "2025-05-14 12:00"], Self.home, false),
            Leg(["2025-05-15 12:00", "2025-05-15 17:00", "2025-05-16 10:00", "2025-05-16 15:00", "2025-05-17 11:00"], Self.nuremberg, true)])
        let joined = TripCorrections(forcedJoins: [DateInterval(start: Fixture.date("2025-05-10 10:00"), end: Fixture.date("2025-05-17 11:00"))])
        #expect(world.trips().flatMap(\.albumAssetIDs) == inAlbum && world.trips().count == 2)
        #expect(world.trips(joined).map(\.albumAssetIDs) == [inAlbum])
    }

    /// S4 (sixth check): what the photos at the airport show does not change with a third trip joined on. After a stay in Salzburg, too
    /// near for a flight, someone is met at the airport: Rome, a night at home before it, brought that photo in the album. Also when
    /// Salzburg has too few photos for a trip.
    @Test(arguments: [1, 3])
    func joiningAThirdTripBringsNoPhotoAtTheAirport(everyNthHour: Int) {
        let inSalzburg = stride(from: 7, through: 12, by: everyNthHour).map { String(format: "2025-05-13 %02d:00", $0) }
        let (world, inAlbum) = world([
            Leg(Self.threeDays, Self.rome, true), Leg(["2025-05-12 20:00"], Self.home, false), Leg(inSalzburg, Self.salzburg, true),
            Leg(["2025-05-13 14:00"], Self.airport, false), Leg(["2025-05-13 18:00", "2025-05-14 09:00"], Self.home, false),
            Leg(["2025-05-15 10:00", "2025-05-15 12:00", "2025-05-15 14:00", "2025-05-16 10:00", "2025-05-16 14:00"], Self.nuremberg, true)])
        func joined(from start: String) -> TripCorrections {
            TripCorrections(forcedJoins: [DateInterval(start: Fixture.date(start), end: Fixture.date("2025-05-16 14:00"))])
        }
        #expect(world.trips(joined(from: "2025-05-10 10:00")).map(\.albumAssetIDs) == [inAlbum])
        #expect(world.trips(joined(from: "2025-05-13 07:00")).flatMap(\.albumAssetIDs) == inAlbum)
        #expect(Set(world.trips().flatMap(\.albumAssetIDs)).isSubset(of: inAlbum))
    }

    /// M6 (seventh check): two trips to Rome joined and split again at midnight, where the photos at the airport on the way back lie on
    /// both sides of the split: none of them is lost.
    @Test func splittingWhereTwoTripsWereJoinedLosesNoPhoto() {
        let (world, inAlbum) = world([
            Leg(Self.threeDays, Self.rome, true), Leg(["2025-05-12 23:40", "2025-05-13 00:10"], Self.airport, true),
            Leg(["2025-05-13 10:00", "2025-05-13 20:00", "2025-05-14 09:00"], Self.home, false),
            Leg(["2025-05-15 12:00", "2025-05-15 17:00", "2025-05-16 10:00", "2025-05-16 15:00", "2025-05-17 11:00"], Self.rome, true)])
        let joined = TripCorrections(forcedJoins: [DateInterval(start: Fixture.date("2025-05-10 10:00"), end: Fixture.date("2025-05-17 11:00"))])
        #expect(world.trips().count == 2 && world.trips().flatMap(\.albumAssetIDs) == inAlbum)
        #expect(world.trips(joined).map(\.albumAssetIDs) == [inAlbum])
        let split = world.trips(joined.splitting(at: Fixture.date("2025-05-13 00:00")))
        #expect(split.count == 2 && split.flatMap(\.albumAssetIDs) == inAlbum)
    }

    /// M2: a trip split at midnight while the user changed planes: each part keeps the photos at the airport on its side, so both
    /// together have as many as the trip had (the workshop's preview counts them so).
    @Test(arguments: [salzburg, oslo])
    func splittingAtAChangeOfPlanesLosesNoPhoto(on: GeoCoordinate) {
        let (world, inAlbum) = world([
            Leg(Self.threeDays.dropLast() + ["2025-05-12 21:00"], Self.rome, true),
            Leg(["2025-05-12 23:30", "2025-05-13 00:20", "2025-05-13 00:40"], Self.airport, true),
            Leg(["2025-05-13 04:30", "2025-05-13 10:00", "2025-05-13 15:00", "2025-05-14 11:00", "2025-05-14 16:00"], on, true)])
        #expect(world.trips().map(\.albumAssetIDs) == [inAlbum])
        let parts = world.trips(TripCorrections().splitting(at: Fixture.date("2025-05-13")))
        #expect(parts.map(\.albumAssetIDs) == [Array(inAlbum[..<7]), Array(inAlbum[7...])])
    }
}
