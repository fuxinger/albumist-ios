import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

@Suite("Travel atlas")
struct TravelAtlasTests {
    /// Trips in the home country alone are trips (P4-R4): "Deine Welt" shows them with their towns, never "Die Karte füllt
    /// sich mit deiner ersten Reise" (second check 22.12.2026, M11).
    @Test func tripsInTheHomeCountryAreNoEmptyWorld() throws {
        var atlas = TravelAtlas()
        #expect(atlas.isEmpty)
        (atlas.tripCount, atlas.cityCount) = (2, 2)
        #expect(!atlas.isEmpty && atlas.countryCodes.isEmpty)
        (atlas.tripCount, atlas.countryCodes) = (0, ["IT"])
        #expect(!atlas.isEmpty)
        let tile = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartWorldTile.swift"), keepStrings: true)
        // Since the passport (E30-109) from its count: `withoutATripThereIsNoPassportAndWithoutACountryItWaits`.
        #expect(tile.contains("if passport.isEmpty {") && tile.contains(#"countries == 0 ? [String(localized: "Noch kein Stempel")]"#))
    }
}
