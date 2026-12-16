import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// The lifecycle export itself on one small library in every test run, so a change in the app cannot break it unseen.
/// Both phases write what the contract wants, and a plan that is not the app's choice stops the run before anything is
/// carried out. What the five moments say is for ChatGPT's comparison, not checked here.
extension LifecycleExportTests {
    /// 794 photos, seven trips, three albums of the user: something to create and something to extend (16.12.2026).
    static let smallSeed = 7

    /// What the harness writes between the phases (Research `kampagnen/referenz-v2-swift/lebenszyklus.py`), with
    /// stand-in hashes: this test does not hash.
    static func pin(_ out: URL, seed: Int, dropFirstAction: Bool = false) throws {
        let data = try Data(contentsOf: out.appendingPathComponent("picks/\(seed).json"))
        let picks = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var actions = try #require(picks["actions"] as? [[String: Any]])
        if dropFirstAction { actions.removeFirst() }
        let fixture = String(repeating: "a", count: 64)
        let plan: [String: Any] = ["schema": "a148-lifecycle-plan/1", "data_class": "synthetic", "app_commit": picks["app_commit"] ?? "",
                                   "fixture_sha256": fixture, "asset_ids": picks["asset_ids"] ?? [], "actions": actions]
        try write(try Self.data(plan), to: out, "plan", seed)
        try write(try Self.data(["fixture_sha256": fixture, "plan_sha256": String(repeating: "b", count: 64)]), to: out, "pins", seed)
    }

    static func object(_ out: URL, _ folder: String, _ seed: Int) throws -> [String: Any] {
        let data = try Data(contentsOf: out.appendingPathComponent("\(folder)/\(seed).json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func bothPhasesWriteTheFilesOfTheContractAndAForeignPlanStopsTheRun() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("a148-lifecycle-\(UUID().uuidString)")
        defer { try? files.removeItem(at: root) }
        let (out, foreign) = (root.appendingPathComponent("pinned"), root.appendingPathComponent("foreign"))
        let commit = String(repeating: "0", count: 40)
        let seed = Self.smallSeed
        try await Self.planPhase(seed: seed, out: out, commit: commit)
        let picks = try Self.object(out, "picks", seed)
        try #require(!(picks["actions"] as? [Any] ?? []).isEmpty, "seed \(seed) has nothing to apply now; take another small seed")
        #expect(picks["unsupported"] as? [String] == [])

        // A plan without the first of the app's actions: refused before anything is carried out.
        for folder in ["fixture", "picks"] {
            try files.createDirectory(at: foreign.appendingPathComponent(folder), withIntermediateDirectories: true)
            try files.copyItem(at: out.appendingPathComponent("\(folder)/\(seed).json"), to: foreign.appendingPathComponent("\(folder)/\(seed).json"))
        }
        try Self.pin(foreign, seed: seed, dropFirstAction: true)
        await #expect(throws: ExportError.self) { try await Self.runPhase(seed: seed, out: foreign, commit: commit) }
        #expect(!files.fileExists(atPath: foreign.appendingPathComponent("trace/\(seed).json").path))

        try Self.pin(out, seed: seed)
        try await Self.runPhase(seed: seed, out: out, commit: commit)
        let trace = try Self.object(out, "trace", seed)
        #expect(trace["schema"] as? String == "a148-lifecycle-trace/1" && trace["plan_sha256"] as? String == String(repeating: "b", count: 64))
        let snapshots = try #require(trace["snapshots"] as? [String: [String: Any]])
        #expect(Set(snapshots.keys) == ["before", "applied", "reanalyzed", "undone", "final"])
        for (stage, snapshot) in snapshots {
            #expect(Set(snapshot.keys) == ["albums", "folders", "proposals", "ring", "pending_safe_ids", "remembered_album_ids"], "\(stage)")
        }
        let evidence = try Self.object(out, "evidence", seed)
        #expect(evidence["analyses_complete"] as? [Bool] == [true, true, true])
        #expect((evidence["apply"] as? [String: Any])?["status"] as? String == "completed")
        #expect((evidence["undo"] as? [String: Any])?["status"] as? String == "completed")
    }
}
