import Foundation
import AlbumistCore
@testable import AlbumistEngine
import AlbumistTestSupport

/// The self-check (A157) as the app calls it, for the random libraries: whatever they hold, no rule may be broken.
enum SelfCheckProbe {
    /// What the overview shows after the last run, made as the app makes it; nil without suggestions.
    static func input(_ pipeline: AnalysisPipeline, settings: OrganizationSettings, managed: [ManagedAlbumState] = [],
                      scope: OrganizationScope = .all) async throws -> SelfCheckInput? {
        guard let snapshot = try await pipeline.latestProposals() else { return nil }
        let library = try await pipeline.derivedLibrary(snapshot: snapshot, settings: settings, managed: managed, scope: scope,
                                                        ownAlbums: Set(managed.map(\.albumID)))
        var home = Calendar.albumistDefault
        home.timeZone = try await pipeline.homeTimeZone()
        return SelfCheckInput(library, snapshot: snapshot, settings: settings, kept: Set(try await pipeline.heldSuggestions().map(\.id)), calendar: home)
    }

    /// The broken rules of S1 to S5 with their numbers, or nil. What is only suspicious (V) is no fault.
    static func faults(_ pipeline: AnalysisPipeline, settings: OrganizationSettings, managed: [ManagedAlbumState] = []) async throws -> String? {
        guard let input = try await input(pipeline, settings: settings, managed: managed),
              let found = SelfCheck.findings(in: input) else { return "the self-check did not finish" }
        let looked = Set(found.counts.keys).union(found.skipped.keys).union([.secondRunDiffers])
        let missing = Set(SelfCheck.afterRun).subtracting(looked)
        guard missing.isEmpty else { return "not looked at: \(missing.map(\.rawValue).sorted())" }
        return broken(found)
    }

    static func broken(_ found: SelfCheckFindings) -> String? {
        let broken = SelfCheckKind.allCases.filter { !$0.isSuspicion && (found.counts[$0] ?? 0) > 0 }
        return broken.isEmpty ? nil : "self-check: " + broken.map { "\($0.rawValue) \(found.counts[$0] ?? 0) \($0.reportText)" }.joined(separator: "; ")
    }
}
