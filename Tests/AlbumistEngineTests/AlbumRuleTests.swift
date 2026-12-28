import Foundation
import Testing
@testable import AlbumistCore

/// The learned album rule (A183, E30-149) against values worked out without the app's code (`AlbumRuleReference`). A red one means
/// that the app's rule is another one than the rule that was tested on photos: never change the values or the table for it.
@Suite("The learned album rule on real photos")
struct AlbumRuleTests {
    @Test("The table is the one the values were made from, and decides 16 motifs by their own labels")
    func tableIsTheReference() throws {
        let reference = try AlbumRuleReference.stored(), rule = AlbumRule.learned
        #expect(reference.photos.count == 302)
        #expect(AlbumRuleTable.source == reference.rule)
        #expect(rule.motifs.count == 16)
        var thresholds = Dictionary(uniqueKeysWithValues: rule.motifs.map { ($0.category, $0.threshold) })
        thresholds["papers"] = rule.papers.threshold
        #expect(thresholds == reference.thresholds)
        for head in AlbumRuleTable.text.split(separator: "\n").map({ $0.split(separator: " ").map(String.init) }) where head.first == "album" {
            #expect(Set(head.dropFirst(5)) == Set(ImageTaxonomy.byID[head[1]]?.visionIdentifiers ?? []), "\(head[1])")
        }
        let unchanged = ["nature.lake", "misc.art", "animal.bird", "nature.flower", "nature", "vehicle", "sport.hiking"]
        #expect(unchanged.allSatisfy { !rule.decides($0) })
    }

    /// Checked before the rule was built in as well: the app's rule until then is the one the values compare with.
    @Test("The rule until E30-149 gives what the reference says of it, in every category")
    func ownLabelsAreTheReference() throws {
        for photo in try AlbumRuleReference.stored().photos {
            #expect(AlbumRuleReference.words(ImageTaxonomy.categoriesByOwnLabels(from: photo.observations)) == photo.today, "photo \(photo.nr)")
        }
    }

    @Test("Every photo has the points of the reference")
    func pointsAreTheReference() throws {
        let rule = AlbumRule.learned
        for photo in try AlbumRuleReference.stored().photos {
            for (motif, points) in zip(rule.motifs, rule.points(of: photo.observations)) {
                let expected = try #require(photo.scores[motif.category])
                #expect(abs(points - expected) <= 1e-6, "photo \(photo.nr), \(motif.category): \(points), not \(expected)")
            }
            let paper = rule.pointsAsPaper(of: photo.observations, isUtility: photo.utility ?? false, aestheticsScore: photo.aesthetics ?? 0)
            #expect(abs(paper - photo.papersScore) <= 1e-6, "photo \(photo.nr) as a paper: \(paper), not \(photo.papersScore)")
        }
    }

    @Test("Every photo lies in the categories of the reference, also in the parent ones")
    func categoriesAreTheReference() throws {
        for photo in try AlbumRuleReference.stored().photos {
            #expect(AlbumRuleReference.words(ImageTaxonomy.categories(from: photo.observations)) == photo.new, "photo \(photo.nr)")
        }
    }

    /// The search goes from `.plausible` on: it finds all it found until E30-149, and every photo of the album.
    @Test("The search loses no photo to the rule")
    func searchLosesNothing() throws {
        for photo in try AlbumRuleReference.stored().photos {
            let before = ImageTaxonomy.categoriesByOwnLabels(from: photo.observations).filter { $0.value >= .plausible }
            let now = ImageTaxonomy.categories(from: photo.observations).filter { $0.value >= .plausible }
            #expect(Set(before.keys).isSubset(of: now.keys), "photo \(photo.nr)")
        }
    }

    @Test("The order of the labels does not matter, and of one that comes twice the highest counts")
    func orderAndRepetition() throws {
        for photo in try AlbumRuleReference.stored().photos.prefix(60) {
            let labels = photo.observations.sorted { $0.identifier < $1.identifier }
            let twice = labels.map { (identifier: $0.identifier, confidence: $0.confidence / 2) } + labels.reversed()
            #expect(AlbumRule.learned.points(of: labels) == AlbumRule.learned.points(of: twice), "photo \(photo.nr)")
        }
    }

    @Test("A label without a confidence counts like none, and exactly the threshold is not enough")
    func edges() throws {
        let rule = AlbumRule.learned, none = rule.points(of: [])
        #expect(none == rule.motifs.map(\.base))
        #expect(rule.points(of: [("ocean", 0), ("beach", -1), ("beach", .nan), ("not_a_label", 1)]) == none)
        #expect(ImageTaxonomy.categories(from: []).isEmpty)
        let table = "album nature.sea 0.5 0.5 1.0 ocean\nbeach 1.0\npapers 0.0 0.0 1.0 1.0\nbeach 1.0"
        let edge = try #require(AlbumRule(table: table))
        #expect(edge.motifs(of: []).isEmpty)
        #expect(edge.motifs(of: [("beach", 0.001)]) == ["nature.sea"])
        #expect(edge.motifs(of: [("ocean", 0.001)]) == ["nature.sea"])
    }

    @Test("A damaged table is refused, never read in part", arguments: [
        "", "beach 1.0", "album nature.sea 0.5 0.5 1.0 ocean\nbeach 1.0", "album nature.sea 0.5 x 1.0 ocean\nbeach 1.0\npapers 0 0 1 1\nbeach 1",
        "album nature.sea 0.5 0.5 1.0 ocean\nbeach\npapers 0 0 1 1\nbeach 1", "album nature.sea 0.5 0.5 1.0 ocean\nbeach 1.0\npapers 0 0 1 x\nbeach 1",
        "papers 0 0 1 1\nbeach 1", "album nature.sea 0.5 0.5 1.0 ocean\npapers 0 0 1 1\nalbum nature.lake 0.5 0.5 1.0 lake\nbeach 1",
    ])
    func damagedTable(_ table: String) {
        #expect(AlbumRule(table: table) == nil)
    }
}
