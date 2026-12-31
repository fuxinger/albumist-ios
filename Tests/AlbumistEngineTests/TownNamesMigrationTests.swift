import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// Second check of U-03 (Fable): stored places named before `TownNames` kept "København V"
/// while new photos got "København", so one city had two keys until a rebuild.
@Suite("Stored Danish postal districts are named as their town once (U-03)")
struct TownNamesMigrationTests {
    static let copenhagen = GeoCoordinate(latitude: 55.6761, longitude: 12.5683)

    @Test func storedDistrictsAreNamedAsTheirTownOnce() async throws {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-01-01", to: "2025-12-31", at: Fixture.Places.munichHome, perDay: 1,
                      skipping: [("2025-05-10", "2025-05-14")])
        _ = lib.daily(from: "2025-05-10", to: "2025-05-14", at: Self.copenhagen, perDay: 4, hour: 10)
        let answer = PlaceComponents(isoCountryCode: "DK", country: "Dänemark", locality: "København V")
        let geocoder = FakeGeocoder(answers: FakeGeocoder.defaultAnswers + [(Self.copenhagen, answer)])
        let run = try AlbumNameLanguageTests.run(lib.assets, geocoder: geocoder, levels: [.country, .administrativeArea, .locality])
        #expect(try await run.pipeline.run().isComplete)
        func towns() async throws -> Set<String> {
            Set(try await run.store.places().values.filter { $0.components.isoCountryCode == "DK" }.compactMap(\.components.locality))
        }
        #expect(try await towns() == ["København"])

        // As stored before TownNames: the district, and no version.
        var places = try await run.store.places()
        for (id, place) in places where place.components.isoCountryCode == "DK" { places[id]?.components.locality = "København V" }
        try await run.store.setPlaces(places)
        try await run.store.removeValue(forKey: AnalysisPipeline.Key.townNamesVersion)
        #expect(try await towns() == ["København V"])

        // Through a run, as on a device after the update (not `renameTowns` alone).
        #expect(try await run.pipeline.run().isComplete)
        #expect(try await towns() == ["København"])
        #expect(try await run.store.value(Int.self, forKey: AnalysisPipeline.Key.townNamesVersion) == TownNames.version)

        // Once: a place stored with a district after that (none would be) stays.
        places = try await run.store.places()
        let one = try #require(places.first { $0.value.components.isoCountryCode == "DK" })
        places[one.key]?.components.locality = "København V"
        try await run.store.setPlaces([one.key: try #require(places[one.key])])
        try await run.pipeline.renameTowns()
        #expect(try await towns() == ["København", "København V"])
    }

    /// Until 22.12.2026 a photo on the beach of Nizza, where the map is not sure of the country, was stored in
    /// „Clipperton-Insel“, the first area of the map with France's code (`OfflineWorldMap.country(code:)`). Named once.
    @Test func aStoredBeachInFranceIsNoLongerClipperton() async throws {
        let nice = GeoCoordinate(latitude: 43.6942, longitude: 7.2655), clipperton = GeoCoordinate(latitude: 10.303, longitude: -109.217)
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-01-01", to: "2025-12-31", at: Fixture.Places.munichHome, perDay: 1,
                      skipping: [("2025-05-10", "2025-05-12"), ("2025-08-10", "2025-08-12")])
        let beach = Set(lib.daily(from: "2025-05-10", to: "2025-05-12", at: nice, perDay: 4, hour: 10))
        let island = Set(lib.daily(from: "2025-08-10", to: "2025-08-12", at: clipperton, perDay: 4, hour: 10))
        let geocoder = FakeGeocoder(answers: FakeGeocoder.defaultAnswers + [
            (nice, PlaceComponents(isoCountryCode: "FR", country: "Frankreich", locality: "Nizza")),
            (clipperton, PlaceComponents(isoCountryCode: "FR", country: "Frankreich", locality: "Clipperton")),
        ])
        let run = try AlbumNameLanguageTests.run(lib.assets, geocoder: geocoder, levels: [.country, .administrativeArea, .locality])
        #expect(try await run.pipeline.run().isComplete)
        func countries(_ photos: Set<AssetID>) async throws -> Set<String?> {
            Set(try await run.store.places().filter { photos.contains($0.key) }.map(\.value.components.country))
        }
        let fresh = try await countries(beach), there = try await countries(island)
        #expect(fresh == ["Frankreich"] || fresh == ["France"])

        var places = try await run.store.places()
        for id in beach { places[id]?.components.country = "Clipperton-Insel" }
        try await run.store.setPlaces(places)
        try await run.store.removeValue(forKey: AnalysisPipeline.Key.countryNamesVersion)
        #expect(try await run.pipeline.run().isComplete)
        #expect(try await countries(beach) == fresh)
        #expect(try await countries(island) == there, "a photo on the island keeps the island's name")
    }

    /// Overnight the smaller cell's answer came without a town (Z812): the photos keep the one they have, and nothing is asked again. Those
    /// that lost it so before have it back once, from the answer stored for the larger cell, without a question to Apple.
    @Test func aTownStaysWhenTheNightFindsNone() async throws {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-01-01", to: "2025-12-31", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2025-05-10", "2025-05-14")])
        let rome = Set(lib.daily(from: "2025-05-10", to: "2025-05-14", at: Fixture.Places.romeEast, perDay: 4, hour: 10))
        let run = try AlbumNameLanguageTests.run(lib.assets, levels: [.country, .administrativeArea, .locality])
        #expect(try await run.pipeline.run().isComplete)
        func stored() async throws -> [ResolvedPlace] { try await run.store.places().filter { rome.contains($0.key) }.map(\.value) }
        let before = try await stored(), town = try #require(before.first?.components.locality)
        try #require(before.count == rome.count && before.allSatisfy { $0.components.locality == town && ($0.precisionMeters ?? 0) == 5_000 })

        // The night: Apple knows nothing in any smaller cell there.
        let empty = FakeGeocoder(answers: FakeGeocoder.defaultAnswers.map { ($0.0, $0.1.locality == town ? PlaceComponents() : $0.1) })
        let night = try AlbumNameLanguageTests.run(lib.assets, geocoder: empty, levels: [.country, .administrativeArea, .locality], store: run.store)
        #expect(try await night.pipeline.run(mode: .refinement).isComplete)
        #expect(try await stored().allSatisfy { $0.components.locality == town && ($0.precisionMeters ?? .infinity) <= 1_000 })
        let asked = empty.calls.count
        #expect(asked > 0)
        #expect(try await night.pipeline.run(mode: .refinement).isComplete)

        // As the version before left them.
        var lost = try await run.store.places().filter { rome.contains($0.key) }
        for id in lost.keys { lost[id]?.components.locality = nil }
        try await run.store.setPlaces(lost)
        try await run.store.removeValue(forKey: AnalysisPipeline.Key.lostTownsGivenBack)
        #expect(try await night.pipeline.run().isComplete)
        #expect(try await stored().allSatisfy { $0.components.locality == town })
        #expect(empty.calls.count == asked)
    }
}
