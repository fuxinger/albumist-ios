import Foundation

/// The results of the self-check the app keeps (A157, store key `analysis.selfCheck`): for each kind its last number, the
/// build it is from, the numbers of the builds before, and the suggestions the list in the settings opens. Rebuilt by the
/// next check, so „Analyse neu aufbauen“ may drop it.
public struct SelfCheckRecord: Hashable, Sendable, Codable {
    /// How many builds each kind remembers.
    public static let buildsKept = 5

    /// The numbers a build had for a kind.
    public struct Point: Hashable, Sendable, Codable {
        public var build: String
        /// The last one.
        public var count: Int
        /// The highest one. A second analysis and the nights compare something else each time, so a fault they found once
        /// must not be gone from the report a day later.
        public var most: Int

        public init(build: String, count: Int, most: Int? = nil) {
            self.build = build
            self.count = count
            self.most = max(count, most ?? count)
        }
    }

    public struct Entry: Hashable, Sendable, Codable {
        /// One for each build that checked it, the oldest first; never empty for a kind that was checked.
        public var builds: [Point] = []
        /// The suggestions of the last number.
        public var subjects: [AlbumistID] = []
        /// Why the last pass did not look; nil when `builds.last` is from the last pass.
        public var skipped: SelfCheckKind.Skip?

        public init() {}

        public var count: Int? { builds.last?.count }

        /// The highest number of the last build that checked it.
        public var most: Int? { builds.last?.most }

        /// Since which build each one found some; nil while the last one found none or nothing is known.
        public var sinceBuild: String? { builds.reversed().prefix { $0.most > 0 }.last?.build }
    }

    /// One pass: its build, how many photos it saw, how long it took and when it ended.
    public struct Pass: Hashable, Sendable, Codable {
        public var build: String
        public var photos: Int
        public var seconds: Double
        /// For „Zuletzt geprüft“ in the settings only; the diagnostic report does not say it.
        public var date: Date?

        public init(build: String, photos: Int, seconds: Double, date: Date? = nil) {
            self.build = build
            self.photos = photos
            self.seconds = seconds
            self.date = date
        }
    }

    /// By the code of the kind, so a kind of a later build does not make the record unreadable.
    private var entries: [String: Entry] = [:]
    public private(set) var afterRun: Pass?
    public private(set) var atNight: Pass?

    public init() {}

    enum CodingKeys: String, CodingKey { case entries, afterRun, atNight }

    /// Lenient: what this build cannot read counts as not checked.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let stored = ((try? c.decodeIfPresent([String: Lenient<Entry>].self, forKey: .entries)) ?? nil) ?? [:]
        entries = stored.compactMapValues(\.value)
        afterRun = (try? c.decodeIfPresent(Pass.self, forKey: .afterRun)) ?? nil
        atNight = (try? c.decodeIfPresent(Pass.self, forKey: .atNight)) ?? nil
    }

    public subscript(kind: SelfCheckKind) -> Entry { entries[kind.rawValue] ?? Entry() }

    /// Takes in a pass; `atNight`: the pass of the night, which looks at other kinds.
    public mutating func add(_ findings: SelfCheckFindings, pass: Pass, atNight night: Bool = false) {
        for kind in SelfCheckKind.allCases {
            var entry = self[kind]
            if let count = findings.counts[kind] {
                let before = entry.builds.last?.build == pass.build ? entry.builds.popLast() : nil
                entry.builds.append(Point(build: pass.build, count: count, most: before?.most))
                entry.builds.removeFirst(max(0, entry.builds.count - Self.buildsKept))
                entry.subjects = findings.subjects[kind] ?? []
                entry.skipped = nil
            } else if let why = findings.skipped[kind] {
                entry.skipped = why
            } else {
                continue
            }
            entries[kind.rawValue] = entry
        }
        if night { atNight = pass } else { afterRun = pass }
    }

    /// Whether the last number of `kind` is from the build of its last pass: after an update a fault of the build before
    /// counts no more until this build looked itself.
    public func isCurrent(_ kind: SelfCheckKind) -> Bool {
        guard let build = self[kind].builds.last?.build, let afterRun else { return false }
        guard kind.isAtNight, let atNight else { return build == afterRun.build }
        return build == atNight.build && (build == afterRun.build || (atNight.date ?? .distantPast) > (afterRun.date ?? .distantPast))
    }

    /// The kinds of `class` with a number above 0, in the order of the codes.
    public func found(_ class: SelfCheckKind.Class) -> [SelfCheckKind] {
        SelfCheckKind.allCases.filter { $0.class == `class` && (self[$0].count ?? 0) > 0 }
    }

    // MARK: The diagnostic report

    /// The lines of the diagnostic report. Only what the app itself wrote: codes, numbers, builds and the constant texts of
    /// the kinds. Nothing else of this record is read here, above all not `subjects`.
    ///
    /// One line says which kinds are fine, one for each reason which were not checked last time, with the build of their last
    /// number; a kind that was never checked never reads as fine. Every kind with a number has its own line with the builds
    /// before it, and the made-up example of the kind.
    public var reportLines: [String] {
        guard let afterRun else { return ["self-check not done yet"] }
        var lines = ["self-check " + Self.text(afterRun) + "; at night " + (atNight.map(Self.text) ?? "not yet")]
        let fine = SelfCheckKind.allCases.filter { self[$0].most == 0 && self[$0].skipped == nil }
        if !fine.isEmpty { lines.append("self-check 0 found: " + fine.map(\.rawValue).joined(separator: " ")) }
        for kind in SelfCheckKind.allCases {
            let entry = self[kind]
            guard let count = entry.count, let most = entry.most, most > 0 else { continue }
            var line = "self-check \(kind.rawValue) \(kind.isSuspicion ? "suspicious" : "FAULT"): \(count) \(kind.reportText)"
            if most > count { line += ", \(most) before in this build" }
            if let since = entry.sinceBuild { line += ", since build \(since)" }
            if entry.builds.count > 1 { line += " (" + entry.builds.map { "\($0.build): \($0.most)" }.joined(separator: ", ") + ")" }
            lines.append(line + ". Made-up example: " + kind.example)
        }
        let missing = Dictionary(grouping: SelfCheckKind.allCases.filter { self[$0].skipped != nil }) { self[$0].skipped ?? .failed }
        for why in SelfCheckKind.Skip.allCases {
            guard let kinds = missing[why] else { continue }
            lines.append("self-check not checked last time (\(why.rawValue)): " + kinds.map { kind in
                kind.rawValue + (self[kind].builds.last.map { " (\($0.count) in build \($0.build))" } ?? "")
            }.joined(separator: " "))
        }
        let never = SelfCheckKind.allCases.filter { self[$0].builds.isEmpty && self[$0].skipped == nil }
        if !never.isEmpty { lines.append("self-check never checked: " + never.map(\.rawValue).joined(separator: " ")) }
        return lines
    }

    private static func text(_ pass: Pass) -> String {
        "build \(pass.build), \(pass.photos) photos in \(Int((pass.seconds * 1_000).rounded())) ms"
    }
}
