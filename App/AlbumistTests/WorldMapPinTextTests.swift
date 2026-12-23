import Foundation
import Testing
import AlbumistCore
import AlbumistMap
@testable import Albumist

/// The map for laypeople said its pins in German in every language: names on the map and VoiceOver
/// came from the globe prototype's German texts ("Nordeuropa", "Reise", "1 Foto",
/// "und 2 weitere Stecknadeln"). Found 28.11.2026 by the map thread; `WorldMapPinText` says them
/// in the user's language.
@Suite("Map pins in English")
struct WorldMapPinTextTests {
    private func english() throws -> Bundle { try language("en") }

    private func language(_ code: String) throws -> Bundle {
        let path = try #require(Bundle.main.path(forResource: code, ofType: "lproj"), "\(code).lproj missing")
        return try #require(Bundle(path: path))
    }

    private func pin(_ level: MapPinLevel, title: String? = nil, country: String? = nil, region: WorldRegion? = nil, count: Int) -> MapPin {
        MapPin(id: "test", level: level, coordinate: GeoCoordinate(latitude: 48, longitude: 11), title: title,
               countryKey: country, region: region, count: count)
    }

    /// S-37: "Kyoto, Oktober 2024" stood over "Oktober 2024" in the map's list of trips.
    @Test func aTripRowSaysItsTimeOnlyOnce() {
        #expect(WorldMapText.rowDetail(title: "Kyoto, Oktober 2024", when: "Oktober 2024", photos: "16 Fotos") == "16 Fotos")
        #expect(WorldMapText.rowDetail(title: "Dolomiten", when: "Juli 2025", photos: "48 Fotos") == "Juli 2025 · 48 Fotos")
        #expect(WorldMapText.rowDetail(title: "Lisbon, october 2024", when: "October 2024", photos: "3 photos") == "3 photos")
    }

    @Test func everyWorldRegionHasAnEnglishName() throws {
        let en = try english(), german = try language("de")
        let de = WorldRegion.allCases.map { WorldMapPinText.regionName($0, bundle: german) }
        for region in WorldRegion.allCases {
            let name = WorldMapPinText.regionName(region, bundle: en)
            #expect(!name.isEmpty)
            #expect(!de.contains(name), "\(region) is still German in English: \(name)")
        }
        #expect(WorldMapPinText.regionName(.northernEurope, bundle: en) == "Northern Europe")
    }

    @Test func pinsAndTheirVoiceOverLabelSpeakEnglish() throws {
        let en = try english()
        #expect(WorldMapPinText.name(of: pin(.trip, count: 3), bundle: en) == "Trip")
        #expect(WorldMapPinText.name(of: pin(.place, count: 3), bundle: en) == "Place")
        #expect(WorldMapPinText.label(for: pin(.place, title: "Lisboa", count: 1), groupSize: 1, bundle: en) == "Lisboa, 1 photo")
        #expect(WorldMapPinText.label(for: pin(.worldRegion, region: .southernEurope, count: 3), groupSize: 2, bundle: en)
            == "Southern Europe, 3 countries, and 1 more pin")
        #expect(WorldMapPinText.label(for: pin(.country, count: 1), groupSize: 3, bundle: en) == "Country, 1 trip, and 2 more pins")
    }

    @Test func countriesTakeTheUsersLanguageAndDisputedAreasNoCountry() throws {
        let en = try english()
        #expect(WorldMapPinText.countryName("PT", bundle: en, locale: Locale(identifier: "en_US")) == "Portugal")
        #expect(WorldMapPinText.countryName("DE", bundle: en, locale: Locale(identifier: "en_US")) == "Germany")
        #expect(WorldMapPinText.countryName("disputed-1", bundle: en) == "Disputed area")
    }

    /// German says what the globe prototype said (gone since the globe of E30-111, its words are fixed here).
    @Test func germanStaysAsBefore() throws {
        let german = try language("de")
        for (p, size, said) in [(pin(.country, title: "Portugal", count: 3), 3, "Portugal, 3 Reisen, und 2 weitere Stecknadeln"),
                                (pin(.trip, count: 1), 2, "Reise, 1 Foto, und 1 weitere Stecknadel"),
                                (pin(.worldRegion, region: .caribbean, count: 1), 1, "Karibik, 1 Land")] {
            #expect(WorldMapPinText.label(for: p, groupSize: size, bundle: german) == said)
        }
    }
}
