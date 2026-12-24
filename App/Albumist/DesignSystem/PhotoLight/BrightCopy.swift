import SwiftUI
import UIKit
import AlbumistCore

/// The photo in its own light, laid over its ordinary picture (HDR everywhere, E30-140, A194): the sky, a lamp, the sun on
/// water are brighter than the white of the page, as in Apple Fotos, on an iPhone whose screen can show it.
///
/// - The ordinary picture comes and shows exactly as before; the bright one fades in over it when it is there, so nothing
///   waits for it and nothing jumps. It is the same photo in the same crop, only brighter.
/// - How bright, and whether at all, is `PhotoLight`'s rule for the place, the screen and the moment (the low power mode,
///   heat, „Kontrast erhöhen“): what no longer may be bright fades back to the ordinary picture under it.
/// - A photo without light of its own, or of which only a preview is on the iPhone, stays the ordinary picture.
/// - Never in what leaves the app: the share picture, the passport and the film draw their own pictures.
///
/// Nothing for touches and VoiceOver.
struct BrightCopy<Picture: View>: View {
    var id: AssetID
    /// The ordinary picture it lies over.
    var ordinary: UIImage
    /// The size it is drawn at, in points; `density`: the pixels asked for, per pixel of the screen (2 where the photo is
    /// zoomed).
    var size: CGSize
    var density: CGFloat = 1
    var place: PhotoPlace
    /// Fitted into `size`, otherwise it fills it.
    var fits = false
    /// Off for a page beside the one on screen.
    var isWanted = true
    var alignment = Alignment.center
    /// Draws the bright picture exactly as the ordinary one under it.
    @ViewBuilder var picture: (UIImage) -> Picture

    private struct Copy {
        var id: AssetID
        var image: UIImage
        var light: PhotoLight
    }

    private struct Request: Equatable {
        var wish: BrightCopies.Wish
        /// The ordinary picture: another one is a sharper one, or the photo was edited in Photos.
        var ordinary: ObjectIdentifier
        var asks: Bool
    }

    @State private var copy: Copy?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast

    /// How the light comes and goes: slower than a photo fades in, so it seems to open up.
    static var fade: Animation { .easeInOut(duration: 0.4) }

    var body: some View {
        // Nothing at all on a screen without HDR and in the small places, most of a dense grid.
        if PhotoLightNow.shared.screenHeadroom > 1, PhotoLight.most(at: place) > .standard || copy != nil {
            light
        }
    }

    private var light: some View {
        let shown = copy.flatMap { $0.id == id ? $0 : nil }
        let now = PhotoLightNow.shared
        let asks = isWanted && size.width >= 1 && size.height >= 1
            && PhotoLight.asksForHDR(at: place, now.conditions(contrast: contrast), screenHeadroom: now.screenHeadroom)
        let pixels = CGSize(width: size.width.rounded(.up) * displayScale * density, height: size.height.rounded(.up) * displayScale * density)
        let request = Request(wish: BrightCopies.Wish(id: id, pixels: pixels, fits: fits), ordinary: ObjectIdentifier(ordinary), asks: asks)
        return Color.clear
            .overlay(alignment: alignment) {
                if let shown {
                    // The level belongs to the picture, which keeps it while it fades: never darker at one blow.
                    picture(shown.image)
                        .allowedDynamicRange(shown.light.dynamicRange)
                        .transition(.opacity)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: request) { await follow(request) }
    }

    private func follow(_ request: Request) async {
        guard request.asks else {
            turnDown()
            return
        }
        let light = PhotoLight.most(at: place)
        let found = await BrightCopies.shared.picture(request.wish, over: PixelSize(of: ordinary), kind: place.kind,
                                                      rest: place.rest, readsFile: PhotoLight.readsFile(at: place))
        guard !Task.isCancelled else { return }
        guard let found else {
            // The one that shows was made for another size or before the photo was edited.
            turnDown()
            return
        }
        if copy?.id == id {
            // The same photo at another size: already bright.
            copy = Copy(id: id, image: found, light: light)
        } else {
            withAnimation(Self.fade) { copy = Copy(id: id, image: found, light: light) }
        }
    }

    /// Back to the ordinary picture under it.
    private func turnDown() {
        guard copy != nil else { return }
        withAnimation(Self.fade) { copy = nil }
    }
}

extension PhotoLight {
    var dynamicRange: Image.DynamicRange {
        switch self {
        case .standard: .standard
        case .softened: .constrainedHigh
        case .full: .high
        }
    }
}

extension PhotoPlace {
    /// What the diagnostic report counts it as.
    var kind: PhotoLightTally.Kind {
        switch self {
        case .photoView, .lifted: .photoView
        case .pageCover, .cover, .underWords: .cover
        case .thumbnail, .covered: .thumbnail
        case .journey: .journey
        }
    }

    /// How long a photo stays on screen before its light is asked for: in lists and grids until the scrolling rests on it.
    var rest: Duration {
        switch self {
        case .photoView, .lifted, .journey: .zero
        case .pageCover, .cover, .underWords, .thumbnail, .covered: .milliseconds(300)
        }
    }
}
