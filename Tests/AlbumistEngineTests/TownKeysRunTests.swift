import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport

/// Z375 through whole runs: a town in several regions, or with two names for its region, is one town with one album, and it
/// keeps its key after an update, a rebuild and a restore.
@Suite("A town is one town, whatever its region is called (Z375)")
struct TownKeysRunTests {
    static let marina = GeoCoordinate(latitude: 1.3000, longitude: 103.8400), changi = GeoCoordinate(latitude: 1.3546, longitude: 103.9886)
    /// Basel's railway station, near the border of the canton (the map is not sure of it), and the old town, where it is.
    static let basel = GeoCoordinate(latitude: 47.5474, longitude: 7.5896), altstadt = GeoCoordinate(latitude: 47.5596, longitude: 7.5886)

    /// Home in Munich, two holidays in each of `places` (so many photos a day), a week each, from March 2025 on.
    static func run(_ places: [(GeoCoordinate, Int)], answers: [(GeoCoordinate, PlaceComponents)],
                    store: AlbumistStore? = nil) throws -> AlbumNameLanguageTests.Run {
        var lib = LibraryBuilder()
        let weeks = [("2025-03-10", "2025-03-16"), ("2025-06-10", "2025-06-16"), ("2025-09-10", "2025-09-16"), ("2025-12-10", "2025-12-16")]
        _ = lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: weeks)
        for (index, week) in weeks.enumerated() {
            let (place, perDay) = places[index % places.count]
            _ = lib.daily(from: week.0, to: week.1, at: place, perDay: perDay, hour: 10)
        }
        return try AlbumNameLanguageTests.run(lib.assets, geocoder: FakeGeocoder(answers: FakeGeocoder.defaultAnswers + answers),
                                              levels: [.country, .administrativeArea, .locality], store: store)
    }

    static func answer(_ code: String, _ country: String, _ region: String, _ town: String) -> PlaceComponents {
        PlaceComponents(isoCountryCode: code, country: country, administrativeArea: region, locality: town)
    }

    static let singapore = answer("SG", "Singapur", "SG", "Singapur"), baselTown = answer("CH", "Schweiz", "BS", "Basel")

    static func towns(_ run: AlbumNameLanguageTests.Run, _ code: String) async throws -> Set<String> {
        Set(try await run.store.places().values.filter { $0.components.isoCountryCode == code }.compactMap { $0.components.key(at: .locality)?.path })
    }

    static func townAlbums(_ run: AlbumNameLanguageTests.Run, named name: String) async throws -> [AlbumProposal] {
        let all = try await run.pipeline.latestProposals()
        return ((all?.proposals ?? []) + (all?.dismissed ?? [])).filter { $0.kind != .trip && $0.title.hasPrefix(name) && !$0.title.contains("Region") }
    }

    @Test func aTownInTwoRegionsOfTheMapHasOneAlbum() async throws {
        let map = PipelineTests.map
        try #require(map.lookup(Self.marina).regionIsCertain && map.lookup(Self.changi).regionIsCertain)
        try #require(map.lookup(Self.marina).region != map.lookup(Self.changi).region)
        let run = try Self.run([(Self.marina, 6), (Self.changi, 4)], answers: [(Self.marina, Self.singapore), (Self.changi, Self.singapore)])
        #expect(try await run.pipeline.run().isComplete)
        #expect(try await Self.towns(run, "SG").count == 1)
        let albums = try await Self.townAlbums(run, named: "Singapur").filter { $0.kind.area == .places }
        let largest = try #require(albums.map(\.assetIDs.count).max())
        #expect(largest == 2 * 7 * 6 + 2 * 7 * 4, "\(albums.map { "\($0.title): \($0.assetIDs.count)" })")
        #expect(!albums.contains { $0.title.hasSuffix("2") }, "\(albums.map(\.title))")
    }

    /// The first run meets the photos in the order of their days: two far ends of a town, then the part between them. One town in
    /// that run already, not a second album that the next run would take back.
    @Test func partsThatGrowTogetherInOneRunAreOneTown() async throws {
        let north = GeoCoordinate(latitude: 1.4400, longitude: 103.7000), south = GeoCoordinate(latitude: 1.2650, longitude: 103.8950)
        let between = GeoCoordinate(latitude: 1.3300, longitude: 103.8100)
        try #require(GeoMath.distance(north, south) > 27_000)
        let run = try Self.run([(north, 5), (south, 5), (between, 5)], answers: [north, south, between].map { ($0, Self.singapore) })
        #expect(try await run.pipeline.run().isComplete)
        #expect(try await Self.towns(run, "SG").count == 1)
        #expect(try await run.pipeline.run().isComplete)
        #expect(try await Self.towns(run, "SG").count == 1)
    }

    /// Where the map is not sure of the region Apple's „BS“ stood beside the map's „Kanton Basel-Stadt“.
    @Test func aRegionWithTwoNamesIsOneRegion() async throws {
        let map = PipelineTests.map
        try #require(!map.lookup(Self.basel).regionIsCertain && map.lookup(Self.altstadt).regionIsCertain)
        let run = try Self.run([(Self.basel, 6), (Self.altstadt, 4)], answers: [(Self.basel, Self.baselTown), (Self.altstadt, Self.baselTown)])
        #expect(try await run.pipeline.run().isComplete)
        #expect(try await Self.towns(run, "CH").count == 1)
        let regions = Set(try await run.store.places().values.filter { $0.components.isoCountryCode == "CH" }.map(\.components.administrativeArea))
        #expect(regions == ["Kanton Basel-Stadt"])
    }

    /// A library of an earlier version: „Basel“ under two keys. The one with more photos stays, and what the user decided on it, through
    /// the update, „Analyse neu aufbauen“ and a restore onto a new iPhone.
    @Test func anEarlierLibraryKeepsTheKeyOfMostPhotosAndTheDecision() async throws {
        let answers = [(Self.basel, Self.baselTown), (Self.altstadt, Self.baselTown)], places = [(Self.basel, 6), (Self.altstadt, 4)]
        let run = try Self.run(places, answers: answers)
        #expect(try await run.pipeline.run().isComplete)
        // As stored before: Apple's name without a region key where the map is not sure, no key of the town.
        var stored = try await run.store.places()
        let locations = Dictionary(uniqueKeysWithValues: await run.reader.assets.map { ($0.id, $0.usableLocation) })
        let sure = try #require(PipelineTests.map.lookup(Self.altstadt).region)
        for (id, place) in stored where place.components.isoCountryCode == "CH" {
            let location = try #require(locations[id] ?? nil)
            let isStation = GeoMath.distance(location, Self.basel) < 700
            stored[id]?.components.localityKey = nil
            stored[id]?.components.administrativeArea = isStation ? "BS" : sure.nameDE
            stored[id]?.components.administrativeAreaKey = isStation ? nil : PlaceKey.normalize(sure.nameDE)
        }
        try await run.store.setPlaces(stored)
        try await run.store.removeValue(forKey: AnalysisPipeline.Key.townKeys)
        try await run.store.removeValue(forKey: AnalysisPipeline.Key.regionNamesVersion)
        #expect(try await Self.towns(run, "CH") == ["ch/bs/basel", "ch/kanton-basel-stadt/basel"])

        #expect(try await run.pipeline.run().isComplete)
        #expect(try await Self.towns(run, "CH") == ["ch/bs/basel"])
        let names = Set(try await run.store.places().values.filter { $0.components.isoCountryCode == "CH" }.map(\.components.administrativeArea))
        #expect(names == ["Kanton Basel-Stadt"])
        let album = try #require(try await Self.townAlbums(run, named: "Basel").first { $0.kind.area == .places && $0.assetIDs.count == 140 })
        try await run.store.addOverride(UserOverride(scope: .source(album.id), decision: .rejectProposal))

        try await run.pipeline.resetAnalysis()
        #expect(try await run.pipeline.run().isComplete)
        #expect(try await Self.towns(run, "CH") == ["ch/bs/basel"], "after a rebuild")
        var snapshot = try #require(try await run.pipeline.latestProposals())
        #expect(snapshot.dismissed.contains { $0.id == album.id } && !snapshot.proposals.contains { $0.id == album.id })

        let fresh = try AlbumistStore(url: nil)
        #expect(try await fresh.restore(try await run.store.safetyBackup(), includingLibraryState: true))
        let restored = try Self.run(places.reversed(), answers: answers, store: fresh)
        #expect(try await restored.pipeline.run().isComplete)
        #expect(try await Self.towns(restored, "CH") == ["ch/bs/basel"], "after a restore")
        snapshot = try #require(try await restored.pipeline.latestProposals())
        #expect(!snapshot.proposals.contains { $0.id == album.id })
    }
}
