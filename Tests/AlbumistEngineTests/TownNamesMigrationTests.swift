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
}
