import Foundation
import Testing
@testable import AlbumistCore

/// The label names Albumist asks for, against all that Vision knows (macOS 27, `Fixtures/AlbumRule/vision-labels.txt`; BEFUNDE Z429). A
/// name Vision does not know never comes: nothing breaks, and nothing is ever found by it.
@Suite("Vision knows the labels Albumist goes by")
struct KnownLabelTests {
    let known: Set<String>

    init() throws {
        let names = try #require(String(bytes: AlbumRuleReference.file("vision-labels.txt"), encoding: .utf8))
        known = Set(names.split(separator: "\n").map(String.init))
        #expect(known.count == 1_303)
    }

    @Test("Every label of the categories, of the documents and of the learned rule")
    func everyLabelIsKnown() {
        let categories = Set(ImageTaxonomy.all.flatMap(\.visionIdentifiers))
        #expect(categories.subtracting(known).sorted() == [])
        #expect(ContentAnalysis.documentLabels.subtracting(known).sorted() == [])
        #expect(Self.namesOfTheTable.subtracting(known).sorted() == [])
        #expect(Self.namesOfTheTable.count > 200)
    }

    /// 55 labels the words of the search ask for do not exist. The list may only get shorter: take a name out here once the
    /// lexicon does not ask for it any more.
    @Test("The labels the search asks for in vain are these and no new ones")
    func searchLabels() {
        var asked: Set<String> = []
        func collect(_ criterion: SearchCriterion) {
            switch criterion {
            case .label(let name): asked.insert(name)
            case .any(let list), .all(let list): list.forEach(collect)
            default: break
            }
        }
        SearchLexicon.shared.entries.forEach { collect($0.criterion) }
        #expect(asked.count > 500)
        #expect(asked.subtracting(known).sorted() == Self.askedInVain)
    }

    static let askedInVain = [
        "backyard", "bird_other", "boutonniere", "cake_other", "calzone", "caribou", "catfish", "cellphone", "chinese_wedding", "church_exterior",
        "church_interior", "cocktail_other", "custard", "dessert_other", "dog_other", "dress", "electronic_toy", "fajita", "fish_other",
        "flower_other", "food_other", "frozen_yogurt", "fruit_other", "hotel", "indian_wedding", "insect_other", "japanese_wedding", "minaret",
        "monkey", "mosque_exterior", "mosque_interior", "muslim_wedding", "office", "oktoberfest", "pie_chart", "pinata", "pork", "primate",
        "puddle", "rain", "sandbox", "sauna", "scaffolding", "shopping_bag", "sky_other", "sport_other", "straw_hat", "streamer", "telephone",
        "temple_exterior", "toy_other", "tree_other", "vegetable_other", "warning_sign", "wine_other",
    ]

    /// Every name in the table, read without `AlbumRule`: its words that are neither a number nor a heading.
    static var namesOfTheTable: Set<String> {
        Set(AlbumRuleTable.text.split(separator: "\n").flatMap { line -> [String] in
            let words = line.split(separator: " ").map(String.init)
            if words[0] == "album" { return Array(words.dropFirst(5)) }
            if words[0] == "papers" { return [] }
            return words.filter { Double($0) == nil }
        })
    }
}
