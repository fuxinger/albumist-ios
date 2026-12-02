import Foundation

/// Whether a launch gives the simulator's demo library fixed analysis results instead of Vision's
/// (rebuild stage S4, `-AlbumistUITestAnalysedLibrary`): only a debug build on the simulator, only
/// in a UI run (`-AlbumistUITestUnlocked`), only with the argument. Compiled in every
/// configuration, so the release answer is built and tested everywhere (as `MapPrototypeGate`);
/// the results themselves (`DemoAnalysis`) exist in debug builds only.
public enum AnalysedLibraryGate {
    /// The launch argument (UI tests: `UITestOnboarding.analysedLibrary`).
    public static let argument = "-AlbumistUITestAnalysedLibrary"

    public static func isOn(debugBuild: Bool, simulator: Bool, uiTestRun: Bool, arguments: [String]) -> Bool {
        debugBuild && simulator && uiTestRun && arguments.contains(argument)
    }
}

#if DEBUG
/// Fixed analysis results for the simulator's demo library (`DemoLibrary`), for the UI tests that
/// need an analysed library but do not test the analysis (rebuild stage S4). Debug builds only.
///
/// Only Vision is replaced: the labels, the aesthetics score and the utility flag of a photo, and
/// the text of a screenshot or paper. Everything after it runs as in every other launch (the
/// store, the places, trips, suggestions, the counts and the search index), so the analysed state
/// is always the one the current code makes. A photo that is not one of the demo library's (the
/// simulator's own sample photos, the video, a large library's photos) goes to Vision as always.
///
/// The results follow from what the demo library drew: a screenshot's and a paper's text are the
/// lines it rendered, and both are utility images; a photo gets the labels of a nature photo (the
/// demo crops the simulator's sample photos), taken from identifiers of `ImageTaxonomy` (verified
/// Vision identifiers), in a fixed rotation, and a score that only orders the covers.
public enum DemoAnalysis {
    public enum Kind: Hashable, Sendable {
        /// A trip photo, a photo at home or a visit: has a location.
        case photo
        /// The screenshot's lines (title first) as `DemoLibrary.screenshotPNG` draws them.
        case screenshot([String])
        /// The paper's lines as `DemoLibrary.documentPhoto` draws them.
        case document([String])
    }

    /// One photo of the demo library: its file name, its capture date and what it shows.
    public struct Entry: Hashable, Sendable {
        /// Its position in the demo library (0 for its first photo).
        public var index: Int
        public var name: String
        public var date: Date
        public var kind: Kind

        public init(index: Int, name: String, date: Date, kind: Kind) {
            self.index = index
            self.name = name
            self.date = date
            self.kind = kind
        }

        /// Only the photos have a location; screenshots and papers have none.
        var hasLocation: Bool { kind == .photo }
    }

    /// The demo library's photos, found by file name and date.
    public struct Table: Sendable {
        public let entries: [Entry]
        private let bySecond: [Int: [Entry]]

        public init(_ entries: [Entry]) {
            self.entries = entries
            bySecond = Dictionary(grouping: entries) { Self.second($0.date) }
        }

        /// The demo photo `asset` is, or nil: a still image whose capture date is the entry's (to
        /// the second), with a location exactly when the entry is a photo, and the entry's file
        /// name when the snapshot has one (a library read without file details has none).
        public func entry(for asset: AssetSnapshot) -> Entry? {
            guard asset.kind == .image, let date = asset.creationDate else { return nil }
            let key = Self.second(date)
            let near = (bySecond[key] ?? []) + (bySecond[key - 1] ?? []) + (bySecond[key + 1] ?? [])
            return near
                .filter { abs($0.date.timeIntervalSince(date)) < 1 }
                .filter { $0.hasLocation == (asset.location != nil) }
                .filter { asset.originalFilename == nil || asset.originalFilename == $0.name }
                .min { $0.index < $1.index }
        }

        /// The demo photo `asset` must be: its entry, or the refusal when it carries a demo file
        /// name (`looksLikeDemoPhoto`) but matches no entry (the seed and the table drifted apart).
        /// Nil for every other photo, which goes to Vision.
        public func required(for asset: AssetSnapshot) -> Result<Entry, Refusal>? {
            if let entry = entry(for: asset) { return .success(entry) }
            guard DemoAnalysis.looksLikeDemoPhoto(asset) else { return nil }
            return .failure(.unmatchedDemoPhoto(name: asset.originalFilename ?? "?"))
        }

        /// The library against the table: every photo with a demo file name is an entry, and every
        /// entry is in the library. Nil when they agree. A photo that is there twice is not seen here
        /// (the entries found are a set; second review of A100 1a-1c, round 2, N2): the count in the
        /// app sees it (`AnalysedLibraryCheck.count`). Read with file names (the check after seeding,
        /// `AnalysedLibraryCheck` in the app).
        public func coverage(of assets: [AssetSnapshot]) -> Refusal? {
            var found = Set<Int>()
            for asset in assets {
                switch required(for: asset) {
                case .success(let entry)?: found.insert(entry.index)
                case .failure(let refusal)?: return refusal
                case nil: continue
                }
            }
            guard found.count == entries.count else { return .incomplete(found: found.count, expected: entries.count) }
            return nil
        }

        private static func second(_ date: Date) -> Int {
            Int(date.timeIntervalSince1970.rounded())
        }
    }

    // MARK: Stamp (format version and checksum of the reused state)

    /// The format of the fixed results. Raise it with every change to what `content` or `text`
    /// give, so a library analysed with the old results is refused, never reused.
    public static let formatVersion = 1

    /// The user defaults key of the stamp in the app (`AnalysedLibraryAnalyzer`).
    public static let stampKey = "uitest.analysedLibrary.stamp"

    /// The checksum of the fixed results: every entry of the table with what it gets, in order.
    /// A change to the demo library (a photo, a date, a line) or to the results changes it.
    public static func checksum(of table: Table) -> String {
        let request = ContentAnalysisRequest()
        let lines = table.entries.map { entry -> String in
            let content = DemoAnalysis.content(for: entry, request: request)
            let labels = content.labels.map { "\($0.identifier)=\($0.confidence)" }.joined(separator: ",")
            let score = content.aestheticsScore.map { "\($0)" } ?? "-"
            let utility = content.isUtility.map { "\($0)" } ?? "-"
            let date = String(format: "%.3f", entry.date.timeIntervalSince1970)
            return [String(entry.index), entry.name, date, labels, score, utility, DemoAnalysis.text(for: entry).text]
                .joined(separator: "\u{1F}")
        }
        return StableHash.hex("v\(formatVersion)\n" + lines.joined(separator: "\n"))
    }

    /// What a launch with the fixed results leaves beside the analysed library (the app keeps it in
    /// the user defaults, `AnalysedLibraryAnalyzer`): the format, the table's size and checksum,
    /// and a seal over all three, so a damaged record is told from a different one.
    public struct Stamp: Codable, Hashable, Sendable {
        public var version: Int
        public var entries: Int
        public var checksum: String
        public var seal: String

        public init(table: Table) {
            version = DemoAnalysis.formatVersion
            entries = table.entries.count
            checksum = DemoAnalysis.checksum(of: table)
            seal = Self.seal(version: version, entries: entries, checksum: checksum)
        }

        static func seal(version: Int, entries: Int, checksum: String) -> String {
            StableHash.hex("stamp|\(version)|\(entries)|\(checksum)")
        }

        public func encoded() -> Data {
            (try? JSONEncoder().encode(self)) ?? Data()
        }
    }

    /// Why a stored stamp is refused. Each one makes the UI run red; none falls back to Vision.
    public enum Refusal: Error, Equatable, Sendable {
        /// Not a stamp at all (damaged, cut off, another format).
        case unreadable
        /// The seal does not match the stamp's own fields: the record was changed or damaged.
        case sealBroken
        /// Written by another format of the fixed results (older or newer).
        case version(found: Int, expected: Int)
        /// The same format, but other photos or other results.
        case checksum(found: String, expected: String)
        /// A photo with a demo file name that is no entry of the table.
        case unmatchedDemoPhoto(name: String)
        /// The library holds another number of the table's photos than the table.
        case incomplete(found: Int, expected: Int)
    }

    /// The stored stamp against this build's table. `nil` stored: nothing analysed with fixed
    /// results yet (a fresh simulator, or a library Vision analysed), which is fine.
    public static func verify(stored: Data?, against table: Table) -> Result<Stamp?, Refusal> {
        guard let stored else { return .success(nil) }
        guard let stamp = try? JSONDecoder().decode(Stamp.self, from: stored) else { return .failure(.unreadable) }
        guard stamp.seal == Stamp.seal(version: stamp.version, entries: stamp.entries, checksum: stamp.checksum) else {
            return .failure(.sealBroken)
        }
        guard stamp.version == formatVersion else { return .failure(.version(found: stamp.version, expected: formatVersion)) }
        let expected = Stamp(table: table)
        guard stamp.checksum == expected.checksum, stamp.entries == expected.entries else {
            return .failure(.checksum(found: stamp.checksum, expected: expected.checksum))
        }
        return .success(stamp)
    }

    /// A file name the demo library gives its photos: `IMG_1` and three digits, `.JPG` or `.PNG`
    /// (the simulator's own photos are `IMG_0…`, a large library's `IMG_2…` with five digits).
    public static func looksLikeDemoPhoto(_ asset: AssetSnapshot) -> Bool {
        guard asset.kind == .image, let name = asset.originalFilename, name.count == 12, name.hasPrefix("IMG_1") else { return false }
        guard name.hasSuffix(".JPG") || name.hasSuffix(".PNG") else { return false }
        return name.dropFirst(5).prefix(3).allSatisfy(\.isASCII) && name.dropFirst(5).prefix(3).allSatisfy(\.isNumber)
    }

    /// Label sets for the photos, one after another: flowers, mountains and a lake, the sea, a
    /// forest. Each set names taxonomy identifiers above their category's minimum confidence.
    static let photoLabels: [[LabelScore]] = [
        [LabelScore("flower", 0.86), LabelScore("plant", 0.74)],
        [LabelScore("mountain", 0.82), LabelScore("lake", 0.61)],
        [LabelScore("beach", 0.84), LabelScore("ocean", 0.66)],
        [LabelScore("forest", 0.79), LabelScore("grass", 0.58)],
    ]

    /// The button every demo screenshot shows at its foot, and its status bar's time.
    static let screenshotButton = "Details anzeigen"
    static let screenshotClock = "9:41"

    /// What Vision's look at the preview would give (`VisionAnalyzer.analyzeContent`).
    public static func content(for entry: Entry, request: ContentAnalysisRequest) -> ContentAnalysis {
        switch entry.kind {
        case .photo:
            let labels = request.classify ? photoLabels[entry.index % photoLabels.count] : []
            // 0.10 … 0.59: ordinary photos, never a utility image.
            let score = 0.1 + Double((entry.index * 37) % 50) / 100
            return ContentAnalysis(labels: labels, source: .localPreview, aestheticsScore: score, isUtility: false)
        case .screenshot:
            return ContentAnalysis(labels: [], source: .localPreview, aestheticsScore: -0.3, isUtility: true)
        case .document:
            let labels = request.classify ? [LabelScore("document", 0.82)] : []
            return ContentAnalysis(labels: labels, source: .localPreview, aestheticsScore: -0.2, isUtility: true)
        }
    }

    /// What Vision's text recognition would read (`VisionAnalyzer.recognizeText`): the drawn lines,
    /// top to bottom, one per line. A photo has no text.
    public static func text(for entry: Entry) -> TextAnalysis {
        let lines: [String]
        switch entry.kind {
        case .photo: lines = []
        case let .screenshot(drawn): lines = [screenshotClock] + drawn + [screenshotButton]
        case let .document(drawn): lines = drawn
        }
        return TextAnalysis(text: lines.joined(separator: "\n"), source: .original)
    }
}
#endif
