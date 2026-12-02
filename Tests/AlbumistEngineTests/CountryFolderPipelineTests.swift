import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// E30-23 through the analysis, with albums made before it: they stay where they are and get
/// the new photos; Albumist never makes a second album of the same place next to them.
@Suite("Trips in the folder of their country, with albums from before")
struct CountryFolderPipelineTests {
    /// The photos of `munichAndRome` taken in Rome, by trip.
    static func romePhotos() -> (first: Set<AssetID>, second: Set<AssetID>) {
        var lib = LibraryBuilder()
        HomePipelineTests.munichAndRome(&lib)
        let rome = lib.assets.filter { $0.usableLocation.map { GeoMath.distance($0, Fixture.Places.rome) < 10_000 } ?? false }
        let first = rome.filter { ($0.creationDate ?? .distantFuture) < Fixture.date("2026-01-01") }
        return (Set(first.map { $0.id }), Set(rome.map { $0.id }).subtracting(first.map { $0.id }))
    }

    /// The album of the Rome visits Albumist made before E30-23 lies in "Reisen" itself and holds
    /// the first trip. Now Rome's album belongs in "Reisen › Italien": the suggestion "Rom" fills
    /// the old album where it is (with towns on, the standard, and without them), it never makes
    /// a second "Rom"; the trips are albums of their own in Italy's folder, and no "Italien" is made.
    @Test(arguments: [true, false])
    func theOldAlbumOfAPlaceGetsTheNewPhotosWhereItIs(towns: Bool) async throws {
        let rome = Self.romePhotos()
        #expect(rome.first.count == 48 && rome.second.count == 30)
        let folder = CollectionSnapshot(id: "reisen", title: "Reisen", kind: .folder, childIDs: ["album-rom"])
        let album = CollectionSnapshot(id: "album-rom", title: "Rom", parentID: "reisen", assetIDs: rome.first)
        let s = try HomePipelineTests().setup(HomePipelineTests.munichAndRome, inventory: CollectionInventory([folder, album]))
        try await s.store.saveManagedAlbums([ManagedAlbumState(albumID: "album-rom", sourceID: AlbumistID("rome-visits-before"), lastKnownTitle: "Rom",
                                                               lastKnownParentID: "reisen", lastKnownMembers: rome.first,
                                                               addedByAlbumist: rome.first, createdByAlbumist: true)])
        var settings = s.settings
        settings.places.includesCities = towns
        await s.pipeline.update(settings: settings)
        _ = try await s.pipeline.run()
        let snapshot = try #require(try await s.pipeline.latestProposals())

        let named = snapshot.proposals.filter { $0.title == "Rom" }
        #expect(named.count == 1, "\(named.map(\.kind))")
        let place = try #require(named.first)
        #expect(place.assetIDs == rome.first.union(rome.second))
        #expect(place.madeOfTrips == !towns, "with towns the town's own album, without them the album of the visits")
        let match = try #require(snapshot.matches[place.id])
        #expect(match.status == .extendable)
        #expect(match.best?.albumID == "album-rom")
        // Nothing else is put into the old album, and nothing else is called "Rom".
        #expect(!snapshot.proposals.contains { $0.id != place.id && snapshot.matches[$0.id]?.best?.albumID == "album-rom"
                    && [.extendable, .alreadyComplete].contains(snapshot.matches[$0.id]?.status) })
        let trips = snapshot.proposals.filter { $0.kind == .trip }
        #expect(trips.map(\.title).sorted() == ["Rom, April 2026", "Rom, Mai 2025"])
        #expect(trips.allSatisfy { $0.folderPath == ["Reisen", "Italien"] && snapshot.matches[$0.id]?.status == .newAlbumRequired })
        #expect(!snapshot.proposals.contains { $0.title == "Italien" })
        #expect(snapshot.withheld.map(\.title) == ["Italien"])
    }

    /// "Rückgängig machen" as the app plans it (`AppModel.undo`): from the album records and from
    /// the folders the journal says Albumist made (`collectionsMadeByAlbumist`). Two changes fill
    /// "Reisen › Italien"; taken back in the order they were made, nothing is left behind.
    @Test func theAppsUndoLeavesNoEmptyFolderOfAlbumistsBehind() async throws {
        let store = try AlbumistStore(url: nil)
        let library = InMemoryPhotoLibrary(assets: Set((0..<40).map { AssetID("a-\($0)") }))
        let planner = OrganizationPlanner(rootFolderTitle: "", chunkSize: 50)
        var records: [ManagedAlbumState] = []
        func run(_ id: String, _ title: String, _ range: Range<Int>) async throws -> ChangePlan {
            let proposal = AlbumProposal(id: AlbumistID(id), kind: .trip, title: title, folderPath: ["Reisen", "Italien"],
                                         assetIDs: Set(range.map { AssetID("a-\($0)") }))
            var plan = planner.makePlan(from: [ConfirmedProposal(proposal: proposal, decision: .createNew(title: nil, folderPath: nil))],
                                        inventory: try await library.currentInventory())
            plan.confirmedAt = Date()
            plan.status = .confirmed
            let done = try await ChangeExecutor(library: library, store: store).execute(plan)
            #expect(done.status == .completed)
            records = ManagedAlbumTracker().record(done, into: records, inventory: try await library.currentInventory())
            return done
        }
        func undo(_ executed: ChangePlan) async throws {
            var plan = UndoPlanner().undoPlan(for: executed, albums: records, current: try await library.currentInventory(),
                                              foldersByAlbumist: try await store.collectionsMadeByAlbumist(), earlierUndos: [])
            plan.confirmedAt = Date()
            plan.status = .confirmed
            let done = try await ChangeExecutor(library: library, store: store).execute(plan)
            #expect(done.status == .completed)
            records = ManagedAlbumTracker().record(done, into: records, inventory: try await library.currentInventory())
        }
        let first = try await run("r1", "Rom, Mai 2024", 0..<10)
        let second = try await run("r2", "Rom, September 2025", 10..<20)
        let folders = try await library.currentInventory().folders.map(\.id)
        #expect(folders.count == 2)
        #expect(try await store.collectionsMadeByAlbumist().isSuperset(of: folders))
        try await undo(first)
        #expect(try await library.currentInventory().collections.count == 3)
        try await undo(second)
        #expect(try await library.currentInventory().collections.isEmpty)
    }
}
