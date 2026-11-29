import Foundation
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistEngine
import AlbumistTestSupport
@testable import Albumist

/// How one image test draws a screen (rebuild stage S5, 29.11.2026): the language, light or dark,
/// the text size, Increase Contrast and the iPhone's size. The screens are the app's own views,
/// drawn in the test host in a window of that size (`ScreenRendering`).
struct ScreenVariant: Sendable, CustomStringConvertible {
    var name: String
    var width: CGFloat = 375
    var height: CGFloat = 667
    /// The device's safe area at the top and the bottom (iPhone SE: the status bar, no home bar).
    var top: CGFloat = 20
    var bottom: CGFloat = 0
    var dark = false
    var largest = false
    var english = false
    var increaseContrast = false

    var description: String { name }

    var sizeCategory: UIContentSizeCategory { largest ? .accessibilityExtraExtraExtraLarge : .large }
    var typeSize: DynamicTypeSize { largest ? .accessibility5 : .large }
    var locale: Locale { Locale(identifier: english ? "en_US" : "de_DE") }

    /// The variants of the accessibility walk on the small iPhone (light, dark at the largest
    /// size, English, Increase Contrast light and dark), English also at the largest size, and the
    /// largest iPhone (440 × 956, iPhone Pro Max), which no UI run had.
    static let all: [ScreenVariant] = [
        ScreenVariant(name: "de-light-375"),
        ScreenVariant(name: "de-dark-375-xxxl", dark: true, largest: true),
        ScreenVariant(name: "en-light-375", english: true),
        ScreenVariant(name: "en-light-375-xxxl", largest: true, english: true),
        ScreenVariant(name: "de-light-440", width: 440, height: 956, top: 62, bottom: 34),
        ScreenVariant(name: "de-light-375-contrast", increaseContrast: true),
        ScreenVariant(name: "de-dark-375-contrast", dark: true, increaseContrast: true),
    ]

    /// The language this test run draws in: the app's own (`Bundle.main`, the test host), which
    /// every `String(localized:)` follows, whatever the view's locale says. CI's app tests run
    /// in English; a second pass of `ScreenImageTests` runs in German (`-testLanguage de`, the
    /// step "Screen images in German" in ci.yml and ui.yml).
    static var runLanguage: String {
        (Bundle.main.preferredLocalizations.first ?? "de").hasPrefix("en") ? "en" : "de"
    }

    /// The variants in the run's language: a German variant is never drawn in a run in English
    /// (its `String(localized:)` texts would be English), nor an English one in German.
    static var forThisRun: [ScreenVariant] {
        all.filter { $0.english == (runLanguage == "en") }
    }
}

/// A window whose safe area is the device's, not the test host's: the host simulator is another
/// iPhone (CI: iPhone 17e), and a window larger than its screen would get the host's home bar
/// in the middle of the page.
private final class ScreenWindow: UIWindow {
    var insets = UIEdgeInsets.zero
    override var safeAreaInsets: UIEdgeInsets { insets }
}

/// One drawn screen: its window (on screen until `close`), its image and what the accessibility
/// tree reads back.
@MainActor
final class RenderedScreen {
    let window: UIWindow
    let variant: ScreenVariant

    fileprivate init(window: UIWindow, variant: ScreenVariant) {
        self.window = window
        self.variant = variant
    }

    var bounds: CGRect { window.bounds }

    /// The screen as the user sees it, at 1x (small enough for the CI log).
    func image(scale: CGFloat = 1) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let window = window
        return UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { context in
            if !window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) {
                window.layer.render(in: context.cgContext)
            }
        }
    }

    /// Every accessibility element on screen, as VoiceOver and XCUITest see them.
    func elements() -> [ScreenChecks.Element] { ScreenTree.elements(in: window) }

    /// The views that scroll sideways (shelves of cards): a card peeking in from the side is by design.
    func shelves() -> [CGRect] {
        ScreenTree.views(in: window, of: UIScrollView.self)
            .filter { $0.contentSize.width > $0.bounds.width + 1 && $0.bounds.width < window.bounds.width + 1 }
            .map { $0.convert($0.bounds, to: nil) }
    }

    /// The system's bars (navigation bars, tab bars, toolbars): what lies under them is the
    /// system's (the UI walk left them to the audit too).
    func bars() -> [CGRect] {
        ScreenTree.views(in: window, of: UIView.self)
            .filter { ($0 is UINavigationBar || $0 is UITabBar || $0 is UIToolbar) && !$0.isHidden && $0.alpha > 0.01 }
            .map { $0.convert($0.bounds, to: nil) }
    }

    /// How far the tallest view that scrolls up and down runs past its frame (0: everything fits):
    /// a page longer than the window is checked only in part, which must not pass quietly.
    func overflow() -> CGFloat {
        ScreenTree.views(in: window, of: UIScrollView.self)
            .filter { !$0.isHidden && $0.bounds.height > 1 }
            .map { $0.contentSize.height + $0.adjustedContentInset.top + $0.adjustedContentInset.bottom - $0.bounds.height }
            .max().map { max(0, $0) } ?? 0
    }

    /// Whether the screen shows one of `expected` (`ScreenTree.shows`).
    func shows(_ expected: [String]) -> Bool { ScreenTree.shows(elements(), expected) }

    func navigationBar() -> CGRect? { ScreenTree.views(in: window, of: UINavigationBar.self).first.map { $0.convert($0.bounds, to: nil) } }
    func tabBar() -> CGRect? { ScreenTree.views(in: window, of: UITabBar.self).first.map { $0.convert($0.bounds, to: nil) } }

    func close() {
        window.isHidden = true
        window.rootViewController = nil
    }
}

@MainActor
enum ScreenRendering {
    /// Draws `view` in a window of the variant's size, or `height` tall (the whole page at once,
    /// for the checks: nothing needs scrolling, so no screen is checked at a scrolled position),
    /// with the variant's traits, waits until it shows one of `expecting` (its own content, at
    /// most about 6 s: a search, a plan or a receipt is made after the first frame), and then until
    /// it stands still (at most about 2 s).
    static func render(_ view: some View, _ variant: ScreenVariant, height: CGFloat? = nil, model: AppModel,
                       expecting: [String] = []) async throws -> RenderedScreen {
        let root = view
            .environment(model)
            .environment(Purchases.shared)
            .environment(\.locale, variant.locale)
            .environment(\.dynamicTypeSize, variant.typeSize)
        let controller = UIHostingController(rootView: root)
        controller.traitOverrides.preferredContentSizeCategory = variant.sizeCategory
        controller.traitOverrides.accessibilityContrast = variant.increaseContrast ? .high : .normal
        controller.overrideUserInterfaceStyle = variant.dark ? .dark : .light
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw RenderError.noScene
        }
        let window = ScreenWindow(windowScene: scene)
        let tall = height != nil
        window.insets = UIEdgeInsets(top: variant.top, left: 0, bottom: tall ? 0 : variant.bottom, right: 0)
        window.frame = CGRect(x: 0, y: 0, width: variant.width, height: height ?? variant.height)
        window.overrideUserInterfaceStyle = variant.dark ? .dark : .light
        window.rootViewController = controller
        window.isHidden = false
        window.layoutIfNeeded()
        let rendered = RenderedScreen(window: window, variant: variant)
        var waits = 0
        while !expecting.isEmpty, waits < 30, !rendered.shows(expecting) {
            try? await Task.sleep(for: .milliseconds(200))
            window.layoutIfNeeded()
            waits += 1
        }
        await settle(rendered)
        return rendered
    }

    enum RenderError: Error { case noScene }

    /// Until two small pictures a moment apart are the same (fades, loaded outlines), at most
    /// about 2 s: a screen that keeps moving (the sorting show) is drawn as it is then.
    static func settle(_ screen: RenderedScreen) async {
        var last: Data?
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(160))
            screen.window.layoutIfNeeded()
            let now = screen.image(scale: 0.15).pngData()
            if let now, now == last { return }
            last = now
        }
    }

    /// The text styles at the variant's size, for the one-line check (`ScreenChecks.cutOnOneLine`).
    static func lineFonts(_ variant: ScreenVariant) -> [ScreenChecks.LineFont] {
        let traits = UITraitCollection(preferredContentSizeCategory: variant.sizeCategory)
        let styles: [(String, UIFont.TextStyle)] = [
            ("largeTitle", .largeTitle), ("title", .title1), ("title2", .title2), ("title3", .title3), ("headline", .headline),
            ("body", .body), ("callout", .callout), ("subheadline", .subheadline), ("footnote", .footnote),
            ("caption", .caption1), ("caption2", .caption2),
        ]
        return styles.map { name, style in
            let font = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).pointSize)
            return ScreenChecks.LineFont(name: name, lineHeight: Double(font.lineHeight)) { text in
                Double((text as NSString).size(withAttributes: [.font: font]).width)
            }
        }
    }

    /// The screen as JPEG lines in the CI log (`PREVIEW_JPEG`, as `renderPreviews`), for the
    /// owner to look at once; no pixel comparison yet.
    static func emit(_ name: String, _ screen: RenderedScreen) {
        AtlasRenderingTests.emit(name, screen.image().jpegData(compressionQuality: 0.55))
    }
}

/// The app's tabs around one screen, as `MainTabs` has them, with only that tab's page drawn.
struct ScreenTabs<Content: View>: View {
    var selected: Int
    var search: SearchInput?
    @ViewBuilder var content: Content

    var body: some View {
        let tabs = TabView(selection: .constant(selected)) {
            Tab("Vorschläge", systemImage: MainTabs.suggestionsSymbol, value: 0) { page(0) }
            Tab("Unsortiert", systemImage: "photo.on.rectangle", value: 1) { page(1) }
            Tab("Alben", systemImage: "rectangle.stack", value: 2) { page(2) }
            Tab("Suchen", systemImage: "magnifyingglass", value: 3, role: MainTabs.searchRole) { page(3) }
        }
        if let search {
            tabs.searchField(search, on: .tabView)
        } else {
            tabs
        }
    }

    @ViewBuilder private func page(_ tab: Int) -> some View {
        if tab == selected {
            NavigationRoot { content }
        } else {
            Color.clear
        }
    }
}

/// Reads the accessibility tree of a window as VoiceOver does: an element's own label and frame,
/// a container's children, a view's subviews.
@MainActor
enum ScreenTree {
    static func elements(in root: UIView) -> [ScreenChecks.Element] {
        var found: [ScreenChecks.Element] = []
        var seen = Set<ObjectIdentifier>()
        func visit(_ object: NSObject, depth: Int) {
            guard depth < 80, seen.insert(ObjectIdentifier(object)).inserted, !object.accessibilityElementsHidden else { return }
            if let view = object as? UIView, view.isHidden || view.alpha < 0.01 { return }
            if object.isAccessibilityElement {
                found.append(element(object))
                return
            }
            for child in children(of: object) { visit(child, depth: depth + 1) }
        }
        visit(root, depth: 0)
        return found
    }

    private static func children(of object: NSObject) -> [NSObject] {
        if let listed = object.accessibilityElements, !listed.isEmpty {
            return listed.compactMap { $0 as? NSObject }
        }
        let count = object.accessibilityElementCount()
        if count > 0 && count != NSNotFound {
            return (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject }
        }
        return (object as? UIView)?.subviews ?? []
    }

    private static func element(_ object: NSObject) -> ScreenChecks.Element {
        let traits = object.accessibilityTraits
        let kind: ScreenChecks.Kind
        if traits.contains(.button) {
            kind = .button
        } else if traits.contains(.link) {
            kind = .link
        } else if traits.contains(.staticText) {
            kind = .text
        } else if traits.contains(.image) {
            kind = .image
        } else {
            kind = .other
        }
        return ScreenChecks.Element(kind, object.accessibilityLabel ?? "", identifier: identifier(of: object), frame: object.accessibilityFrame)
    }

    private static func identifier(of object: NSObject) -> String {
        if let identified = object as? any UIAccessibilityIdentification {
            return identified.accessibilityIdentifier ?? ""
        }
        guard object.responds(to: NSSelectorFromString("accessibilityIdentifier")) else { return "" }
        return object.value(forKey: "accessibilityIdentifier") as? String ?? ""
    }

    /// Whether `elements` hold one of `expected`: "x.y" an identifier, "x." any identifier that
    /// starts with it, any other entry a label that contains it.
    static func shows(_ elements: [ScreenChecks.Element], _ expected: [String]) -> Bool {
        expected.contains { entry in
            if entry.hasSuffix(".") { return elements.contains { $0.identifier.hasPrefix(entry) } }
            if entry.contains("."), !entry.contains(" ") { return elements.contains { $0.identifier == entry } }
            return elements.contains { $0.label.contains(entry) }
        }
    }

    /// Every view of type `T` below `root`.
    static func views<T: UIView>(in root: UIView, of type: T.Type) -> [T] {
        var found: [T] = []
        var stack: [UIView] = [root]
        while let view = stack.popLast() {
            if let match = view as? T { found.append(match) }
            stack.append(contentsOf: view.subviews)
        }
        return found
    }
}

/// A small library for the screens, the same in every run: four trips with their photos and
/// places, as their suggestions. No photo exists in Photos, so every picture is the calm ground
/// Albumist shows while a photo loads. Made-up names only (the repository is public).
@MainActor
enum ScreenFixture {
    struct Trip {
        var title: String
        var code: String
        var city: String
        var latitude: Double
        var longitude: Double
        var year: Int
        var month: Int
        var photos: Int
    }

    static let trips = [
        Trip(title: "Roma 2024", code: "IT", city: "Roma", latitude: 41.9028, longitude: 12.4964, year: 2024, month: 10, photos: 14),
        Trip(title: "Lisboa 2025", code: "PT", city: "Lisboa", latitude: 38.7223, longitude: -9.1393, year: 2025, month: 5, photos: 14),
        Trip(title: "København 2025", code: "DK", city: "København", latitude: 55.6761, longitude: 12.5683, year: 2025, month: 8, photos: 12),
        Trip(title: "Dolomiti 2025", code: "IT", city: "Cortina", latitude: 46.5405, longitude: 11.893, year: 2025, month: 2, photos: 14),
    ]

    /// The model of the main screens: analysed, with the trips' suggestions open.
    static func model() -> AppModel {
        let model = AppModel()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        var facts: [AssetFacts] = []
        var proposals: [AlbumProposal] = []
        for (index, trip) in trips.enumerated() {
            let id = AlbumistID("screen-fixture-trip-\(index)")
            let start = calendar.date(from: DateComponents(year: trip.year, month: trip.month, day: 3, hour: 10)) ?? .now
            var ids: [AssetID] = []
            for photo in 0..<trip.photos {
                let asset = AssetID("screen-fixture-\(index)-\(photo)")
                ids.append(asset)
                let taken = start.addingTimeInterval(Double(photo) * 4 * 3_600)
                let place = GeoCoordinate(latitude: trip.latitude + Double(photo) * 0.001, longitude: trip.longitude)
                facts.append(AssetFacts(asset: AssetSnapshot(id: asset, creationDate: taken, location: place),
                                        place: PlaceComponents(isoCountryCode: trip.code, locality: trip.city), tripID: id))
            }
            let end = start.addingTimeInterval(Double(trip.photos) * 4 * 3_600)
            proposals.append(AlbumProposal(id: id, kind: .trip, title: trip.title, assetIDs: Set(ids),
                                           reasons: [.photosInPlaceDuringPeriod(count: ids.count, place: trip.city, start: start, end: end)],
                                           dateRange: DateInterval(start: start, end: end),
                                           placeKeys: [PlaceKey(level: .country, path: trip.code)]))
        }
        model.facts = facts
        model.snapshot = ProposalSnapshot(generatedAt: .now, scope: .all, proposals: proposals, matches: [:])
        model.phase = .ready
        return model
    }

    /// The photos of one trip, in the order they were taken.
    static func photoIDs(trip: Int) -> [AssetID] {
        (0..<trips[trip].photos).map { AssetID("screen-fixture-\(trip)-\($0)") }
    }

    /// The plan of the preview, the same plan carried out, and the albums afterwards.
    struct Plans {
        var draft: ChangePlan
        var done: ChangePlan
        var inventory: CollectionInventory
    }

    /// The first two trips as new albums in the folder "Albumist", as the preview shows them,
    /// then carried out on a library in memory (nothing reaches Photos) for the result and the
    /// receipt, with that library's albums afterwards.
    static func plans(_ model: AppModel) async throws -> Plans {
        let confirmed = model.proposals.prefix(2).map { ConfirmedProposal(proposal: $0, decision: .createNew(title: nil, folderPath: nil)) }
        let draft = OrganizationPlanner(rootFolderTitle: "Albumist").makePlan(from: Array(confirmed), inventory: CollectionInventory())
        var confirmedPlan = draft
        confirmedPlan.confirmedAt = .now
        confirmedPlan.status = .confirmed
        let library = InMemoryPhotoLibrary(assets: Set(model.facts.map(\.asset.id)))
        let done = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(confirmedPlan)
        return Plans(draft: draft, done: done, inventory: await library.inventory)
    }

    /// The sorting show's albums (the trips).
    static func showAlbums() -> [SortingShow.Album] {
        trips.enumerated().map { index, trip in
            let ids = (0..<trip.photos).map { AssetID("screen-fixture-\(index)-\($0)") }
            return SortingShow.Album(id: index, title: trip.title, assets: ids, shown: ids, cover: ids, hidesPreview: false)
        }
    }
}
