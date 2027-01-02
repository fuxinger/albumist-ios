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
    func theNewStartPageInFullSharpness() async throws { try await VoyageProbe.sharp() }

    @Test(.enabled(if: FilmProofGate.isOn))
    func theNewStartPagesLongestNames() async throws { try await VoyageProbe.sharp(named: VoyageProbe.longest) }

    @Test(.enabled(if: FilmProofGate.isOn))
    func theSwitchTurnsTheAppAndBack() async throws { try await VoyageProbe.turn() }
}

enum VoyageLookOf: String, Sendable {
    case usual, largest, contrast, firstDay
}

@MainActor
enum VoyageProbe {
    /// What stands in front in a photo. A test build takes many seconds for the sky of one, so only the usual look has it.
    static func front(_ look: VoyageLookOf) -> VoyageCut.Finder { { look == .usual ? await VoyagePhotoFront.found(in: $0) : .init() } }

    static func open(_ view: some View, _ model: AppModel, _ look: VoyageLookOf = .usual) throws -> UIWindow {
        // Without it no window has a tree of elements (run 53233297937: the film found no page, alone in its run).
        guard AccessibilityHost.enabled else { throw ScreenRendering.RenderError.noAccessibility }
        // The pictures are of a page at rest; a film asks for the light that runs through the thread there (`VoyageStrip.breathes`).
        VoyageStrip.breathesByItself = false
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first), window = UIWindow(windowScene: scene)
        // A window of a test does not count as in front by itself (run 53223391831: the thread did not answer the hand).
        let host = UIHostingController(rootView: view.environment(model).environment(Purchases.shared).environment(\.scenePhase, .active)
            .environment(\.locale, Locale(identifier: "de_DE")))
        if look == .largest { host.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge }
        if look == .contrast { host.traitOverrides.accessibilityContrast = .high }
        window.rootViewController = host
        window.makeKeyAndVisible()
        return window
    }

    /// The pictures of a walk are printed at its end: printing them holds the main thread for seconds, and with it what is measured.
    private static var kept: [(name: String, data: Data?)] = []
    /// So many points a point. An iPhone has three; two are enough to find a fault, and a log carries all pictures of a walk.
    private(set) static var sharpness = 2.0

    /// The run's second pass has the months in German: its pictures have names of their own, so a log can be told to carry those alone.
    static let tongue = ProcessInfo.processInfo.environment["ALBUMIST_SCREEN_LANGUAGE"] == "de" ? "voyage-de" : "voyage"

    static func keep(_ picture: UIImage, as name: String, _ window: UIWindow) {
        kept.append(("\(tongue)-\(name)-\(Int(window.bounds.width))", picture.jpegData(compressionQuality: 0.6)))
    }

    static func printPictures() {
        for picture in kept { AtlasRenderingTests.emit(picture.name, picture.data) }
        kept = []
    }

    static func walk(_ look: VoyageLookOf) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("voyage-\(UUID().uuidString)", isDirectory: true)
        let model = try model(in: folder)
        if look == .firstDay { model.snapshot = nil }
        let stalls = VoyageStalls(), hand = VoyageHand()
        if look == .usual { PhotoTiltSensor.shared.give { hand.reading() } }
        let window = try open(VoyageRoot(photos: FreePhotos(), front: front(look)), model, look), page = Walk(window: window, look: look, model: model)
        defer {
            stalls.ends()
            PhotoTiltSensor.shared.give(nil)
            printPictures()
            window.isHidden = true
            window.rootViewController = nil
            try? FileManager.default.removeItem(at: folder)
        }
        if look == .firstDay { return try await page.firstDay() }
        try await page.start()
        if look == .usual { try await page.tilts(hand) }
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

    /// Ten pictures as sharp as the iPhone shows them, to lay beside the draft: every trip, one between two photos, the earth and the search.
    /// `named`: only these trips, with other names.
    static func sharp(named other: [String: String] = [:]) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("voyage-\(UUID().uuidString)", isDirectory: true)
        let all = trips.filter { $0.value.photo != nil && $0.key != "florenz" }
        let seven = other.isEmpty ? all : Dictionary(uniqueKeysWithValues: other.map { ($0.key, Trip(title: $0.value, photo: all[$0.key]?.photo)) })
        let model = try model(in: folder, of: seven)
        givesFilms(model)
        givesTiles(model, of: seven)
        let window = try open(VoyageRoot(photos: FreePhotos(trips: seven), front: front(.usual)), model)
        sharpness = other.isEmpty ? 3 : 2
        defer {
            sharpness = 2
            printPictures()
            window.isHidden = true
            window.rootViewController = nil
            try? FileManager.default.removeItem(at: folder)
        }
        try await Walk(window: window, look: .usual, model: model).sharp(other.isEmpty ? "sharp" : "name")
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
        try #require(await until(60) { object("overview.settings", in: window) != nil }, "today's page did not draw: \(known(window))")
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

    /// The window as one sees it. What the graphics chip draws is not in UIKit's pictures: so its layers are drawn once more, laid where the page has
    /// them, and taken out again. Meanwhile the chip's own are hidden: now and then one of them was in the picture after all, a moment older, and the
    /// thread was there twice (run 53244531517, 2 of 486 pictures).
    static func shot(_ window: UIWindow) async throws -> UIImage {
        let machine = await SilkMachine.shared.value, format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (sharpness, true)
        var laid: [UIView] = [], hidden: [UIView] = []
        defer {
            laid.forEach { $0.removeFromSuperview() }
            hidden.forEach { $0.isHidden = false }
        }
        func lays(_ picture: UIImage?, for view: UIView) {
            guard let around = view.superview, !view.isHidden else { return }
            let copy = UIImageView(image: picture)
            (copy.frame, copy.alpha) = (view.frame, view.alpha)
            around.insertSubview(copy, aboveSubview: view)
            view.isHidden = true
            laid.append(copy)
            hidden.append(view)
        }
        for silk in ScreenTree.views(in: window, of: SilkView.self) where silk.bounds.width > 0 {
            guard let machine else { break }
            let scene = silk.now
            if let floor = silk.floor, floor.window != nil { lays(try SilkPictureTests.picture(scene, floor.bounds.size, isFloor: true, machine), for: floor) }
            lays(try SilkPictureTests.picture(scene, silk.bounds.size, isAlone: silk.floor == nil, machine), for: silk)
        }
        for live in ScreenTree.views(in: window, of: VoyageEarthLive.self) where live.earth.isLive {
            guard var scene = live.earth.scene, let globe = live.earth.globe else { continue }
            scene.globe = globe
            lays(live.earth.brush?.picture(scene).map { UIImage(cgImage: $0) }, for: live)
        }
        return UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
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
