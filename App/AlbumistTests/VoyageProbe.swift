#if ALBUMIST_OWNER
import QuartzCore
import SwiftUI
import Testing
import UIKit
import AlbumistCore
@testable import Albumist

/// „Neue Startseite (Test)“ (A299) as a Mac shows it, once in the Mac proof (`FilmProofGate`): its pages with free photos, the thread while the
/// photos pass, what the buttons open, and the way back to today's app. Among the picture tests, so it never has the screen together with one.
extension ScreenImageTests {
    @Test(.enabled(if: FilmProofGate.isOn), arguments: VoyageLookOf.allCases)
    func theNewStartPage(_ look: VoyageLookOf) async throws { try await VoyageProbe.walk(look) }

    @Test(.enabled(if: FilmProofGate.isOn))
    func theSwitchTurnsTheAppAndBack() async throws { try await VoyageProbe.turn() }
}

enum VoyageLookOf: String, CaseIterable, Sendable {
    case usual, largest, contrast, firstDay
}

@MainActor
private enum VoyageProbe {
    /// The project's free photos (`FilmProof/FOTOS.md`) stand for the made-up trips' own; those of a trip not named here are not on the iPhone.
    struct FreePhotos: CoverSource {
        static let names = ["wien": "castellina", "rom": "montepulciano", "paris": "paris", "newyork": "lissabon-bica", "kopenhagen": "kopenhagen",
                            "florenz": "florenz", "kyoto": "siena", "lissabon": "lissabon-tram", "bodensee": "lissabon-abend", "island": "lissabon-balkon"]

        func cover(for id: AssetID, pixels: CGSize) async -> CoverFetch {
            guard let trip = Self.names.keys.first(where: { id.rawValue.contains("-\($0)-") }), let name = Self.names[trip],
                  let photo = FilmProofTests.photo(named: name) else { return .missing }
            // As large as Photos would give it: it fills what is asked for.
            let scale = max(pixels.width / photo.size.width, pixels.height / photo.size.height, 1)
            let size = CGSize(width: (photo.size.width * scale).rounded(.up), height: (photo.size.height * scale).rounded(.up))
            let format = UIGraphicsImageRendererFormat()
            (format.scale, format.opaque) = (1, true)
            let large = UIGraphicsImageRenderer(size: size, format: format).image { _ in photo.draw(in: CGRect(origin: .zero, size: size)) }
            return .image(large, screenshot: false)
        }

        func lookUp(_ ids: [AssetID]) async {}
    }

    static func open(_ view: some View, _ model: AppModel, _ look: VoyageLookOf = .usual) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first), window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: view.environment(model).environment(Purchases.shared).environment(\.locale, Locale(identifier: "de_DE")))
        if look == .largest { host.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge }
        if look == .contrast { host.traitOverrides.accessibilityContrast = .high }
        window.rootViewController = host
        window.makeKeyAndVisible()
        return window
    }

    static func walk(_ look: VoyageLookOf) async throws {
        guard AccessibilityHost.enabled else { throw ScreenRendering.RenderError.noAccessibility }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("voyage-\(UUID().uuidString)", isDirectory: true)
        let model = try PassportFixture.modelOfTrips(in: folder)
        if look == .firstDay { model.snapshot = nil }
        let window = try open(VoyageRoot(photos: FreePhotos()), model, look), page = Walk(window: window, look: look, model: model)
        defer {
            window.isHidden = true
            window.rootViewController = nil
            try? FileManager.default.removeItem(at: folder)
        }
        if look == .firstDay { return try await page.firstDay() }
        try await page.start()
        try await page.betweenTwoPhotos()
        try await page.older()
        try await page.behind()
        guard look == .usual else { return }
        try await page.rows()
        try await page.tripAndNeeds()
    }

    /// One walk through the pages.
    @MainActor
    struct Walk {
        let window: UIWindow
        let look: VoyageLookOf
        let model: AppModel

        private func picture(_ name: String) async throws {
            let shown = try await VoyageProbe.shot(window)
            AtlasRenderingTests.emit("voyage-\(name)-\(look.rawValue)-\(Int(window.bounds.width))", shown.jpegData(compressionQuality: 0.7))
        }

        private func wait(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }
        private func tap(_ id: String, until isDone: () -> Bool) async throws { try await VoyageProbe.tap(id, in: window, until: isDone) }
        private func isThere(_ id: String) -> Bool { VoyageProbe.object(id, in: window) != nil }
        private var pages: Int { VoyageProbe.pages(in: window) }
        private var known: [String] { VoyageProbe.known(window).sorted() }
        private var step: Double { window.bounds.width + VoyageRoom.gap }

        private var strip: UIScrollView {
            get throws { try #require(ScreenTree.views(in: window, of: UIScrollView.self).max { $0.contentSize.width < $1.contentSize.width }) }
        }

        private func goBack(to count: Int) async throws {
            VoyageProbe.stack(in: window)?.popViewController(animated: false)
            try #require(await VoyageProbe.until(5) { pages == count }, "no way back to \(count) pages")
            try await wait(0.7)
        }

        func firstDay() async throws {
            try #require(await VoyageProbe.until(10) { isThere("voyage.first.title") }, "no first day: \(known)")
            try await wait(1)
            try await picture("first")
        }

        func start() async throws {
            try #require(await VoyageProbe.until(15) { isThere("voyage.open") }, "the page did not draw: \(known)")
            #expect(model.voyageTrips.count >= 5, "\(model.voyageTrips.count) trips")
            try await wait(4)
            try await picture("start")
            print("VOYAGE_FACT \(look) \(model.voyageTrips.count) trips, on the page \(known)")
            print("VOYAGE_FACT words \(ScreenTree.objects(in: window).compactMap(\.accessibilityLabel))")
            for id in ["voyage.open", "voyage.film", "voyage.behind", "voyage.world", "voyage.older"] {
                let place = VoyageProbe.object(id, in: window)?.accessibilityFrame ?? .zero
                #expect(place.width >= 44 && place.height >= 44 && window.bounds.contains(place.insetBy(dx: 1, dy: 1)), "\(id) at \(place)")
            }
        }

        /// By hand between two photos, as a finger holds them.
        func betweenTwoPhotos() async throws {
            let strip = try strip, last = strip.contentOffset.x
            #expect(abs(last / step - Double(model.voyageTrips.count - 1)) < 0.01, "it begins at \(last / step), not with the newest")
            strip.contentOffset.x = last - step * 0.45
            try await wait(0.5)
            try await picture("between")
            strip.contentOffset.x = last
            try await wait(2)
        }

        /// The button „Frühere Reise“: the thread hears of every step of the way.
        func older() async throws {
            let strip = try strip, last = strip.contentOffset.x, silk = try #require(ScreenTree.views(in: window, of: SilkView.self).first, "no thread")
            let before = silk.pace.pictures
            try await tap("voyage.older") { abs(strip.contentOffset.x - (last - step)) < 1 }
            try await wait(2.5)
            let drawn = silk.pace.pictures - before
            print("VOYAGE_FACT \(look) thread while the button moves the photos: \(drawn) pictures, rests \(!silk.isMoving), \(silk.pace.line)")
            #expect(drawn > 30, "the thread did not go along")
            #expect(!silk.isMoving, "the thread does not come to rest")
            for number in 1...min(4, model.voyageTrips.count - 2) {
                if number > 1 { try await tap("voyage.older") { abs(strip.contentOffset.x - (last - step * Double(number))) < 1 } }
                try await wait(2)
                try await picture("older\(number)")
            }
        }

        func behind() async throws {
            try await tap("voyage.behind") { isThere("voyage.search") }
            try await wait(1.5)
            try await picture("behind")
            print("VOYAGE_FACT behind: \(known)")
        }

        /// The ways of the page behind the magnifier, there and back.
        func rows() async throws {
            for row in ["voyage.trips", "voyage.suggestions", "voyage.albums", "voyage.history", "voyage.search"] {
                try await tap(row) { pages == 3 }
                try await wait(1)
                try await picture(String(row.dropFirst(7)))
                try await goBack(to: 2)
            }
            try await goBack(to: 1)
            try await picture("back")
        }

        /// A tap on the photo, and what waits for the person: the capsule, and today's cards behind it.
        func tripAndNeeds() async throws {
            try await tap("voyage.open") { pages == 2 }
            try await wait(1.5)
            try await picture("trip")
            try await goBack(to: 1)
            model.recheckedSuggestions = 3
            try #require(await VoyageProbe.until(5) { isThere("voyage.need") }, "no capsule: \(known)")
            try await wait(0.7)
            try await picture("need")
            try await tap("voyage.need") { window.rootViewController?.presentedViewController != nil }
            try await wait(1.5)
            try await picture("needs")
            model.recheckedSuggestions = 0
            try #require(await VoyageProbe.until(5) { window.rootViewController?.presentedViewController == nil }, "the sheet stays though nothing waits")
            try await tap("voyage.world") { pages == 2 }
        }
    }

    /// Off: today's tabs. On in the settings, over them: the new page, and no sheet left. And back the same way.
    static func turn() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("voyage-\(UUID().uuidString)", isDirectory: true)
        let model = try PassportFixture.modelOfTrips(in: folder), window = try open(RootView(), model)
        defer {
            VoyageSwitch.shared.turn(false)
            window.isHidden = true
            window.rootViewController = nil
            try? FileManager.default.removeItem(at: folder)
        }
        #expect(!VoyageSwitch.shared.isOn)
        try #require(await until(15) { object("overview.settings", in: window) != nil }, "today's page did not draw: \(known(window))")
        try await tap("overview.settings", in: window) { window.rootViewController?.presentedViewController != nil }
        try? await Task.sleep(for: .seconds(1))
        VoyageSwitch.shared.turn(true)
        try #require(await until(8) { object("voyage.open", in: window) != nil && window.rootViewController?.presentedViewController == nil },
                     "the new page did not come: \(known(window))")
        #expect(object("overview.settings", in: window) == nil)
        try await tap("voyage.behind", in: window) { object("voyage.settings", in: window) != nil }
        try? await Task.sleep(for: .seconds(1))
        try await tap("voyage.settings", in: window) { window.rootViewController?.presentedViewController != nil }
        try? await Task.sleep(for: .seconds(1))
        VoyageSwitch.shared.turn(false)
        let isBack = await until(8) { object("overview.settings", in: window) != nil && window.rootViewController?.presentedViewController == nil }
        print("VOYAGE_FACT the switch: back \(isBack), \(known(window).sorted().prefix(12))")
        #expect(isBack, "today's app did not come back")
    }

    // MARK: Helpers

    /// The window with the thread: Metal's own layer is not in UIKit's pictures, so it is drawn once more over them.
    static func shot(_ window: UIWindow) async throws -> UIImage {
        let machine = await SilkMachine.shared.value, threads = ScreenTree.views(in: window, of: SilkView.self).filter { $0.window != nil }
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (2, true)
        return try UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            guard let machine, let top = threads.last, window.rootViewController?.presentedViewController == nil else { return }
            let size = top.bounds.size, screen = SilkScreen(width: size.width, height: size.height, scale: 2)
            guard let drawn = try? SilkPictureTests.drawn(top.strands, screen, machine) else { return }
            clear(drawn.bytes, Int(size.width * 2), Int(size.height * 2))?.draw(in: top.convert(top.bounds, to: window))
        }
    }

    private static func clear(_ bytes: [UInt8], _ width: Int, _ height: Int) -> UIImage? {
        let form = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let data = CGDataProvider(data: Data(bytes) as CFData), let colours = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: colours, bitmapInfo: form,
                       provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent).map { UIImage(cgImage: $0) }
    }

    static func tap(_ id: String, in window: UIWindow, until isDone: () -> Bool) async throws {
        try #require(await until(8) { object(id, in: window) != nil }, "no \(id) among \(known(window))")
        #expect(object(id, in: window)?.accessibilityActivate() == true || press(id, in: window), "\(id) took no tap")
        try #require(await until(8, isDone), "\(id) opened nothing")
    }

    /// A button of a bar is one of UIKit's own, which leaves VoiceOver's tap to a touch in its middle.
    private static func press(_ id: String, in window: UIWindow) -> Bool {
        guard let place = object(id, in: window)?.accessibilityFrame else { return false }
        let middle = CGPoint(x: place.midX, y: place.midY)
        let under = ScreenTree.views(in: window, of: UIControl.self).filter { $0.convert($0.bounds, to: nil).contains(middle) }
        guard let button = under.min(by: { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }) else { return false }
        button.sendActions(for: .touchUpInside)
        return true
    }

    static func known(_ window: UIWindow) -> Set<String> {
        Set(ScreenTree.objects(in: window).map { ScreenTree.identifier(of: $0) }.filter { !$0.isEmpty })
    }

    /// The one that is in sight: the pages beside it have the same buttons.
    static func object(_ id: String, in window: UIWindow) -> NSObject? {
        ScreenTree.objects(in: window).last {
            ScreenTree.identifier(of: $0) == id && window.bounds.contains(CGPoint(x: $0.accessibilityFrame.midX, y: $0.accessibilityFrame.midY))
        }
    }

    static func stack(in window: UIWindow) -> UINavigationController? {
        var waiting = [window.rootViewController].compactMap { $0 }
        while let next = waiting.popLast() {
            if let stack = next as? UINavigationController, stack.viewIfLoaded?.window != nil { return stack }
            waiting += next.children
        }
        return nil
    }

    static func pages(in window: UIWindow) -> Int { stack(in: window)?.viewControllers.count ?? 0 }

    static func until(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
        let end = CACurrentMediaTime() + seconds
        while CACurrentMediaTime() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }
}
#endif
