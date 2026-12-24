import Foundation
import Photos
import QuartzCore
import SwiftUI
import Testing
import UIKit
import AlbumistCore
@testable import Albumist

/// The dark mode (E30-148) on the simulator's own screen with free photos in Photos: every page with a large photo while it scrolls, and
/// the other main pages. For the recording of the Mac proof (mode film), because no picture taken in the app shows the system's bars and
/// their edge as they are. It says what colour lies under the bar at each stop and how evenly the pictures came (`SCREEN_FACT light …`),
/// and fails only when a page does not draw.
///
/// One of the picture tests, so that it never has the screen together with them.
extension ScreenImageTests {
    @Test(.enabled(if: FilmProofGate.isOn))
    func theDarkPages() async throws { try await PageLightProbe.pages() }
}

@MainActor
private enum PageLightProbe {
    /// The free photos (`FilmProof/FOTOS.md`), one line per trip of the fixture: evening light, white marble, painted houses, green hills.
    private static let photos = [
        ["florenz", "florenz-ponte-vecchio", "siena", "siena-dom", "san-gimignano", "castellina"],
        ["lissabon-abend", "lissabon-balkon", "lissabon-bica", "lissabon-gasse", "lissabon-morgen", "lissabon-tram"],
        ["kopenhagen", "paris"],
        ["montalcino", "pienza", "monticchiello", "san-quirico", "san-quirico-zypressen", "montepulciano"],
    ]

    private enum Page {
        case start, trip(Int), country, unsorted, albums, suggestions, settings

        var name: String {
            switch self {
            case .start: "start"
            case .trip(let index): "trip-\(index)"
            case .country: "country"
            case .unsorted: "unsorted"
            case .albums: "albums"
            case .suggestions: "suggestions"
            case .settings: "settings"
            }
        }

        @MainActor
        func view(_ model: AppModel) throws -> AnyView {
            switch self {
            case .start: return AnyView(ScreenTabs(selected: 0) { OverviewView() })
            case .trip(let index):
                let trip = try #require(model.proposals.first { $0.title == ScreenFixture.trips[index].title })
                return AnyView(ScreenTabs(selected: 0) { ProposalDetailView(proposal: trip) })
            case .country: return AnyView(ScreenTabs(selected: 0) { CountryPhotosView(code: "IT") })
            case .unsorted: return AnyView(ScreenTabs(selected: 1) { LibraryView() })
            case .albums: return AnyView(ScreenTabs(selected: 2) { AlbumsView() })
            case .suggestions: return AnyView(ScreenTabs(selected: 0) { ProposalListView(area: nil) })
            case .settings: return AnyView(NavigationRoot { SettingsView() })
            }
        }
    }

    static func pages() async throws {
        let model = ScreenFixture.model(ids: try await putIntoPhotos())
        for index in [0, 1, 2, 3] { try await show(.trip(index), model, isDark: true) }
        for page in [Page.start, .country, .unsorted, .suggestions, .settings] { try await show(page, model, isDark: true) }
        for page in [Page.trip(0), .start] { try await show(page, model, isDark: false) }
        model.inventory = try await ScreenFixture.plans(model).inventory
        try await show(.albums, model, isDark: true)
    }

    /// The page as it opens, then scrolled down and up again.
    private static func show(_ page: Page, _ model: AppModel, isDark: Bool) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene), name = "\(page.name)-\(isDark ? "dark" : "light")"
        window.overrideUserInterfaceStyle = isDark ? .dark : .light
        window.rootViewController = UIHostingController(rootView: try page.view(model).environment(model).environment(Purchases.shared))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        mark("\(name) opens")
        try? await Task.sleep(for: .seconds(2.5))
        mark("\(name) stands")
        try? await Task.sleep(for: .seconds(1))
        let scrolls = try #require(ScreenTree.views(in: window, of: UIScrollView.self).max { $0.contentSize.height < $1.contentSize.height },
                                   "\(name): nothing that scrolls")
        let top = -scrolls.adjustedContentInset.top, bar = window.safeAreaInsets.top + 22
        let way = min(560, max(0, scrolls.contentSize.height + scrolls.adjustedContentInset.bottom - scrolls.bounds.height - top))
        guard way > 40 else { return }
        for part in [0.25, 0.5, 0.75, 1] {
            await scroll(scrolls, to: top + way * part, in: 0.9)
            mark("\(name) at \(Int(way * part)), under the bar \(colour(in: window, at: bar))")
            try? await Task.sleep(for: .seconds(0.8))
        }
        let frames = FrameWatch()
        frames.start()
        await scroll(scrolls, to: top, in: 1.2)
        await scroll(scrolls, to: top + way, in: 1.2)
        await scroll(scrolls, to: top, in: 1.2)
        frames.stop()
        print("SCREEN_FACT light \(name): \(frames.told)")
        mark("\(name) ends")
        try? await Task.sleep(for: .seconds(0.6))
    }

    /// The colour a third from the left, between the bar's button and its title.
    private static func colour(in window: UIWindow, at y: CGFloat) -> String {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { _ in
            let frame = CGRect(origin: CGPoint(x: -window.bounds.width * 0.3, y: -y), size: window.bounds.size)
            window.drawHierarchy(in: frame, afterScreenUpdates: false)
        }
        var bytes = [UInt8](repeating: 0, count: 4)
        guard let image = picture.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return "unknown" }
        let isRead = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        return isRead ? "\(bytes[0]) \(bytes[1]) \(bytes[2])" : "unknown"
    }

    /// As a finger does: a little at every picture.
    private static func scroll(_ view: UIScrollView, to end: CGFloat, in seconds: Double) async {
        let start = view.contentOffset.y, began = CACurrentMediaTime()
        while true {
            let share = min(1, (CACurrentMediaTime() - began) / seconds), eased = share * share * (3 - 2 * share)
            view.contentOffset.y = start + (end - start) * eased
            guard share < 1 else { return }
            try? await Task.sleep(for: .milliseconds(8))
        }
    }

    private static func mark(_ what: String) {
        print("SCREEN_FACT light \(what) unix_ms=\(Int((Date().timeIntervalSince1970 * 1_000).rounded()))")
    }

    /// The free photos in the simulator's library, one list of ids per trip of the fixture.
    private static func putIntoPhotos() async throws -> [[AssetID]] {
        var trips: [[AssetID]] = []
        for names in photos {
            var ids: [AssetID] = []
            for name in names {
                let photo = try #require(FilmProofTests.photo(named: name), "\(name).jpg is not in the test bundle")
                ids.append(AssetID(try #require(try await put(photo), "Photos did not take \(name).jpg")))
            }
            trips.append(ids)
        }
        return trips
    }

    /// Off the main actor: Photos calls the change on a queue of its own.
    private nonisolated static func put(_ photo: UIImage) async throws -> String? {
        let made = MadePhoto()
        try await PHPhotoLibrary.shared().performChanges {
            made.id = PHAssetChangeRequest.creationRequestForAsset(from: photo).placeholderForCreatedAsset?.localIdentifier
        }
        return made.id
    }

    /// Written once, inside Photos' own change.
    private final class MadePhoto: @unchecked Sendable { var id: String? }

    /// How evenly the pictures came.
    private final class FrameWatch: NSObject {
        private var link: CADisplayLink?
        private var last: CFTimeInterval?
        private var gaps: [Double] = []

        func start() {
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        func stop() { link?.invalidate() }

        @objc private func tick(_ link: CADisplayLink) {
            if let last { gaps.append(link.timestamp - last) }
            last = link.timestamp
        }

        var told: String {
            let ms = gaps.map { Int(($0 * 1_000).rounded()) }
            return "\(ms.count) pictures, longest \(ms.max() ?? 0) ms, over 34 ms: \(ms.filter { $0 > 34 })"
        }
    }
}
