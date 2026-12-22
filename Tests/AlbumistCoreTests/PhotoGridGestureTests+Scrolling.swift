import Foundation
import Testing
@testable import AlbumistCore

/// The grid scrolls by itself near an edge while a finger drags (`PhotoGridGestureTests`).
extension PhotoGridGestureTests {
    // MARK: Scrolling by itself

    /// Near the top or bottom edge of what is visible the grid scrolls by itself, faster the
    /// closer the finger is to the edge, at the fastest at it and beyond (over a bar); in the
    /// middle it stands still.
    @Test func nearAnEdgeTheGridScrollsFasterTheCloserTheFinger() {
        let top = 100.0, bottom = 800.0
        #expect(PhotoGridAutoScroll.speed(y: 450, top: top, bottom: bottom) == 0)
        #expect(PhotoGridAutoScroll.speed(y: top + PhotoGridAutoScroll.edge, top: top, bottom: bottom) == 0)
        var last = 0.0
        for y in stride(from: bottom - PhotoGridAutoScroll.edge + 1, through: bottom, by: 4) {
            let speed = PhotoGridAutoScroll.speed(y: y, top: top, bottom: bottom)
            #expect(speed > last, "\(y)")
            last = speed
        }
        #expect(PhotoGridAutoScroll.speed(y: bottom, top: top, bottom: bottom) == PhotoGridAutoScroll.fastest)
        #expect(PhotoGridAutoScroll.speed(y: bottom + 60, top: top, bottom: bottom) == PhotoGridAutoScroll.fastest)
        #expect(PhotoGridAutoScroll.speed(y: top + 10, top: top, bottom: bottom) < 0, "up")
        #expect(PhotoGridAutoScroll.speed(y: top - 30, top: top, bottom: bottom) == -PhotoGridAutoScroll.fastest)
        // Smooth from a standstill: the first points into the zone barely move it.
        #expect(PhotoGridAutoScroll.speed(y: bottom - PhotoGridAutoScroll.edge + 2, top: top, bottom: bottom) < 5)
        // Symmetric.
        #expect(PhotoGridAutoScroll.speed(y: top + 20, top: top, bottom: bottom) == -PhotoGridAutoScroll.speed(y: bottom - 20, top: top, bottom: bottom))
    }

    /// The edges' zones begin where the bars end. "Unsortiert" insets its content by the bars, and the scroll view's
    /// own space ends there; a suggestion's cover reaches up under them (no content inset at the top), and they cover
    /// it all the same. The numbers as iOS 27.2 gave them on the iPhone 18 Pro, 874 pt high (Z358).
    @Test func theEdgesAreWhereTheBarsEnd() throws {
        // "Unsortiert": the navigation bar above, the tab bar below, both outside the scroll view's own space.
        #expect(PhotoGridAutoScroll.seenArea(height: 675, insetTop: 116, insetBottom: 83, safeTop: 116, safeBottom: 83) == 0...675)
        // A trip while photos are picked: its cover under the status bar and the bar's buttons, the toolbar below.
        let trip = try #require(PhotoGridAutoScroll.seenArea(height: 788, insetTop: 0, insetBottom: 86, safeTop: 116, safeBottom: 86))
        #expect(trip == 116...788)
        #expect(PhotoGridAutoScroll.speed(y: 126, top: trip.lowerBound, bottom: trip.upperBound) < 0, "just below the bar scrolls up")
        #expect(PhotoGridAutoScroll.speed(y: 198, top: trip.lowerBound, bottom: trip.upperBound) == 0)
        // A safe area larger than the inset covers the rest of the scroll view's own space.
        #expect(PhotoGridAutoScroll.seenArea(height: 791, insetTop: 0, insetBottom: 83, safeTop: 103, safeBottom: 100) == 103...774)
        // Nothing to see, or the page not laid out yet.
        #expect(PhotoGridAutoScroll.seenArea(height: 100, insetTop: 0, insetBottom: 0, safeTop: 60, safeBottom: 40) == nil)
        #expect(PhotoGridAutoScroll.seenArea(height: 0, insetTop: 0, insetBottom: 0, safeTop: 0, safeBottom: 0) == nil)
        // An inset below zero does not widen the area beyond the scroll view.
        #expect(PhotoGridAutoScroll.seenArea(height: 500, insetTop: -20, insetBottom: -10, safeTop: 0, safeBottom: 0) == 0...500)
    }

    /// UI run 50941872334 (22.12.2026, Z358): a finger drawn along a trip's row 102 pt above the bar scrolled the page to its
    /// end and ticked all 15 photos instead of three; the insets were taken off twice, so the zone began 158 pt above the
    /// bar. In "Unsortiert" a finger 188 pt under the navigation bar still scrolled up. Both rest now.
    @Test func aFingerAwayFromTheBarsDoesNotScroll() throws {
        let trip = try #require(PhotoGridAutoScroll.seenArea(height: 788, insetTop: 0, insetBottom: 86, safeTop: 116, safeBottom: 86))
        #expect(PhotoGridAutoScroll.speed(y: 686, top: trip.lowerBound, bottom: trip.upperBound) == 0, "the row of the red run")
        #expect(PhotoGridAutoScroll.speed(y: 788 - 73, top: trip.lowerBound, bottom: trip.upperBound) == 0)
        #expect(PhotoGridAutoScroll.speed(y: 788 - 60, top: trip.lowerBound, bottom: trip.upperBound) > 0)
        let unsorted = try #require(PhotoGridAutoScroll.seenArea(height: 675, insetTop: 116, insetBottom: 83, safeTop: 116, safeBottom: 83))
        for y in stride(from: 73.0, through: 675 - 73, by: 1) {
            #expect(PhotoGridAutoScroll.speed(y: y, top: unsorted.lowerBound, bottom: unsorted.upperBound) == 0, "\(y)")
        }
        #expect(PhotoGridAutoScroll.speed(y: 40, top: unsorted.lowerBound, bottom: unsorted.upperBound) < 0)
        #expect(PhotoGridAutoScroll.speed(y: 640, top: unsorted.lowerBound, bottom: unsorted.upperBound) > 0)
    }

    /// The offsets from top to end: UIKit's end is the content plus the bottom inset less the whole height, bars and all,
    /// the same as the content less the part inside the insets and the top inset.
    @Test func theOffsetsEndWhereTheContentEnds() {
        let whole = 874.0, top = 116.0, bottom = 83.0
        #expect(PhotoGridAutoScroll.offsets(content: 6_983, height: whole - top - bottom, insetTop: top) == -top...(6_983 + bottom - whole))
        // The trip's page: no inset at the top.
        #expect(PhotoGridAutoScroll.offsets(content: 1_653, height: 788, insetTop: 0) == 0...865)
        // Content that fits rests at its top.
        #expect(PhotoGridAutoScroll.offsets(content: 300, height: 675, insetTop: top) == -top...(-top))
    }

    /// On a short visible area the edges take at most a quarter each, so the middle stays still.
    @Test func aShortAreaKeepsAStillMiddle() {
        #expect(PhotoGridAutoScroll.speed(y: 150, top: 100, bottom: 200) == 0)
        #expect(PhotoGridAutoScroll.speed(y: 120, top: 100, bottom: 200) < 0)
        #expect(PhotoGridAutoScroll.speed(y: 180, top: 100, bottom: 200) > 0)
        #expect(PhotoGridAutoScroll.speed(y: 150, top: 100, bottom: 100) == 0, "no area")
    }

    /// One frame's step: speed times its time, a frame after a stall no larger than one of a
    /// thirtieth of a second, so the grid never jumps.
    @Test func aFramesStep() {
        #expect(abs(PhotoGridAutoScroll.step(speed: 600, seconds: 1.0 / 60) - 10) < 1e-9)
        #expect(abs(PhotoGridAutoScroll.step(speed: -600, seconds: 1.0 / 60) + 10) < 1e-9)
        #expect(abs(PhotoGridAutoScroll.step(speed: 600, seconds: 2) - 20) < 1e-9)
        #expect(PhotoGridAutoScroll.step(speed: 600, seconds: -1) == 0)
    }

    /// Steps go on from the last one asked for until the scroll view reports it, within the
    /// content; at an end nothing more is asked.
    @Test func targetsGoOnFromTheLastAskedWithinTheContent() {
        var target = PhotoGridAutoScroll.Target()
        #expect(target.next(by: 10, offset: 100, range: -50...1_000) == 110)
        // The scroll view has not reported 110 yet: the next step goes on from it.
        #expect(target.next(by: 10, offset: 100, range: -50...1_000) == 120)
        target.reported(120)
        #expect(target.next(by: -30, offset: 120, range: -50...1_000) == 90)
        target.reset()
        #expect(target.next(by: 30, offset: 990, range: -50...1_000) == 1_000)
        target.reported(1_000)
        #expect(target.next(by: 30, offset: 1_000, range: -50...1_000) == nil, "at the end")
        #expect(target.next(by: -60, offset: -20, range: -50...1_000) == -50)
    }
}
