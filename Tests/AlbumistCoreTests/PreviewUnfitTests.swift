import Foundation
import Testing
@testable import AlbumistCore

/// E30-117 (Fuchs 22. and 23.12.2026): blurred photos and mistakes are never a cover while there is anything else. The limit was
/// measured on 300 trips (A180): below −0.5 of Vision's aesthetics score.
@Suite("Preview photos: blurred photos and mistakes")
struct PreviewUnfitTests {
    static func photo(_ id: AssetID, day: Int = 0, score: Double?, favorite: Bool = false, known: Bool = true, screenshot: Bool = false) -> AssetFacts {
        var facts = AssetFacts(asset: AssetSnapshot(id: id, subtypes: screenshot ? [.screenshot] : [],
                                                    creationDate: Date(timeIntervalSince1970: 1_750_000_000 + Double(day) * 86_400),
                                                    isFavorite: favorite),
                               contentKnown: known)
        facts.aestheticsScore = score
        // A screenshot whose text explains it as a harmless one.
        if screenshot { facts.recognizedText = "Bestellung versandt" }
        return facts
    }

    static let ranks: [AssetID: PreviewRank] = ["blurred": .unfit, "black": .unfit, "new": .unknown, "shot": .document, "card": .sensitive]

    @Test("−0.51 is unfit, −0.5 and −0.49 are not; a favourite and a photo without a score never")
    func limit() {
        #expect(PreviewRank(Self.photo("p", score: -0.51)) == .unfit)
        #expect(PreviewRank(Self.photo("p", score: -0.5)) == .photo)
        #expect(PreviewRank(Self.photo("p", score: -0.49)) == .photo)
        #expect(PreviewRank(Self.photo("p", score: -1, favorite: true)) == .photo)
        #expect(PreviewRank(Self.photo("p", score: nil)) == .photo)
        #expect(PreviewRank(Self.photo("p", score: nil, known: false)) == .unknown)
        #expect(PreviewRank.unfitBelow < PreviewPicker.poorScore)
    }

    @Test("A document stays a document however Vision rates it, and a sensitive one stays hidden")
    func documentsFirst() {
        #expect(PreviewRank(Self.photo("shot", score: -0.9, screenshot: true)) == .document)
        var card = Self.photo("card", score: -0.9)
        card.document = DocumentInfo(type: .letter, typeReliability: .likely, keywords: [], sensitivity: .financial)
        #expect(PreviewRank(card) == .sensitive)
    }

    @Test("A cover is an unfit photo only when there is nothing else")
    func covers() {
        let id = AlbumistID.stable("test", "unfit")
        func cover(_ ids: Set<AssetID>, preferred: AssetID?) -> AssetID? {
            PreviewPicker.cover(ids, preferred: preferred, proposal: id, ranks: Self.ranks)
        }
        // The suggestion's own choice is the blurred one: another photo takes its place, also one not looked at yet.
        #expect(cover(["blurred", "good"], preferred: "blurred") == "good")
        #expect(cover(["blurred", "new"], preferred: "blurred") == "new")
        #expect(cover(["blurred", "card"], preferred: "card") == "blurred")
        #expect(cover(["blurred", "black"], preferred: "black") == "black")
        // An album's cover: the newest photo that suits, not the blurred one taken after it.
        let dates = Dictionary(uniqueKeysWithValues: ["good", "new", "blurred"].enumerated().map {
            (AssetID($0.element), Date(timeIntervalSince1970: Double($0.offset) * 60))
        })
        #expect(PreviewPicker.newest(["good", "blurred"], dates: dates, ranks: Self.ranks) == "good")
        #expect(PreviewPicker.newest(["blurred"], dates: dates, ranks: Self.ranks) == "blurred")
    }

    @Test("A cover's candidates hold no unfit photo next to others, not even last; alone they are there, best first")
    func candidates() {
        func candidates(_ ids: Set<AssetID>, cover: AssetID? = nil) -> [AssetID] {
            PreviewPicker.coverCandidates(ids, cover: cover, dates: [:], ranks: Self.ranks, count: 5)
        }
        #expect(candidates(["good", "blurred", "black"]) == ["good"])
        #expect(candidates(["good", "blurred"], cover: "blurred") == ["good"])
        #expect(candidates(["new", "blurred"]) == ["new"])
        #expect(Set(candidates(["blurred", "black", "shot", "card"])) == ["blurred", "black"])
        #expect(candidates(["shot", "card"]).isEmpty)
    }

    @Test("A preview of eight takes unfit photos only for tiles left, before screenshots, and counts stay")
    func tiles() {
        let good = (0..<8).map { Self.photo(AssetID("g\($0)"), day: $0, score: 0.2) }
        let blurred = (0..<3).map { Self.photo(AssetID("b\($0)"), day: 10 + $0, score: -0.8) }
        let shots = (0..<8).map { Self.photo(AssetID("s\($0)"), day: 20 + $0, score: nil, screenshot: true) }
        func tiles(_ facts: [AssetFacts]) -> [String] {
            let dates = Dictionary(uniqueKeysWithValues: facts.map { ($0.id, $0.asset.creationDate ?? .distantPast) })
            return PreviewPicker.pick(Set(facts.map(\.id)), dates: dates, cover: nil, count: 8, ranks: PreviewRank.ranks(of: facts)).map(\.rawValue)
        }
        #expect(tiles(good + blurred + shots).allSatisfy { $0.hasPrefix("g") })
        let mixed = tiles(Array(good.prefix(4)) + blurred + shots)
        #expect(mixed.count == 8 && mixed.count { $0.hasPrefix("g") } == 4 && mixed.count { $0.hasPrefix("b") } == 3)
        #expect(PreviewPicker.firstSuited((blurred + good).map(\.id), count: 1, ranks: PreviewRank.ranks(of: blurred + good)) == ["g0"])
    }
}
