import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// BEFUNDE Z642: a trip split or merged is no trip any more, but its card shows until the next suggestions are there, and no album may be
/// made of it. The app knew that only until it ended; now the suggestions say which splits and merges they were made with.
@Suite("Trips split or merged since the suggestions were made (Z642)")
struct OutdatedTripsTests {
    static func outdated(_ user: TripUser) async throws -> Set<AlbumistID> {
        try await user.analysis.pipeline.derivedRefresh(settings: LibraryPropertyTests.Analysis.settings, managed: [], scope: .all, historyLimit: 1,
                                                        once: .init(reopened: { _ in }, undone: { _ in })).outdatedTrips
    }

    static func split(_ trip: AlbumProposal, before day: Int, _ user: TripUser) async throws {
        let at = TripWorkshop.splitInstant(before: try await user.days(of: trip)[day])
        try await user.analysis.pipeline.setTripCorrections(user.analysis.pipeline.tripCorrections().splitting(at: at))
    }

    /// Only the trip that was split, also after a new start, until the analysis has made its two parts.
    @Test func aNewStartKnowsThem() async throws {
        let folder = try LibraryPropertyTests.DatabaseFolder()
        var user = try await TakenOutOfTripsTests.user(TakenOutOfTripsTests.twoTrips, storeURL: folder.url)
        let trips = try await user.trips()
        #expect(try await Self.outdated(user).isEmpty)
        try await Self.split(trips[0], before: 2, user)
        #expect(try await Self.outdated(user) == [trips[0].id])
        user.analysis = try user.analysis.restarted(at: folder.url, pauseAfterChecks: nil)
        #expect(try await Self.outdated(user) == [trips[0].id])
        try await user.analyse()
        #expect(try await user.trips().count == 3)
        #expect(try await Self.outdated(user).isEmpty)
        // Taken back before its analysis: the card shows the right trip again. (Split more than a week after the trip before it, which
        // `isChanged(from:to:)` would count too: it could be the other side of an undone split.)
        let before = try await user.analysis.pipeline.tripCorrections(), parts = try await user.trips()
        try await Self.split(parts[2], before: 2, user)
        #expect(try await Self.outdated(user) == [parts[2].id])
        try await user.analysis.pipeline.setTripCorrections(before)
        #expect(try await Self.outdated(user).isEmpty)
    }

    /// Suggestions of a version that did not say it: the first change notes what they were made with.
    @Test func suggestionsOfAnEarlierVersion() async throws {
        let user = try await TakenOutOfTripsTests.user(TakenOutOfTripsTests.twoTrips), trips = try await user.trips()
        try await user.analysis.store.removeValue(forKey: AnalysisPipeline.Key.suggestedCorrections)
        #expect(try await Self.outdated(user).isEmpty)
        try await Self.split(trips[1], before: 2, user)
        #expect(try await Self.outdated(user) == [trips[1].id])
        try await user.analyse()
        #expect(try await Self.outdated(user).isEmpty)
    }

    /// A plan made before the change makes no album of that trip; one of another trip and an undo do not matter.
    @Test func aPlanSaysWhichSuggestionsItFills() {
        let add = PlanStep(id: "1", operation: .addAssets(album: .planned("A"), assets: ["x"]), sourceID: AlbumistID("rome"), state: .pending)
        let folder = PlanStep(id: "0", operation: .createFolder(key: "F", title: "Reisen", parent: .topLevel), sourceID: AlbumistID("paris"),
                              state: .pending)
        var plan = ChangePlan(id: AlbumistID("p"), createdAt: Date(), confirmedAt: Date(), status: .confirmed, baseline: [:], baselineCollectionIDs: [],
                              steps: [folder, add], conflicts: [], notes: [], resolvedKeys: [:])
        let rome = AlbumistID("rome"), paris = AlbumistID("paris")
        #expect(plan.fills([rome, paris]) && !plan.fills([paris]) && !plan.fills([]))
        plan.reverts = AlbumistID("earlier")
        #expect(!plan.fills([rome]))
    }
}
