import Testing
@testable import AlbumistCore

/// The light under a page's bar while the page scrolls (E30-148; blind review of 24.12.2026, S1: it went after six points).
@Suite("Page light under the bar")
struct PageLightWayTests {
    @Test func itStaysWhileThePhotoIsThere() {
        for scrolled in stride(from: 1.0, through: 176, by: 5) {
            let way = PageLightWay(scrolled: scrolled, photo: 321)
            #expect(way.isUnderBar && way.gone == 0 && !way.isOver, "\(scrolled)")
        }
    }

    @Test func itLeavesWithTheLastPartOfThePhoto() {
        var last = 0.0
        for scrolled in stride(from: 176.0, through: 321, by: 1) {
            let way = PageLightWay(scrolled: scrolled, photo: 321)
            #expect(way.gone >= last, "\(scrolled): it comes back")
            last = way.gone
        }
        #expect(PageLightWay(scrolled: 250, photo: 321).gone > 0.4 && PageLightWay(scrolled: 250, photo: 321).gone < 0.6)
        #expect(!PageLightWay(scrolled: 315, photo: 321).isOver)
        #expect(PageLightWay(scrolled: 321, photo: 321).isOver && PageLightWay(scrolled: 5_000, photo: 321).isOver)
    }

    /// At its place, or pulled down, the photo carries its light itself.
    @Test func atTheTopNothingLiesUnderTheBar() {
        for scrolled in [-120.0, -1, 0, 0.3] {
            let way = PageLightWay(scrolled: scrolled, photo: 321)
            #expect(way == PageLightWay(), "\(scrolled)")
        }
    }

    /// Scrolling through the whole photo draws the bar's light a few dozen times at most.
    @Test func itChangesInSteps() {
        let ways = Set(stride(from: 0.0, through: 400, by: 0.25).map { PageLightWay(scrolled: $0, photo: 321) })
        #expect(ways.count <= 26, "\(ways.count)")
    }

    @Test func aPageWithoutAPhotoHasNone() {
        #expect(PageLightWay(scrolled: 0, photo: 0) == PageLightWay())
        #expect(PageLightWay(scrolled: 10, photo: 0).isOver)
    }
}
