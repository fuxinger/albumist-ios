import Foundation
@testable import AlbumistCore

/// The reference values of the learned album rule (A183, E30-149), worked out in the research repo without any code of the
/// app: real photos as the labels Albumist stores (`Fixtures/AlbumRule`, README there), what the rule until A183 made of each
/// (`today`) and what the new one has to (`new`).
struct AlbumRuleReference: Decodable {
    struct Photo: Decodable {
        /// Its number in the file; the photos of `AlbumRuleLibrary` name it.
        var nr: Int
        var labels: [String: Double]
        var utility: Bool?
        var aesthetics: Double?
        /// The points of the rule for each of the 16 albums, and those of the rule for papers.
        var scores: [String: Double]
        var papersScore: Double
        /// Category → "uncertain", "plausible" or "likely".
        var today: [String: String]
        var new: [String: String]
        /// Whether the app took it for a paper until E30-149, and whether it does now, its text read (`ContentAnalysis.isPaper`).
        var paperToday: Bool
        var paperNew: Bool
        /// What a made-up photo is about; nil for a real one.
        var `case`: String?

        var observations: [(identifier: String, confidence: Double)] { labels.map { (identifier: $0.key, confidence: $0.value) } }
        var content: ContentAnalysis {
            ContentAnalysis(labels: labels.sorted { $0.key < $1.key }.map { LabelScore($0.key, $0.value) }, aestheticsScore: aesthetics, isUtility: utility)
        }
    }

    var rule: String
    var thresholds: [String: Double]
    var photos: [Photo]

    static func stored() throws -> AlbumRuleReference { try JSONDecoder().decode(Self.self, from: file("referenz.json")) }

    static func file(_ name: String) throws -> Data {
        guard let folder = Bundle.module.resourceURL else { throw CocoaError(.fileNoSuchFile) }
        return try Data(contentsOf: folder.appendingPathComponent("Fixtures/AlbumRule/\(name)"))
    }

    /// The names of the bands as the files write them.
    static func words(_ categories: [String: Reliability]) -> [String: String] {
        categories.mapValues { band in
            switch band {
            case .uncertain: "uncertain"
            case .plausible: "plausible"
            case .likely: "likely"
            default: "other"
            }
        }
    }
}
