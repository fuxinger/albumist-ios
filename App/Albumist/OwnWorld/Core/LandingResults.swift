#if ALBUMIST_OWNER
import Foundation

/// How the film may end in every photo of a landscape's trip (`LandingJudge`), found out once, long before the film, and kept beside the landscape.
/// Never while the film flies, and never anywhere but on this iPhone.
struct LandingResults: Codable, Hashable, Sendable {
    /// Why there is none at all: every photo then ends softly.
    enum Problem: String, Codable, Sendable {
        /// The landscape brings no network, or no heights the rules can read.
        case noNetwork = "no network", noHeights = "no heights"
        /// Its heights are not those of its own places: they were read wrongly.
        case wrongHeights = "wrong heights"
    }

    struct Entry: Codable, Hashable, Sendable {
        var ending: LandingVerdict.Ending
        var reason: LandingVerdict.Reason
        var direction: Double?
        var pitch: Double?
        var roll: Double?
        var focal: Double?
        var eye: Double?
        var value: Double?
        /// Milliseconds the network took, and everything.
        var network: Int?
        var all: Int

        init(_ verdict: LandingVerdict, network: Int?, all: Int) {
            (ending, reason, direction, eye) = (verdict.ending, verdict.reason, verdict.direction, verdict.eye)
            (pitch, roll, focal) = (verdict.camera?.pitch, verdict.camera?.roll, verdict.camera?.focal)
            value = verdict.value.flatMap { $0.isFinite ? $0 : nil }
            (self.network, self.all) = (network, all)
        }
    }

    /// A change of the rules asks every photo again.
    static let rules = 1

    var rules = Self.rules
    var problem: Problem?
    /// By the photo's file.
    var photos: [String: Entry] = [:]
    /// Milliseconds until the network was ready, and until the heights were.
    var opened: Int?
    var heights: Int?
    /// Megabytes the app had in use before, and at most.
    var before: Int?
    var most: Int?

    /// For the diagnosis report: only counts, no photo and no place.
    var lines: [String] {
        if let problem { return ["landing: every photo softly, \(problem.rawValue)"] }
        func count(_ ending: LandingVerdict.Ending) -> Int { photos.values.count { $0.ending == ending } }
        let reasons = Dictionary(grouping: photos.values, by: \.reason).mapValues(\.count).sorted { ($0.value, $1.key.rawValue) > ($1.value, $0.key.rawValue) }
        func most(_ values: [Int]) -> String { values.max().map(String.init) ?? "?" }
        return [
            "landing: \(photos.count) photos, \(count(.exact)) exactly, \(count(.partly)) partly, \(count(.soft)) softly; "
                + reasons.map { "\($0.key.rawValue) \($0.value)" }.joined(separator: ", "),
            "landing: network ready after \(opened.map(String.init) ?? "?") ms, heights after \(heights.map(String.init) ?? "?"), a photo at most "
                + "\(most(photos.values.compactMap(\.network))) ms in the network and \(most(photos.values.map(\.all))) in all, app memory "
                + "\(before.map(String.init) ?? "?") MB before, \(self.most.map(String.init) ?? "?") most"
        ]
    }
}
#endif
