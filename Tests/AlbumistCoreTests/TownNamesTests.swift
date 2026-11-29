import Testing
@testable import AlbumistCore

/// U-03 (usability review 28.11.): Apple's lookup names a Danish town by its postal district,
/// "København V", and not in the language of album names. An album named so stays in Photos.
struct TownNamesTests {
    @Test func aDanishPostalDistrictIsTheTown() {
        let place = PlaceComponents(isoCountryCode: "DK", country: "Dänemark", locality: "Aarhus C")
        #expect(TownNames.named(place, language: .german).locality == "Aarhus")
        for suffix in ["K", "V", "Ø", "N", "S", "C", "M", "J", "NV", "NØ", "SV", "SØ"] {
            let district = PlaceComponents(isoCountryCode: "DK", locality: "Odense \(suffix)")
            #expect(TownNames.named(district, language: .english).locality == "Odense", "\(suffix)")
        }
    }

    /// Copenhagen in the language of album names, as Apple names Lisbon "Lissabon".
    @Test func copenhagenIsNamedInTheLanguageOfAlbumNames() {
        let place = PlaceComponents(isoCountryCode: "DK", country: "Dänemark", locality: "København V")
        #expect(TownNames.named(place, language: .german).locality == "Kopenhagen")
        #expect(TownNames.named(place, language: .english).locality == "Copenhagen")
        #expect(TownNames.named(PlaceComponents(isoCountryCode: "DK", locality: "København"), language: .german).locality == "Kopenhagen")
    }

    /// Two districts of one town are one town: one trip, one album (not "København V" and "København K").
    @Test func twoDistrictsAreOneTown() {
        let west = TownNames.named(PlaceComponents(isoCountryCode: "DK", locality: "København V"), language: .german)
        let centre = TownNames.named(PlaceComponents(isoCountryCode: "DK", locality: "København K"), language: .german)
        #expect(west.key(at: .locality) == centre.key(at: .locality))
    }

    /// Only Danish postal districts: a town whose name ends in a capital letter elsewhere, or a
    /// Danish town whose last word is a real word, stays as Apple named it.
    @Test func otherTownsStayAsTheyAre() {
        #expect(TownNames.named(PlaceComponents(isoCountryCode: "DE", locality: "Frankfurt am Main"), language: .german).locality == "Frankfurt am Main")
        #expect(TownNames.named(PlaceComponents(isoCountryCode: "SE", locality: "Malmö C"), language: .german).locality == "Malmö C")
        #expect(TownNames.named(PlaceComponents(isoCountryCode: "DK", locality: "Ringkøbing"), language: .german).locality == "Ringkøbing")
        #expect(TownNames.named(PlaceComponents(isoCountryCode: "DK", locality: "Store Heddinge"), language: .german).locality == "Store Heddinge")
        #expect(TownNames.named(PlaceComponents(isoCountryCode: "DK", locality: "V"), language: .german).locality == "V")
        #expect(TownNames.named(PlaceComponents(isoCountryCode: "DK"), language: .german).locality == nil)
    }

    /// Everything but the town stays.
    @Test func onlyTheTownChanges() {
        let place = PlaceComponents(isoCountryCode: "DK", country: "Dänemark", administrativeArea: "Hauptstadtregion",
                                    locality: "København V", subLocality: "Vesterbro", timeZoneIdentifier: "Europe/Copenhagen")
        var expected = place
        expected.locality = "Kopenhagen"
        #expect(TownNames.named(place, language: .german) == expected)
    }
}
