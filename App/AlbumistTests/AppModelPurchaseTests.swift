import Foundation
import Testing
import AlbumistCore
import AlbumistEngine
@testable import Albumist

/// AlbumistLockedUITests.test7_LockedPlanOffersTheFreeAlbumsLeft without a screen (rebuild stage
/// S6, plan of 26.11.2026 section 4): one free album left, a plan of several suggestions shows the
/// unlock card instead of "Jetzt anlegen", "Die ersten 1 jetzt kostenlos anlegen" shrinks the plan
/// to the free album (`AppModel.keepFirst`), the plan says "noch 0 von 10 kostenlosen Alben", and
/// once it ran no free album is left. The rule of the free albums is `FreeAlbumLedger` (Linux,
/// PurchaseRulesTests), the count of a plan `ChangePlan.freeAlbumUse` (Linux); here the app's
/// `Purchases` and `AppModel` that the plan's screen asks. The purchase sheet itself is still
/// opened on the simulator by AlbumistLockedUITests.test8. A break it catches: `keepFirst` keeping
/// the smallest suggestions, or none given back (the plan would still need the unlock).
@Suite("AppModel: a locked plan keeps the free albums left")
@MainActor
struct AppModelPurchaseTests {
    private let newAlbum = ProposalDecision.createNew(title: nil, folderPath: nil)

    /// `Purchases` on defaults of its own, with `used` of the ten free albums used.
    func purchases(used: Int) -> Purchases {
        let defaults = UserDefaults(suiteName: "albumist-tests-\(UUID().uuidString)")!
        let purchases = Purchases(defaults: defaults)
        purchases.recordUsage(plan: AlbumistID("earlier"), albums: used)
        return purchases
    }

    func suggestion(_ id: String, photos: Int) -> AlbumProposal {
        AlbumProposal(id: AlbumistID(id), kind: .trip, title: id, folderPath: ["Reisen"],
                      assetIDs: Set((0..<photos).map { AssetID("\(id)-\($0)") }))
    }

    /// The model with three suggestions picked for one preview, as "N Alben anlegen" opens it.
    struct Preview {
        let model: AppModel
        let selection: AppModel.PreviewSelection
        let picked: [AlbumProposal]
    }

    func preview() -> Preview {
        let model = AppModel()
        let picked = [suggestion("Rom", photos: 20), suggestion("Paris", photos: 12), suggestion("Wien", photos: 5)]
        model.snapshot = ProposalSnapshot(generatedAt: Date(), scope: .all, proposals: picked, matches: [:])
        let selection = model.selectForPreview(picked.map { ($0, newAlbum) })
        return Preview(model: model, selection: selection, picked: picked)
    }

    /// The plan the preview makes of what it plans, as `buildPlan` does it (no Photos here).
    func plan(_ model: AppModel, _ selection: AppModel.PreviewSelection) -> ChangePlan {
        let confirmed = model.plannedProposals(in: selection).map { ConfirmedProposal(proposal: $0, decision: newAlbum) }
        return OrganizationPlanner(rootFolderTitle: "").makePlan(from: confirmed, inventory: CollectionInventory())
    }

    @Test func aPlanOverTheFreeAlbumsShrinksToTheOneLeft() async {
        let purchases = purchases(used: Purchases.freeAlbumLimit - 1)
        #expect(purchases.remainingFreeAlbums == 1)
        let opened = preview()
        let (model, selection, picked) = (opened.model, opened.selection, opened.picked)
        let full = plan(model, selection)
        #expect(full.freeAlbumUse(applied: false) == 3)
        // "A plan with 3 albums and 1 free albums left shows no unlock card" (PlanReviewView's
        // obstacle `.unlock`, and no "Jetzt anlegen").
        #expect(!purchases.allows(albums: full.freeAlbumUse(applied: false)))

        // "Die ersten 1 jetzt kostenlos anlegen": the biggest suggestion stays, the others are
        // given back as if never picked (they stay open, "laufen dir nicht weg").
        _ = await model.keepFirst(purchases.remainingFreeAlbums, in: selection)
        #expect(model.plannedProposals(in: selection).map(\.id) == [picked[0].id])
        #expect(model.decisions[picked[1].id] == nil)
        #expect(model.decisions[picked[2].id] == nil)
        let kept = plan(model, selection)
        let used = kept.freeAlbumUse(applied: false)
        #expect(used == 1)
        #expect(purchases.allows(albums: used), "The plan within the free albums cannot be applied")
        // "Kostenlos. Danach hast du noch 0 von 10 kostenlosen Alben."
        #expect(purchases.remainingFreeAlbums - used == 0)

        // As if the plan ran: recorded here by hand, so this checks only what is left afterwards.
        // That `AppModel.finalize` records it is AppModelFinalizeUsageTests (and FinalizeUsageSourceTests).
        purchases.recordUsage(plan: kept.id, albums: used)
        #expect(purchases.remainingFreeAlbums == 0)
        #expect(!purchases.allows(albums: 1))
    }

    /// "A plan with 1 albums shows the unlock card although 1 free albums are left": a plan that
    /// fits the free albums is never locked.
    @Test func aPlanWithinTheFreeAlbumsIsNotLocked() {
        let purchases = purchases(used: Purchases.freeAlbumLimit - 3)
        let opened = preview()
        let (model, selection) = (opened.model, opened.selection)
        #expect(purchases.allows(albums: plan(model, selection).freeAlbumUse(applied: false)))
    }
}
