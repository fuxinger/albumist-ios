import Darwin
import Foundation
import Photos
import QuartzCore
import SwiftUI
import Testing
import UIKit
import UniformTypeIdentifiers
import AlbumistCore
@testable import Albumist

/// The dark mode (E30-148) on the simulator's own screen with free photos in Photos: every page with a large photo while it scrolls, and
/// the other main pages. For the recording of the Mac proof (mode film), because no picture taken in the app shows the system's bars and
/// their edge as they are. It says what colour lies under the bar at each stop, how evenly the pictures came and where the main thread
/// stood when a page kept it for a second or more (`SCREEN_FACT light …`), and fails only when a page does not draw.
///
/// One of the picture tests, so that it never has the screen together with them.
extension ScreenImageTests {
    @Test(.enabled(if: FilmProofGate.isOn))
    func theDarkPages() async throws { try await PageLightProbe.pages() }
}

@MainActor
private enum PageLightProbe {
    /// The free photos (`FilmProof/FOTOS.md`), one line per trip of the fixture: evening light, white marble, painted houses, green hills.
    /// Two trips show theirs twice, so their pages are long enough for the large photo to leave them.
    private static let photos = [
        ["florenz", "florenz-ponte-vecchio", "siena", "siena-dom", "san-gimignano", "castellina",
         "florenz", "florenz-ponte-vecchio", "siena", "siena-dom", "san-gimignano", "castellina"],
        ["lissabon-abend", "lissabon-balkon", "lissabon-bica", "lissabon-gasse", "lissabon-morgen", "lissabon-tram"],
        ["kopenhagen", "paris"],
        ["montalcino", "pienza", "monticchiello", "san-quirico", "san-quirico-zypressen", "montepulciano",
         "montalcino", "pienza", "monticchiello", "san-quirico", "san-quirico-zypressen", "montepulciano"],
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
        // Without it, saving the photos waited for an answer nobody gives, up to the proof's time limit (Z756, Mac run 52419525810).
        try #require(PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized, "Mode film of mac-proof.yml gives the photo access")
        let model = ScreenFixture.model(ids: try await putIntoPhotos()), stands = StandstillWatch()
        stands.start()
        defer { stands.stop() }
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
        guard way > 10 else {
            try? await Task.sleep(for: .seconds(1.5))
            return
        }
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

    /// The free photos in the simulator's library, one list of ids per trip of the fixture: through the demo library's own door, which
    /// only simulator builds have (`PhotoChangeSourceTests`), each at a minute of its own, by which it is found again.
    private static func putIntoPhotos() async throws -> [[AssetID]] {
        let first = Date(timeIntervalSince1970: 1_500_000_000), names = photos.flatMap(\.self)
        let items = try names.enumerated().map { index, name in
            let photo = try #require(FilmProofTests.photo(named: name), "\(name).jpg is not in the test bundle")
            return DemoLibrary.Item(data: large(photo), type: .jpeg, name: "\(name).jpg", date: first.addingTimeInterval(Double(index) * 60), location: nil)
        }
        try await DemoLibrary.save(items)
        var ids: [Int: AssetID] = [:]
        PHAsset.fetchAssets(with: .image, options: nil).enumerateObjects { asset, _, _ in
            guard let date = asset.creationDate else { return }
            ids[Int((date.timeIntervalSince(first) / 60).rounded())] = AssetID(asset.localIdentifier)
        }
        var next = 0
        return try photos.map { trip in
            try trip.map { name in
                defer { next += 1 }
                return try #require(ids[next], "\(name).jpg did not come back out of Photos")
            }
        }
    }

    /// As large as an iPhone's photo has to be for a page's large cover: at 900 pixels it is taken for a small preview and not shown (first run
    /// of this probe, 24.12.2026).
    private static func large(_ photo: UIImage) -> Data {
        let grown = 2_400 / max(photo.size.width, photo.size.height), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: (photo.size.width * grown).rounded(), height: (photo.size.height * grown).rounded())
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { _ in
            photo.draw(in: CGRect(origin: .zero, size: size))
        }
    }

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

    /// Where the main thread stands when it does not answer: its frames after 1, 3 and 5 seconds. In the second run of this probe
    /// (24.12.2026) the start page came only 8 seconds after it was opened, and nothing said why.
    private final class StandstillWatch: @unchecked Sendable {
        private let lock = NSLock()
        private var answered = Date(), isOver = false

        @MainActor
        func start() {
            MainThreadWatch.shared.mainPort = mach_thread_self()
            let thread = Thread { [self] in watch() }
            thread.name = "Page light standstill watch"
            thread.start()
        }

        func stop() { lock.withLock { isOver = true } }

        private func watch() {
            var told = 0
            while !lock.withLock({ isOver }) {
                DispatchQueue.main.async { [self] in lock.withLock { answered = Date() } }
                Thread.sleep(forTimeInterval: 0.1)
                let waited = Date().timeIntervalSince(lock.withLock { answered })
                guard waited >= 1 else {
                    told = 0
                    continue
                }
                guard told < 3, waited >= [1, 3, 5][told] else { continue }
                told += 1
                let main = MainThreadWatch.shared.readThreads().first(where: \.isMain)?.addresses ?? []
                let frames = main.enumerated().map { MainThreadWatch.symbol($0.element, isReturnAddress: $0.offset > 0) }
                print("SCREEN_FACT light standstill \(String(format: "%.1f", waited)) s: \(frames.joined(separator: " | "))")
            }
        }
    }
}
