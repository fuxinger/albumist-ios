import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// The outcome export checks itself on every run, on one small library (seed 134, 397 photos, every way it has).
extension OutcomeExportTests {
    static let smallSeed = 134

    /// Both phases as the harness drives them (stand-in hashes): a plan for other photos stops the run before a side is
    /// written; pinned, each way writes both sides in full and its evidence, with the same settings on both sides, and
    /// where the right side runs more than once both clocks passed the hour before its last run.
    @Test func bothPhasesWriteBothSidesAndAForeignPlanStopsTheRun() async throws {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("a148-outcome-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: out) }
        let library = RandomLibraryTests.library(seed: Self.smallSeed)
        try await Self.planPhase(library, seed: Self.smallSeed, out: out, commit: "check", modes: Mode.allCases)
        let ways = try Mode.allCases.filter { try Self.json(out, "ways", $0)["unsupported"] == nil }
        #expect(Set(ways).isSuperset(of: [.repeated, .permutation, .timezone, .resume]))
        try Self.pin(out, library: library, mode: .repeated, assetIDs: ["photo-not-in-the-library"])
        await #expect(throws: Lifecycle.ExportError.self) {
            try await Self.runPhase(library, seed: Self.smallSeed, out: out, commit: "check", modes: [.repeated])
        }
        #expect(!FileManager.default.fileExists(atPath: out.appendingPathComponent("left/\(Self.smallSeed)-repeat.json").path))
        for mode in ways { try Self.pin(out, library: library, mode: mode, assetIDs: nil) }
        try await Self.runPhase(library, seed: Self.smallSeed, out: out, commit: "check", modes: ways)
        let hour = Int(AnalysisPipeline.foregroundOnlineCooldown) * 1_000_000
        for mode in ways {
            #expect(try Self.json(out, "left", mode)["snapshot"] is [String: Any], "\(mode)")
            #expect(try Self.json(out, "right", mode)["snapshot"] is [String: Any], "\(mode)")
            let evidence = try Self.json(out, "evidence", mode)
            #expect(evidence["settings_equal"] as? Bool == true, "\(mode)")
            let runs = try #require((evidence["right"] as? [String: Any])?["runs"] as? [[String: Any]])
            let lastStart = try #require(runs.last?["clock_start"] as? Int)
            #expect(runs.dropLast().allSatisfy { lastStart - ($0["clock_end"] as? Int ?? .max) >= hour }, "\(mode)")
        }
    }

    /// What the harness writes between the phases, with stand-in hashes: the way's plan and its pins. `assetIDs`: other
    /// photos than the library's, for a plan the run must refuse.
    static func pin(_ out: URL, library: Library, mode: Mode, assetIDs: [String]?) throws {
        let name = "\(smallSeed)-\(mode.rawValue)", input = String(repeating: "a", count: 64)
        let plan: [String: Any] = ["schema": "a148-outcome-plan/1", "data_class": "synthetic", "app_commit": "check",
                                   "mode": mode.rawValue, "final_input_sha256": input,
                                   "asset_ids": assetIDs ?? library.assets.map(\.id.rawValue).sorted()]
        let pins = ["plan_sha256": String(repeating: "b", count: 64), "final_input_sha256": input,
                    "way_sha256": String(repeating: "c", count: 64)]
        for (folder, object) in [("plan", plan), ("pins", pins as [String: Any])] {
            try? FileManager.default.removeItem(at: out.appendingPathComponent("\(folder)/\(name).json"))
            try write(try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), to: out, folder, name)
        }
    }

    /// One file the export wrote for the small library's way.
    static func json(_ out: URL, _ folder: String, _ mode: Mode) throws -> [String: Any] {
        let data = try Data(contentsOf: out.appendingPathComponent("\(folder)/\(smallSeed)-\(mode.rawValue).json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
