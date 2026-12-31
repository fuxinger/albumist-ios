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
    // Each by itself, so a proof can ask for one of them.
    @Test(.enabled(if: FilmProofGate.isOn))
    func theNewStartPage() async throws { try await VoyageProbe.walk(.usual) }

    @Test(.enabled(if: FilmProofGate.isOn))
    func theNewStartPageInTheLargestText() async throws { try await VoyageProbe.walk(.largest) }

    @Test(.enabled(if: FilmProofGate.isOn))
    func theNewStartPageWithMoreContrast() async throws { try await VoyageProbe.walk(.contrast) }

    @Test(.enabled(if: FilmProofGate.isOn))
    func theNewStartPageOnTheFirstDay() async throws { try await VoyageProbe.walk(.firstDay) }

    @Test(.enabled(if: FilmProofGate.isOn))
    func theSwitchTurnsTheAppAndBack() async throws { try await VoyageProbe.turn() }
}

enum VoyageLookOf: String, Sendable {
    case usual, largest, contrast, firstDay
}

@MainActor
enum VoyageProbe {
    /// The project's free photos (`FilmProof/FOTOS.md`) stand for the made-up trips' own; those of a trip not named here are not on the iPhone.
    struct FreePhotos: CoverSource {
        static let names = ["wien": "castellina", "rom": "montepulciano", "paris": "paris", "newyork": "lissabon-bica", "kopenhagen": "kopenhagen",
                            "florenz": "florenz", "kyoto": "siena", "lissabon": "lissabon-tram", "bodensee": "lissabon-abend", "island": "lissabon-balkon"]

        func cover(for id: AssetID, pixels: CGSize) async -> CoverFetch {
            guard let trip = Self.names.keys.first(where: { id.rawValue.contains("-\($0)-") }), let name = Self.names[trip],
                  let photo = FilmProofTests.photo(named: name) else { return .missing }
            VoyageProbe.given += 1
            // As large as Photos would give it: it fills what is asked for. Made once: Photos does not draw on the main thread either.
            let scale = max(pixels.width / photo.size.width, pixels.height / photo.size.height, 1)
            let size = CGSize(width: (photo.size.width * scale).rounded(.up), height: (photo.size.height * scale).rounded(.up))
            if let known = Self.drawn[name], known.size == size { return .image(known, screenshot: false) }
            let format = UIGraphicsImageRendererFormat()
            (format.scale, format.opaque) = (1, true)
            let large = UIGraphicsImageRenderer(size: size, format: format).image { _ in photo.draw(in: CGRect(origin: .zero, size: size)) }
            Self.drawn[name] = large
            return .image(large, screenshot: false)
        }

        private static var drawn: [String: UIImage] = [:]

        func lookUp(_ ids: [AssetID]) async {}
    }

    /// How many photos were given, and looked at for what stands in front. A test build takes many seconds for the sky of one, so only the usual
    /// look has it.
    private(set) static var given = 0
    private(set) static var looked = 0

    static func front(_ look: VoyageLookOf) -> VoyagePhotos.Finder {
        (given, looked) = (0, 0)
        return { photo in
            let found = look == .usual ? await VoyagePhotoFront.found(in: photo) : .init()
            await MainActor.run { looked += 1 }
            return found
        }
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

    /// The pictures of a walk are printed at its end: printing them holds the main thread for seconds, and with it what is measured.
    private static var kept: [(name: String, data: Data?)] = []

    static func keep(_ picture: UIImage, as name: String, _ window: UIWindow) {
        kept.append(("voyage-\(name)-\(Int(window.bounds.width))", picture.jpegData(compressionQuality: 0.6)))
    }

    static func printPictures() {
        for picture in kept { AtlasRenderingTests.emit(picture.name, picture.data) }
        kept = []
    }

    static func walk(_ look: VoyageLookOf) async throws {
        guard AccessibilityHost.enabled else { throw ScreenRendering.RenderError.noAccessibility }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("voyage-\(UUID().uuidString)", isDirectory: true)
        let model = try PassportFixture.modelOfTrips(in: folder)
        if look == .firstDay { model.snapshot = nil }
        let stalls = VoyageStalls()
        let window = try open(VoyageRoot(photos: FreePhotos(), front: front(look)), model, look), page = Walk(window: window, look: look, model: model)
        defer {
            stalls.ends()
            printPictures()
            window.isHidden = true
            window.rootViewController = nil
            try? FileManager.default.removeItem(at: folder)
        }
        if look == .firstDay { return try await page.firstDay() }
        try await page.start()
        try await page.betweenTwoPhotos()
        try await page.older()
        try await page.below()
        if look == .usual {
            try await page.turnsTheEarth()
            try await page.rows()
            try await page.undoNote()
        }
        try await page.photoAgain()
        try await page.search()
        if look == .usual { try await page.tripAndNeeds() }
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
        try await tap("voyage.world", in: window) { object("voyage.settings", in: window) != nil }
        try? await Task.sleep(for: .seconds(1))
        try await tap("voyage.settings", in: window) { pages(in: window) == 2 }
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
            // The first one lies on top (`ScreenTree.views`).
            guard let machine, let top = threads.first, window.rootViewController?.presentedViewController == nil else { return }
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
        let isOpen = await until(8, isDone)
        if !isOpen { print("VOYAGE_FACT \(id) opened nothing: \(pages(in: window)) pages, \(known(window).sorted())") }
        try #require(isOpen, "\(id) opened nothing")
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
