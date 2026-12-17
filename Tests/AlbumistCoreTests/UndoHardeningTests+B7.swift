import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

extension UndoHardeningTests {
    /// B7-01 (A148 mutation probe; P2-07): the first open step of a resumed plan may have run before the journal lost
    /// its entry. In the user's own album, the photos of that step already there cannot be proven Albumist's: they are
    /// unclear, the undo leaves them in the album, and the app names them (`UndoRemainder`). Here the user put two of
    /// them into "Sommer" while the app was ended; the undo takes out only what Albumist added.
    @Test func photosAlreadyInTheUsersAlbumAtTheFirstOpenStepStayAfterTheUndo() async throws {
        let library = representativeLibrary()
        let plan = representativePlan(try await library.currentInventory())
        // The app ends at the save that would mark the add to "Sommer" as running: on the next launch it is the first
        // open step, and nothing tells whether it ran.
        let store = DyingPlanStore { plan in
            plan.steps.contains { step in
                guard case .addAssets(.existing("sommer"), _) = step.operation, case .running = step.state else { return false }
                return true
            }
        }
        _ = try? await ChangeExecutor(library: library, store: store).execute(plan)
        let interrupted = try #require(await store.saved.last)
        let usersOwn = ids("a", 100..<102)
        await library.userEdit { inv in
            var sommer = inv["sommer"]!
            sommer.assetIDs.formUnion(usersOwn)
            inv.upsert(sommer)
        }
        let resumed = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(interrupted)
        #expect(Set(resumed.record?.unclear.values.flatMap { $0 } ?? []) == usersOwn)
        let undo = confirmed(UndoPlanner().undoPlan(for: resumed, current: try await library.currentInventory()))
        _ = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(undo)
        let inv = try await library.currentInventory()
        #expect(inv["sommer"]?.assetIDs == Self.ownPhotos.union(usersOwn))
        #expect(!UndoRemainder(plan: resumed, current: inv).isEmpty)
    }
}
