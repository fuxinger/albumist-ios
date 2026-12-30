import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistOwnerCheck
import AlbumistMap
import AlbumistTestSupport

/// Whether the iPhone recognises rooms (A274), with invented photos and prints: only counts, for the report.
struct OwnerRoomsTests {
    typealias Rooms = OwnerRooms
    static let first = Fixture.date("2024-01-05 18:00"), day = 86_400.0

    static func photo(_ id: String, _ days: Int, _ place: GeoCoordinate?, subtypes: MediaSubtypes = []) -> AssetFacts {
        AssetFacts(asset: AssetSnapshot(id: AssetID(id), subtypes: subtypes, creationDate: first + Double(days) * day, location: place),
                   place: PlaceComponents(isoCountryCode: "DE"), placeSource: .gpsReverseGeocoded)
    }

    static func trip(_ photos: [AssetFacts]) -> Trip {
        Trip(id: AlbumistID(photos[0].id.rawValue), start: first, end: first, geotaggedAssetIDs: photos.map(\.id), inferredAssetIDs: [],
             centroid: Fixture.Places.rome, maxDistanceFromHomeMeters: 500_000, distinctStops: 1, kind: .shortTrip)
    }

    /// A print that lies `apart` from that of its room and in another direction for each photo; rooms have nothing in common.
    static func print(room: Int, _ photo: Int, apart: Float) -> PhotoPrint? {
        var numbers = [Float](repeating: 0, count: PhotoPrint.length)
        numbers[room] = 1
        numbers[100 + photo] = apart
        return PhotoPrint(numbers.withUnsafeBytes { Data($0) })
    }

    /// A year: twenty weeks at home, twenty visits to a second place every 18 days, ten trips of two days, a room of its own each.
    struct Year {
        var facts: [AssetFacts], trips: [Trip], room: [AssetID: Int]
    }

    static func year() -> Year {
        var facts: [AssetFacts] = [], trips: [Trip] = [], room: [AssetID: Int] = [:]
        func add(_ fact: AssetFacts, _ number: Int) { facts.append(fact); room[fact.id] = number }
        for week in 0..<20 { add(photo("home-\(week)", week * 18 + 6, Fixture.Places.munichHome), 0) }
        for visit in 0..<20 { for night in 0..<2 { add(photo("often-\(visit)-\(night)", visit * 18 + night, Fixture.Places.lakeVillage), 1) } }
        for number in 0..<10 {
            let photos = (0..<3).map { photo("trip-\(number)-\($0)", number * 36 + 10 + $0 % 2, Fixture.Places.rome) }
            for one in photos { add(one, 2 + number) }
            trips.append(trip(photos))
        }
        return Year(facts: facts, trips: trips, room: room)
    }

    static func shots(_ year: Year, least: Double = 1) -> [Rooms.Shot] {
        Rooms.chosen(year.facts, rooms: year.room.mapValues { _ in least }, trips: year.trips, home: Fixture.Places.munichHome,
                     often: [Fixture.Places.lakeVillage])
    }

    @Test func aRoomIsWhatTheLabelsSay() {
        #expect(Rooms.room([LabelScore("sofa", 0.8), LabelScore("cat", 0.9)]) == 0.8)
        #expect(Rooms.room([LabelScore("sofa", 0.5), LabelScore("restaurant", 0.7)]) < 0)
        #expect(Rooms.room([]) == 0 && Rooms.leastRoom > 0)
    }

    @Test func photosOfEveryVisitTakeTurns() {
        let year = Self.year(), shots = Self.shots(year)
        func of(_ kind: Rooms.Kind) -> [Rooms.Shot] { shots.filter { $0.kind == kind } }
        #expect(of(.home).count == 20 && of(.often).count == 40 && of(.trip).count == 20, "two of each trip")
        #expect(Set(of(.often).map { $0.visit }).count == 20 && Set(of(.often).prefix(20).map { $0.visit }).count == 20, "first one of each")
        #expect(Self.shots(year, least: 0.1).isEmpty, "none was taken in a room")
        // Not where he sent for it, nor without a place, nor a screenshot; and without a home and a trip nothing.
        let odd = [Self.photo("a", 1, nil), Self.photo("b", 1, Fixture.Places.munichHome, subtypes: .screenshot), Self.photo("c", 1, Fixture.Places.sydney)]
        #expect(Rooms.chosen(odd, rooms: ["a": 1, "b": 1, "c": 1], trips: [], home: Fixture.Places.munichHome, often: []).isEmpty)
    }

    /// Without an answer the place is found by its visits; too few visits, or one long stay, make none.
    @Test func thePlaceHeComesBackToIsFound() throws {
        let facts = Self.year().facts, home = Fixture.Places.munichHome
        let found = try #require(Rooms.regular(facts.reversed(), home: home))
        #expect(GeoMath.distance(found, Fixture.Places.lakeVillage) < Rooms.near)
        #expect(Rooms.regular(facts, home: nil) == nil && Rooms.regular([], home: home) == nil)
        let few = (0..<9).flatMap { visit in (0..<3).map { Self.photo("few-\(visit)-\($0)", visit * 40 + $0, Fixture.Places.lakeVillage) } }
        #expect(Rooms.regular(few, home: home) == nil, "nine visits are not enough")
        let long = (0..<60).map { Self.photo("long-\($0)", $0, Fixture.Places.rome) }
        #expect(Rooms.regular(long, home: home) == nil, "one long stay is one visit")
    }

    /// More visits than photos to take: they are spread over all the years.
    @Test func manyVisitsAreSpreadOverTheYears() throws {
        let facts = (0..<300).map { Self.photo("v\($0)", $0 * 20, Fixture.Places.lakeVillage) }
        let looks = Dictionary(uniqueKeysWithValues: facts.map { ($0.id, 1.0) })
        let shots = Rooms.chosen(facts, rooms: looks, trips: [], home: nil, often: [Fixture.Places.lakeVillage])
        #expect(shots.count == Rooms.most && Set(shots.map { $0.visit }).count == Rooms.most)
        #expect(try #require(shots.map { $0.visit }.max()) > 280)
    }

    @Test func theSameRoomIsFoundAgainAndNoOther() {
        let year = Self.year(), shots = Self.shots(year)
        let prints = Dictionary(uniqueKeysWithValues: shots.enumerated().map { index, shot in
            (shot.photo, [Self.print(room: year.room[shot.photo] ?? 0, index, apart: 0.3)].compactMap { $0 })
        })
        let found = Rooms(shots, prints: prints)
        // 0.3 to each side: about 0.41 apart in one room, 1.4 between two.
        #expect(found.tallies[.often]?.whole[4] == 40 * 38 / 2 && found.tallies[.often]?.whole.reduce(0, +) == 40 * 38 / 2, "\(found.tallies)")
        #expect(found.tallies[.home]?.whole[4] == 20 * 19 / 2 && found.tallies[.trip]?.whole[4] == 10)
        #expect(found.tallies[.between]?.whole.prefix(12).allSatisfy { $0 == 0 } == true)
        #expect(found.tallies[.other]?.whole.prefix(12).allSatisfy { $0 == 0 } == true)
        #expect(found.joined[.often]?.map(\.whole) == [20, 20, 20, 20, 20] && found.joined[.trip]?.map(\.parts) == [0, 0, 0, 0, 0], "\(found.joined)")
        #expect(found.nearest == (40, 40, 40))
    }

    /// The whole pictures say nothing, one part of each shows the same cupboard.
    @Test func aPartCanTellWhatTheWholeDoesNot() {
        let year = Self.year(), shots = Self.shots(year)
        let prints = Dictionary(uniqueKeysWithValues: shots.enumerated().map { index, shot in
            (shot.photo, [Self.print(room: 90, index, apart: 9), Self.print(room: year.room[shot.photo] ?? 0, index, apart: 0.2)].compactMap { $0 })
        })
        let found = Rooms(shots, prints: prints)
        #expect(found.joined[.often]?.first?.whole == 0 && found.joined[.often]?.first?.parts == 20)
        #expect(found.nearest.parts == 40 && found.nearest.of == 40)
    }

    @Test func aPhotoWithoutAPrintIsOnlyCounted() {
        let shots = Self.shots(Self.year())
        let found = Rooms(shots, prints: [shots[0].photo: [], shots[1].photo: [Self.print(room: 1, 1, apart: 0)].compactMap { $0 }])
        #expect(found.shots.count == 1 && found.tallies.isEmpty && found.joined.isEmpty)
        let line = "rooms: photos home 1 in 1, often 0 in 0, trip 0 in 0; without a print 79; places often been to 0; in 500 ms"
        #expect(found.lines(asked: shots.count, seconds: 0.5) == [line])
    }

    @Test func linksJoinVisits() {
        #expect(Rooms.largest([]) == 0 && Rooms.largest([(1, 2)]) == 2 && Rooms.largest([(1, 2), (3, 4), (5, 6), (4, 5)]) == 4)
        #expect(Rooms.largest([(1, 2), (2, 1), (1, 2)]) == 2)
    }

    /// In a whole pass: the lines stand among the words of the diagnosis and hold nothing but counts; nobody asked, nothing is said.
    @Test func thePassTellsOnlyCounts() async throws {
        let world = try await OwnerCheckWorld(decided: true)
        let rooms = try await world.store.results(ContentAnalysis.self, kind: "content").mapValues { content in
            var content = content
            content.labels = [LabelScore("bedroom", 0.9)]
            return content
        }
        try await world.store.saveResults(rooms.map { ($0.key, $0.value) }, kind: "content", version: 99, markingAnalyzed: [])
        let asked = Locked(0)
        var around = world.surroundings()
        around.rooms = { photo in
            let number = asked.withLock { $0 += 1; return $0 }
            if number == 2 { throw CocoaError(.fileNoSuchFile) }
            return [Self.print(room: photo.rawValue.count, number, apart: 0.3)].compactMap { $0 }
        }
        let lines = try await world.work.run(around, made: OwnerCheckWorld.made).diagnosis.filter { $0.hasPrefix("rooms") }
        #expect(lines.first?.hasPrefix("rooms: photos home ") == true && lines.first?.contains("without a print 1;") == true, "\(lines)")
        #expect(lines.count > 3 && asked.withLock { $0 } > 10)
        for secret in OwnerCheckWorld.secrets { #expect(!lines.contains { $0.contains(secret) }) }
        #expect(!lines.joined().contains("48.1") && !lines.joined().contains("2025"), "no place, no year")
        #expect(try await !world.report().diagnosis.contains { $0.hasPrefix("rooms") })
    }
}
