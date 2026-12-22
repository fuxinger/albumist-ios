import Foundation
import Testing
import AlbumistCore
@testable import AlbumistEngine

/// U-01 (decision Fuchs 29.11.2026, changes the earlier ring decision): before the first album the first card said
/// "0 % · 0 von 176 Reisefotos sortiert" beside "Alle 247 Fotos analysiert". While nothing is
/// sorted and suggestions are open there is no ring; it comes with the first sorted photo, also
/// one sorted in part. "16 Vorschläge bereit · Ansehen" in its place went with A159, point 1 (one
/// number per thing): the page itself shows what to do next.
@Suite("First card before the first album (U-01)")
struct NothingSortedYetCardTests {
    static func progress(fully: Int = 0, partially: Int = 0, total: Int = 176) -> OrganizationStatusResolver.Progress {
        var p = OrganizationStatusResolver.Progress()
        p.total = total
        p.fully = fully
        p.partially = partially
        p.unorganized = total - fully - partially
        return p
    }

    static func card(_ p: OrganizationStatusResolver.Progress, open: Int, running: Bool = false, once: Bool = true,
                     recount: RecountState? = nil) -> SortedCountCard {
        SortedCountCard.make(.init(progress: p, recount: recount, settings: OrganizationSettings(), hasSuggestions: open > 0,
                                   analysisRunning: running, analysedOnce: once, openSuggestions: open))
    }

    @Test func nothingSortedWithOpenSuggestionsHasNoRing() {
        #expect(Self.card(Self.progress(), open: 16) == .nothingSortedYet)
        // Also while the first analysis still runs and suggestions came early.
        #expect(Self.card(Self.progress(), open: 3, running: true, once: false) == .nothingSortedYet)
    }

    @Test func theFirstSortedPhotoBringsTheRing() {
        guard case .ring(let ring) = Self.card(Self.progress(fully: 12), open: 15) else {
            Issue.record("no ring after the first album")
            return
        }
        #expect(ring.fully == 12 && ring.total == 176)
        guard case .ring = Self.card(Self.progress(partially: 4), open: 15) else {
            Issue.record("no ring with photos sorted in part")
            return
        }
    }

    /// Without open suggestions the count stays as before.
    @Test func withoutOpenSuggestionsTheCountStays() {
        guard case .ring(let ring) = Self.card(Self.progress(), open: 0) else {
            Issue.record("no ring without open suggestions")
            return
        }
        #expect(ring.fully == 0)
    }

    /// What came first stays first: no main area, a held count. "Nichts zu sortieren" only
    /// when no suggestion is open either.
    @Test func theEarlierCardsKeepTheirPlace() {
        var none = OrganizationSettings()
        none.primaryAreas = []
        let noArea = SortedCountCard.make(.init(progress: Self.progress(), settings: none, hasSuggestions: true,
                                                analysisRunning: false, analysedOnce: true, openSuggestions: 5))
        #expect(noArea == .noMainAreaChosen)
        guard case .nothingToSort = Self.card(Self.progress(total: 0), open: 0) else {
            Issue.record("nothing to sort lost its place")
            return
        }
        let held = RecountState(fully: 40, total: 176)
        #expect(Self.card(Self.progress(), open: 5, recount: held) == .recountWaiting(held))
    }

    /// The number is the start page's (`StartPage.openCount`), not the analysis' list: a
    /// suggestion picked for a preview or for "Anlegen", or changed under "Anpassen", is still
    /// open on the page, so it never shows "0 %" beside it (review Fable 29.11.). Set aside with "Nicht jetzt", complete, or in an area turned off, it is not.
    @Test func theCountIsTheStartPagesOpenCards() {
        func proposal(_ name: String, _ kind: ProposalKind) -> AlbumProposal {
            AlbumProposal(id: AlbumistID(name), kind: kind, title: name, assetIDs: [AssetID("\(name).0")])
        }
        let picked = proposal("Kyoto", .trip)
        let changed = proposal("Rom", .trip)
        let setAside = proposal("Split", .trip)
        let complete = proposal("Japan", .placeCollection(.country))
        let turnedOff = proposal("Belege", .screenshotCategory("receipts"))
        let decisions: [AlbumistID: ProposalDecision] = [
            picked.id: .createNew(title: nil, folderPath: nil),
            changed.id: .createNew(title: "Bella Roma", folderPath: ["Reisen"]),
            setAside.id: .reject,
        ]
        let all = [picked, changed, setAside, complete, turnedOff]
        let open = Set(all.filter { StartPage.isOpen(decision: decisions[$0.id], complete: $0.id == complete.id) }.map(\.id))
        let count = StartPage.openCount(proposals: all, open: open, areas: [.trips, .places])
        #expect(count == 2)
        #expect(Self.card(Self.progress(), open: count) == .nothingSortedYet)
        // Only the picked one left: still no ring at 0.
        let one = StartPage.openCount(proposals: [picked], open: [picked.id], areas: [.trips])
        #expect(Self.card(Self.progress(), open: one) == .nothingSortedYet)
    }

    /// A recount that ended lower says so under the ring ("Neu gezählt · Mehr dazu"): the ring
    /// stays then, also at 0, so the note is not lost (review Fable 29.11., K1).
    @Test func aLowerRecountKeepsTheRingAndItsNote() {
        let card = SortedCountCard.make(.init(progress: Self.progress(), settings: OrganizationSettings(), hasSuggestions: true,
                                              analysisRunning: false, analysedOnce: true, openSuggestions: 4, recounted: true))
        guard case .ring = card else {
            Issue.record("a lower recount lost its ring: \(card)")
            return
        }
    }

    /// Every photo of the main areas left out, but suggestions open in other areas (screenshots,
    /// documents): they are something to do, so never "Nichts zu sortieren" (coordinator 29.11.2026).
    @Test func openSuggestionsOutsideTheMainAreasComeBeforeNothingToSort() {
        #expect(Self.card(Self.progress(total: 0), open: 7) == .nothingSortedYet)
    }
}
