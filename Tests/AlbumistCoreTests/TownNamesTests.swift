import Testing
@testable import AlbumistCore

/// U-03 (usability review 28.11.): Apple's lookup names a Danish town by its postal district,
/// "København V". An album named so stays in Photos.
struct TownNamesTests {
    static func town(_ name: String, in country: String = "DK") -> String? {
        TownNames.named(PlaceComponents(isoCountryCode: country, locality: name)).locality
    }

    @Test func aDanishPostalDistrictIsTheTown() {
        #expect(Self.town("København V") == "København")
        #expect(Self.town("Aarhus C") == "Aarhus")
        #expect(Self.town("Odense M") == "Odense")
        for suffix in ["K", "V", "Ø", "N", "S", "C", "NV", "NØ", "SV", "SØ"] {
            #expect(Self.town("Aalborg \(suffix)") == "Aalborg", "\(suffix)")
        }
        #expect(Self.town("København V", in: "dk") == "København")
    }

    /// The town keeps Apple's name in every language: its key does not depend on the language
    /// of album names (second check of U-03).
    @Test func copenhagenKeepsItsNameAndKey() {
        let place = PlaceComponents(isoCountryCode: "DK", country: "Dänemark", locality: "København V")
        #expect(TownNames.named(place).locality == "København")
        #expect(Self.town("København") == "København")
    }

    /// Two districts of one town are one town: one trip, one album (not "København V" and "København K").
    @Test func twoDistrictsAreOneTown() {
        let west = TownNames.named(PlaceComponents(isoCountryCode: "DK", locality: "København V"))
        let centre = TownNames.named(PlaceComponents(isoCountryCode: "DK", locality: "København K"))
        #expect(west.key(at: .locality) == centre.key(at: .locality))
    }

    /// Letters that tell towns of one name apart stay ("Viby J", "Nykøbing F", "Nykøbing M" on
    /// Mors), as do towns elsewhere and Danish towns whose last word is a word.
    @Test func otherTownsStayAsTheyAre() {
        for name in ["Viby J", "Nykøbing F", "Nykøbing M", "Nykøbing Sj", "Aalborg Øst", "Ringkøbing", "Store Heddinge", "V"] {
            #expect(Self.town(name) == name, "\(name)")
        }
        #expect(Self.town("Frankfurt am Main", in: "DE") == "Frankfurt am Main")
        #expect(Self.town("Malmö C", in: "SE") == "Malmö C")
        #expect(TownNames.named(PlaceComponents(isoCountryCode: "DK")).locality == nil)
    }

    /// Everything but the town stays.
    @Test func onlyTheTownChanges() {
        let place = PlaceComponents(isoCountryCode: "DK", country: "Dänemark", administrativeArea: "Hauptstadtregion",
                                    locality: "København V", subLocality: "Vesterbro", timeZoneIdentifier: "Europe/Copenhagen")
        var expected = place
        expected.locality = "København"
        #expect(TownNames.named(place) == expected)
    }
}
