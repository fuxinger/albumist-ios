import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// One photo per trip on every screen (design review 22.12.2026, point 1; A144, D-13): the start page's big trip and the
/// trip's own page put the user's favourites first, the lists and the shelf did not, and the map chose by itself, so Iceland
/// had three pictures.
@Suite("A suggestion has one cover on every screen")
struct SuggestionCoversTests {
    /// `count` photos an hour apart, p0 the oldest; `edit` changes one by its number.
    static func facts(_ count: Int, edit: (Int, inout AssetFacts) -> Void = { _, _ in }) -> [AssetFacts] {
        (0..<count).map { index in
            var fact = AssetFacts(asset: AssetSnapshot(id: AssetID("p\(index)"), creationDate: Date(timeIntervalSince1970: Double(index) * 3_600)),
                                  tripID: AlbumistID("trip"), contentKnown: true)
            fact.aestheticsScore = 0.4
            edit(index, &fact)
            return fact
        }
    }

    static func covers(_ facts: [AssetFacts]) -> SuggestionCovers {
        SuggestionCovers(dates: Dictionary(uniqueKeysWithValues: facts.compactMap { fact in fact.asset.creationDate.map { (fact.id, $0) } }),
                         ranks: PreviewRank.ranks(of: facts), facts: FactsByID(facts))
    }

    static func trip(_ facts: [AssetFacts], cover: AssetID?) -> AlbumProposal {
        AlbumProposal(id: AlbumistID("trip"), kind: .trip, title: "Island", assetIDs: Set(facts.map(\.id)), coverAssetID: cover)
    }

    /// Its own cover leads; a dark one gives way, first to a favourite wherever it is asked, then to the newest.
    @Test func aDarkCoverGivesWayToAFavourite() {
        let dark = Self.facts(6) { index, fact in
            if index == 2 { fact.aestheticsScore = -0.5 }
            if index == 1 { fact.asset.isFavorite = true }
        }
        let trip = Self.trip(dark, cover: "p2")
        #expect(Self.covers(dark).candidates(of: trip) == ["p1", "p5", "p4", "p3"])
        #expect(Self.covers(dark).candidates(of: trip, removed: ["p1"]) == ["p5", "p4", "p3", "p0"])
        let bright = Self.facts(6) { index, fact in if index == 1 { fact.asset.isFavorite = true } }
        #expect(Self.covers(bright).candidates(of: Self.trip(bright, cover: "p2")).first == "p2")
    }

    /// The map asks for all suggestions at once and gets for each what its card shows first, with the photos the user took
    /// out left out, and nothing for one without a photo to show.
    @Test func theMapGetsTheCardsPhotos() {
        let facts = Self.facts(6) { index, fact in
            if index == 5 { fact.asset.subtypes = [.screenshot] }
        }
        let covers = Self.covers(facts)
        let trip = Self.trip(facts, cover: "p0")
        let screenshot = AlbumProposal(id: AlbumistID("screenshot"), kind: .trip, title: "", assetIDs: ["p5"], coverAssetID: "p5")
        let first = covers.first(of: [trip, screenshot], removed: [trip.id: ["p0"]])
        #expect(first == [trip.id: covers.candidates(of: trip, removed: ["p0"])[0]])
        #expect(first[trip.id] != "p0")
    }

    /// The library's favourites once, for every suggestion.
    @Test func theFactsKnowTheFavourites() {
        let facts = Self.facts(4) { index, fact in fact.asset.isFavorite = index % 2 == 0 }
        #expect(FactsByID(facts).favorites == ["p0", "p2"])
        #expect(FactsByID().favorites.isEmpty)
    }

    /// No screen has a rule of its own: every cover of a suggestion comes from the model's one function, which takes nothing
    /// that could differ between screens, and the map's pins and rows from the same rule. Only the tab "Alben" asks the
    /// picker itself: an album shows its newest photo, as in Photos.
    @Test func everyScreenAsksTheSameRule() throws {
        let model = AppSource.code(try AppSource.read("App/Albumist/Model/AppModel+ProposalCard.swift"), keepStrings: true)
        #expect(model.contains("func proposalCoverIDs(for proposal: AlbumProposal) -> [AssetID] {"))
        #expect(model.contains("covers.first(of: proposals, removed: removed)"))
        for path in AppSource.swiftFiles(under: "App/Albumist") where !path.hasSuffix("/AlbumTiles.swift") {
            let code = AppSource.code(try AppSource.read(path), keepStrings: true)
            #expect(!code.contains("PreviewPicker.coverCandidates("), "\(path) has a rule of its own")
        }
        let map = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapData.swift"), keepStrings: true)
        #expect(map.contains("covers = await model.proposalCovers()") && map.contains("made?.summary.showing(covers)"), "\(map)")
        let sheet = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift"), keepStrings: true)
        #expect(sheet.contains("if let cover = data.cover(trip) {"))
    }
}
