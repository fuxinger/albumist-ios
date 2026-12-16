import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// The late-photos export checks itself on every run, on one small library (seed 30, 607 photos, a clean trip of 15).
extension LatePhotosExportTests {
    static let smallSeed = 30

    /// Both phases as the harness drives them (stand-in hashes): the contract's files are written; photos after that are
    /// not exactly the planned ones stop the run before anything arrives.
    @Test func bothPhasesWriteTheFilesOfTheContractAndForeignPhotosStopTheRun() async throws {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("a148-late-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: out) }
        try await Self.planPhase(seed: Self.smallSeed, out: out, commit: "check")
        try Self.pin(out, seed: Self.smallSeed, extra: true)
        await #expect(throws: Lifecycle.ExportError.self) { try await Self.runPhase(seed: Self.smallSeed, out: out, commit: "check") }
        #expect(!FileManager.default.fileExists(atPath: out.appendingPathComponent("trace/\(Self.smallSeed).json").path))
        try Self.pin(out, seed: Self.smallSeed, extra: false)
        try await Self.runPhase(seed: Self.smallSeed, out: out, commit: "check")
        let trace = try Self.object(Data(contentsOf: out.appendingPathComponent("trace/\(Self.smallSeed).json")), "trace")
        #expect(Set(trace.keys) == ["schema", "data_class", "app_commit", "plan_sha256", "before_fixture_sha256", "after_fixture_sha256",
                                    "baseline_proposals", "reanalyzed_proposals", "recommendation", "before_inventory", "after_inventory"])
        let evidence = try Self.object(Data(contentsOf: out.appendingPathComponent("evidence/\(Self.smallSeed).json")), "evidence")
        #expect(evidence["analyses_complete"] as? [Bool] == [true, true])
        #expect(evidence["arrived"] as? [String] == ["late-1", "late-2", "late-3"])
        #expect((evidence["taken"] as? [String: Any])?["plan"] is [String: Any])
    }

    /// What the harness does between the phases, with stand-in hashes: three photos at the first photo's place (an hour
    /// before the trip's first photo, halfway, an hour after its last), all photos after, the plan and the pins. With
    /// `extra` the photos after hold one more photo than planned.
    static func pin(_ out: URL, seed: Int, extra: Bool) throws {
        let file = { (folder: String) in out.appendingPathComponent("\(folder)/\(seed).json") }
        let picks = try object(Data(contentsOf: file("picks")), "picks")
        var fixture = try object(Data(contentsOf: file("fixture")), "fixture")
        let trips = try #require(picks["trips"] as? [[String]]), chosen = try #require(picks["chosen"] as? Int)
        let album = try #require((picks["made"] as? [String: Any])?["album_id"] as? String)
        var assets = try #require(fixture["assets"] as? [[String: Any]])
        let byID = Dictionary(assets.map { ($0["id"] as? String ?? "", $0) }, uniquingKeysWith: { first, _ in first })
        let trip = trips[chosen].compactMap { byID[$0] }.sorted { ($0["creation_date"] as? Int ?? 0) < ($1["creation_date"] as? Int ?? 0) }
        let first = try #require(trip.first?["creation_date"] as? Int), last = try #require(trip.last?["creation_date"] as? Int)
        let times = [first - 3_600, first + (last - first) / 2, last + 3_600] + (extra ? [last + 7_200] : [])
        let late = times.enumerated().map { index, time in
            trip[0].merging(["id": "late-\(index + 1)", "creation_date": time]) { _, new in new }
        }
        assets += late
        fixture["assets"] = assets
        let micros = { (rows: [[String: Any]]) in
            Dictionary(rows.map { ($0["id"] as? String ?? "", ($0["creation_date"] as? Int ?? 0) * 1_000_000) }, uniquingKeysWith: { a, _ in a })
        }
        let plan: [String: Any] = [
            "schema": "a148-late-photo-plan/1", "data_class": "synthetic", "app_commit": "check", "album_id": album,
            "before_fixture_sha256": String(repeating: "a", count: 64), "after_fixture_sha256": String(repeating: "b", count: 64),
            "baseline_asset_ids": byID.keys.sorted(), "original_times": micros(trip), "late_times": micros(Array(late.prefix(3))),
        ]
        let pins = ["before_fixture_sha256": String(repeating: "a", count: 64), "after_fixture_sha256": String(repeating: "b", count: 64),
                    "plan_sha256": String(repeating: "c", count: 64)]
        for (folder, object) in [("after", fixture), ("plan", plan), ("pins", pins as [String: Any])] {
            try? FileManager.default.removeItem(at: file(folder))
            try Lifecycle.write(try Lifecycle.data(object), to: out, folder, seed)
        }
    }
}
