import Foundation
import Testing
import AlbumistCore
import AlbumistEngine
@testable import AlbumistOwnerCheck
import AlbumistTestSupport
import AlbumistWorldMap

#if os(Linux)
/// How long one pass of the big self-test takes with 50,000 photos, and how much memory it needs on top (A226). Run with
/// ALBUMIST_LOAD_TEST=1; the runs find it by its name (`LoadTests`). Only on Linux: a Mac's test build is ten times as slow
/// (`LoadTests.selfCheck`), and the finished app on an iPhone is faster than both. Measured 28.12.2026: 15 s and 268 MB on top.
@Suite("Load test of the big self-test", .serialized, .enabled(if: ProcessInfo.processInfo.environment["ALBUMIST_LOAD_TEST"] != nil))
struct OwnerCheckLoadTests {
    /// Five years at home, 22 photos a day, and a trip every two months.
    static func library() -> [AssetSnapshot] {
        var builder = LibraryBuilder()
        let places = [Fixture.Places.rome, Fixture.Places.gardaLake, Fixture.Places.sydney, Fixture.Places.florence, Fixture.Places.naples]
        let trips = (2021...2025).flatMap { year in [3, 5, 7, 8, 10, 12].map { String(format: "%d-%02d-", year, $0) } }
        builder.daily(from: "2021-01-01", to: "2025-12-31", at: Fixture.Places.munichHome, perDay: 22, skipping: trips.map { ($0 + "10", $0 + "15") })
        for (index, trip) in trips.enumerated() {
            builder.daily(from: trip + "10", to: trip + "15", at: places[index % places.count], perDay: 80, hour: 0)
        }
        return Array(builder.assets.prefix(50_000))
    }

    @Test func fiftyThousandPhotos() async throws {
        let world = try await OwnerCheckWorld(Self.library())
        #expect(world.assets.count == 50_000)
        var surroundings = world.surroundings()
        surroundings.map = try WorldMapResource.load()
        _ = surroundings.map?.lookup(Fixture.Places.rome)
        try? "5".write(toFile: "/proc/self/clear_refs", atomically: false, encoding: .utf8)
        let before = Self.memoryMB("VmRSS:"), clock = ContinuousClock(), started = clock.now
        let marks = Locked<[(OwnerCheckWork.Stage, ContinuousClock.Instant)]>([])
        let report = try await world.work.run(surroundings) { stage, _ in marks.withLock { $0.append((stage, .now)) } }
        let checked = started.duration(to: clock.now)
        let json = try report.encoded(), all = started.duration(to: clock.now)
        let more = Self.memoryMB("VmHWM:").flatMap { peak in before.map { peak - $0 } }
        let steps = marks.withLock { $0 }.map(\.1) + [clock.now]
        let still = zip(steps, steps.dropFirst()).map { $0.duration(to: $1) }.max() ?? .zero
        print("LOAD_OWNERCHECK photos \(world.assets.count) checked \(checked) | with the JSON \(all), \(json.count / 1_000) kB | "
              + "longest without a step \(still) | memory on top \(more.map { "\($0) MB" } ?? "unknown")")
        #expect(report.library.assets.count == world.assets.count)
        #expect(report.checks.filter { $0.isFault && ($0.count ?? 0) > 0 }.isEmpty)
        #expect(TimingLimit.holds(all, under: .seconds(60), "the big self-test with 50,000 photos"), "took \(all)")
        if let more { #expect(more < 600) }
    }

    /// How big the copy is, how long it takes and how many edits fit into half a minute (A228, part 2).
    @Test func editsWithFiftyThousandPhotos() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("owner-load-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let world = try await OwnerCheckWorld(Self.library(), storeURL: folder.appendingPathComponent("app.sqlite"))
        let clock = ContinuousClock(), started = clock.now
        let copy = try await OwnerCopy(of: world.store, in: folder.appendingPathComponent("copy"), setting: .init(
            settings: world.settings, calendar: Fixture.calendar, now: { Fixture.date("2026-01-05 14:00") },
            trips: try await world.trips().compactMap(\.assetIDs.first)))
        let copied = started.duration(to: clock.now), size = try FileManager.default.attributesOfItem(atPath: copy.folder.path + "/original.sqlite")
        let outcome = await OwnerEdits.tried(on: copy, firstSeed: 1, seconds: 30, stoppingWhen: { false })
        let took = started.duration(to: clock.now) - copied
        print("LOAD_OWNEREDITS copy \(copied), \((size[.size] as? NSNumber)?.intValue ?? 0) bytes | \(outcome.sequences) sequences, "
              + "\(outcome.edits) edits in \(took)")
        #expect(outcome.faults == [] && outcome.why == nil && outcome.sequences > 0)
    }

    /// A line of `/proc/self/status` in MB; nil where there is none.
    private static func memoryMB(_ name: String) -> Int? {
        guard let status = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8),
              let line = status.split(separator: "\n").first(where: { $0.hasPrefix(name) }),
              let kb = Int(line.split(separator: " ").dropFirst().first ?? "") else { return nil }
        return kb / 1_024
    }
}
#endif
