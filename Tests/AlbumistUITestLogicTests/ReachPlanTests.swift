import Foundation
#if canImport(CoreGraphics)
// CGRect is Equatable only through CoreGraphics' own module on Apple platforms, which Foundation
// alone does not make visible to SwiftPM's macOS build (CI 44862185266).
import CoreGraphics
#endif
import Testing
@testable import AlbumistUITestLogic

/// How the UI tests bring an element into the band where a tap lands on the page and where they tap it (`ReachPlan`,
/// used by `UITestScreens.Cards.reach` and `tapVisible`). The frames are those of test11 on the iPhone 18 Pro
/// (402 × 874 points): UI night 47968584243 (8.12.2026, red) and 48210837545 (9.12.2026, same app, map in 4.3 s).
@Suite("Reach and tap on the page")
struct ReachPlanTests {
    /// 8.12.: the atlas card stood at y -1059 under a navigation bar ending at y 116, the tap went to its middle at
    /// y -944 (off the screen, iOS took it as a tap on the status bar). The plan swipes down and never taps there.
    @Test func aCardAboveThePageIsSwipedDownAndNeverTappedOffTheScreen() {
        let card = CGRect(x: 16, y: -1059, width: 370, height: 230)
        #expect(ReachPlan.swipe(for: card, top: 116, bottom: 793, after: nil) == .down)
        #expect(ReachPlan.swipe(for: card, top: 116, bottom: 793, after: .down) == .down)
        #expect(ReachPlan.tapPoint(for: card, top: 116, bottom: 793, left: 0, right: 402) == nil)
    }

    /// 9.12.: the same card at y 238 under a large title ending at y 168: no swipe, the tap at its middle (y 353).
    @Test func aCardInTheBandIsTappedAtItsMiddle() throws {
        let card = CGRect(x: 16, y: 238.33, width: 370, height: 230)
        #expect(ReachPlan.swipe(for: card, top: 168, bottom: 793, after: nil) == nil)
        let point = try #require(ReachPlan.tapPoint(for: card, top: 168, bottom: 793, left: 0, right: 402))
        #expect(abs(point.x - 201) < 0.01)
        #expect(abs(point.y - 353.33) < 0.01)
    }

    /// An element under the tab bar goes up, also when only its lower edge is there; the part above the bar is tapped.
    @Test func anElementBelowGoesUpAndItsVisiblePartIsTapped() throws {
        #expect(ReachPlan.swipe(for: CGRect(x: 16, y: 900, width: 370, height: 230), top: 116, bottom: 793, after: nil) == .up)
        let partly = CGRect(x: 16, y: 700, width: 370, height: 230)
        #expect(ReachPlan.swipe(for: partly, top: 116, bottom: 793, after: .up) == .up)
        let point = try #require(ReachPlan.tapPoint(for: partly, top: 116, bottom: 793, left: 0, right: 402))
        #expect(abs(point.y - 746.5) < 0.01)
    }

    /// An element whose middle is under the navigation bar goes down; its visible part (24 points) can be tapped.
    @Test func anElementUnderTheNavigationBarGoesDown() throws {
        let row = CGRect(x: 16, y: 100, width: 370, height: 40)
        #expect(ReachPlan.swipe(for: row, top: 116, bottom: 793, after: nil) == .down)
        let point = try #require(ReachPlan.tapPoint(for: row, top: 116, bottom: 793, left: 0, right: 402))
        #expect(abs(point.y - 128) < 0.01)
    }

    /// A thin element right under the navigation bar at the page's top (a section's "Alle N") is in the band: a swipe
    /// down there would pull the page to refresh. It is tapped at its middle.
    @Test func aThinElementUnderTheBarIsNotSwipedDown() throws {
        let all = CGRect(x: 16, y: 170, width: 120, height: 20)
        #expect(ReachPlan.swipe(for: all, top: 168, bottom: 793, after: nil) == nil)
        let point = try #require(ReachPlan.tapPoint(for: all, top: 168, bottom: 793, left: 0, right: 402))
        #expect(abs(point.y - 180) < 0.01)
    }

    /// Whatever `swipe` leaves in place (neither below nor above) can be tapped: the two agree for every frame.
    @Test func whatNeedsNoSwipeCanBeTapped() {
        for y in stride(from: -400.0, through: 1000.0, by: 7.0) {
            for height in [10.0, 20.0, 30.0, 44.0, 60.0, 230.0, 600.0] {
                let frame = CGRect(x: 16, y: y, width: 370, height: height)
                guard ReachPlan.swipe(for: frame, top: 168, bottom: 793, after: nil) == nil,
                      frame.maxY <= 793, frame.minY >= 168 || frame.midY >= 168 + ReachPlan.minimumVisible else { continue }
                #expect(ReachPlan.tapPoint(for: frame, top: 168, bottom: 793, left: 0, right: 402) != nil, "y \(y), height \(height)")
            }
        }
    }

    /// Never back the other way: an element taller than the band that went too far stays where it is, and one that is
    /// below and above at once is not swiped at all.
    @Test func aTurnEndsTheSwiping() {
        let tall = CGRect(x: 0, y: -350, width: 402, height: 900)
        #expect(ReachPlan.swipe(for: tall, top: 116, bottom: 793, after: nil) == .down)
        #expect(ReachPlan.swipe(for: tall, top: 116, bottom: 793, after: .up) == nil)
        let bothSides = CGRect(x: 0, y: -600, width: 402, height: 1400)
        #expect(ReachPlan.swipe(for: bothSides, top: 116, bottom: 793, after: nil) == nil)
    }

    /// An element without size (not laid out yet) asks for up, as a lazy page builds what comes next below; it is never
    /// tapped.
    @Test func anElementWithoutSizeGoesUpAndIsNotTapped() {
        #expect(ReachPlan.swipe(for: .zero, top: 116, bottom: 793, after: nil) == .up)
        #expect(ReachPlan.tapPoint(for: .zero, top: 116, bottom: 793, left: 0, right: 402) == nil)
    }

    /// A card that peeks in from the side of a shelf is tapped on its part on the screen, one off the screen not at all.
    @Test func theTapStaysOnTheScreenSideways() throws {
        let peeking = CGRect(x: 300, y: 300, width: 200, height: 100)
        let point = try #require(ReachPlan.tapPoint(for: peeking, top: 116, bottom: 793, left: 0, right: 402))
        #expect(abs(point.x - 351) < 0.01)
        #expect(abs(point.y - 350) < 0.01)
        #expect(ReachPlan.tapPoint(for: CGRect(x: -500, y: 300, width: 200, height: 100), top: 116, bottom: 793, left: 0, right: 402) == nil)
    }

    /// A thin element needs only its own height in the band, but not less: half a row under the bar is not tapped.
    @Test func aThinElementNeedsItsWholeHeight() {
        #expect(ReachPlan.tapPoint(for: CGRect(x: 16, y: 300, width: 370, height: 10), top: 116, bottom: 793, left: 0, right: 402) != nil)
        #expect(ReachPlan.tapPoint(for: CGRect(x: 16, y: 111, width: 370, height: 10), top: 116, bottom: 793, left: 0, right: 402) == nil)
    }

    /// UI run 50941872334 (22.12.2026): the shelf "Deine Reisen" began at y 560 under a tall hero, its lower part under the
    /// tab bar; one swipe took it to the navigation bar. A drag goes just the way it lacks, both ways, and then rests.
    @Test func aDragBringsAnElementBetweenTheBars() throws {
        let top: CGFloat = 116, bottom: CGFloat = 791
        for start in [CGFloat(560), 700, 1_100, 30, -139, -600] {
            var frame = CGRect(x: 0, y: start, width: 402, height: 255)
            var drags = 0
            while let way = ReachPlan.drag(for: frame, top: top, bottom: bottom) {
                #expect(abs(way) <= (bottom - top) * 0.7 && way != 0)
                frame.origin.y += way
                drags += 1
                try #require(drags <= 3, "from \(start) it does not come to rest: \(frame)")
            }
            #expect(frame.minY >= top - ReachPlan.near && frame.maxY <= bottom + ReachPlan.near, "from \(start) to \(frame)")
            #expect(ReachPlan.tapPoint(for: frame, top: top, bottom: bottom, left: 0, right: 402) != nil)
        }
    }

    /// Night run 51261275913 (23.12.2026, Z447): one swipe flung the first card up to y -163, `reach` does not turn back, and
    /// the long press at its middle went off the screen. No press there, and one drag brings it wholly under the bar.
    @Test func aCardFlungUnderTheNavigationBarComesBack() throws {
        var card = CGRect(x: 16, y: -163, width: 266, height: 282)
        #expect(ReachPlan.swipe(for: card, top: 116, bottom: 791, after: .up) == nil)
        #expect(card.midY < 0 && ReachPlan.tapPoint(for: card, top: 116, bottom: 791, left: 0, right: 402) == nil)
        card.origin.y += try #require(ReachPlan.drag(for: card, top: 116, bottom: 791))
        #expect(card.minY == 116 && ReachPlan.drag(for: card, top: 116, bottom: 791) == nil)
    }

    /// An element between the bars, or within a finger's slop of them, is not dragged; nor one without a size. One taller
    /// than the band comes in until its other edge would leave, and rests there.
    @Test func aDragStopsWhereNothingIsWon() {
        #expect(ReachPlan.drag(for: CGRect(x: 0, y: 300, width: 402, height: 255), top: 116, bottom: 791) == nil)
        #expect(ReachPlan.drag(for: CGRect(x: 0, y: 546, width: 402, height: 255), top: 116, bottom: 791) == nil)
        #expect(ReachPlan.drag(for: .zero, top: 116, bottom: 791) == nil)
        var tall = CGRect(x: 0, y: 400, width: 402, height: 900)
        while let way = ReachPlan.drag(for: tall, top: 116, bottom: 791) { tall.origin.y += way }
        #expect(tall.minY == 116)
    }
}
