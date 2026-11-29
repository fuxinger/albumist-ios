import Foundation
import Testing
import AlbumistCore
@testable import AlbumistEngine

/// U-01 (decision Fuchs 29.11.2026, changes the earlier ring decision): before the first album the first card said
/// "0 % · 0 von 176 Reisefotos sortiert" beside "Alle 247 Fotos analysiert". Now, while nothing
/// is sorted and suggestions are open, it says "16 Vorschläge bereit · Ansehen"; the ring comes
/// with the first sorted photo, also one sorted in part.
@Suite("First card before the first album (U-01)")
struct SuggestionsReadyCardTests {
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

    @Test func nothingSortedWithOpenSuggestionsNamesThem() {
        #expect(Self.card(Self.progress(), open: 16) == .suggestionsReady(16))
        // Also while the first analysis still runs and suggestions came early.
        #expect(Self.card(Self.progress(), open: 3, running: true, once: false) == .suggestionsReady(3))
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

    /// Without open suggestions there is nothing to name: the count stays as before.
    @Test func withoutOpenSuggestionsTheCountStays() {
        guard case .ring(let ring) = Self.card(Self.progress(), open: 0) else {
            Issue.record("no ring without open suggestions")
            return
        }
        #expect(ring.fully == 0)
    }

    /// What came first stays first: no main area, nothing to sort, a held count.
    @Test func theEarlierCardsKeepTheirPlace() {
        var none = OrganizationSettings()
        none.primaryAreas = []
        let noArea = SortedCountCard.make(.init(progress: Self.progress(), settings: none, hasSuggestions: true,
                                                analysisRunning: false, analysedOnce: true, openSuggestions: 5))
        #expect(noArea == .noMainAreaChosen)
        guard case .nothingToSort = Self.card(Self.progress(total: 0), open: 5) else {
            Issue.record("nothing to sort lost its place")
            return
        }
        let held = RecountState(fully: 40, total: 176)
        #expect(Self.card(Self.progress(), open: 5, recount: held) == .recountWaiting(held))
    }
}
