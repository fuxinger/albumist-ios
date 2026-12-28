import Foundation
import Testing
import AlbumistCore
@testable import AlbumistOwnerCheck
import AlbumistStore
import AlbumistTestSupport

/// The big self-test's real albums (A228, E30-164) in a library in memory: whatever happens, Photos ends as it was, or the trial says that
/// something is left and `tidyUp` takes it away. No photo and no album of the user is ever touched.
struct OwnerAlbumTrialTests {
    private static let photos = (0..<900).map { AssetID("p\($0)") }
    private static let own = [
        CollectionSnapshot(id: "folder", title: "Urlaube", kind: .folder, childIDs: ["mine"]),
        CollectionSnapshot(id: "mine", title: "Albumist Test 1", parentID: "folder", assetIDs: Set(photos.prefix(12))),
        CollectionSnapshot(id: "other", title: "Hochzeit", assetIDs: Set(photos.suffix(30))),
    ]
    private static let trips = [40, 700, 8, 120, 60].enumerated().map { index, count in
        AlbumProposal(id: AlbumistID("trip-\(index)"), kind: .trip, title: "Rom \(index)", assetIDs: Set(photos[(index * 20)..<(index * 20 + count)]))
    }

    private struct World {
        var library: InMemoryPhotoLibrary
        var trial: OwnerAlbumTrial
        var before: CollectionInventory

        init(_ collections: [CollectionSnapshot] = own, wrapped: ((InMemoryPhotoLibrary) -> any PhotoLibraryWriting)? = nil) async throws {
            library = InMemoryPhotoLibrary(assets: Set(photos), collections: collections)
            trial = try OwnerAlbumTrial(library: wrapped?(library) ?? library, journal: AlbumistStore(url: nil))
            before = await library.inventory
        }

        func writes() async -> Int { await library.writeCount }

        func isAsBefore() async -> Bool {
            let photos = await library.assets, now = await library.inventory
            return now == before && photos == Set(OwnerAlbumTrialTests.photos)
        }
    }

    @Test func everythingIsThereAndThenGone() async throws {
        let world = try await World()
        let outcome = await world.trial.run(Self.trips, build: "7")
        #expect(outcome.isSound && outcome.end == .whole && outcome.albums == 3, "\(outcome)")
        // The smallest, the one in the middle, and of the largest at most as many as one album gets.
        #expect(OwnerAlbumTrial.chosen(Self.trips).map(\.assetIDs.count) == [8, 60, 600])
        #expect(outcome.found.count == 5 && outcome.checks.allSatisfy { $0.count == 0 && $0.isFault && $0.how == nil })
        #expect(await world.isAsBefore())
        // It really was in Photos meanwhile.
        #expect(await world.writes() >= 8)
        // Once more right away.
        #expect(await world.trial.run(Self.trips, build: "7").isSound)
        #expect(await world.isAsBefore())
    }

    @Test func itDoesNothingWhereItMustNot() async throws {
        let taken = try await World([CollectionSnapshot(id: "his", title: "albumist  Test", kind: .folder)])
        #expect(await taken.trial.run(Self.trips, build: "7").end == .nameTaken)
        #expect(await taken.isAsBefore())
        #expect(await taken.writes() == 0)
        let closed = try await World()
        await closed.library.setWriteAllowed(false)
        #expect(await closed.trial.run(Self.trips, build: "7").end == .noAccess)
        let empty = try await World()
        #expect(await empty.trial.run([], build: "7").end == .noTrips)
        for world in [closed, empty] {
            #expect(await world.isAsBefore())
            #expect(await world.writes() == 0)
        }
    }

    /// The app ends after any of its writes, before or after Photos made them: a new start of the trial takes everything away.
    @Test(arguments: 0..<11, [false, true])
    func cutOffAnywhereNothingStays(_ writes: Int, _ afterApplying: Bool) async throws {
        let world = try await World()
        await world.library.setFailAfterWrites(writes, afterApplying: afterApplying)
        let outcome = await world.trial.run(Self.trips, build: "7")
        await world.library.setFailAfterWrites(nil)
        let isAsBefore = await world.isAsBefore()
        #expect(outcome.isLeft == !isAsBefore, "\(outcome)")
        if !isAsBefore { #expect(!outcome.isSound && outcome.checks.last?.count == 1) }
        try await world.trial.tidyUp()
        #expect(await world.isAsBefore(), "\(outcome)")
        #expect(await !world.trial.isLeft())
        #expect(await world.trial.run(Self.trips, build: "7").isSound)
    }

    /// iOS asks before it deletes albums, and he says no: that is said, and the next tap takes them away.
    @Test func hisNoIsKept() async throws {
        let world = try await World()
        await world.library.setDeletionBehavior(.declined, times: 1)
        let outcome = await world.trial.run(Self.trips, build: "7")
        #expect(outcome.end == .stopped && outcome.isLeft && (outcome.found[OwnerAlbumTrial.Rule.gone.rawValue] ?? 0) == 4, "\(outcome)")
        #expect(outcome.found[OwnerAlbumTrial.Rule.others.rawValue] == 0 && outcome.found[OwnerAlbumTrial.Rule.photos.rawValue] == 0)
        try await world.trial.tidyUp()
        #expect(await world.isAsBefore())
    }

    /// A photo he put into a test album meanwhile: that album is his now.
    @Test func whatHeAddedStays() async throws {
        let world = try await World()
        await world.library.setDeletionBehavior(.declined, times: 1)
        _ = await world.trial.run(Self.trips, build: "7")
        let extra = try #require(Self.photos.last)
        await world.library.userEdit { inventory in
            guard var album = inventory.albums.first(where: { $0.title == "Albumist Test 1" && $0.id != "mine" }) else { return }
            album.assetIDs.insert(extra)
            inventory.upsert(album)
        }
        try await world.trial.tidyUp()
        let left = await world.library.inventory.albums.filter { $0.title.hasPrefix(OwnerAlbumTrial.folder) && $0.id != "mine" }
        #expect(left.map(\.assetIDs) == [[extra]])
        #expect(await world.trial.isLeft())
    }

    /// A library that lacks a photo in the album, touches another album or loses a photo: each is found by its own rule.
    @Test(arguments: [Careless.Slip.lacksOne, .touchesAnother, .losesOne])
    func aPlantedFaultIsFound(_ slip: Careless.Slip) async throws {
        let world = try await World(wrapped: { Careless(library: $0, slip: slip) })
        let outcome = await world.trial.run(Self.trips, build: "7")
        let rule = switch slip {
        case .lacksOne: OwnerAlbumTrial.Rule.made
        case .touchesAnother: OwnerAlbumTrial.Rule.others
        case .losesOne: OwnerAlbumTrial.Rule.photos
        }
        #expect((outcome.found[rule.rawValue] ?? 0) > 0 && !outcome.isSound, "\(slip): \(outcome)")
    }

    /// Before Photos hears of anything: a plan that would touch an album that was there, or remove one that is not the trial's, is none.
    @Test func onlyItsOwnAlbumsMayBeInAPlan() async throws {
        let inventory = CollectionInventory(Self.own), trip = Self.trips[0], planner = OrganizationPlanner(rootFolderTitle: OwnerAlbumTrial.folder)
        func plan(_ decision: ProposalDecision) -> ChangePlan {
            planner.makePlan(from: [ConfirmedProposal(proposal: trip, decision: decision)], inventory: inventory)
        }
        #expect(OwnerAlbumTrial.onlyMakes(plan(.createNew(title: "Albumist Test 1", folderPath: []))))
        #expect(!OwnerAlbumTrial.onlyMakes(plan(.extendExisting("other"))) && !OwnerAlbumTrial.onlyMakes(plan(.reject)))
        #expect(!OwnerAlbumTrial.onlyMakes(plan(.renameExisting("other", newTitle: "Neu", extend: false))))
        #expect(!OwnerAlbumTrial.onlyMakes(OrganizationPlanner(rootFolderTitle: "Urlaube").makePlan(
            from: [ConfirmedProposal(proposal: trip, decision: .createNew(title: "A", folderPath: []))], inventory: inventory)))
        func undo(_ operations: [PlannedOperation]) -> ChangePlan {
            var plan = plan(.reject)
            plan.steps = operations.enumerated().map { PlanStep(id: "\($0)", operation: $1, sourceID: nil) }
            return plan
        }
        #expect(OwnerAlbumTrial.onlyRemoves(undo([.removeAssets(album: "new", assets: ["p1"]), .deleteCollection("new", title: "")]), ["new"]))
        #expect(!OwnerAlbumTrial.onlyRemoves(undo([.deleteCollection("new", title: ""), .deleteCollection("other", title: "")]), ["new"]))
        #expect(!OwnerAlbumTrial.onlyRemoves(undo([.addAssets(album: .existing("new"), assets: ["p1"])]), ["new"]))
        #expect(!OwnerAlbumTrial.onlyRemoves(undo([]), ["new"]))
    }

    @Test func theReportHasNumbersOnly() throws {
        let outcome = OwnerAlbumTrial.Outcome(made: Date(timeIntervalSince1970: 0), build: "7", end: .nameTaken)
        #expect(outcome.checks.count == 5 && outcome.checks.allSatisfy { $0.count == nil && $0.why == "a folder of that name was there" })
        let again = try JSONDecoder().decode(OwnerAlbumTrial.Outcome.self, from: JSONEncoder().encode(outcome))
        #expect(again == outcome)
    }
}

/// Photos with one slip.
struct Careless: PhotoLibraryWriting {
    enum Slip: Sendable { case lacksOne, touchesAnother, losesOne }

    let library: InMemoryPhotoLibrary
    let slip: Slip

    func canWrite() async -> Bool { await library.canWrite() }
    func currentInventory() async throws -> CollectionInventory { try await library.currentInventory() }
    func availableAssets(_ ids: [AssetID]) async throws -> Set<AssetID> { try await library.availableAssets(ids) }
    func createFolder(title: String, parent: CollectionID?) async throws -> CollectionID { try await library.createFolder(title: title, parent: parent) }
    func createAlbum(title: String, parent: CollectionID?) async throws -> CollectionID { try await library.createAlbum(title: title, parent: parent) }
    func addAssets(_ assets: [AssetID], to album: CollectionID) async throws {
        try await library.addAssets(slip == .lacksOne ? Array(assets.dropLast()) : assets, to: album)
        if slip == .touchesAnother { try await library.removeAssets(Array(await library.inventory["other"]?.assetIDs.sorted().prefix(1) ?? []), from: "other") }
        if slip == .losesOne { await library.userDeletesAssets(Set(assets.prefix(1))) }
    }
    func removeAssets(_ assets: [AssetID], from album: CollectionID) async throws { try await library.removeAssets(assets, from: album) }
    func renameCollection(_ id: CollectionID, to title: String) async throws { try await library.renameCollection(id, to: title) }
    func moveCollection(_ id: CollectionID, from oldParent: CollectionID?, to newParent: CollectionID?) async throws {
        try await library.moveCollection(id, from: oldParent, to: newParent)
    }
    func deleteCollection(_ id: CollectionID) async throws { try await library.deleteCollection(id) }
}
