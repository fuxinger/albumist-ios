import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// The period of a suggestion's photos for the name of a new album beside one of its name (E30-92 T3-F2, `TitleDates`), as the
/// analysis makes it.
@Suite("The period in a new album's name")
struct TitleDatesTests {
    typealias Rules = ProposalCurationRuleTests

    static func suggestions(_ configure: (inout OrganizationSettings) -> Void = { _ in }, _ fill: (inout LibraryBuilder) -> Void) -> [AlbumProposal] {
        var lib = Rules().everydayLibrary(away: [("2025-05-03", "2025-05-12"), ("2025-09-06", "2025-09-10"), ("2026-03-01", "2026-03-05")])
        fill(&lib)
        return germanEngine(configure).proposals(for: Rules().analysis(lib, places: Rules().places))
    }

    /// The names beside an album of the title, then beside one of that name too.
    static func names(_ proposal: AlbumProposal?, taken: [String] = []) -> String? {
        let taken = Set((taken + [proposal?.title ?? ""]).map(AlbumTitle.normalized))
        return proposal?.newAlbumTitle { taken.contains($0) }
    }

    @Test func tripsSayTheirDaysAndPlacesTheirMonthsOrYears() throws {
        func both(second: (String, String)) -> [AlbumProposal] {
            Self.suggestions { lib in
                for (from, to) in [("2025-05-03", "2025-05-12"), second] { _ = Rules().trip(&lib, Rules.marrakeshSpot, from: from, to: to, perDay: 8) }
                _ = Rules().passingBy(&lib, Rules.marrakeshSpot, on: "2025-07-10")
            }
        }
        let years = both(second: ("2026-03-01", "2026-03-05")), months = both(second: ("2025-09-06", "2025-09-10"))
        let trip = years.first { $0.title == "Marrakesch, Mai 2025" }
        #expect(Self.names(trip) == "Marrakesch, 3.–12. Mai 2025")
        #expect(Self.names(trip, taken: ["Marrakesch, 3.–12. Mai 2025"]) == "Marrakesch, 3.–12. Mai 2025 (2)")
        #expect(Self.names(years.first { $0.title == "Marrakesch" }) == "Marrakesch 2025–2026")
        #expect(Self.names(months.first { $0.title == "Marrakesch" }) == "Marrakesch, Mai–September 2025")
        #expect(trip?.newAlbumTitle { _ in false } == "Marrakesch, Mai 2025", "no album of the name: the title as ever")
    }

    /// A trip of one day says its day already: a number tells the albums apart, never only a number after the town.
    @Test func aTitleAsFineAsItGetsIsNumbered() {
        let trip = Self.suggestions { lib in _ = Rules().trip(&lib, Rules.innsbruckSpot, from: "2025-07-10", to: "2025-07-10", perDay: 12) }
            .first { $0.kind == .trip }
        #expect(trip?.title == "Innsbruck, 10. Juli 2025")
        #expect(Self.names(trip) == "Innsbruck, 10. Juli 2025 (2)")
        #expect(Self.names(trip, taken: ["Innsbruck, 10. Juli 2025 (2)"]) == "Innsbruck, 10. Juli 2025 (3)")
    }

    /// Years and months say their period themselves (E30-92 T3-F2 names trips, places and themes); a period the user named does not.
    @Test func aYearOrMonthIsNumbered() {
        let period = CustomPeriod(title: "Elternzeit", start: Fixture.date("2025-03-01"), end: Fixture.date("2025-06-30"))
        let suggestions = Self.suggestions { settings in
            settings.enabledAreas = [.chronology]
            settings.chronology.customPeriods = [period]
        } _: { _ in }
        let calendar = suggestions.filter { if case .chronology = $0.kind { true } else { false } }
        #expect(!calendar.isEmpty && calendar.allSatisfy { $0.titleDates == nil && Self.names($0) == "\($0.title) (2)" })
        #expect(Self.names(suggestions.first { $0.kind == .customPeriod }) == "Elternzeit, März–Juni 2025")
    }

    /// The first and the last photo each on the date where they were taken: New Year in Tokyo is still the old year at home.
    @Test func thePeriodIsThatOfThePlace() {
        let tokyo = PlaceComponents(isoCountryCode: "JP", country: "Japan", locality: "Tokio", timeZoneIdentifier: "Asia/Tokyo")
        func photo(_ id: String, _ iso: String) -> AssetFacts {
            AssetFacts(asset: AssetSnapshot(id: AssetID(id), creationDate: ISO8601DateFormatter().date(from: iso)), place: tokyo,
                       placeSource: .gpsReverseGeocoded)
        }
        let facts = [photo("a", "2025-12-31T16:00:00Z"), photo("b", "2026-05-31T16:00:00Z"), AssetFacts(asset: AssetSnapshot(id: "undated"))]
        let town = AlbumProposal(id: AlbumistID("t"), kind: .placeCollection(.locality), title: "Tokio", assetIDs: ["a", "b", "undated"])
        let dated = germanEngine().withTitleDates([town], facts: facts)[0]
        #expect(Self.names(dated) == "Tokio, Januar–Juni 2026")
        // Without a dated photo there is no period: only the number is left.
        let undated = AlbumProposal(id: AlbumistID("u"), kind: .placeCollection(.locality), title: "Tokio", assetIDs: ["undated"])
        #expect(Self.names(germanEngine().withTitleDates([undated], facts: facts)[0]) == "Tokio (2)")
    }

    /// The name of another suggestion is no way out: the town of one month beside its trip of that month says its days.
    @Test func thePeriodIsNeverAnotherSuggestionsName() {
        func photo(_ id: String, _ day: String) -> AssetFacts { AssetFacts(asset: AssetSnapshot(id: AssetID(id), creationDate: Fixture.date(day))) }
        let town = AlbumProposal(id: AlbumistID("t"), kind: .placeCollection(.locality), title: "Rom", assetIDs: ["a", "b"])
        let trip = AlbumProposal(id: AlbumistID("r"), kind: .trip, title: "Rom, Mai 2024", assetIDs: ["a"])
        let facts = [photo("a", "2024-05-10"), photo("b", "2024-05-20")]
        #expect(Self.names(germanEngine().withTitleDates([town, trip], facts: facts)[0]) == "Rom, 10.–20. Mai 2024")
        #expect(Self.names(germanEngine().withTitleDates([town], facts: facts)[0]) == "Rom, Mai 2024")
    }

    /// A name at the longest an album may have keeps its period: the title gives way.
    @Test func aLongNameKeepsItsPeriod() {
        var long = AlbumProposal(id: AlbumistID("l"), kind: .imageCategory("x"), title: String(repeating: "a", count: AlbumTitle.maxLength), assetIDs: ["a"])
        long.titleDates = TitleDates(endings: [" 2024–2025"])
        let name = Self.names(long) ?? ""
        #expect(name.count == AlbumTitle.maxLength && name.hasSuffix("a 2024–2025"))
    }

    /// Stored before the period existed: read as before, and numbered until the next analysis.
    @Test func suggestionsStoredBeforeAreRead() throws {
        let old = AlbumProposal(id: AlbumistID("o"), kind: .trip, title: "Rom, Mai 2024", assetIDs: ["a"])
        let json = try JSONEncoder().encode(old)
        #expect(String(bytes: json, encoding: .utf8)?.contains("titleDates") == false)
        let read = try JSONDecoder().decode(AlbumProposal.self, from: json)
        #expect(read == old && Self.names(read) == "Rom, Mai 2024 (2)")
        var new = old
        new.titleDates = TitleDates(replaces: "Mai 2024", endings: ["10.–12. Mai 2024"])
        #expect(try JSONDecoder().decode(AlbumProposal.self, from: JSONEncoder().encode(new)) == new)
        #expect(Self.names(new) == "Rom, 10.–12. Mai 2024")
        // Another name since: its old period is not looked for in it.
        new.title = "Rom, Mai 2024 2"
        #expect(Self.names(new) == "Rom, Mai 2024 2 (2)")
    }
}
