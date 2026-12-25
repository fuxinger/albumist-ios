#if DEBUG && targetEnvironment(simulator)
import Foundation
import AlbumistCore

/// ONLY ON THE REVIEW'S BRANCH, never in main (A219): what the Mac's own Vision said about the walk's photos (`tour_looks.swift`), for a
/// simulator that has no answer. Beside it, one line per photo says what the simulator itself had answered.
enum TourLooks {
    private struct Look: Decodable {
        struct Label: Decodable { let id: String; let confidence: Double; let precise: Bool }
        let labels: [Label]
        let score: Double
        let utility: Bool
    }

    static let isOn = ProcessInfo.processInfo.environment["TOUR_LOOKS"] != nil
    private static let looks: [String: Look] = {
        guard let path = ProcessInfo.processInfo.environment["TOUR_LOOKS"], let data = FileManager.default.contents(atPath: path) else { return [:] }
        return (try? JSONDecoder().decode([String: Look].self, from: data)) ?? [:]
    }()
    private static let writing = NSLock()

    static func analysis(_ name: String?, simulator: [LabelScore], beauty: Double?, failure: String?) -> ContentAnalysis? {
        guard isOn, let name else { return nil }
        let own = simulator.sorted { $0.confidence > $1.confidence }.prefix(4).map { "\($0.identifier) \(String(format: "%.2f", $0.confidence))" }
        note("\(name)\tlook=\(looks[name] != nil)\tsimulator labels=\(simulator.count) [\(own.joined(separator: ", "))]\tbeauty="
            + "\(beauty.map { String(format: "%.3f", $0) } ?? "-")\t\(failure ?? "")")
        guard let look = looks[name] else { return nil }
        return ContentAnalysis(labels: look.labels.map { LabelScore($0.id, $0.confidence, isPrecise: $0.precise) }, source: .localPreview,
                               aestheticsScore: look.score, isUtility: look.utility, utilityCheckFailed: nil)
    }

    private static func note(_ line: String) {
        guard let path = ProcessInfo.processInfo.environment["TOUR_SEEN"] else { return }
        writing.withLock {
            if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
            guard let file = FileHandle(forWritingAtPath: path) else { return }
            _ = try? file.seekToEnd()
            try? file.write(contentsOf: Data((line + "\n").utf8))
            try? file.close()
        }
    }
}
#endif
