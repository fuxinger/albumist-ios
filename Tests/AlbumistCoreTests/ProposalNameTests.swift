import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// The suggestions of one area that read the same (`AlbumTitle.normalized`), shown or set aside:
/// "places|regensburg ×2". Never any (I-11, see below).
func sameNames(_ suggestions: Suggestions) -> [String] {
    let all = suggestions.open + suggestions.dismissed
    let groups = Dictionary(grouping: all) { "\($0.kind.area.rawValue)|\(AlbumTitle.normalized($0.title))" }
    return groups.filter { $0.value.count > 1 }.map { "\($0.key) ×\($0.value.count)" }.sorted()
}

/// The photos a stand-in names that its suggestion's album will never hold: the sorted count
/// would wait for them for good (`LibraryStatus`). Never any.
func standInsBeyondTheirAlbum(_ suggestions: Suggestions) -> [String] {
    let byID = Dictionary((suggestions.open + suggestions.dismissed).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    return suggestions.standIns.compactMap { s in
        guard let album = byID[s.suggestion] else { return "\(s.suggestion.rawValue): no such suggestion" }
        let outside = s.assetIDs.subtracting(album.assetIDs).subtracting(album.optionalAssetIDs)
        return outside.isEmpty ? nil : "\(s.reason) → \(album.title): \(outside.count) photos it does not hold"
    }
}

/// One name, one album (Fuchs' iPhone 2.12.2026, I-11): "Alle Vorschläge › Länder und Orte"
/// showed one town twice under the same name, with two counts ("734 Fotos", "632 Fotos"). The
/// town's album held every photo taken there, the album of the repeated trips there (in
/// "Reisen", same area) only those trips; curation rule 3 took two suggestions for one album only
/// when they shared 90 % of the larger one, so both stayed. Test gap: duplicates were looked for
/// by their photos alone, never by the name the user reads (`nearDuplicates`); this case was in
/// no test library (the simulated one's routine places share nearly all photos with their town).
extension ProposalCurationRuleTests {
    static let regensburgSpot = GeoCoordinate(latitude: 49.0134, longitude: 12.1016)
    /// A village 3 km away: within reach of the visits, a town of its own.
    static let villageSpot = GeoCoordinate(latitude: 49.0400, longitude: 12.1100)
    var townPlaces: [(GeoCoordinate, PlaceComponents)] {
        places + [(Self.regensburgSpot, place("DE", "Deutschland", "Bayern", "Regensburg")),
                  (Self.villageSpot, place("DE", "Deutschland", "Bayern", "Lappersdorf"))]
    }

    /// Two stays in a town and a day out there: the town's album holds all three, the album of
    /// the repeated stays only those (77 %), as on Fuchs' iPhone (86 %).
    @Test func aTownIsOneSuggestionNotTwoOfTheSameName() throws {
        let stays = [("2025-05-10", "2025-05-15"), ("2025-09-06", "2025-09-11")]
        var lib = everydayLibrary(away: stays)
        var town: [AssetID] = []
        for (from, to) in stays { town += trip(&lib, Self.regensburgSpot, from: from, to: to, perDay: 4) }
        town += trip(&lib, Self.regensburgSpot, from: "2026-03-08", to: "2026-03-08", perDay: 14)
        let a = analysis(lib, places: townPlaces)
        let engine = germanEngine { $0.places.includesCities = true }
        let suggestions = engine.suggestions(for: a)
        #expect(sameNames(suggestions).isEmpty, "\(sameNames(suggestions))")
        let named = suggestions.open.filter { $0.title == "Regensburg" }
        #expect(named.count == 1, "\(named.map { "\($0.title) \($0.folderPath) \($0.assetIDs.count)" })")
        // The town's album stays: it holds every photo taken there.
        let album = try #require(named.first)
        #expect(album.folderPath == ["Länder", "Deutschland"])
        #expect(album.assetIDs == Set(town))
        // The stays are still trips of their own, and the album of the stays stands aside for the
        // town's album: its photos count as sorted with it.
        #expect(suggestions.open.filter { $0.kind == .trip }.count == 3)
        #expect(suggestions.standIns.contains { $0.suggestion == album.id && $0.reason == .samePhotos })
        #expect(standInsBeyondTheirAlbum(suggestions).isEmpty, "\(standInsBeyondTheirAlbum(suggestions))")
        // Without towns the album of the stays is the town's album, as before.
        let plain = germanEngine().suggestions(for: a)
        #expect(plain.open.filter { $0.title == "Regensburg" }.map(\.folderPath) == [["Reisen"]])
    }

    /// Routine visits to a town that went on to a village nearby (30 % of the photos): the
    /// album of the visits shares too few photos with the town's album for rule 3, but it is the
    /// same place, so with towns as albums the town's album is the album of the visits too. Its
    /// stand-ins name only photos the town's album holds.
    @Test func theVisitsToATownGiveWayToItsAlbumAlsoWithPhotosNearby() throws {
        var lib = everydayLibrary()
        for day in ["2025-05-04", "2025-06-08", "2025-07-13", "2025-08-17"] {
            _ = trip(&lib, Self.regensburgSpot, from: day, to: day, perDay: 7)
            _ = lib.daily(from: day, to: day, at: Self.villageSpot, perDay: 3, hour: 14)
        }
        let a = analysis(lib, places: townPlaces)
        let plain = germanEngine().suggestions(for: a)
        let visits = try #require(plain.open.first { $0.title == "Regensburg" }, "\(plain.open.map(\.title))")
        #expect(visits.folderPath == ["Reisen"] && visits.assetIDs.count == 40)
        let suggestions = germanEngine { $0.places.includesCities = true }.suggestions(for: a)
        #expect(sameNames(suggestions).isEmpty, "\(sameNames(suggestions))")
        #expect(suggestions.open.filter { $0.title == "Regensburg" }.map(\.folderPath) == [["Länder", "Deutschland"]])
        #expect(standInsBeyondTheirAlbum(suggestions).isEmpty, "\(standInsBeyondTheirAlbum(suggestions))")
    }

    /// Two towns of one name are two places (their keys differ): both stay, told apart by their
    /// region, so neither the list nor the folder in Photos has the name twice.
    @Test func twoTownsOfOneNameAreToldApartByTheirRegion() {
        let hesse = GeoCoordinate(latitude: 50.8500, longitude: 9.1167)
        let saxony = GeoCoordinate(latitude: 51.0167, longitude: 14.2167)
        let stays = [("2025-04-05", "2025-04-08"), ("2025-06-07", "2025-06-10"), ("2025-08-02", "2025-08-05"), ("2025-10-04", "2025-10-07")]
        var lib = everydayLibrary(away: stays)
        _ = trip(&lib, hesse, from: stays[0].0, to: stays[0].1, perDay: 6)
        _ = trip(&lib, saxony, from: stays[1].0, to: stays[1].1, perDay: 6)
        _ = trip(&lib, hesse, from: stays[2].0, to: stays[2].1, perDay: 6)
        _ = trip(&lib, saxony, from: stays[3].0, to: stays[3].1, perDay: 6)
        let a = analysis(lib, places: places + [(hesse, place("DE", "Deutschland", "Hessen", "Neustadt")),
                                                (saxony, place("DE", "Deutschland", "Sachsen", "Neustadt"))])
        let suggestions = germanEngine { $0.places.includesCities = true }.suggestions(for: a)
        #expect(sameNames(suggestions).isEmpty, "\(sameNames(suggestions))")
        let towns = suggestions.open.filter { $0.kind == .placeCollection(.locality) && $0.folderPath.first == "Länder" }
        #expect(Set(towns.map(\.title)) == ["Neustadt (Hessen)", "Neustadt (Sachsen)"], "\(towns.map(\.title))")
    }
}

/// The names of one area are told apart where nothing else does (`ProposalEngine.distinctTitles`).
@Suite("One name per album")
struct DistinctTitleTests {
    func proposal(_ id: String, _ title: String, _ assets: [String], kind: ProposalKind = .frequentPlace) -> AlbumProposal {
        AlbumProposal(id: AlbumistID(id), kind: kind, title: title, folderPath: ["Häufige Orte"], assetIDs: Set(assets.map { AssetID($0) }),
                      reliability: .certain, reasons: [])
    }

    func at(_ district: String?, town: String = "München") -> PlaceComponents {
        PlaceComponents(isoCountryCode: "DE", country: "Deutschland", administrativeArea: "Bayern", locality: town, subLocality: district)
    }

    /// Two places the user is often at in one town: told apart by their quarter.
    @Test func placesInOneTownAreToldApartByTheirQuarter() {
        let places: [AssetID: PlaceComponents] = ["a1": at("Schwabing"), "a2": at("Schwabing"), "b1": at("Giesing"), "b2": at("Giesing")]
        let titles = ProposalEngine.distinctTitles([proposal("a", "München", ["a1", "a2"]), proposal("b", "München", ["b1", "b2"])]) { places[$0] }
            .map(\.title)
        #expect(titles == ["München (Schwabing)", "München (Giesing)"])
    }

    /// Nothing tells them apart: the larger keeps the name, the other is numbered, as unnamed
    /// places are ("Häufiger Ort in München 2"); a number already taken is skipped.
    @Test func otherwiseTheyAreNumbered() {
        let places: [AssetID: PlaceComponents] = ["a1": at(nil), "b1": at(nil), "b2": at(nil)]
        let list = [proposal("a", "München", ["a1"]), proposal("b", "München", ["b1", "b2"]), proposal("c", "München 2", ["c1"])]
        let titles = ProposalEngine.distinctTitles(list) { places[$0] }.map(\.title)
        #expect(titles == ["München 3", "München", "München 2"])
    }

    /// A suggestion the user chose before a change in "Dein Zuhause" keeps its name; a new one of
    /// the same name is numbered, a set-aside one too (`AnalysisPipeline`, `HeldSuggestions`).
    @Test func whatTheUserChoseBeforeKeepsItsName() {
        var suggestions = Suggestions(open: [proposal("new", "München", ["n1", "n2", "n3"]), proposal("held", "München", ["h1"])],
                                      dismissed: [proposal("aside", "München", ["s1"])])
        suggestions.distinguishTitles(keeping: [AlbumistID("held")]) { _ in nil }
        #expect(suggestions.open.map(\.title) == ["München 2", "München"])
        #expect(suggestions.dismissed.map(\.title) == ["München 3"])
        // A second pass changes nothing.
        let again = suggestions
        suggestions.distinguishTitles(keeping: [AlbumistID("held")]) { _ in nil }
        #expect(suggestions.open == again.open && suggestions.dismissed == again.dismissed)
    }

    /// Other areas, other names, and the ids: untouched.
    @Test func onlyTheSameNameInOneAreaChanges() {
        let list = [proposal("a", "Hunde", ["a1"], kind: .imageCategory("animal.dog")), proposal("b", "Hunde", ["b1"], kind: .documentCategory("dogs")),
                    proposal("c", "Rom", ["c1"])]
        let result = ProposalEngine.distinctTitles(list) { _ in nil }
        #expect(result == list)
    }
}

/// The property over the realistic library, with and without towns, in both languages.
extension SimulatedLibraryProposalTests {
    @Test func neverTwoSuggestionsOfOneNameInOneArea() {
        for configure in [{ (_: inout OrganizationSettings) in }, { $0.places.includesCities = true }, { $0.titleLanguage = .english },
                          { $0.places.levels = PlaceSettings.Preset.withPlaceGroups.levels }] {
            let suggestions = germanEngine(configure).suggestions(for: Self.analysis)
            #expect(sameNames(suggestions).isEmpty, "\(sameNames(suggestions))")
            #expect(standInsBeyondTheirAlbum(suggestions).isEmpty, "\(standInsBeyondTheirAlbum(suggestions))")
        }
    }
}
