import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A148 F5, F7, F9 and F10 for ChatGPT's independent `outcome_compare.py` (research
/// `kampagnen/referenz-v2/OUTCOME-COMPARE.md`): what the app suggests after two ways to the same library. Six ways
/// (`Mode`): a second analysis (F5), the photos in another order and the iPhone in another time zone (F10), the photos
/// in two stages, photos imported and deleted again, and an analysis paused again and again (F9); stand-ins (F7) on
/// both sides of each. Two phases like `LifecycleExportTests`: `plan` writes the library and each concrete way (`Way`),
/// the harness pins them; `run` takes only a pinned way and writes both sides' suggestions in full and what it saw
/// (`evidence/`). Off without `ALBUMIST_OUTCOME_OUT`; harness: research `kampagnen/referenz-v2-swift/inhalte.py`.
@Suite("Outcome export (A148 F5 F7 F9 F10)")
struct OutcomeExportTests {
    typealias Library = RandomLibraryTests.Library
    typealias Analysis = LibraryPropertyTests.Analysis
    typealias Lifecycle = LifecycleExportTests

    /// The ways, named as the contract names them.
    enum Mode: String, CaseIterable, Sendable {
        case repeated = "repeat", permutation, timezone, append, delete, resume
    }

    static let environment = ProcessInfo.processInfo.environment
    static let output = environment["ALBUMIST_OUTCOME_OUT"].map { URL(fileURLWithPath: $0) }
    static let phase = environment["ALBUMIST_OUTCOME_PHASE"]
    static let seeds = (environment["ALBUMIST_OUTCOME_SEEDS"] ?? "").split(separator: ",").compactMap { Int($0) }
    static let modes: [Mode] = {
        let named = (environment["ALBUMIST_OUTCOME_MODES"] ?? "").split(separator: ",").compactMap { Mode(rawValue: String($0)) }
        return named.isEmpty ? Mode.allCases : named
    }()

    @Test(.enabled(if: output != nil && ["plan", "run"].contains(phase ?? "")), arguments: seeds.isEmpty ? [0] : seeds)
    func export(seed: Int) async throws {
        let out = try #require(Self.output)
        let commit = Self.environment["ALBUMIST_OUTCOME_APP_COMMIT"] ?? "unknown"
        let library = RandomLibraryTests.library(seed: seed)
        if Self.phase == "plan" {
            try await Self.planPhase(library, seed: seed, out: out, commit: commit)
        } else {
            try await Self.runPhase(library, seed: seed, out: out, commit: commit)
        }
    }

    /// Phase `plan`: the library once (`fixture/`) and each way to it (`ways/`).
    static func planPhase(_ library: Library, seed: Int, out: URL, commit: String, modes: [Mode] = OutcomeExportTests.modes) async throws {
        try write(try fixture(library, seed: seed), to: out, "fixture", "\(seed)")
        for mode in modes {
            let way = try await Way(mode, library: library, seed: seed, commit: commit)
            try write(try way.json(), to: out, "ways", "\(seed)-\(mode.rawValue)")
        }
    }

    /// Phase `run`: only the ways the harness pinned. Stops without a file when the library, the way or the plan is not
    /// the pinned one.
    static func runPhase(_ library: Library, seed: Int, out: URL, commit: String, modes: [Mode] = OutcomeExportTests.modes) async throws {
        for mode in modes {
            let name = "\(seed)-\(mode.rawValue)"
            let file = { (folder: String) in out.appendingPathComponent("\(folder)/\(name).json") }
            guard FileManager.default.fileExists(atPath: file("pins").path) else { continue }
            let pins = try Pins(Data(contentsOf: file("pins")))
            let way = try await Way(mode, library: library, seed: seed, commit: commit)
            guard try fixture(library, seed: seed) == Data(contentsOf: out.appendingPathComponent("fixture/\(seed).json")),
                  try way.json() == Data(contentsOf: file("ways")),
                  try pins.fit(plan: Data(contentsOf: file("plan")), mode: mode, commit: commit, library: library) else {
                throw Lifecycle.ExportError.stopped("\(name): the library, the way or the plan is not the pinned one")
            }
            let (left, right) = try await sides(way, library: library)
            try write(try observation(left, pins: pins, commit: commit), to: out, "left", name)
            try write(try observation(right, pins: pins, commit: commit), to: out, "right", name)
            try write(try await evidence(way, left: left, right: right), to: out, "evidence", name)
        }
    }

    /// One side of a way: its analysis, each run of it and the suggestions after the last one.
    struct Side {
        let analysis: Analysis
        let zone: String
        var runs: [RunFact] = []
        var snapshot: ProposalSnapshot?

        init(_ assets: [AssetSnapshot], albums: [CollectionSnapshot], pauseAfterChecks: Int? = nil, zone: String = "UTC") throws {
            var calendar = Fixture.calendar
            calendar.timeZone = try #require(TimeZone(identifier: zone))
            analysis = try Analysis(assets, albums: albums, pauseAfterChecks: pauseAfterChecks, calendar: calendar)
            self.zone = zone
        }

        mutating func run() async throws {
            let start = Clocks(analysis)
            let report = try await analysis.pipeline.run()
            runs.append(RunFact(report, start: start, end: Clocks(analysis)))
            snapshot = try await analysis.pipeline.latestProposals()
        }
    }

    /// Left: one analysis of the library as it is, photos and albums sorted by id (for `repeat` its first run). Right:
    /// the way. Where the right side runs more than once, both clocks move past the hour without online lookups before
    /// its last run (`Way.laterSeconds`), so that an hour a run started hides no lookup.
    static func sides(_ way: Way, library: Library) async throws -> (Side, Side) {
        let assets = library.assets.sorted { $0.id < $1.id }
        let albums = library.albums.sorted { $0.id.rawValue < $1.id.rawValue }
        var left = try Side(assets, albums: albums)
        try await left.run()
        var right: Side
        switch way.mode {
        case .repeated:
            right = left
            right.analysis.later(by: TimeInterval(try #require(way.laterSeconds)))
        case .permutation: right = try Side(try way.ordered(assets), albums: try way.ordered(albums))
        case .timezone: right = try Side(assets, albums: albums, zone: try #require(way.zone))
        case .append: return (left, try await twoStages(way, assets: assets, albums: albums))
        case .delete: return (left, try await importedAndDeleted(way, assets: assets, albums: albums))
        case .resume: return (left, try await paused(way, assets: assets, albums: albums))
        }
        try await right.run()
        return (left, right)
    }

    /// The photos before the way's day first, the rest after the hour (R-M3, F9 a).
    static func twoStages(_ way: Way, assets: [AssetSnapshot], albums: [CollectionSnapshot]) async throws -> Side {
        let early = Set(try #require(way.early))
        var side = try Side(assets.filter { early.contains($0.id.rawValue) }, albums: albums.map { album in
            var album = album
            album.assetIDs = album.assetIDs.filter { early.contains($0.rawValue) }
            return album
        })
        try await side.run()
        side.analysis.later(by: TimeInterval(try #require(way.laterSeconds)))
        await side.analysis.reader.set(assets: assets)
        await side.analysis.reader.set(inventory: CollectionInventory(albums))
        try await side.run()
        return side
    }

    /// The library with the way's extra photos, after the hour without them (F9 c).
    static func importedAndDeleted(_ way: Way, assets: [AssetSnapshot], albums: [CollectionSnapshot]) async throws -> Side {
        var side = try Side(assets + (try way.extraPhotos(assets)), albums: albums)
        try await side.run()
        side.analysis.later(by: TimeInterval(try #require(way.laterSeconds)))
        await side.analysis.reader.set(assets: assets)
        try await side.run()
        return side
    }

    /// Paused after the way's numbers of checks, run after run, until a run ends; then the clock past the hour without
    /// online lookups and one more run (F9 d, like `LibraryPropertyTests.pauseMatters`).
    static func paused(_ way: Way, assets: [AssetSnapshot], albums: [CollectionSnapshot]) async throws -> Side {
        let pauses = try #require(way.pauses)
        var side = try Side(assets, albums: albums, pauseAfterChecks: pauses.first)
        try await side.run()
        for pause in pauses.dropFirst() where side.runs.last?.complete == false {
            side.analysis.conditions.set(pauseAfterChecks: pause)
            try await side.run()
        }
        side.analysis.later(by: TimeInterval(try #require(way.laterSeconds)))
        side.analysis.conditions.set(pauseAfterChecks: nil)
        try await side.run()
        return side
    }

    /// Both clocks of an analysis: the runs' clock (`now:` of the pipeline, microseconds since 1970) and the time source
    /// of the geocoder's throttle (`ManualTime`, seconds).
    struct Clocks {
        var clock: Int
        var time: Double

        init(_ analysis: Analysis) {
            clock = OutcomeExportTests.micros(analysis.clock.now.withLock { $0 })
            let elapsed = analysis.time.now.withLock { $0 }.components
            time = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
        }
    }

    /// One run as the evidence names it: ended or paused, both clocks before and after it, places still waiting for
    /// Apple and whether Apple's throttle stopped the lookups (`Report.placesThrottled`).
    struct RunFact {
        var complete: Bool
        var paused: String?
        var start: Clocks
        var end: Clocks
        var placesPendingOnline: Int
        var placesThrottled: Bool
        var onlineRequests: Int

        init(_ report: AnalysisPipeline.Report, start: Clocks, end: Clocks) {
            complete = report.isComplete
            paused = report.pausedBecause.map { "\($0)" }
            self.start = start
            self.end = end
            placesPendingOnline = report.placesPendingOnline
            placesThrottled = report.placesThrottled
            onlineRequests = report.onlineRequests
        }

        var object: [String: Any] {
            ["complete": complete, "paused": paused as Any? ?? NSNull(), "clock_start": start.clock, "clock_end": end.clock,
             "time_start": start.time, "time_end": end.time, "places_pending_online": placesPendingOnline,
             "places_throttled": placesThrottled, "online_requests": onlineRequests]
        }
    }

    static func micros(_ date: Date) -> Int {
        Int((date.timeIntervalSince1970 * 1_000_000).rounded())
    }

    static func write(_ data: Data, to out: URL, _ folder: String, _ name: String) throws {
        let directory = out.appendingPathComponent(folder)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent("\(name).json"), options: .withoutOverwriting)
    }
}
