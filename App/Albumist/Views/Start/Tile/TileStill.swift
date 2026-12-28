import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The start page as it stood at the tap on a tile (A197, E30-145): the pages of the globe and of the passport grow out of this picture and go
/// back into it (`TileOpening`). They only do while the start page would still look the same, and while the whole tile was in sight; otherwise
/// they open and close as Apple's pages do.
@MainActor
final class TileStill {
    let opening: TileOpening
    let isWide: Bool
    /// The whole page, the tile's picture on it, and that picture once more for what lies over the opened page (`EarthTileCover`).
    let page: UIView
    let picture: UIView
    let cover: UIView
    /// The earth on the tile, on the screen; nil for the passport's tile.
    private(set) var earth: EarthView?
    /// The globe and the photo on its needle, in the tile's picture.
    private(set) var globe: [CGRect] = []
    /// The drawn passport's cover, on the screen; nil for the globe's tile.
    private(set) var pass: TileQuad?
    /// The photos on the passport's table (`StartTable`).
    private(set) var photos: [AssetID] = []
    private let look: Look

    private struct Look: Equatable {
        var size: CGSize
        var style: UIUserInterfaceStyle
        var contrast: UIAccessibilityContrast
        var category: UIContentSizeCategory

        @MainActor init(_ window: UIWindow) {
            size = window.bounds.size
            let traits = window.traitCollection
            (style, contrast, category) = (traits.userInterfaceStyle, traits.accessibilityContrast, traits.preferredContentSizeCategory)
        }
    }

    /// What the bars take of the page: the bar under the clock, the tab bar.
    private static let bar = 54.0, tabBar = 83.0

    /// `picture`: the tile's picture on the screen.
    private init?(of picture: CGRect, isWide: Bool) {
        guard let window = Self.window else { return nil }
        let insets = window.safeAreaInsets
        opening = TileOpening(tile: .init(x: picture.minX, y: picture.minY, width: picture.width, height: picture.height),
                              screen: .init(width: window.bounds.width, height: window.bounds.height), isRound: insets.bottom > 0)
        guard opening.isInSight(top: insets.top + Self.bar, bottom: Self.tabBar),
              let page = window.snapshotView(afterScreenUpdates: false),
              let tile = window.resizableSnapshotView(from: picture, afterScreenUpdates: false, withCapInsets: .zero),
              let cover = window.resizableSnapshotView(from: picture, afterScreenUpdates: false, withCapInsets: .zero) else { return nil }
        (self.isWide, self.page, self.picture, self.cover, look) = (isWide, page, tile, cover, Look(window))
    }

    /// The tile with this globe on it.
    convenience init?(of picture: CGRect, isWide: Bool, globe: TileGlobe) {
        self.init(of: picture, isWide: isWide)
        let scale = Double(picture.width) / TileTable.Picture(globe: true, wide: isWide).size.width
        func circle(_ middle: EarthView.Point, _ radius: Double) -> CGRect {
            CGRect(x: (middle.x - radius) * scale, y: (middle.y - radius) * scale, width: radius * 2 * scale, height: radius * 2 * scale)
        }
        var view = globe.view(wide: isWide)
        self.globe = [circle(view.centre, view.radius + 0.5)] + (globe.drawing(wide: isWide).head.map { [circle($0, TileGlobe.photo + 2)] } ?? [])
        view.radius *= scale
        view.centre = .init(x: Double(picture.minX) + view.centre.x * scale, y: Double(picture.minY) + view.centre.y * scale)
        earth = view
    }

    /// The tile with the passport on it.
    convenience init?(ofPassport picture: CGRect, isWide: Bool, photos: [AssetID]) {
        self.init(of: picture, isWide: isWide)
        self.photos = photos
        let scale = Double(picture.width) / TileTable.Picture(globe: false, wide: isWide).size.width
        pass = TileTable.cover(wide: isWide).scaled(by: scale).moved(byX: Double(picture.minX), y: Double(picture.minY))
    }

    /// The start page looks as it did: the same appearance, contrast, text size and screen.
    var isCurrent: Bool { Self.window.map { Look($0) == look } ?? false }

    private static var window: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.keyWindow
    }
}

/// A picture of UIKit's in SwiftUI, as large as its place.
struct TileStillView: UIViewRepresentable {
    let still: UIView

    func makeUIView(context: Context) -> UIView {
        let place = UIView()
        place.isUserInteractionEnabled = false
        place.accessibilityElementsHidden = true
        still.frame = place.bounds
        still.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        place.addSubview(still)
        return place
    }

    func updateUIView(_ place: UIView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}

/// Behind the opened page while it is on its way: the start page, on it the tile's picture, grown, and over that the opened page's own
/// ground. `table`: what changes on the picture, in the tile's size.
struct TileOpeningGround<Table: View, Ground: View>: View {
    var still: TileStill
    var picture: TileOpening.Rect
    var window: TileOpening.Window
    /// How much of the opened page's ground is there, 0…1.
    var opacity: Double
    @ViewBuilder var table: Table
    @ViewBuilder var ground: Ground

    var body: some View {
        let screen = still.opening.screen
        ZStack(alignment: .topLeading) {
            TileStillView(still: still.page)
            ZStack(alignment: .topLeading) {
                ZStack {
                    TileStillView(still: still.picture)
                    table
                }
                .modifier(TileGrown(tile: still.opening.tile, picture: picture))
                ground.opacity(opacity)
            }
            .frame(width: screen.width, height: screen.height, alignment: .topLeading)
            .clipShape(TileWindow(window: window))
        }
        .frame(width: screen.width, height: screen.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The bar of a page on its way out of the tile or back into it. It shows nothing yet, but keeps its height: without title and buttons
/// iOS takes the bar away, and the page would jump by its 54 points when they come (Mac run 51497090570).
struct TileOpeningBar: View {
    var body: some View { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
}

/// The tile's picture, laid out as large as on the tile and grown from there.
struct TileGrown: ViewModifier {
    var tile: TileOpening.Rect
    var picture: TileOpening.Rect

    func body(content: Content) -> some View {
        content
            .frame(width: tile.width, height: tile.height)
            .scaleEffect(picture.width / max(tile.width, 1), anchor: .topLeading)
            .offset(x: picture.x, y: picture.y)
    }
}

private struct TileWindow: Shape {
    var window: TileOpening.Window

    func path(in _: CGRect) -> Path {
        let rect = CGRect(x: window.rect.x, y: window.rect.y, width: window.rect.width, height: window.rect.height)
        return UnevenRoundedRectangle(topLeadingRadius: window.top, bottomLeadingRadius: window.bottom, bottomTrailingRadius: window.bottom,
                                      topTrailingRadius: window.top, style: .continuous).path(in: rect)
    }
}

/// Draws `content` anew for each step of an animation that moves `part`: what the core works out for a moment needs that moment itself.
struct Along<Content: View>: View, Animatable {
    var part: Double
    @ViewBuilder var content: (Double) -> Content

    nonisolated var animatableData: Double {
        get { part }
        set { part = newValue }
    }

    var body: some View { content(part) }
}

extension Navigator {
    /// The page on top goes back, unless anything was pushed or popped since it began to (`mark`).
    func pop(ifStill mark: Mark) {
        guard self.mark == mark, !path.isEmpty else { return }
        path.removeLast()
    }

    /// The page lies on the start page's tile again and goes. `showBar`: it has the tab bar again first. Coming only with the start page it was
    /// missing for a picture or two (Mac run 51505465372). False when another page came over it meanwhile (a tap, Siri, Spotlight): this one
    /// stays below, and has to open again, or whoever comes back to it finds a picture of the start page that takes no tap (finding Z612).
    func leave(ifStill mark: Mark, showBar: @MainActor () -> Void) async -> Bool {
        guard self.mark == mark else { return false }
        still { _ in showBar() }
        try? await Task.sleep(for: .milliseconds(50))
        guard self.mark == mark else { return false }
        still { $0.pop(ifStill: mark) }
        return true
    }

    /// Changes the path without a motion of iOS: the page brings its own.
    func still(_ change: (Navigator) -> Void) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { change(self) }
    }
}
