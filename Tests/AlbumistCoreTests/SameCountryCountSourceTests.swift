import Foundation
import Testing
import AlbumistTestSupport

/// Z41 (limit "Dieselbe Zahl ist in allen Ansichten gleich"): the start page's "Deine Welt" and the atlas said
/// "12 Länder", the map's sheet right after "11 Länder, 12 Reisen": it counted only the trips' countries, the others every
/// country with photos (`TravelAtlas.countryCodes`). The sheet is SwiftUI and runs only on the Mac; the one source of
/// the number is checked here on Linux, and `WorldMapUITests` compares the numbers the screens show. Since A159 point 4
/// the map is made with the atlas's count (`TravelCount`, `MapInput.count`), and its sheet says the countries of that
/// summary, from the same state as the trips it lists (Fable B1-W1).
@Suite("The countries' number has one source")
struct SameCountryCountSourceTests {
    /// The views that say how many countries the user has, each with the atlas's number.
    static let views = [
        "App/Albumist/Views/Start/StartWorldTile.swift",
        "App/Albumist/Views/Atlas.swift",
    ]

    @Test("Start page, atlas and the map's sheet say the atlas's number of countries")
    func oneSource() throws {
        for file in Self.views {
            let source = try AppSource.read(file)
            #expect(source.contains("countryCodes.count"), "\(file) no longer says the atlas's number of countries")
        }
        let sheet = try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift")
        #expect(sheet.contains("let countries = data.summary?.countries.count ?? 0"), "the sheet no longer says the summary's countries")
        let map = try AppSource.read("App/Albumist/Model/AppModel+Map.swift")
        #expect(map.contains("count: given?.count)"), "the map is no longer made with the atlas's count")
        // The trips' own countries, as the sheet counted them before.
        #expect(!sheet.contains("countryPhotos.keys }).count"), "The sheet counts the trips' countries again (Z41)")
    }
}
