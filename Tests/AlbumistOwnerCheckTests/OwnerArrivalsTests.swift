import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistOwnerCheck
import AlbumistTestSupport

/// How many photos came into the library long after they were taken (finding Z274), with invented ones: only counts, for the report.
struct OwnerArrivalsTests {
    static let taken = Fixture.date("2025-05-01 12:00")

    /// `days`: how long after it was taken each photo came; nil: Photos says nothing of it.
    static func photos(_ name: String, _ days: [Double?], place: Bool = true) -> (facts: [AssetFacts], added: [AssetID: Date]) {
        var facts: [AssetFacts] = [], added: [AssetID: Date] = [:]
        for (index, day) in days.enumerated() {
            let photo = AssetSnapshot(id: AssetID("\(name)-\(index)"), creationDate: taken, location: place ? Fixture.Places.rome : nil)
            facts.append(AssetFacts(asset: photo))
            added[photo.id] = day.map { taken + $0 * 86_400 }
        }
        return (facts, added)
    }

    static func trip(_ name: String, _ count: Int, unplaced: Int = 0) -> Trip {
        let ids = (0..<count).map { AssetID("\(name)-\($0)") }
        return Trip(id: AlbumistID(name), start: taken, end: taken, geotaggedAssetIDs: Array(ids.dropLast(unplaced)),
                    inferredAssetIDs: Array(ids.suffix(unplaced)), centroid: Fixture.Places.rome, maxDistanceFromHomeMeters: 500_000, distinctStops: 1,
                    kind: .shortTrip)
    }

    @Test func eachStepIsCounted() {
        // Exactly a day is not later than a day; a photo without a date is not known.
        let some = Self.photos("a", [0, 0.99, 1, 1.01, 6, 8, 31, 400, -0.5, -3, nil])
        let undated = AssetFacts(asset: AssetSnapshot(id: AssetID("undated"), creationDate: nil))
        let unplaced = Self.photos("b", [400.1], place: false)
        let found = OwnerArrivals(some.facts + [undated] + unplaced.facts, trips: [],
                                  added: some.added.merging(unplaced.added) { a, _ in a }.merging([AssetID("undated"): Self.taken]) { a, _ in a })
        #expect(found.known == 11 && found.unknown == 2)
        #expect(found.later == [6, 4, 3, 2] && found.before == 1)
        #expect(found.withPlace == 5 && found.fromMessenger == 0)
        #expect(found.days == 5 && found.most == 2, "the two that came after 400 days came on one day")
        #expect(found.lines[0] == "photos added later than taken: known 11, unknown 2, more than 1 d 6, 7 d 4, 30 d 3, 365 d 2; a day before 1; "
                + "of those a day later: with a place 5, from a messenger 0, on 5 days, most on one day 2")
    }

    @Test func aTripIsLaterOnlyWithEveryPhoto() {
        let kinds: [(String, [Double?])] = [("all", [40, 40, 41]), ("day", [400, 400, 400, 400]), ("half", [2, 0]), ("some", [2, 0, 0]), ("none", [0, 0]),
                                            ("silent", [nil, nil]), ("doubtful", [50, nil]), ("rest", [0, nil])]
        let photos = kinds.map { Self.photos($0.0, $0.1) }
        let found = OwnerArrivals(photos.flatMap(\.facts), trips: kinds.map { Self.trip($0.0, $0.1.count, unplaced: 1) },
                                  added: photos.reduce(into: [:]) { $0.merge($1.added) { a, _ in a } })
        #expect(found.trips == .init(all: 2, half: 1, some: 1, none: 2, unknown: 2, allOnTheDay: 1), "\(found.trips)")
        #expect(found.lines[1] == "trips of photos added later: all photos 2 (on the one day 1), half or more 1, some 1, none 2, unknown 2")
    }

    @Test func anEmptyLibraryAndASilentPhotosAreNoError() {
        let photos = Self.photos("a", [0, 0])
        let empty = OwnerArrivals([], trips: [], added: [:]), silent = OwnerArrivals(photos.facts, trips: [Self.trip("a", 2)], added: [:])
        #expect(empty.known == 0 && empty.most == 0 && silent.unknown == 2 && silent.trips == .init(unknown: 1))
    }

    /// In the report the counts stand among the words of the diagnosis; without an answer it says so, and the rest of the pass goes on.
    @Test func theReportHasTheCountsOnly() async throws {
        let world = try await OwnerCheckWorld(), late = Set(world.assets.filter { $0.creationDate != nil }.suffix(3).map(\.id))
        var around = world.surroundings()
        let asked = Asked()
        around.added = { photos in
            await asked.hears(photos.count)
            let dates = Dictionary(uniqueKeysWithValues: world.assets.compactMap { photo in photo.creationDate.map { (photo.id, $0) } })
            return Dictionary(uniqueKeysWithValues: photos.compactMap { id in dates[id].map { (id, $0 + (late.contains(id) ? 90 * 86_400 : 60)) } })
        }
        let report = try await world.work.run(around, made: OwnerCheckWorld.made)
        let lines = report.diagnosis.filter { $0.contains("added later") }
        #expect(lines.count == 2 && lines[0].contains("more than 1 d 3, 7 d 3, 30 d 3, 365 d 0;"), "\(lines)")
        #expect(await asked.count == report.library.assets.count)

        around.added = { _ in throw CocoaError(.featureUnsupported) }
        let silent = try await world.work.run(around, made: OwnerCheckWorld.made)
        #expect(silent.diagnosis.contains("photos added later than taken: Photos did not say") && silent.checks.count == report.checks.count)
        #expect(try await !world.report().diagnosis.contains { $0.contains("added later") })
    }

    actor Asked {
        var count = 0
        func hears(_ photos: Int) { count += photos }
    }
}
