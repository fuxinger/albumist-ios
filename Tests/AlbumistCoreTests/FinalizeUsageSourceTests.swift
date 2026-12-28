import Foundation
import Testing
import AlbumistTestSupport

/// Where the app counts the free albums a plan used (second review of S6, Fable, round 1): the
/// end of every plan, `AppModel.finalize`, settles them first, before Photos is asked and before
/// the store write, so a crash in between is completed at the next launch; the settling records
/// the usage of an applied plan and gives it back after a completed undo. The behaviour through
/// `finalize`: AlbumistTests `AppModelFinalizeUsageTests`. Breaks this catches: the count removed
/// from `settleFreeAlbums`, or `finalize` no longer settling (or settling after the store write).
@Suite("The end of a plan counts its free albums: where the app does it")
struct FinalizeUsageSourceTests {
    static let file = "App/Albumist/Model/AppModel.swift"

    @Test func finalizeSettlesTheFreeAlbumsBeforeAnythingElse() throws {
        let source = AppSource.code(try AppSource.read(Self.file))
        let finalize = try #require(AppSource.body(of: "func finalize(_ result: ChangePlan)", in: source), "no finalize")
        let settle = try #require(finalize.range(of: "try await settleFreeAlbums(result)"), "finalize does not settle the free albums")
        for later in ["library.currentInventory()", "store.finalize("] {
            let at = try #require(finalize.range(of: later), "finalize no longer has \(later)")
            #expect(settle.lowerBound < at.lowerBound, "the free albums are settled after \(later)")
        }
    }

    @Test func settlingRecordsAnAppliedPlanAndGivesBackAnUndo() throws {
        let source = AppSource.code(try AppSource.read(Self.file))
        let settle = try #require(AppSource.body(of: "private func settleFreeAlbums(", in: source), "no settleFreeAlbums")
        // Counted per album (audit 9.12.2026, KAUF-03): adding photos to an album counted already costs nothing.
        #expect(settle.contains("freeAlbums.recordUsage(plan: result.id, use: result.freeAlbums(applied: true))"))
        #expect(settle.contains("freeAlbums.returnUsage(plan: executed.id, albums: executed.freeAlbumUse(applied: true))"))
        // "Rückgängig machen" on one album (BEFUNDE Z641): the album gives its place back, and takes it again once it is back.
        #expect(settle.contains("if let original = result.reverts { freeAlbums.takeAgain(result, undoing: original) }"))
        #expect(settle.contains("freeAlbums.letGo(of: ManagedAlbumTracker().ended(by: result, in: states, inventory: inventory), by: result.id)"))
        #expect(source.contains("var freeAlbums: Purchases = .shared"), "the app counts in another purchase state than Purchases.shared")
    }
}
