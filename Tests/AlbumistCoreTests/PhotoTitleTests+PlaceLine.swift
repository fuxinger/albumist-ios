import Foundation
import Testing
@testable import AlbumistCore

/// The place line of a photo's details (Info, "Ort"): the title's name, then the country (A160 F10, Fuchs 17.12.2026:
/// the title said the region, the details only the country).
extension PhotoTitleTests {
    @Test func theDetailsNameThePlaceAsTheTitleWithItsCountry() {
        let town = PlaceComponents(isoCountryCode: "IT", country: "Italien", administrativeArea: "Toskana", locality: "Siena")
        #expect(PhotoTitle.placeLine(town) == "Siena, Italien")
        let region = PlaceComponents(isoCountryCode: "IT", country: "Italien", administrativeArea: "Toskana")
        #expect(PhotoTitle.placeLine(region) == "Toskana, Italien")
        let lake = PlaceComponents(isoCountryCode: "IT", country: "Italien", administrativeArea: "Lombardei", inlandWater: "Gardasee")
        #expect(PhotoTitle.placeLine(lake) == "Gardasee, Italien")
        let country = PlaceComponents(isoCountryCode: "IS", country: "Island")
        #expect(PhotoTitle.placeLine(country) == "Island")
        let sea = PlaceComponents(ocean: "Nordsee")
        #expect(PhotoTitle.placeLine(sea) == "Nordsee")
        let blankCountry = PlaceComponents(isoCountryCode: "IT", country: " ", administrativeArea: "Toskana")
        #expect(PhotoTitle.placeLine(blankCountry) == "Toskana")
        #expect(PhotoTitle.placeLine(nil) == nil)
        #expect(PhotoTitle.placeLine(PlaceComponents()) == nil)
    }

    /// Every combination of town, lake, region and country, named, blank or missing: the line begins with the title's
    /// name, so the title and the details never name two places.
    @Test func theDetailsLineAlwaysBeginsWithTheTitlesName() {
        func name(_ value: String?, _ word: String) -> String? { value == "A" ? word : value }
        let values: [String?] = [nil, "  ", "A"]
        let places = values.flatMap { country in values.flatMap { region in values.flatMap { town in values.map { water in
            PlaceComponents(country: name(country, "Land"), administrativeArea: name(region, "Gegend"),
                            locality: name(town, "Stadt"), inlandWater: name(water, "See"))
        } } } }
        #expect(places.count == 81)
        for place in places {
            let title = PhotoTitle.placeName(place)
            let line = PhotoTitle.placeLine(place)
            #expect((title == nil) == (line == nil))
            if let title, let line { #expect(line == title || line.hasPrefix(title + ", ")) }
        }
    }
}
