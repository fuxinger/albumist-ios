import SwiftUI
import UIKit
import AlbumistCore

extension View {
    /// The long press on a photo of a grid (design wave 2, DS-06a; draft E4 "lang drücken"): the
    /// photo lifted larger, and what this place offers for it (`PhotoMenu`), also as VoiceOver's
    /// actions of the photo. `side`: the side the cell's thumbnail is asked for
    /// (`AssetThumbnail`), whose image is lifted. `gridWidth`: the width of a grid that zooms
    /// (`PhotoGrid`), whose photo is lifted at least as large as at three in a row, from the
    /// sharpest image kept of it (review L9 of design wave 3); nil elsewhere. `perform` runs
    /// "Ansehen", "Zu Album hinzufügen …" and "Aus Vorschlag entfernen" the place's way;
    /// "Ignorieren" and "Nicht mehr ignorieren" are the model's, the same everywhere, with
    /// "Rückgängig" on the screen (`IgnoreUndoBar`).
    func photoMenu(_ id: AssetID, place: PhotoMenu.Place, side: CGFloat, gridWidth: CGFloat? = nil, selecting: Bool = false,
                   available: Bool = true, perform: @escaping @MainActor (PhotoMenu.Item) -> Void) -> some View {
        modifier(PhotoLongPress(id: id, place: place, side: side, gridWidth: gridWidth, selecting: selecting,
                                available: available, perform: perform))
    }
}

/// Apple's long press: the menu and the lifted photo; the same items for VoiceOver, Voice
/// Control and Switch Control on the photo itself.
///
/// A photo without a menu now gets no context menu and no actions at all. A menu closure that
/// returns nothing beside a preview of its own is not documented to switch the lift off (UIKit
/// shows a preview without actions), and a lift there would take the press that ticks a photo
/// while the grid selects (review C2 of design wave 2, N1). The switch rebuilds the photo's
/// cell, unseen: it is not animated, and the rebuilt thumbnail starts with the image in memory
/// (`AssetThumbnail.init`).
private struct PhotoLongPress: ViewModifier {
    @Environment(AppModel.self) private var model
    var id: AssetID
    var place: PhotoMenu.Place
    var side: CGFloat
    var gridWidth: CGFloat?
    var selecting: Bool
    var available: Bool
    var perform: @MainActor (PhotoMenu.Item) -> Void

    func body(content: Content) -> some View {
        Group {
            if offered {
                content
                    .contextMenu {
                        items(forVoiceOver: false)
                    } preview: {
                        PhotoPreview(id: id, side: side, gridWidth: gridWidth)
                    }
                    .accessibilityActions {
                        items(forVoiceOver: true)
                    }
            } else {
                content
            }
        }
        // At once: the pages toggle "Auswählen" in `withAnimation` (their bars move), which
        // would cross-fade every photo on screen into its rebuilt cell.
        .transaction(value: offered) { $0.animation = nil }
    }

    /// Whether the photo has a menu now (`PhotoMenu.isOffered`): not while the grid selects or
    /// the photo cannot open. Without one it gets no context menu and no actions (see above).
    private var offered: Bool {
        PhotoMenu.isOffered(selecting: selecting, available: available)
    }

    private func items(forVoiceOver: Bool) -> PhotoMenuItems {
        PhotoMenuItems(model: model, id: id, place: place, selecting: selecting, available: available,
                       forVoiceOver: forVoiceOver, perform: perform)
    }
}

/// The items of a photo's long press (`PhotoMenu`) in their groups, or, for VoiceOver, its
/// actions: every item but "Ansehen", the photo's own (a double tap opens it). Reads the model,
/// handed in by the photo, in its own body, not in the cell's, and nothing from the environment
/// (the system draws the menu apart from the grid). SwiftUI evaluates these items to show the
/// menu, and to give the photo's actions to an assistive technology or a UI test that asks for
/// them: while one of those is on, every photo on screen follows the photos the user ignored
/// and the analysis' states (`isIgnored`), which a recount sets anew (review C2 of design wave
/// 2, N3).
struct PhotoMenuItems: View {
    var model: AppModel
    var id: AssetID
    var place: PhotoMenu.Place
    var selecting: Bool
    var available: Bool
    var forVoiceOver: Bool
    var perform: @MainActor (PhotoMenu.Item) -> Void

    var body: some View {
        let ignored = place != .suggestion && model.isIgnored(id)
        let menu = PhotoMenu(place: place, isIgnored: ignored, selecting: selecting, available: available)
        if forVoiceOver {
            ForEach(menu.accessibilityItems) { item in
                button(item)
            }
        } else {
            ForEach(Array(menu.sections.enumerated()), id: \.offset) { index, section in
                if index > 0 {
                    Divider()
                }
                ForEach(section) { item in
                    button(item)
                }
            }
        }
    }

    @ViewBuilder
    private func button(_ item: PhotoMenu.Item) -> some View {
        switch item {
        case .view:
            Button { perform(.view) } label: { Label("Ansehen", systemImage: "photo") }
                .accessibilityIdentifier("photoMenu.view")
        case .addToAlbum:
            Button { perform(.addToAlbum) } label: { Label("Zu Album hinzufügen …", systemImage: "rectangle.stack.badge.plus") }
                .accessibilityIdentifier("photoMenu.addToAlbum")
        case .ignore:
            // Not red: nothing is deleted, and "Rückgängig" takes it back (design review D4).
            Button { model.ignore([id]) } label: { Label("Ignorieren", systemImage: IgnoreSymbol.name) }
                .accessibilityIdentifier("photoMenu.ignore")
        case .stopIgnoring:
            Button { model.unignore([id]) } label: { Label("Nicht mehr ignorieren", systemImage: "arrow.uturn.backward") }
                .accessibilityIdentifier("photoMenu.unignore")
        case .removeFromSuggestion:
            // Not red: the photo stays in the library, and the note after it takes it back (A159 point 7).
            Button { perform(.removeFromSuggestion) } label: {
                Label("Aus Vorschlag entfernen", systemImage: "minus.circle")
            }
            .accessibilityIdentifier("photoMenu.removeFromSuggestion")
        }
    }
}

/// A photo larger, as the long press lifts it out of its grid (I-04, Fuchs' iPhone 2.12.2026:
/// "sollte etwas größer sein"): whole, in its own proportions, as large as the screen leaves room
/// for beside the menu (`PhotoMenu.liftSize`: about 320 × 427 pt for a photo taken upright on
/// the smallest iPhone), as Photos lifts a photo. At once the image its cell shows, from the
/// thumbnails' memory (review C of design wave 2, M2: never an empty surface where the cell shows
/// a photo); in a grid that zooms (`gridWidth`) the sharpest image of it in memory at the grid's
/// sizes (review L9 of design wave 3). That image is enlarged, so a sharp one follows at the
/// lift's size, as the photo view gets its large picture (`ThumbnailCache.largeImage`): only
/// what is on the iPhone, nothing downloaded, not kept in memory, and no lift counted as a cover
/// (`CoverStats` counts the cards' covers). It replaces the first only when it has more pixels
/// (`PhotoGridZoom.sharpestKept`); the size stays as the first image set it. Gone from memory (a
/// memory warning) while its cell still shows it: a square of its cell, in a zooming grid as at
/// three in a row, asked for again as the cell asks. Worked out in its own body, when SwiftUI
/// draws the preview, not in the cell's; gets everything handed in (the system draws it apart
/// from the screen). Decorative: the menu says what can be done with it.
struct PhotoPreview: View {
    var id: AssetID
    /// The side its cell's thumbnail is asked for (`AssetThumbnail.side`), in points.
    var side: CGFloat
    /// The width of a grid that zooms (`PhotoGrid`), nil elsewhere.
    var gridWidth: CGFloat?
    /// The screen's size in points; nil: the screen the app shows on (`screenSize`). The image
    /// tests hand in the small and the large iPhone's.
    var screen: CGSize?
    @Environment(\.displayScale) private var displayScale
    /// The sharp image that followed, at the size the first one set.
    @State private var sharp: Lift?

    /// An image of the photo and the size it is lifted at, in points.
    struct Lift {
        var image: UIImage
        var size: CGSize
    }

    var body: some View {
        if let lift = sharp ?? fromMemory {
            Image(uiImage: lift.image)
                .resizable()
                .accessibilityIgnoresInvertColors()
                .scaledToFill()
                .frame(width: lift.size.width, height: lift.size.height)
                .overlay {
                    BrightCopy(id: id, ordinary: lift.image, size: lift.size, place: .lifted) { bright in
                        Image(uiImage: bright).resizable().accessibilityIgnoresInvertColors().scaledToFill()
                    }
                }
                .clipped()
                .accessibilityHidden(true)
                .task { await sharpen() }
        } else {
            AssetThumbnail(id: id, side: side)
                .environment(\.thumbnailShowsVideoLength, false) // the lifted photo, as from memory
                .frame(width: cellSquare, height: cellSquare)
        }
    }

    /// The lift while no image of the photo is in memory: a square of its cell, in a zooming grid
    /// as at three in a row (`PhotoGridZoom.liftSide`).
    private var cellSquare: CGFloat {
        gridWidth.map { CGFloat(PhotoGridZoom.liftSide(cell: Double(side), gridWidth: Double($0))) } ?? side
    }

    /// The image in memory and its lift's size on this screen; nil when none is in memory.
    private var fromMemory: Lift? {
        guard let image = sharpestInMemory else { return nil }
        let pixels = Self.pixels(of: image)
        let screen = self.screen ?? Self.screenSize()
        let size = PhotoMenu.liftSize(imageWidth: pixels.width, imageHeight: pixels.height, screenWidth: Double(screen.width),
                                      screenHeight: Double(screen.height), cellSide: Double(cellSquare))
        return Lift(image: image, size: CGSize(width: size.width, height: size.height))
    }

    /// The photo at the lift's pixels from the iPhone (`largeImage`: nothing downloaded, not
    /// kept), in place of the enlarged first image when it has more pixels, at its size; not
    /// asked for when the first image has the lift's pixels already (a panorama at three in a
    /// row). Once: the task ends with the menu. It reads the first image again rather than
    /// taking it along (an image is not handed into a task).
    private func sharpen() async {
        guard sharp == nil, let first = fromMemory else { return }
        let pixels = CGSize(width: first.size.width * displayScale, height: first.size.height * displayScale)
        let kept = Self.pixels(of: first.image)
        guard kept.width < Double(pixels.width) || kept.height < Double(pixels.height) else { return }
        guard let loaded = await ThumbnailCache.shared.largeImage(for: id, pixels: pixels), !Task.isCancelled else { return }
        guard PhotoGridZoom.sharpestKept([Self.pixels(of: first.image), Self.pixels(of: loaded)]) == 1 else { return }
        sharp = Lift(image: loaded, size: first.size)
    }

    /// The image of the photo to lift, from memory only. In a zooming grid the sharpest kept
    /// (`PhotoGridZoom.sharpestKept`): its cell's, one of the grid's other sizes, or the one a
    /// grid showed last. Elsewhere (album, search) its cell's own, as before.
    private var sharpestInMemory: UIImage? {
        let cache = ThumbnailCache.shared
        guard let gridWidth else { return cache.cachedThumbnail(for: id, side: side) }
        let sides: [CGFloat] = [side] + PhotoGridZoom.sides(width: Double(gridWidth)).map { CGFloat($0) }
        var images = sides.compactMap { cache.cachedThumbnail(for: id, side: $0) }
        if let last = cache.thumbnailInMemory(for: id) { images.append(last) }
        return PhotoGridZoom.sharpestKept(images.map(Self.pixels(of:))).map { images[$0] }
    }

    /// An image's size in pixels (`PhotoGridZoom.sharpestKept`, `PhotoMenu.liftSize`).
    nonisolated private static func pixels(of image: UIImage) -> (width: Double, height: Double) {
        (width: Double(image.size.width * image.scale), height: Double(image.size.height * image.scale))
    }

    /// The size the app shows on, in points (upright, its only way): the window of the active
    /// window scene, which is the screen on an iPhone and smaller as an iPhone app on a Mac; its
    /// screen's while it has no window; the smallest iPhone's (375 × 667) while none is known.
    static func screenSize() -> CGSize {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        let window = scene?.keyWindow ?? scene?.windows.first
        return window?.bounds.size ?? scene?.screen.bounds.size ?? CGSize(width: 375, height: 667)
    }
}
