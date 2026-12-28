import Foundation

/// The learned rule for 16 of the motif albums (A183, E30-149, Fuchs 24.12.2026: „Ja, für alle 16 Alben“). Until then a motif
/// went by its own label alone, at 0.8; on travel photos that found 16 of 100 fitting ones. This one weighs every label Vision
/// gave the photo. It was learned on real photos and tested once on others; its numbers are `AlbumRuleTable`.
///
/// A label of confidence p counts m(p) = ln((p + 0.01) / 0.01) / ln(101), a label that is not there 0. The points of a motif are its
/// base, the weight of each label times its m, and one weight more times the m of the highest of the motif's own labels. A
/// photo is of the motif when it has more points than the threshold. Labels the table does not name do not count.
struct AlbumRule: Sendable {
    /// One motif of the table.
    struct Motif: Sendable {
        /// The category of `ImageTaxonomy` it decides.
        var category: String
        var base: Double
        var threshold: Double
        var weightOfHighest: Double
    }

    /// The block "papers" of the table: receipts, documents and signs. Its labels count like a motif's, and with them Vision's
    /// two answers about the whole picture.
    struct Papers: Sendable {
        var base: Double
        var threshold: Double
        var weightOfUtility: Double
        var weightOfAesthetics: Double
    }

    /// What one label counts for, by the place of the motif in `motifs`.
    private struct Label: Sendable {
        var weights: [(motif: Int, weight: Double)] = []
        /// The motifs it is one of the own labels of.
        var ownOf: [Int] = []
        var weightForPapers = 0.0
    }

    let motifs: [Motif]
    let papers: Papers
    /// The categories of `motifs`.
    private let categories: Set<String>
    private let labels: [Label]
    /// The place of each label in `labels`.
    private let places: [String: Int]

    /// The rule of the app, read once.
    static let learned: AlbumRule = {
        guard let rule = AlbumRule(table: AlbumRuleTable.text) else { preconditionFailure("AlbumRuleTable is damaged") }
        return rule
    }()

    /// Reads a table as `AlbumRuleTable` describes it; nil for one it cannot read whole.
    init?(table: String) {
        var motifs: [Motif] = []
        var papers: Papers?
        var labels: [Label] = [], places: [String: Int] = [:]
        func place(of name: String) -> Int {
            if let place = places[name] { return place }
            places[name] = labels.count
            labels.append(Label())
            return labels.count - 1
        }
        for line in table.split(separator: "\n") {
            let words = line.split(separator: " ").map(String.init)
            if words.first == "album", words.count > 5, Double(words[1]) == nil {
                let numbers = words.dropFirst(2).prefix(3).compactMap(Double.init)
                guard numbers.count == 3, papers == nil else { return nil }
                motifs.append(Motif(category: words[1], base: numbers[0], threshold: numbers[1], weightOfHighest: numbers[2]))
                for name in words.dropFirst(5) {
                    let label = place(of: name)
                    labels[label].ownOf.append(motifs.count - 1)
                }
            } else if words.first == "papers", words.count == 5 {
                let numbers = words.dropFirst().compactMap(Double.init)
                guard numbers.count == 4, papers == nil else { return nil }
                papers = Papers(base: numbers[0], threshold: numbers[1], weightOfUtility: numbers[2], weightOfAesthetics: numbers[3])
            } else {
                guard !motifs.isEmpty, let weights = Self.weights(in: words) else { return nil }
                for (name, weight) in weights {
                    let label = place(of: name)
                    if papers == nil { labels[label].weights.append((motifs.count - 1, weight)) } else { labels[label].weightForPapers = weight }
                }
            }
        }
        guard let papers, !motifs.isEmpty else { return nil }
        self.motifs = motifs
        self.papers = papers
        self.labels = labels
        self.places = places
        categories = Set(motifs.map(\.category))
    }

    /// A line of labels, each with its weight; nil when one of them has none.
    private static func weights(in words: [String]) -> [(name: String, weight: Double)]? {
        guard words.count.isMultiple(of: 2) else { return nil }
        let pairs = stride(from: 0, to: words.count, by: 2).compactMap { place in Double(words[place + 1]).map { (name: words[place], weight: $0) } }
        return pairs.count * 2 == words.count ? pairs : nil
    }

    /// Whether the rule decides this category; every other one goes by its own labels.
    func decides(_ category: String) -> Bool { categories.contains(category) }

    /// The categories the photo with these labels belongs to by this rule.
    func motifs(of observations: [(identifier: String, confidence: Double)]) -> Set<String> {
        Set(zip(motifs, points(of: observations)).lazy.filter { $1 > $0.threshold }.map(\.0.category))
    }

    /// The points of each motif, in the order of `motifs`.
    func points(of observations: [(identifier: String, confidence: Double)]) -> [Double] {
        var points = motifs.map(\.base), highest = [Double](repeating: 0, count: motifs.count)
        for (label, value) in counted(observations) {
            for (motif, weight) in labels[label].weights { points[motif] += weight * value }
            for motif in labels[label].ownOf { highest[motif] = max(highest[motif], value) }
        }
        for motif in motifs.indices { points[motif] += motifs[motif].weightOfHighest * highest[motif] }
        return points
    }

    /// Whether the photo is of a paper by this rule: a receipt, a document or a sign (`ContentAnalysis.isPaper`).
    func isPaper(_ observations: [(identifier: String, confidence: Double)], isUtility: Bool, aestheticsScore: Double) -> Bool {
        pointsAsPaper(of: observations, isUtility: isUtility, aestheticsScore: aestheticsScore) > papers.threshold
    }

    /// The points of a paper: more than `papers.threshold` says it is one.
    func pointsAsPaper(of observations: [(identifier: String, confidence: Double)], isUtility: Bool, aestheticsScore: Double) -> Double {
        counted(observations).reduce(papers.base + (isUtility ? papers.weightOfUtility : 0) + papers.weightOfAesthetics * aestheticsScore) {
            $0 + labels[$1.label].weightForPapers * $1.value
        }
    }

    /// The labels the table names, each once with the m of its highest confidence, in an order of their own: the points do not
    /// hang on the order Vision answered in.
    private func counted(_ observations: [(identifier: String, confidence: Double)]) -> [(label: Int, value: Double)] {
        var known: [(label: Int, confidence: Double)] = []
        known.reserveCapacity(observations.count)
        for observation in observations where observation.confidence > 0 {
            if let label = places[observation.identifier] { known.append((label, observation.confidence)) }
        }
        known.sort { ($0.label, $1.confidence) < ($1.label, $0.confidence) }
        var counted: [(label: Int, value: Double)] = []
        counted.reserveCapacity(known.count)
        for (label, confidence) in known where counted.last?.label != label {
            counted.append((label, log((confidence + 0.01) / 0.01) / Self.full))
        }
        return counted
    }

    /// The logarithm a confidence of 1 has.
    private static let full = log(101.0)
}
