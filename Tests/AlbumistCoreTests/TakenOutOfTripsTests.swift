import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Which entries keep a photo out of the trip it is in now, and which go when the user puts it back (`TakenOutOfTrips`, Z594).
@Suite("What was taken out of a trip goes on to the next one")
struct TakenOutOfTripsRuleTests {
    /// Two trips as they are now, one of before, and a town.
    static let a = AlbumistID("a"), b = AlbumistID("b"), old = AlbumistID("old"), town = AlbumistID("town")

    static func trip(_ id: AlbumistID, _ photos: [AssetID], withoutPlace: [AssetID] = []) -> Trip {
        Trip(id: id, start: Fixture.date("2024-05-01"), end: Fixture.date("2024-05-05"), geotaggedAssetIDs: photos, inferredAssetIDs: withoutPlace,
             centroid: Fixture.Places.rome, maxDistanceFromHomeMeters: 900_000, distinctStops: 1, kind: .vacation)
    }

    static func out(_ photo: AssetID, of source: AlbumistID) -> UserOverride {
        UserOverride(scope: .assetInSource(photo, source), decision: .neverAdd, createdAt: Fixture.date("2024-06-01"))
    }

    static func scopes(_ overrides: [UserOverride]) -> [UserOverride.Scope] { overrides.map(\.scope) }

    @Test func nothingToSay() {
        let trips = [Self.trip(Self.a, ["1", "2"]), Self.trip(Self.b, ["3"])]
        #expect(TakenOutOfTrips.goingOn([], trips: trips, known: []).isEmpty)
        // Out of the trip it is in: said already.
        #expect(TakenOutOfTrips.goingOn([Self.out("1", of: Self.a)], trips: trips, known: [Self.a, Self.b]).isEmpty)
        // Out of a town, a theme or a suggestion nobody knows: nothing about a trip.
        #expect(TakenOutOfTrips.goingOn([Self.out("1", of: Self.town)], trips: trips, known: [Self.a, Self.b]).isEmpty)
        // Another choice about the photo.
        let others = [UserOverride(scope: .asset("1"), decision: .neverAdd), UserOverride(scope: .assetInSource("1", Self.old), decision: .alwaysAdd)]
        #expect(TakenOutOfTrips.goingOn(others, trips: trips, known: [Self.old]).isEmpty)
        // In no trip any more.
        #expect(TakenOutOfTrips.goingOn([Self.out("9", of: Self.a)], trips: trips, known: [Self.a]).isEmpty)
    }

    @Test func saidOfTheTripItIsInNow() throws {
        let trips = [Self.trip(Self.a, ["1", "2"], withoutPlace: ["5"]), Self.trip(Self.b, ["3"])]
        let stored = [Self.out("2", of: Self.old), Self.out("3", of: Self.old), Self.out("5", of: AlbumistID("older"))]
        let more = TakenOutOfTrips.goingOn(stored, trips: trips, known: [Self.old, AlbumistID("older")])
        #expect(Set(Self.scopes(more)) == [.assetInSource("2", Self.a), .assetInSource("5", Self.a), .assetInSource("3", Self.b)])
        #expect(more.allSatisfy { $0.decision == .neverAdd && $0.createdAt == Fixture.date("2024-06-01") })
        // Once is enough, and in any order.
        #expect(TakenOutOfTrips.goingOn(stored + more, trips: trips, known: [Self.old, AlbumistID("older")]).isEmpty)
        #expect(TakenOutOfTrips.goingOn((more + stored).reversed(), trips: trips, known: [Self.old, AlbumistID("older")]).isEmpty)
    }

    /// A photo without a place between two trips is offered in both: out of one of them, it stays in the other.
    @Test func offeredInTwoTrips() {
        let trips = [Self.trip(Self.a, ["1"], withoutPlace: ["5"]), Self.trip(Self.b, ["3"], withoutPlace: ["5"])]
        #expect(TakenOutOfTrips.goingOn([Self.out("5", of: Self.a)], trips: trips, known: []).isEmpty)
        // Out of the one trip that both are parts of now: out of both.
        #expect(Set(Self.scopes(TakenOutOfTrips.goingOn([Self.out("5", of: Self.old)], trips: trips, known: [Self.old])))
            == [.assetInSource("5", Self.a), .assetInSource("5", Self.b)])
    }

    @Test func putBackIntoATrip() {
        let trips = [Self.trip(Self.a, ["1", "2"], withoutPlace: ["5"]), Self.trip(Self.b, ["3"], withoutPlace: ["5"])]
        let one = Self.out("1", of: Self.a), before = Self.out("1", of: Self.old), other = Self.out("2", of: Self.a), town = Self.out("1", of: Self.town)
        let all = [one, before, other, town]
        func back(_ photos: Set<AssetID>, _ trip: Set<AlbumistID>, _ overrides: [UserOverride]) -> Set<AlbumistID> {
            Set(TakenOutOfTrips.puttingBack(photos, into: trip, overrides, trips: trips, known: [Self.old]))
        }
        #expect(back(["1"], [Self.a], all) == [one.id, before.id], "what was said of the trip before would take it out again")
        #expect(back(["1"], [Self.old], all) == [one.id, before.id], "by the note of the trip before")
        #expect(back(["1", "2"], [Self.a], all) == [one.id, before.id, other.id])
        #expect(back(["9"], [Self.a], all).isEmpty && back([], [Self.a], all).isEmpty)
        // Without a place and out of both trips: back in the one the user says.
        let inBoth = [Self.out("5", of: Self.a), Self.out("5", of: Self.b)]
        #expect(back(["5"], [Self.a], inBoth) == [inBoth[0].id])
        #expect(back(["5"], [Self.old], inBoth) == Set(inBoth.map(\.id)))
    }
}
