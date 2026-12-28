import Foundation
import Testing
@testable import AlbumistCore

/// "Spiel meinen Film aus der Schweiz" (A217): the ways a country is said in a sentence.
@Suite("Countries as they are said")
struct SpokenCountryTests {
    @Test func theNameComesFirstAndNothingTwice() {
        #expect(SpokenCountry.forms(of: "IT", name: "Italien", language: "de") == ["Italien"])
        #expect(SpokenCountry.forms(of: "ch", name: "Schweiz", language: "de") == ["Schweiz", "der Schweiz", "die Schweiz"])
        #expect(SpokenCountry.forms(of: "CZ", name: "Tschechien", language: "de").filter { $0 == "Tschechien" }.count == 1)
        #expect(SpokenCountry.forms(of: "US", name: "United States", language: "en").prefix(2) == ["United States", "the United States"])
        #expect(SpokenCountry.forms(of: "US", name: "États-Unis", language: "fr") == ["États-Unis"])
        #expect(SpokenCountry.forms(of: "XX", name: "XX", language: "de") == ["XX"])
    }

    /// Real codes, no empty name, and no name that means two countries: Siri could not tell them apart.
    @Test func everyFormMeansOneCountry() {
        let regions = Set(Locale.Region.isoRegions.map(\.identifier))
        for table in [SpokenCountry.german, SpokenCountry.english] {
            var seen: [String: String] = [:]
            for (code, forms) in table {
                #expect(regions.contains(code), "\(code)")
                for form in forms {
                    #expect(!form.isEmpty && form == form.trimmingCharacters(in: .whitespaces))
                    #expect(seen.updateValue(code, forKey: form) == nil, "\(form) is said of two")
                }
            }
        }
        // Every German article comes in both cases: "aus der Schweiz", "in die Schweiz".
        for (code, forms) in SpokenCountry.german {
            #expect(forms.contains { $0.hasPrefix("der ") || $0.hasPrefix("dem ") || $0.hasPrefix("den ") }
                    == forms.contains { $0.hasPrefix("die ") || $0.hasPrefix("den ") }, "\(code)")
        }
    }
}
