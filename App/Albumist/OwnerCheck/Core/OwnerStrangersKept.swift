#if ALBUMIST_OWNER
import Foundation
import AlbumistCore

/// What this iPhone said about one picture of the strangers' libraries, asked what the analysis asks (`VisionAnalyzer`).
struct OwnerStrangersAnswer: Codable, Equatable, Sendable {
    struct Label: Codable, Equatable, Sendable {
        var name: String
        var confidence: Double
        var isPrecise: Bool
    }

    /// What was read on it. The words wait until the libraries are worked out, on the iPhone only sealed (`OwnerStrangersSeal`), and go then; they
    /// are never part of the result (`OwnerStrangersResult.Look`).
    struct Text: Codable, Equatable, Sendable {
        var words: String
        var codes: [String]
        var openCode: TextAnalysis.OpenCode?
        /// Whether nothing at all stands on the small preview.
        var nothingOnPreview: Bool?
    }

    enum Problem: String, Codable, Sendable {
        /// What came was not the picture of the list.
        case wrongPicture
        /// The picture could not be opened.
        case unreadable
        /// Vision answered twice with an error.
        case noAnswer
    }

    var photo: OwnerStrangers.Photo
    /// Of the preview.
    var width = 0
    var height = 0
    var labels: [Label] = []
    var beauty: Double?
    var isUtility: Bool?
    /// nil: the analysis reads no text on such a picture.
    var text: Text?
    var milliseconds = 0
    var problem: Problem?

    /// Without what is no number: Vision may say so, and no line and no result could hold it.
    var finite: Self {
        var answer = self
        if beauty?.isFinite == false { answer.beauty = nil }
        answer.labels.removeAll { !$0.confidence.isFinite }
        return answer
    }

    var analysis: ContentAnalysis {
        ContentAnalysis(labels: labels.map { LabelScore($0.name, $0.confidence, isPrecise: $0.isPrecise) }, source: .localPreview, aestheticsScore: beauty,
                        isUtility: isUtility, utilityCheckFailed: isUtility == nil ? true : nil)
    }
}

/// Seals the answers for the time they lie on the iPhone, with a key of its own there: no word read on a picture ever lies open in a file.
struct OwnerStrangersSeal: Sendable {
    var seal: @Sendable (Data) throws -> Data
    /// nil: sealed with another key, or cut off.
    var open: @Sendable (Data) -> Data?
    /// The key goes too.
    var forget: @Sendable () -> Void = {}
}

/// Everything of the strangers' libraries on the iPhone, in a folder of its own that is in no backup: the list, one line for each photo that has
/// its answer, how the work went, and in the end the sealed result (`result`). An interrupted check goes on from here. `remove` takes all of it away.
struct OwnerStrangersKept: Sendable {
    var folder: URL
    var seal: OwnerStrangersSeal

    /// Where the one result waits, only ever encrypted.
    var result: OwnerReportFile { OwnerReportFile(folder: folder.appendingPathComponent("result", isDirectory: true)) }
    private var list: URL { folder.appendingPathComponent("list.json") }
    private var answered: URL { folder.appendingPathComponent("answers.jsonl") }
    private var worked: URL { folder.appendingPathComponent("stretches.json") }
    private var label: URL { folder.appendingPathComponent("label.json") }

    /// What is known of the list without reading it, also once it is gone and only the result is left.
    private struct Label: Codable {
        var until: Date
        var checksum: UInt32
    }

    var isThere: Bool { FileManager.default.fileExists(atPath: list.path) }

    private var labelled: Label? { (try? Data(contentsOf: label)).flatMap { try? JSONDecoder().decode(Label.self, from: $0) } }

    /// Whether what is here is of this very list.
    func has(_ data: Data) -> Bool { labelled?.checksum == ZipArchive.checksum(data) }

    /// Another list than the one that is here begins anew, without its result too; the same one goes on, and once its result is here it is not
    /// needed any more.
    func take(_ data: Data, now: Date = Date()) throws {
        let strangers = try OwnerStrangers(data, now: now)
        if !has(data) { try remove() } else if result.isThere { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var here = folder, outOfBackup = URLResourceValues()
        outOfBackup.isExcludedFromBackup = true
        try here.setResourceValues(outOfBackup)
        try JSONEncoder().encode(Label(until: strangers.until, checksum: ZipArchive.checksum(data))).write(to: label, options: .atomic)
        try data.write(to: list, options: .atomic)
    }

    /// Everything goes once the time of the list is over, the result too. A folder without a label is a list that never came whole.
    func removeIfOver(now: Date = Date()) {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        if let labelled, now < labelled.until { return }
        try? remove()
    }

    /// The list that is there; nil: none, or it cannot be read any more, and then everything of it goes.
    func strangers(now: Date = Date()) -> OwnerStrangers? {
        guard let data = try? Data(contentsOf: list) else { return nil }
        do throws(OwnerStrangers.Refusal) {
            return try OwnerStrangers(data, now: now)
        } catch {
            try? remove()
            return nil
        }
    }

    /// A line that was cut off when the app ended counts as none: its photo is asked again.
    func answers() -> [OwnerStrangers.Photo: OwnerStrangersAnswer] {
        guard let data = try? Data(contentsOf: answered) else { return [:] }
        let decoder = JSONDecoder()
        return data.split(separator: UInt8(ascii: "\n")).reduce(into: [:]) { all, line in
            guard let sealed = Data(base64Encoded: Data(line)), let open = seal.open(sealed) else { return }
            if let answer = try? decoder.decode(OwnerStrangersAnswer.self, from: open) { all[answer.photo] = answer }
        }
    }

    func keep(_ answer: OwnerStrangersAnswer) throws {
        // The line's end stands before it, so that one cut off never takes the next one with it.
        let line = Data("\n".utf8) + (try seal.seal(JSONEncoder().encode(answer))).base64EncodedData()
        guard FileManager.default.fileExists(atPath: answered.path) else { return try line.write(to: answered) }
        let file = try FileHandle(forWritingTo: answered)
        defer { try? file.close() }
        try file.seekToEnd()
        try file.write(contentsOf: line)
    }

    func stretches() -> [OwnerStrangersStretch] {
        (try? Data(contentsOf: worked)).flatMap { try? JSONDecoder().decode([OwnerStrangersStretch].self, from: $0) } ?? []
    }

    func keep(_ stretches: [OwnerStrangersStretch]) throws { try JSONEncoder().encode(stretches).write(to: worked, options: .atomic) }

    /// Only the result stays: from then on nothing else is needed.
    func removeAllButTheResult() {
        for file in [list, answered, worked] { try? FileManager.default.removeItem(at: file) }
        seal.forget()
    }

    func remove() throws {
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
        seal.forget()
    }
}
#endif
