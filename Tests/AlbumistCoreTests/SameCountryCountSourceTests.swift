import Foundation
import Testing
import AlbumistTestSupport

/// Z41 (limit "Dieselbe Zahl ist in allen Ansichten gleich"): the start page's "Deine Welt" said "12 Länder", the map's sheet right
/// after "11 Länder, 12 Reisen": it counted only the trips' countries, the start page every country with photos. The views are
/// SwiftUI and run only on the Mac; the one source of the number is checked here on Linux, and `WorldMapUITests` compares the
/// numbers the screens show. Since A159 point 4 the map is made with the one count (`TravelCount`, `MapInput.count`), and its sheet
/// says the countries of that summary, from the same state as the trips it lists (Fable B1-W1); the start page's tile and the
/// passport are `Passport(count:)`.
@Suite("The countries' number has one source")
struct SameCountryCountSourceTests {
    /// The views that say how many countries the user has, each with the passport's number.
    static let views = [
        "App/Albumist/Views/Start/StartWorldTile.swift",
        "App/Albumist/Views/Passport/PassportView.swift",
    ]

    @Test("Start page, passport and the map's sheet say the one count's number of countries")
    func oneSource() throws {
        for file in Self.views {
            let source = try AppSource.read(file)
            #expect(source.contains("Passport(count: model.travelCount)"), "\(file) no longer says the one count's number of countries")
        }
        let tile = try AppSource.read(Self.views[0])
        #expect(tile.contains("moment.countBefore ?? passport.countries.count"), "the tile counts the countries another way")
        let sheet = try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift")
        #expect(sheet.contains("let countries = data.summary?.countries.count ?? 0"), "the sheet no longer says the summary's countries")
        let map = try AppSource.read("App/Albumist/Model/AppModel+Map.swift")
        #expect(map.contains("count: given?.count)"), "the map is no longer made with the one count")
        // The trips' own countries, as the sheet counted them before.
        #expect(!sheet.contains("countryPhotos.keys }).count"), "The sheet counts the trips' countries again (Z41)")
    }
}
