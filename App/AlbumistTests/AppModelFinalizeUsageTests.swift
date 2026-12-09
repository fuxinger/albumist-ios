import Foundation
import Testing
import AlbumistCore
import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport
@testable import Albumist

/// The free albums a plan used are counted by the end of the plan, `AppModel.finalize` (second
/// review of S6, Fable, round 1: `AppModelPurchaseTests` recorded the usage itself, so deleting
/// the count in `finalize` left every test green). Here the plan's end goes through `finalize`
/// on a temporary database and `Purchases` on defaults of their own (`AppModel.freeAlbums`), and
/// the count must follow from it alone; a second `finalize` of the same plan counts nothing
/// more. The source rule (where the count stands, before the store write) is Linux
/// `FinalizeUsageSourceTests`. A break it catches: `settleFreeAlbums` no longer recording usage,
/// or `finalize` no longer calling it.
@Suite("AppModel: the end of a plan counts its free albums", .serialized)
@MainActor
struct AppModelFinalizeUsageTests {
    private let newAlbum = ProposalDecision.createNew(title: nil, folderPath: nil)

    func suggestion(_ id: String, photos: Int) -> AlbumProposal {
        AlbumProposal(id: AlbumistID(id), kind: .trip, title: id, folderPath: ["Reisen"],
                      assetIDs: Set((0..<photos).map { AssetID("\(id)-\($0)") }))
    }

    /// Two new albums, every step done, as the executor hands back a finished plan.
    func finishedPlan() -> ChangePlan {
        let confirmed = [suggestion("Rom", photos: 4), suggestion("Wien", photos: 3)].map {
            ConfirmedProposal(proposal: $0, decision: newAlbum)
        }
        var plan = OrganizationPlanner(rootFolderTitle: "").makePlan(from: confirmed, inventory: CollectionInventory())
        for index in plan.steps.indices {
            plan.steps[index].state = .succeeded(createdID: CollectionID("made-\(index)"), verifiedAt: Date())
        }
        plan.status = .completed
        return plan
    }

    /// A model on a temporary database in `dir`, counting in a purchase state of its own.
    func counting(in dir: URL) throws -> (model: AppModel, purchases: Purchases) {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try AlbumistStore(url: dir.appendingPathComponent("albumist.sqlite"))
        let model = AppModel()
        let pipeline = AnalysisPipeline(store: store, reader: InMemoryLibraryReader(assets: []), analyzer: FakeContentAnalyzer(),
                                        geocoder: nil, map: nil, conditions: FakeConditions(), settings: model.settings)
        model.attachForTesting(store: store, pipeline: pipeline)
        let purchases = Purchases(defaults: UserDefaults(suiteName: "albumist-tests-\(UUID().uuidString)")!)
        model.freeAlbums = purchases
        return (model, purchases)
    }

    @Test func finalizeRecordsTheFreeAlbumsThePlanUsed() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-finalize-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let (model, purchases) = try counting(in: dir)
        let before = purchases.remainingFreeAlbums

        let plan = finishedPlan()
        let used = plan.freeAlbumUse(applied: true)
        #expect(used == 2)
        // Whatever `finalize` stores afterwards (it asks Photos for the albums, which a test
        // host may refuse), the count comes first and from it alone.
        _ = await model.finalize(plan)
        #expect(purchases.remainingFreeAlbums == before - used, "finalize did not count the free albums the plan used")
        // At the next launch the same plan may be finalized again: nothing is counted twice.
        _ = await model.finalize(plan)
        #expect(purchases.remainingFreeAlbums == before - used, "a second finalize of the same plan counted again")
    }

    /// Audit 9.12.2026, KAUF-03: a later plan that only adds photos to an album the free albums counted already costs
    /// nothing, through `finalize` (counted per album, `FreeAlbumLedger`); the rule itself is Linux `FreeAlbumPerAlbumTests`.
    @Test func addingPhotosToACountedAlbumCostsNothing() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-finalize-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let (model, purchases) = try counting(in: dir)
        let before = purchases.remainingFreeAlbums
        let first = finishedPlan()
        _ = await model.finalize(first)
        #expect(purchases.remainingFreeAlbums == before - 2)
        let romStep = try #require(first.steps.firstIndex {
            if case .createAlbum(_, let title, _) = $0.operation { title == "Rom" } else { false }
        })
        let rom = CollectionID("made-\(romStep)")
        #expect(first.freeAlbums(applied: true).albums.contains(rom.rawValue))

        // Photos added to "Rom" by a plan of its own.
        let inventory = CollectionInventory([CollectionSnapshot(id: rom, title: "Rom", assetIDs: [AssetID("Rom-0")])])
        var more = OrganizationPlanner(rootFolderTitle: "").makePlan(
            from: [ConfirmedProposal(proposal: suggestion("Rom", photos: 6), decision: .extendExisting(rom))], inventory: inventory)
        for index in more.steps.indices {
            more.steps[index].state = .succeeded(createdID: nil, verifiedAt: Date())
        }
        more.status = .completed
        #expect(more.freeAlbums(applied: true).albums == [rom.rawValue] && more.freeAlbums(applied: true).new == 0)
        _ = await model.finalize(more)
        #expect(purchases.remainingFreeAlbums == before - 2, "adding photos to a counted album cost a free album")
    }
}
