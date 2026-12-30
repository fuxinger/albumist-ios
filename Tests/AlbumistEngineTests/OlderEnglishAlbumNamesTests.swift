import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// Senior review 5 (E-01, E-03, 30.11.2026): English album names are American now, and a road trip
/// is "Iceland Road Trip" instead of "Iceland-Roadtrip". Album names stay in Photos for good, so the
/// change must reach only new albums: an album an earlier version made under its old English name is
/// still its suggestion's album (Albumist knows it by its id, not by its name). It counts as
/// complete, nothing is planned for it, it is never renamed, and no second album is made.
extension DecisionLifecycleTests {
    /// A name this version never makes: the old road trip compound and the old British date.
    static let oldEnglishName = "Iceland-Roadtrip, 12 July 2026"

    /// Applies the recommended English suggestions, then gives every album Albumist made the name
    /// an earlier version would have given it (also in Albumist's records, as that version left them).
    struct Made { let world: World, items: [ConfirmedProposal], oldNames: [CollectionID: String] }

    /// The same for a trip that was named after its region until E30-223.
    static let olderNames = [oldEnglishName, "Musterregion, Juli 2026"]

    func madeUnderOldNames(_ name: String = oldEnglishName) async throws -> Made {
        let w = try await world(language: .english)
        _ = try await w.pipeline.run()
        let items = acceptSafe(try #require(try await w.pipeline.latestProposals()))
        #expect(items.count >= 2)
        #expect(try await apply(items, in: w).status == .completed)
        var states = try await w.store.managedAlbums()
        var oldNames: [CollectionID: String] = [:]
        for index in states.indices where states[index].createdByAlbumist {
            let old = oldNames.isEmpty ? name : "\(name) (\(oldNames.count + 1))"
            try await w.library.renameCollection(states[index].albumID, to: old)
            states[index].lastKnownTitle = old
            oldNames[states[index].albumID] = old
        }
        #expect(oldNames.count >= 1)
        try await w.store.saveManagedAlbums(states)
        await w.reader.set(inventory: try await w.library.currentInventory())
        return Made(world: w, items: items, oldNames: oldNames)
    }

    /// Nothing planned, every album keeps its old name, and no album was added.
    func expectKept(_ w: World, _ items: [ConfirmedProposal], _ oldNames: [CollectionID: String], albumCount: Int,
                    sourceLocation: SourceLocation = #_sourceLocation) async throws {
        _ = try await w.pipeline.run()
        let next = try #require(try await w.pipeline.latestProposals(), sourceLocation: sourceLocation)
        for item in items {
            let match = next.matches[item.proposal.id]
            #expect(match?.status == .alreadyComplete, "\(item.proposal.title): \(String(describing: match?.status))",
                    sourceLocation: sourceLocation)
        }
        let inventory = try await w.library.currentInventory()
        let again = planner.makePlan(from: acceptSafe(next), inventory: inventory, overrides: OverrideSet(try await w.store.overrides()))
        #expect(again.steps.isEmpty, "would change: \(again.steps.map(\.operation))", sourceLocation: sourceLocation)
        for (id, old) in oldNames { #expect(inventory[id]?.title == old, sourceLocation: sourceLocation) }
        #expect(inventory.albums.count == albumCount, sourceLocation: sourceLocation)
    }

    @Test(arguments: olderNames) func anAlbumMadeUnderAnOlderNameStaysItsSuggestionsAlbum(_ name: String) async throws {
        let made = try await madeUnderOldNames(name)
        let w = made.world, items = made.items, oldNames = made.oldNames
        // The new names differ from the old ones: the names alone could not find the albums.
        #expect(!items.contains { $0.proposal.title == name })
        let states = try await w.store.managedAlbums()
        #expect(ManagedAlbumTracker().reconcile(states, with: try await w.library.currentInventory()).changes.isEmpty)
        try await expectKept(w, items, oldNames, albumCount: try await w.library.currentInventory().albums.count)
    }

    /// Without Albumist's records (lost with the database, before a restore): the photos in the
    /// album still find it, so no album is made twice under the new name.
    @Test(arguments: olderNames) func withoutRecordsTheContentStillFindsTheOldNamedAlbum(_ name: String) async throws {
        let made = try await madeUnderOldNames(name)
        let w = made.world, items = made.items, oldNames = made.oldNames
        try await w.store.saveManagedAlbums([])
        try await expectKept(w, items, oldNames, albumCount: try await w.library.currentInventory().albums.count)
    }
}
