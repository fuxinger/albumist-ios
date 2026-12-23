import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// E30-128 (Z431 a) through the analysis: the albums made in one language, then a new trip in the other.
extension AlbumNameLanguageTests {
    /// Munich every other day, and one trip after another.
    static func life(_ trips: [(from: String, place: GeoCoordinate)]) -> [AssetSnapshot] {
        var lib = LibraryBuilder()
        let stays = trips.map { (from: $0.from, to: String($0.from.dropLast(2)) + "10", place: $0.place) }
        lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, everyNthDay: 2, hour: 19,
                  skipping: stays.map { ($0.from, $0.to) })
        for stay in stays { lib.daily(from: stay.from, to: stay.to, at: stay.place, perDay: 8, hour: 10) }
        return lib.assets
    }

    /// Makes every album the suggestions recommend, as the app does, and keeps the records of them. The folders in Photos afterwards.
    static func makeAlbums(_ run: Run, in library: InMemoryPhotoLibrary) async throws -> Set<String> {
        let snapshot = try #require(try await run.pipeline.latestProposals()), before = try await library.currentInventory()
        let own = Set(try await run.store.managedAlbums().filter(\.createdByAlbumist).map(\.albumID))
        let items = snapshot.proposals.compactMap { proposal -> ConfirmedProposal? in
            let decision = ProposalDecision.recommended(for: proposal, match: snapshot.matches[proposal.id])
            return decision.isAccepted && !decision.isKeepExisting ? ConfirmedProposal(proposal: proposal, decision: decision) : nil
        }
        var plan = OrganizationPlanner(rootFolderTitle: "", knownFolders: KnownFolders(map: PipelineTests.map, ownAlbums: own))
            .makePlan(from: items, inventory: before)
        #expect(plan.conflicts.isEmpty, "\(plan.conflicts)")
        plan.confirmedAt = Date()
        plan.status = .confirmed
        let done = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        #expect(done.status == .completed)
        let after = try await library.currentInventory()
        try await run.store.saveManagedAlbums(ManagedAlbumTracker().record(done, into: try await run.store.managedAlbums(), inventory: after))
        try await run.store.saveInventory(after)
        await run.reader.set(inventory: after)
        return Set(after.folders.map { (after.path(of: $0.id) + [$0.title]).joined(separator: "/") })
    }

    @Test(arguments: [(TitleLanguage.german, TitleLanguage.english), (.english, .german)])
    func aNewTripGoesIntoTheFolderMadeInTheOtherLanguage(first: TitleLanguage, second: TitleLanguage) async throws {
        let madrid = GeoCoordinate(latitude: 40.4168, longitude: -3.7038)
        let all = Self.life([("2025-05-05", Fixture.Places.rome), ("2026-03-05", Fixture.Places.naples), ("2026-05-05", madrid)])
        let until = Fixture.date("2026-01-01")
        let before = try Self.run(all.filter { $0.creationDate! < until }, levels: [], language: first)
        let library = InMemoryPhotoLibrary(assets: Set(all.map(\.id)), collections: [])
        #expect(try await before.pipeline.run().isComplete)
        let german = first == .german
        #expect(try await Self.makeAlbums(before, in: library) == (german ? ["Reisen", "Reisen/Italien"] : ["Trips", "Trips/Italy"]))

        // The iPhone's language changes, then two trips: Naples and, new, Madrid.
        let after = try Self.run(all, levels: [], store: before.store, language: second)
        await after.reader.set(inventory: try await library.currentInventory())
        _ = try await after.pipeline.resuggest(always: true)
        #expect(try await after.pipeline.run().isComplete)
        let folders = try await Self.makeAlbums(after, in: library)
        #expect(folders == (german ? ["Reisen", "Reisen/Italien", "Reisen/Spain"] : ["Trips", "Trips/Italy", "Trips/Spanien"]))
        let inventory = try await library.currentInventory()
        #expect(inventory.albums.map { inventory.path(of: $0.id).last ?? "" }.sorted()
            == (german ? ["Italien", "Italien", "Spain"] : ["Italy", "Italy", "Spanien"]), "\(inventory.albums.map(\.title))")
    }
}
