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

    /// Two stays in a town, a day out there and a few photos of no trip: the town's album holds them all (without the last
    /// ones it would be its trips, and none, E30-116), the album of the repeated stays only those (73 %), as on Fuchs'
    /// iPhone (86 %).
    @Test func aTownIsOneSuggestionNotTwoOfTheSameName() throws {
        let stays = [("2025-05-10", "2025-05-15"), ("2025-09-06", "2025-09-11")]
        var lib = everydayLibrary(away: stays)
        var town: [AssetID] = []
        for (from, to) in stays { town += trip(&lib, Self.regensburgSpot, from: from, to: to, perDay: 4) }
        town += trip(&lib, Self.regensburgSpot, from: "2026-03-08", to: "2026-03-08", perDay: 14)
        town += passingBy(&lib, Self.regensburgSpot, on: "2026-06-10")
        let a = analysis(lib, places: townPlaces)
        let engine = germanEngine()
        let suggestions = engine.suggestions(for: a)
        #expect(sameNames(suggestions).isEmpty, "\(sameNames(suggestions))")
        let named = suggestions.open.filter { $0.title == "Regensburg" }
        #expect(named.count == 1, "\(named.map { "\($0.title) \($0.folderPath) \($0.assetIDs.count)" })")
        // The town's album stays: it holds every photo taken there.
        let album = try #require(named.first)
        #expect(album.folderPath == ["Reisen", "Deutschland"])
        #expect(album.assetIDs == Set(town))
        // The stays are still trips of their own, and the album of the stays stands aside for the
        // town's album: its photos count as sorted with it.
        #expect(suggestions.open.filter { $0.kind == .trip }.count == 3)
        #expect(suggestions.standIns.contains { $0.suggestion == album.id && $0.reason == .samePhotos })
        #expect(standInsBeyondTheirAlbum(suggestions).isEmpty, "\(standInsBeyondTheirAlbum(suggestions))")
        // Without towns the album of the stays would be the town's album: kept back, its trips hold all its photos (E30-116).
        let plain = germanEngine { $0.places.includesCities = false }.suggestions(for: a)
        #expect(!plain.open.contains { $0.title == "Regensburg" })
        #expect(plain.withheld.filter { $0.title == "Regensburg" }.map(\.folderPath) == [["Reisen", "Deutschland"]])
    }

    /// Routine visits to a town that went on to a village nearby (30 % of the photos): the
    /// album of the visits shares too few photos with the town's album for rule 3, but it is the
    /// same place, so with towns as albums the town's album is the album of the visits too, and
    /// holds all 40 photos (Z330: only its own 28; the 12 from the village were in no suggestion).
    @Test func theVisitsToATownGiveWayToItsAlbumAlsoWithPhotosNearby() throws {
        var lib = everydayLibrary()
        for day in ["2025-05-04", "2025-06-08", "2025-07-13", "2025-08-17"] {
            _ = trip(&lib, Self.regensburgSpot, from: day, to: day, perDay: 7)
            _ = lib.daily(from: day, to: day, at: Self.villageSpot, perDay: 3, hour: 14)
        }
        let a = analysis(lib, places: townPlaces)
        let plain = germanEngine { $0.places.includesCities = false }.suggestions(for: a)
        let visits = try #require(plain.open.first { $0.title == "Regensburg" }, "\(plain.open.map(\.title))")
        #expect(visits.folderPath == ["Reisen", "Deutschland"] && visits.assetIDs.count == 40)
        let suggestions = germanEngine().suggestions(for: a)
        #expect(sameNames(suggestions).isEmpty, "\(sameNames(suggestions))")
        #expect(suggestions.open.filter { $0.title == "Regensburg" }.map(\.folderPath) == [["Reisen", "Deutschland"]])
        let album = try #require(suggestions.open.first { $0.title == "Regensburg" })
        #expect(album.kind == .placeCollection(.locality) && album.assetIDs == visits.assetIDs)
        #expect(album.reasons == [.photosInPlace(count: 40, place: "Regensburg")])
        #expect(standInsBeyondTheirAlbum(suggestions).isEmpty, "\(standInsBeyondTheirAlbum(suggestions))")
    }

    /// Two trips to a city and one elsewhere in its region of the same name, and a few photos of
    /// no trip in the cities (E30-116), with countries,
    /// regions and cities as albums: the region's album and the city's are told apart by their
    /// level, as the albums in Photos are then named (second check of A101, M-1: the city was
    /// "Salzburg 2"). A city that is its whole region (Wien) stays one album of its name (rule 3).
    @Test func aRegionAndItsCapitalAreToldApartByTheirLevel() {
        let city = GeoCoordinate(latitude: 47.8095, longitude: 13.0550)
        let valley = GeoCoordinate(latitude: 47.3910, longitude: 12.6370)
        let vienna = GeoCoordinate(latitude: 48.2082, longitude: 16.3738)
        let stays = [("2025-03-08", "2025-03-11"), ("2025-05-10", "2025-05-14"), ("2025-08-02", "2025-08-06"),
                     ("2025-09-06", "2025-09-09"), ("2025-10-04", "2025-10-08")]
        var lib = everydayLibrary(away: stays)
        for (spot, stay) in zip([city, city, valley, vienna, vienna], stays) { _ = trip(&lib, spot, from: stay.0, to: stay.1, perDay: 8) }
        _ = passingBy(&lib, city, on: "2026-06-10") + passingBy(&lib, vienna, on: "2026-07-10")
        let a = analysis(lib, places: places + [(city, place("AT", "Österreich", "Salzburg", "Salzburg")),
                                                (valley, place("AT", "Österreich", "Salzburg", "Saalbach-Hinterglemm")),
                                                (vienna, place("AT", "Österreich", "Wien", "Wien"))])
        let suggestions = germanEngine { $0.places.apply(.countriesRegionsCities) }.suggestions(for: a)
        #expect(sameNames(suggestions).isEmpty, "\(sameNames(suggestions))")
        let places = suggestions.open.filter { $0.kind.area == .places && !$0.isMadeOfTrips(legacyTripFolder: "Reisen") }
        #expect(places.filter { $0.title.hasPrefix("Salzburg") }.map(\.title).sorted() == ["Salzburg (Region)", "Salzburg (Stadt)"],
                "\(places.map { "\($0.title) \($0.kind) \($0.assetIDs.count)" })")
        #expect(places.filter { $0.title.hasPrefix("Wien") }.map(\.title) == ["Wien"], "\(places.map(\.title))")
    }

    /// The album of the trips to a city (in "Reisen") beside its region's album of the same name:
    /// different places, so rule 3 weighs their photos alone. Most of the visits (280 of 300) are
    /// in the region's album, a small part of its 1,000: measured at the less telling one, the
    /// visits give way and one "Salzburg" stays (second check of A101, M-3: measured at the
    /// larger one, both stayed, and no test noticed). Under another name both stay, as before.
    @Test func theSmallerOfOneNameGivesWayWhenMostOfItIsInTheOther() {
        let shared = (0..<280).map { AssetID("s\($0)") }
        let region = AlbumProposal(id: AlbumistID("region"), kind: .placeCollection(.administrativeArea), title: "Salzburg",
                                   folderPath: ["Länder", "Österreich"], assetIDs: Set(shared + (0..<720).map { AssetID("r\($0)") }),
                                   placeKeys: [PlaceKey(level: .administrativeArea, path: "at/salzburg")])
        let visits = AlbumProposal(id: AlbumistID("visits"), kind: .placeCollection(.locality), title: "Salzburg",
                                   folderPath: ["Reisen"], assetIDs: Set(shared + (0..<20).map { AssetID("v\($0)") }),
                                   placeKeys: [PlaceKey(level: .locality, path: "at/salzburg/salzburg")])
        var standIns: [StandIn] = [], insideTrips: [AlbumProposal] = []
        let kept = germanEngine().curated([visits, region], home: HomeContext(), standIns: &standIns, insideTrips: &insideTrips)
        #expect(kept.map(\.id) == [region.id])
        #expect(standIns.contains { $0.dropped == visits.id && $0.suggestion == region.id && $0.reason == .samePhotos })
        var renamed = visits
        renamed.title = "Salzburg-Stadt"
        var none: [StandIn] = []
        let both = germanEngine().curated([renamed, region], home: HomeContext(), standIns: &none, insideTrips: &insideTrips)
        #expect(Set(both.map(\.id)) == [region.id, visits.id])
        #expect(none.isEmpty)
    }

    /// Two towns of one name are two places (their keys differ): both stay, told apart by their
    /// region, so neither the list nor the folder in Photos has the name twice. Each was seen on
    /// two trips and with a few photos of no trip (E30-116).
    @Test func twoTownsOfOneNameAreToldApartByTheirRegion() {
        let hesse = GeoCoordinate(latitude: 50.8500, longitude: 9.1167)
        let saxony = GeoCoordinate(latitude: 51.0167, longitude: 14.2167)
        let stays = [("2025-04-05", "2025-04-08"), ("2025-06-07", "2025-06-10"), ("2025-08-02", "2025-08-05"), ("2025-10-04", "2025-10-07")]
        var lib = everydayLibrary(away: stays)
        _ = trip(&lib, hesse, from: stays[0].0, to: stays[0].1, perDay: 6)
        _ = trip(&lib, saxony, from: stays[1].0, to: stays[1].1, perDay: 6)
        _ = trip(&lib, hesse, from: stays[2].0, to: stays[2].1, perDay: 6)
        _ = trip(&lib, saxony, from: stays[3].0, to: stays[3].1, perDay: 6)
        _ = passingBy(&lib, hesse, on: "2026-06-10") + passingBy(&lib, saxony, on: "2026-07-10")
        let a = analysis(lib, places: places + [(hesse, place("DE", "Deutschland", "Hessen", "Neustadt")),
                                                (saxony, place("DE", "Deutschland", "Sachsen", "Neustadt"))])
        let suggestions = germanEngine().suggestions(for: a)
        #expect(sameNames(suggestions).isEmpty, "\(sameNames(suggestions))")
        let towns = suggestions.open.filter { $0.kind == .placeCollection(.locality) && $0.folderPath == ["Reisen", "Deutschland"] }
        #expect(Set(towns.map(\.title)) == ["Neustadt (Hessen)", "Neustadt (Sachsen)"], "\(towns.map(\.title))")
    }
}

/// The names of one area are told apart where nothing else does (`ProposalEngine.distinctTitles`).
@Suite("One name per album")
struct DistinctTitleTests {
    static let german = Labels(.german)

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
        let list = [proposal("a", "München", ["a1", "a2"]), proposal("b", "München", ["b1", "b2"])]
        let titles = ProposalEngine.distinctTitles(list, labels: Self.german) { places[$0] }.map(\.title)
        #expect(titles == ["München (Schwabing)", "München (Giesing)"])
    }

    /// Nothing tells them apart: the larger keeps the name, the other is numbered, as unnamed
    /// places are ("Häufiger Ort in München 2"); a number already taken is skipped.
    @Test func otherwiseTheyAreNumbered() {
        let places: [AssetID: PlaceComponents] = ["a1": at(nil), "b1": at(nil), "b2": at(nil)]
        let list = [proposal("a", "München", ["a1"]), proposal("b", "München", ["b1", "b2"]), proposal("c", "München 2", ["c1"])]
        let titles = ProposalEngine.distinctTitles(list, labels: Self.german) { places[$0] }.map(\.title)
        #expect(titles == ["München 3", "München", "München 2"])
    }

    /// A suggestion the user chose before a change in "Dein Zuhause" keeps its name; a new one of
    /// the same name is numbered, a set-aside one too (`AnalysisPipeline`, `HeldSuggestions`).
    @Test func whatTheUserChoseBeforeKeepsItsName() {
        var suggestions = Suggestions(open: [proposal("new", "München", ["n1", "n2", "n3"]), proposal("held", "München", ["h1"])],
                                      dismissed: [proposal("aside", "München", ["s1"])])
        suggestions.distinguishTitles(keeping: [AlbumistID("held")], labels: Self.german) { _ in nil }
        #expect(suggestions.open.map(\.title) == ["München 2", "München"])
        #expect(suggestions.dismissed.map(\.title) == ["München 3"])
        // A second pass changes nothing.
        let again = suggestions
        suggestions.distinguishTitles(keeping: [AlbumistID("held")], labels: Self.german) { _ in nil }
        #expect(suggestions.open == again.open && suggestions.dismissed == again.dismissed)
    }

    /// A region and its capital of one name, or a country and its capital: told apart by their
    /// level, in the language of the titles (second check of A101, M-1: the city was "Salzburg
    /// 2", also as its album's name in Photos). What the user chose keeps its name; two cities
    /// of one name are no different levels and go on as before.
    @Test func aRegionAndItsCapitalAreToldApartByTheirLevel() {
        let region = proposal("region", "Salzburg", ["r1", "r2", "c1"], kind: .placeCollection(.administrativeArea))
        let city = proposal("city", "Salzburg", ["c1"], kind: .placeCollection(.locality))
        #expect(ProposalEngine.distinctTitles([region, city], labels: Self.german) { _ in nil }.map(\.title)
                == ["Salzburg (Region)", "Salzburg (Stadt)"])
        #expect(ProposalEngine.distinctTitles([region, city], labels: Labels(.english)) { _ in nil }.map(\.title)
                == ["Salzburg (Region)", "Salzburg (City)"])
        let country = proposal("country", "Luxemburg", ["l1", "l2"], kind: .placeCollection(.country))
        let capital = proposal("capital", "Luxemburg", ["l1"], kind: .placeCollection(.locality))
        #expect(ProposalEngine.distinctTitles([country, capital], labels: Self.german) { _ in nil }.map(\.title)
                == ["Luxemburg (Land)", "Luxemburg (Stadt)"])
        var suggestions = Suggestions(open: [region, city], dismissed: [])
        suggestions.distinguishTitles(keeping: [region.id], labels: Self.german) { _ in nil }
        #expect(suggestions.open.map(\.title) == ["Salzburg", "Salzburg (Stadt)"])
        let other = proposal("other", "Salzburg", ["o1"], kind: .placeCollection(.locality))
        #expect(ProposalEngine.distinctTitles([city, other], labels: Self.german) { _ in nil }.map(\.title) == ["Salzburg", "Salzburg 2"])
        // A second pass changes nothing.
        let once = ProposalEngine.distinctTitles([region, city], labels: Self.german) { _ in nil }
        #expect(ProposalEngine.distinctTitles(once, labels: Self.german) { _ in nil } == once)
    }

    /// The analysis tells the names apart once what the user chose before is back in the set
    /// (held after a change in "Dein Zuhause", decided in an early set), and those keep their
    /// names (second check of A101, M-3: the keeping was tested here only, not its wiring).
    @Test func theAnalysisKeepsTheNamesOfWhatTheUserChose() throws {
        let code = AppSource.code(try AppSource.read("Sources/AlbumistEngine/AnalysisPipeline.swift")).filter { !$0.isWhitespace }
        let held = try #require(code.range(of: "held=HeldSuggestions.apply(held,"), "no held suggestions")
        let early = try #require(code.range(of: "keptEarly=goingOn.decidedEarly("), "no early suggestions kept")
        let distinct = try #require(code.range(of: "suggestions.distinguishTitles(keeping:Set(held.map(\\.id)).union(keptEarly),"
                                                + "labels:Labels(settings.titleLanguage),"), "names not told apart with what the user chose")
        #expect(held.upperBound < distinct.lowerBound && early.upperBound < distinct.lowerBound, "told apart before they are back")
        #expect(code.components(separatedBy: "distinguishTitles(").count == 2, "told apart twice")
    }

    /// Other areas, other names, and the ids: untouched.
    @Test func onlyTheSameNameInOneAreaChanges() {
        let list = [proposal("a", "Hunde", ["a1"], kind: .imageCategory("animal.dog")), proposal("b", "Hunde", ["b1"], kind: .documentCategory("dogs")),
                    proposal("c", "Rom", ["c1"])]
        let result = ProposalEngine.distinctTitles(list, labels: Self.german) { _ in nil }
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
