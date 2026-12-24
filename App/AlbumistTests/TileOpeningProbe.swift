import Foundation
import QuartzCore
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistMap
@testable import Albumist

/// The globe and the passport out of their tiles on the start page and back (A197, E30-145), in the app's own tabs on the simulator's own
/// screen, light and dark: for the recording of the Mac proof (mode film), because no picture taken in the app shows Metal and the start page
/// in one. It says how evenly the pictures came (`SCREEN_FACT opening …`) and fails when a page does not open, does not go, or moves while
/// it does because its bar comes or goes.
///
/// One of the picture tests, so that it never has the screen, and the one kept globe, together with them.
extension ScreenImageTests {
    @Test(.enabled(if: FilmProofGate.isOn), arguments: [false, true])
    func theTilesOpenAndClose(isDark: Bool) async throws { try await TileOpeningProbe.openAndClose(isDark: isDark) }
}

@MainActor
private enum TileOpeningProbe {
    private enum Tile: String, CaseIterable {
        case globe, passport

        var id: String { self == .globe ? "startPage.map" : "startPage.passport" }
        var close: String { self == .globe ? "world.close" : "passport.close" }
    }

    static func openAndClose(isDark: Bool) async throws {
        guard AccessibilityHost.enabled else { throw ScreenRendering.RenderError.noAccessibility }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tile-opening-\(UUID().uuidString)", isDirectory: true)
        let model = try PassportFixture.modelWithMap(in: folder), look = isDark ? "dark" : "light"
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = isDark ? .dark : .light
        ScreenImageTests.keepPhotos(for: model, width: window.bounds.width - 2 * Theme.Spacing.l)
        TileGlobeStore.shared.setForTesting(nil)
        window.rootViewController = UIHostingController(rootView: ScreenTabs(selected: 0) { OverviewView() }
            .environment(model).environment(Purchases.shared))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            try? FileManager.default.removeItem(at: folder)
        }
        try #require(await until(15) { object(Tile.passport.id, in: window) != nil }, "\(look): the tiles did not draw")
        // With the trips' places the page may get another big trip: only then its tiles stay where they are.
        try #require(await until(20) { model.travel.map?.summary != nil }, "\(look): no map of the trips")
        try? await Task.sleep(for: .seconds(1))
        try scroll(to: Tile.globe.id, in: window)
        let hasGlobe = await until(20) { TileGlobeStore.shared.shown != nil }
        #expect(hasGlobe, "\(look): no earth on the tile")
        try? await Task.sleep(for: .seconds(1.5))
        try await watchTheTurn(look)
        for tile in Tile.allCases {
            // Twice: the second time the earth's pictures and the book's pages are there sooner, and it opens where it was left.
            for turn in 1...2 {
                let name = "\(tile.rawValue) \(look) \(turn)"
                try await tap(tile.id, "\(name) opens", in: window) { object(tile.close, in: window) != nil }
                if tile == .passport { try await turnPage(in: window) }
                var isGoing = false
                try await tap(tile.close, "\(name) closes", in: window) {
                    // Once it is on its way back it never stands open again.
                    let stands = object(tile.close, in: window) != nil
                    if isGoing, stands { Issue.record("\(name): the page stood open again while it closed") }
                    isGoing = !stands
                    return pushedTop(in: window) == nil
                }
            }
        }
    }

    /// The globe's one turn to a new trip: the tile gets the globe of the trip before and has to turn by itself, because it is in sight.
    private static func watchTheTurn(_ look: String) async throws {
        let store = TileGlobeStore.shared, now = try #require(store.shown), frames = FrameWatch()
        var before = now
        before.globe = TileGlobe(home: now.globe.home, trips: now.globe.earlier)
        before.order.middle = before.globe.middle
        before.mark = "before"
        before.image = UIImage(cgImage: try await EarthStill.drawn(before.order).get().image, scale: before.order.scale, orientation: .up)
        store.setForTesting(before, next: now)
        frames.start()
        let isThere = await until(8) { store.next == nil }
        frames.stop()
        #expect(isThere && store.shown?.mark == now.mark, "\(look): the globe did not turn to the new trip")
        print("SCREEN_FACT turn \(look): \(frames.told); \(EarthDiagnostics.lines().last ?? "nothing said")")
        try? await Task.sleep(for: .seconds(1.5))
    }

    /// Taps, and watches the pictures until what is to come is there and has come to rest.
    private static func tap(_ id: String, _ name: String, in window: UIWindow, until isDone: () -> Bool) async throws {
        let thing = try #require(object(id, in: window), "\(name): no \(id)"), frames = FrameWatch(), began = CACurrentMediaTime()
        // Where the page's room began, and for how many pictures.
        var rooms: [(top: Double, pictures: Int)] = []
        frames.start {
            guard let top = pushedTop(in: window) else { return }
            if rooms.last?.top == top { rooms[rooms.count - 1].pictures += 1 } else { rooms.append((top, 1)) }
        }
        #expect(thing.accessibilityActivate(), "\(name): nothing took the tap")
        let isThere = await until(8, isDone), seconds = CACurrentMediaTime() - began
        frames.stop()
        #expect(isThere, "\(name): still not after 8 s")
        // Before it is laid out for the first time it says anything.
        let tops = rooms.filter { $0.pictures > 2 }.map(\.top)
        print("SCREEN_FACT opening \(name): \(Int(seconds * 1_000)) ms, \(frames.told); the page's room began at \(rooms)")
        #expect(tops.count <= 1, "\(name): the page moved with its bar, its room began at \(tops)")
        try? await Task.sleep(for: .seconds(1.6))
    }

    /// One page further, so the passport is closed at another page than the first.
    private static func turnPage(in window: UIWindow) async throws {
        guard let pager = object("passport.pager", in: window) else { return }
        pager.accessibilityIncrement()
        try? await Task.sleep(for: .seconds(1.4))
    }

    /// The tile in the middle of the screen, between the bars.
    private static func scroll(to id: String, in window: UIWindow) throws {
        let page = try #require(ScreenTree.views(in: window, of: UIScrollView.self).max { $0.contentSize.height < $1.contentSize.height })
        let tile = try #require(object(id, in: window)).accessibilityFrame
        let lowest = page.contentSize.height + page.adjustedContentInset.bottom - page.bounds.height
        page.contentOffset.y = max(-page.adjustedContentInset.top, min(lowest, page.contentOffset.y + tile.midY - window.bounds.height * 0.52))
        window.layoutIfNeeded()
        print("SCREEN_FACT opening: the tile was at \(tile), the page now stands at \(page.contentOffset.y) of \(lowest)")
    }

    /// Where the room of the opened page begins, under its bar; nil while none is pushed.
    private static func pushedTop(in window: UIWindow) -> Double? {
        var waiting = [window.rootViewController].compactMap { $0 }
        while let next = waiting.popLast() {
            if let pages = next as? UINavigationController, pages.viewControllers.count > 1, let page = pages.topViewController, page.isViewLoaded,
               page.view.window != nil {
                return page.view.safeAreaInsets.top
            }
            waiting += next.children
        }
        return nil
    }

    private static func object(_ id: String, in window: UIWindow) -> NSObject? {
        ScreenTree.objects(in: window).last { ScreenTree.identifier(of: $0) == id }
    }

    private static func until(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
        let end = CACurrentMediaTime() + seconds
        while CACurrentMediaTime() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    /// How long the main thread left a picture standing.
    private final class FrameWatch: NSObject {
        private var link: CADisplayLink?
        private var last: CFTimeInterval?
        private var gaps: [Double] = []
        private var each: () -> Void = {}

        /// `each`: also asked at every picture.
        func start(each: @escaping () -> Void = {}) {
            self.each = each
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        func stop() {
            link?.invalidate()
            each = {}
        }

        @objc private func tick(_ link: CADisplayLink) {
            if let last { gaps.append(link.timestamp - last) }
            last = link.timestamp
            each()
        }

        var told: String {
            let ms = gaps.map { Int(($0 * 1_000).rounded()) }, late = ms.filter { $0 > 34 }
            return "\(ms.count) pictures, longest \(ms.max() ?? 0) ms, over 34 ms: \(late)"
        }
    }
}
