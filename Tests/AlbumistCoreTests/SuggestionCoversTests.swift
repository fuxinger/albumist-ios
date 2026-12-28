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

    /// A trip shows its most beautiful photo, a favourite before it, not the one drawn by lot (E30-132, Z257).
    @Test func aTripShowsItsMostBeautifulPhoto() {
        let facts = Self.facts(6) { index, fact in
            if index == 2 { fact.aestheticsScore = -0.5 }
            if index == 4 { fact.aestheticsScore = 0.9 }
        }
        let trip = Self.trip(facts, cover: "p1")
        #expect(Self.covers(facts).candidates(of: trip) == ["p4", "p0", "p1", "p5"])
        #expect(Self.covers(facts).candidates(of: trip, removed: ["p4"]) == ["p0", "p1", "p3", "p5"])
        var loved = facts
        loved[2].asset.isFavorite = true
        #expect(Self.covers(loved).candidates(of: trip).first == "p2")
        // Before the image analysis every trip has one drawn by lot.
        let before = Self.facts(6) { _, fact in (fact.contentKnown, fact.aestheticsScore) = (false, nil) }
        #expect(Self.covers(before).candidates(of: trip) == ["p1", "p5", "p4", "p3"])
    }

    /// The country of one trip holds the same photos: another of its best, as on 15.11.2026 on Fuchs' iPhone, where many
    /// suggestions showed the same picture.
    @Test func aCountryDoesNotShowThePictureOfItsTrip() {
        let facts = Self.facts(30) { index, fact in fact.aestheticsScore = Double(index % 10) / 10 }
        let covers = Self.covers(facts), trip = Self.trip(facts, cover: nil)
        for name in ["it", "tuscany", "siena", "2026"] {
            let place = AlbumProposal(id: AlbumistID(name), kind: .placeCollection(.country), title: name, assetIDs: trip.assetIDs)
            #expect(covers.candidates(of: place).first != covers.candidates(of: trip).first)
            #expect(covers.candidates(of: place) == covers.candidates(of: place))
        }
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
        let all = covers.candidates(of: [trip, screenshot], removed: [trip.id: ["p0"]])
        #expect(all == [trip.id: covers.candidates(of: trip, removed: ["p0"]), screenshot.id: []])
        #expect(all[trip.id]?.isEmpty == false && all[trip.id]?.contains("p0") == false)
    }

    /// With "iPhone-Speicher optimieren" the big cover may show its second or third candidate: the pin and the rows, with
    /// room for one photo, show the same one (second review of 22.12.2026, M2). The widest cover decides.
    @Test func thePinShowsWhatTheBigCoverShows() {
        var choices = CoverChoices()
        let three: [AssetID] = ["p0", "p1", "p2"]
        #expect(choices.shown(of: three) == "p0" && choices.shown(of: []) == nil)
        choices.note("p2", of: three, width: 1_200)
        #expect(choices.shown(of: three) == "p2" && choices.shown(of: ["p1", "p2"]) == "p1")
        // Sharp on a small card: the big one still shows the other photo.
        choices.note("p0", of: three, width: 300)
        #expect(choices.shown(of: three) == "p2")
        // The original came from iCloud meanwhile: the first one is sharp at full width.
        choices.note("p0", of: three, width: 1_200)
        #expect(choices.shown(of: three) == "p0")
        choices.note("p9", of: ["p0", "p1"], width: 1_200)
        choices.note("p1", of: [], width: 1_200)
        #expect(choices.shown(of: three) == "p0")
    }

    /// Z519: the big cover showed the third photo. Then the text step read it as a bank statement, or the user took it out: it is
    /// no candidate any more, and the pin and the rows must not show it either.
    @Test func whatIsNoCandidateAnyMoreIsNotShown() {
        let trip = Self.trip(Self.facts(6), cover: "p0")
        let before = Self.covers(Self.facts(6)).candidates(of: trip)
        let shown = before[2]
        var choices = CoverChoices()
        choices.note(shown, of: before, width: 1_200)
        #expect(choices.shown(of: before) == shown)
        let sensitive = Self.covers(Self.facts(6) { _, fact in
            guard fact.id == shown else { return }
            fact.document = DocumentInfo(type: .letter, typeReliability: .likely, keywords: [], sensitivity: .financial)
        }).candidates(of: trip)
        let takenOut = Self.covers(Self.facts(6)).candidates(of: trip, removed: [shown])
        for now in [sensitive, takenOut] {
            #expect(now.first == before.first && !now.contains(shown))
            #expect(choices.shown(of: now) == now.first)
        }
    }

    /// Every screen asks with the candidates of now. The start page's tile, newer than the fix, still asked with the first one alone, and
    /// only a Mac saw it (Z519, run 51640232689).
    @Test func everyScreenAsksWithTheCandidatesOfNow() throws {
        var asked = 0
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            let source = AppSource.code(try AppSource.read(path)), shown = source.ranges(of: "choices.shown(").count
            #expect(source.ranges(of: "choices.shown(of:").count == shown, "\(path)")
            // The self-test of Fuchs' own builds asks for each of the three what it shows.
            if !path.contains("/OwnerCheck/") { asked += shown }
        }
        #expect(asked == 5, "the trip's row, the map, the start page's tile, the passport's trips and the globe (Z653)")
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
        #expect(model.contains("covers.candidates(of: trips, removed: removed)"))
        // Where there is room for one photo it is the one the big cover shows (`CoverChoices`).
        #expect(model.contains("return candidates.compactMapValues(CoverLoader.choices.shown(of:))"))
        #expect(model.contains("CoverLoader.choices.shown(of: proposalCoverIDs(for: proposal)) ?? coverID(for: proposal)"))
        let loader = AppSource.code(try AppSource.read("App/Albumist/DesignSystem/CoverLoader.swift"), keepStrings: true)
        #expect(loader.contains("choices.note(id, of: request.ids, width: request.pixels.width)"))
        for path in AppSource.swiftFiles(under: "App/Albumist") where !path.hasSuffix("/AlbumTiles.swift") {
            let code = AppSource.code(try AppSource.read(path), keepStrings: true)
            #expect(!code.contains("PreviewPicker.coverCandidates("), "\(path) has a rule of its own")
        }
        let map = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapData.swift"), keepStrings: true)
        #expect(map.contains("covers = await model.proposalCovers()") && map.contains("made?.work.summary.showing(covers)"), "\(map)")
        let sheet = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift"), keepStrings: true)
        #expect(sheet.contains("if let cover = data.cover(trip) {"))
    }
}
