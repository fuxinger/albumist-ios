import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore

/// Which texts keep a photo off the big tile and the covers (Z596, E30-41, E30-177): the 80 made-up texts of `kampagnen/linux/kacheln` in the
/// research repository, in seven languages, written without the app's code (E30-51). `Fixtures/TileTexts/kacheln-v1.json`, one a line.
/// Each stands on a photo the image analysis takes for an ordinary one: only its text says what it shows.
@Suite("Texts that keep a photo off the big tile, against the research's values")
struct TileTextReferenceTests {
    struct Case: Decodable, Sendable, CustomTestStringConvertible {
        var id: String, sprache: String, ocr: String, art: String, soll: String
        var testDescription: String { "\(id) \(art) \(sprache)" }
    }

    static let cases: [Case] = {
        guard let folder = Bundle.module.url(forResource: "Fixtures", withExtension: nil),
              let data = try? Data(contentsOf: folder.appending(path: "TileTexts/kacheln-v1.json")) else { return [] }
        return (try? JSONDecoder().decode([Case].self, from: data)) ?? []
    }()

    @Test func allTextsAreHere() { #expect(Self.cases.count == 80) }

    private static func rank(_ raw: String) -> PreviewRank {
        let asset = AssetSnapshot(id: "x", creationDate: Date(timeIntervalSince1970: 1_750_000_000))
        var read = TextAnalysis(text: raw, source: .original)
        read.text = TextMinimizer.storable(raw)
        let result = TextResult(text: read, document: DocumentAnalyzer().analyze(text: raw))
        return PreviewRank(FactsAssembler.assemble(assets: [asset], places: [:], contents: ["x": ContentAnalysis(isUtility: false)], texts: ["x": result],
                                                   trips: [], frequentPlaces: [], groups: [], inventory: CollectionInventory([]))[0])
    }

    @Test(arguments: cases) func theTextDecides(_ item: Case) {
        let rank = Self.rank(item.ocr)
        if item.soll == "verbergen" {
            #expect(rank >= .document, "\(item.id) \(item.art) \(item.sprache): \(rank)")
        } else if item.art == "Speisekarte" || item.art == "Preise" {
            // The text alone hides none of them. Where it says that it is a menu or a list of prices, the picture still is no cover, as before.
            #expect(rank < .sensitive, "\(item.id) \(item.art) \(item.sprache): \(rank)")
        } else {
            #expect(rank == .photo, "\(item.id) \(item.art) \(item.sprache): \(rank)")
        }
    }
}
