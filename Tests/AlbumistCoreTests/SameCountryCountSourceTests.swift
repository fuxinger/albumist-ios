import Foundation
import Testing
import AlbumistTestSupport

/// Z41 (limit "Dieselbe Zahl ist in allen Ansichten gleich"): the start page's "Deine Welt" and the atlas said
/// "12 Länder", the map's sheet right after "11 Länder, 12 Reisen": it counted only the trips' countries, the others every
/// country with photos (`TravelAtlas.countryCodes`). The sheet is SwiftUI and runs only on the Mac; the one source of
/// the number is checked here on Linux, and `WorldMapUITests` compares the numbers the screens show.
@Suite("The countries' number has one source")
struct SameCountryCountSourceTests {
    /// The views that say how many countries the user has, each with the atlas's number.
    static let views = [
        "App/Albumist/Views/Start/StartWorldTile.swift",
        "App/Albumist/Views/Atlas.swift",
        "App/Albumist/Map/World/WorldMapSheet.swift",
    ]

    @Test("Start page, atlas and the map's sheet say the atlas's number of countries")
    func oneSource() throws {
        for file in Self.views {
            let source = try AppSource.read(file)
            #expect(source.contains("countryCodes.count"), "\(file) no longer says the atlas's number of countries")
        }
        let sheet = try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift")
        #expect(sheet.contains("model.travelAtlas().countryCodes.count"))
        // The trips' own countries, as the sheet counted them before.
        #expect(!sheet.contains("countryPhotos.keys }).count"), "The sheet counts the trips' countries again (Z41)")
    }
}
