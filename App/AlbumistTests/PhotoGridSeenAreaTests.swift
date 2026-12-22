import SwiftUI
import Testing
import UIKit
import AlbumistCore
@testable import Albumist

/// Z363 (22.12.2026): dragging along a row of photos 102 pt above the bar scrolled the page to its end, because the grid
/// took the scroll view's content insets off its height twice. How SwiftUI counts there stands in no documentation, so it
/// is measured here on the iOS the app is built for: a scroll view in the bars, and one whose content reaches up under
/// them. If a later iOS counts otherwise, this turns red, not the user's hand.
@Suite("Photo grid: the seen area", .serialized)
@MainActor
struct PhotoGridSeenAreaTests {
    enum Page: String, CaseIterable, Sendable {
        /// "Unsortiert": the content inset by the bars.
        case betweenTheBars
        /// A suggestion's page: the cover reaches up under the bars, the page's own bar below.
        case underTheBar
    }

    /// The part the grid takes as seen (`PhotoGridScroller.seenArea`, where the edges' zones of scrolling by itself begin)
    /// is the part between the bars, ±1 pt, at the top and scrolled down; so is where a zoom step lines its photo up
    /// (`visibleArea`), from the top of the screen on the page whose cover reaches up there.
    @Test(arguments: Page.allCases)
    func theSeenAreaIsBetweenTheBars(_ page: Page) async throws {
        let read = Reading()
        let shown = try await ScreenRendering.render(ProbePage(page: page, read: read), ScreenVariant(name: "de-light-375"),
                                                     model: AppModel(), expecting: ["seen.first"])
        defer { shown.close() }
        for _ in 0..<40 where read.between == nil || read.origin == nil || read.scroller?.seenArea == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        let scroller = try #require(read.scroller, "no scroller")
        for place in ["top", "scrolled"] {
            if place == "scrolled" {
                try await Self.scrollDown(scroller, "\(page.rawValue)")
            }
            let between = try #require(read.between), origin = try #require(read.origin)
            let seen = try #require(scroller.seenArea), aligned = try #require(scroller.visibleArea)
            print("SCREEN_FACT z363 \(page.rawValue) \(place): bars leave \(between), the scroll view's space begins at \(origin), "
                  + "seen \(seen), lines up in \(aligned), \(scroller.placeForRecord(unitY: nil))")
            #expect(abs(seen.lowerBound + origin - between.lowerBound) <= 1 && abs(seen.upperBound + origin - between.upperBound) <= 1,
                    "\(page.rawValue), \(place): seen \(seen) from \(origin), but the bars leave \(between)")
            let top = page == .underTheBar ? 0 : between.lowerBound
            #expect(abs(aligned.lowerBound + origin - top) <= 1 && abs(aligned.upperBound + origin - between.upperBound) <= 1,
                    "\(page.rawValue), \(place): lines up in \(aligned) from \(origin)")
            #expect(between.lowerBound > 40 && between.upperBound < Double(shown.window.bounds.height) - 40, "no bars: \(between)")
        }
    }

    /// Scrolls by itself, step by step as a finger at the edge does: the first steps may only learn how `scrollTo(y:)` counts
    /// (`PhotoGridAutoScroll.Calibration`; proof 50957535864: one step of 40 pt left the page between the bars where it was).
    private static func scrollDown(_ scroller: PhotoGridScroller, _ name: String) async throws {
        let start = scroller.offset
        for _ in 0..<100 where scroller.offset < start + 30 {
            scroller.scroll(by: 10)
            try await Task.sleep(for: .milliseconds(20))
        }
        scroller.endAutoScroll()
        try await Task.sleep(for: .milliseconds(200))
        #expect(scroller.offset >= start + 30, "\(name): scrolled by itself from \(start) to \(scroller.offset)")
    }

    /// What the page reads while it lays out.
    @MainActor
    final class Reading {
        var scroller: PhotoGridScroller?
        /// Between the bars, from top to bottom of the screen: where the page lays out what stays clear of them.
        var between: ClosedRange<Double>?
        /// Where the scroll view's own space (`.scrollView`) begins on the screen.
        var origin: Double?
    }

    private struct ProbePage: View {
        let page: Page
        let read: Reading

        var body: some View {
            NavigationStack {
                Group {
                    switch page {
                    case .betweenTheBars: rows.photoGridScrolling()
                    case .underTheBar: rows.ignoresSafeArea(edges: .top).photoGridScrolling()
                    }
                }
                .overlay {
                    Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                        read.between = Double(frame.minY)...Double(frame.maxY)
                    }
                    .allowsHitTesting(false)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { Color.gray.frame(height: 60) }
                .navigationTitle(Text(verbatim: "Fotos"))
                .navigationBarTitleDisplayMode(.inline)
            }
        }

        private var rows: some View {
            ScrollView {
                VStack(spacing: 0) {
                    Text(verbatim: "Erste Zeile").accessibilityIdentifier("seen.first")
                    ForEach(0..<40, id: \.self) { _ in Color.teal.frame(height: 60) }
                }
                .background(ReadScroller(read: read))
            }
        }
    }

    /// Hands out the page's scroller, from inside the scroll view as the grid reads it, and where its space begins.
    private struct ReadScroller: View {
        @Environment(\.photoGridScroller) private var scroller
        let read: Reading

        var body: some View {
            Color.clear
                .onAppear { read.scroller = scroller }
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY - $0.frame(in: .scrollView).minY } action: { read.origin = Double($0) }
        }
    }
}
