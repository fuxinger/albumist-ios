import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// What the settings say under "Orte online genauer bestimmen" (second review of 22.12.2026, M3: "shows only countries and
/// regions" was wrong): since place names are on from the start (E30-98), who turns them off has towns already. Turned off,
/// Albumist asks Apple for nothing more, and the towns found before stay.
@Suite("Place names turned off after the first analysis")
struct PlaceNamesTurnedOffLaterTests {
    @Test func nothingMoreIsAskedAndTheTownsStay() async throws {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2026-01-01", to: "2026-03-31", at: Fixture.Places.munichHome, perDay: 1)
        _ = lib.daily(from: "2026-05-10", to: "2026-05-14", at: Fixture.Places.rome, perDay: 4)
        let geocoder = FakeGeocoder()
        let w = try NeverDoneTests.world(lib.assets, geocoder: geocoder)
        _ = try await w.pipeline.run()
        let asked = geocoder.calls.count
        #expect(asked > 0)
        func towns() async throws -> Set<String> { Set(try await w.pipeline.currentFacts().compactMap { $0.gpsPlace?.locality }) }
        let found = try await towns()
        #expect(!found.isEmpty)

        var off = w.settings
        off.privacy.allowOnlineGeocoding = false
        await w.pipeline.update(settings: off)
        _ = try await w.pipeline.run()
        _ = try await w.pipeline.resuggest(always: true)
        #expect(geocoder.calls.count == asked)
        #expect(try await towns() == found)
    }
}
