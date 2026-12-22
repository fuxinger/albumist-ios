import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The photo on a country's page: the user's own, engraved for the paper (`Engraving`) and in colour under the finger. Made on
/// the iPhone, kept for the last countries looked at.
@MainActor
enum PassportPictures {
    /// The picture on the page, in its points.
    static let size = CGSize(width: 305, height: 229)
    nonisolated private static let pixels = CGSize(width: 640, height: 480)

    struct Picture: Sendable {
        var photo: Image
        /// Only its ink: the page gives it the country's colour.
        var engraving: Image
    }

    private final class Kept { let picture: Picture; init(_ picture: Picture) { self.picture = picture } }
    private static let cache: NSCache<NSString, Kept> = {
        let cache = NSCache<NSString, Kept>()
        cache.countLimit = 12
        return cache
    }()

    /// The cover and a page can want the same photo at once: it is engraved once.
    private static let making = MakingOnce<NSString, Picture?>()

    static func kept(_ id: AssetID, dark: Bool) -> Picture? { cache.object(forKey: key(id, dark))?.picture }

    /// nil when Photos has nothing of it on this iPhone: the page then shows the country's outline.
    static func picture(for id: AssetID, dark: Bool, from source: any CoverSource = ThumbnailCache.shared) async -> Picture? {
        if let kept = kept(id, dark: dark) { return kept }
        guard case .image(let image, let screenshot) = await source.cover(for: id, pixels: pixels), !Task.isCancelled else { return nil }
        return await making.make(key(id, dark)) {
            if let kept = kept(id, dark: dark) { return kept }
            let made = await Task.detached(priority: .userInitiated) { () -> (photo: CGImage, engraving: CGImage)? in
                guard let photo = cropped(image, screenshot: screenshot), let engraving = engraved(photo, dark: dark) else { return nil }
                return (photo, engraving)
            }.value
            guard let made else { return nil }
            return keep(photo: made.photo, engraving: made.engraving, for: id, dark: dark)
        }
    }

    @discardableResult
    private static func keep(photo: CGImage, engraving: CGImage, for id: AssetID, dark: Bool) -> Picture {
        let picture = Picture(photo: Image(decorative: photo, scale: 2),
                              engraving: Image(decorative: engraving, scale: 2).renderingMode(.template))
        cache.setObject(Kept(picture), forKey: key(id, dark))
        return picture
    }

    /// The photo behind the moments: small, blurred and a little dark; nil when Photos has nothing of it on this iPhone.
    static func stage(for id: AssetID, from source: any CoverSource = ThumbnailCache.shared) async -> UIImage? {
        guard case .image(let image, _) = await source.cover(for: id, pixels: pixels) else { return nil }
        return await Task.detached(priority: .userInitiated) { FilmPictureCut.soft(image) }.value
    }

    #if DEBUG
    /// AlbumistTests only: a drawn photo in place of one from Photos, so a page shows its engraving (no photo is in the simulator).
    static func keepForTesting(_ image: UIImage, for id: AssetID) {
        guard let photo = cropped(image, screenshot: false) else { return }
        for dark in [false, true] {
            guard let made = engraved(photo, dark: dark) else { continue }
            keep(photo: photo, engraving: made, for: id, dark: dark)
        }
    }
    #endif

    private static func key(_ id: AssetID, _ dark: Bool) -> NSString { "\(id.rawValue)#\(dark)" as NSString }

    /// The part the page shows, cut like every cover of the app (`CoverLoader.focus`).
    nonisolated private static func cropped(_ image: UIImage, screenshot: Bool) -> CGImage? {
        let focus = CoverLoader.focus(imageSize: image.size, screenshot: screenshot, target: pixels)
        let place = CoverLoader.placement(imageSize: image.size, focus: focus, filling: pixels)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: pixels, format: format).image { _ in image.draw(in: place) }.cgImage
    }

    nonisolated private static func engraved(_ photo: CGImage, dark: Bool) -> CGImage? {
        let width = photo.width, height = photo.height
        var gray = [UInt8](repeating: 0, count: width * height)
        let drawn = gray.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(photo, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        let ink = Engraving.ink(gray: gray, width: width, height: height, onDark: dark)
        guard !ink.isEmpty, let provider = CGDataProvider(data: Data(ink.flatMap { [0, 0, 0, $0] as [UInt8] }) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// The picture of a country's page: engraved, and where a finger holds it (with Reduce Motion: after a tap) in colour, like the
/// pictures of a real passport under special light.
struct PassportPicture: View {
    var country: Passport.Country
    /// On a shared picture and for a change of planes: the outline, never a photo (it can show the place).
    var showsOutline: Bool
    /// Where the stamp lies on it: the engraving gives way there, so its month and year are read.
    var stamp: CGRect
    var onLight: () -> Void = {}
    @State private var picture: PassportPictures.Picture?
    @State private var missing = false
    @State private var light: CGPoint?
    @State private var whole = false
    @State private var geography = PassportGeography.shared
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// With Smart Invert the page is turned round like every page: the engraving is then made for what it becomes, no negative.
    @Environment(\.accessibilityInvertColors) private var inverts
    @Environment(\.passportPrinting) private var printing

    var body: some View {
        let ink = PassportStyle.color(PassportStamp(country: country.code).ink), size = PassportPictures.size
        ZStack {
            if showsOutline || missing || country.cover == nil {
                outline(ink).modifier(EngravingPress(printed: printing?.engraved ?? 1, ink: ink))
            } else if let picture {
                picture.engraving.resizable()
                    .foregroundStyle(ink)
                    .mask { if printing?.stamp(country.code) == .above { Rectangle() } else { givesWay } }
                    .modifier(EngravingPress(printed: printing?.engraved ?? 1, ink: ink))
                picture.photo.resizable()
                    .mask { lightSpot(in: size) }
                    .accessibilityIgnoresInvertColors()
                    .opacity(light == nil && !whole ? 0 : 1)
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay {
            Rectangle().strokeBorder(ink.opacity(0.46), lineWidth: 1).padding(-7)
            Rectangle().strokeBorder(ink.opacity(0.3), lineWidth: 0.6).padding(-3)
        }
        .contentShape(Rectangle())
        .modifier(HoldLight(isOn: picture != nil && !showsOutline, reduceMotion: reduceMotion, light: $light, whole: $whole, onLight: onLight))
        .animation(.easeOut(duration: 0.3), value: light == nil)
        .animation(.easeOut(duration: 0.35), value: whole)
        .task(id: Wanted(id: showsOutline ? nil : country.cover, dark: onDark)) {
            guard !showsOutline, let id = country.cover else { return }
            if let kept = PassportPictures.kept(id, dark: onDark) { picture = kept; return }
            let made = await PassportPictures.picture(for: id, dark: onDark)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.4)) { (picture, missing) = (made, made == nil) }
        }
        .accessibilityElement()
        .accessibilityHidden(showsOutline || picture == nil)
        .accessibilityLabel(Text("\(PassportStyle.countryName(country.code)): dein Foto, wie auf Papier gestochen"))
        .accessibilityHint(Text("Zeigt das Foto in Farbe"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { whole.toggle(); onLight() }
    }

    private var onDark: Bool { (scheme == .dark) != inverts }

    private struct Wanted: Equatable {
        var id: AssetID?
        var dark: Bool
    }

    private func outline(_ ink: Color) -> some View {
        Canvas { context, size in
            guard let shape = geography.outlines[country.code] else { return }
            let side = min(size.width, size.height) - 34
            let place = CGAffineTransform(translationX: (size.width - side) / 2, y: (size.height - side) / 2).scaledBy(x: side, y: side)
            let drawn = shape.applying(place)
            context.fill(drawn, with: .color(ink.opacity(0.16)), style: FillStyle(eoFill: true))
            context.stroke(drawn, with: .color(ink), style: StrokeStyle(lineWidth: 0.9, lineJoin: .round))
        }
    }

    /// Everything but a soft oval under the stamp, where a sixth of the ink stays.
    private var givesWay: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            let across = stamp.width / 2 + 18, down = stamp.height / 2 + 16
            var oval = context
            oval.blendMode = .destinationOut
            oval.translateBy(x: stamp.midX, y: stamp.midY)
            oval.scaleBy(x: 1, y: down / across)
            let fade = Gradient(stops: [.init(color: .black.opacity(0.84), location: 0), .init(color: .black.opacity(0.84), location: 0.58),
                                        .init(color: .black.opacity(0), location: 1)])
            oval.fill(Path(ellipseIn: CGRect(x: -across, y: -across, width: 2 * across, height: 2 * across)),
                      with: .radialGradient(fade, center: .zero, startRadius: 0, endRadius: across))
        }
    }

    @ViewBuilder
    private func lightSpot(in size: CGSize) -> some View {
        if whole {
            Rectangle()
        } else {
            // A little above the finger, so the finger does not hide it.
            let spot = light ?? CGPoint(x: size.width / 2, y: size.height / 2)
            RadialGradient(stops: [.init(color: .black, location: 0.42), .init(color: .clear, location: 1)],
                           center: UnitPoint(x: spot.x / size.width, y: (spot.y - 46) / size.height), startRadius: 0, endRadius: 118)
        }
    }
}

/// Hold to light the photo up under the finger; with Reduce Motion a tap shows it whole and hides it again.
private struct HoldLight: ViewModifier {
    var isOn: Bool
    var reduceMotion: Bool
    @Binding var light: CGPoint?
    @Binding var whole: Bool
    var onLight: () -> Void

    func body(content: Content) -> some View {
        if !isOn {
            content
        } else if reduceMotion {
            content.onTapGesture { whole.toggle(); onLight() }
        } else {
            content.gesture(HoldRecognizer { place in
                if light == nil, place != nil { onLight() }
                light = place
            })
        }
    }
}

/// UIKit's long press, which knows where the finger is from the first moment; a swipe before it still turns the page, a drag up
/// still scrolls.
private struct HoldRecognizer: UIGestureRecognizerRepresentable {
    /// nil once the finger is lifted.
    var onChange: (CGPoint?) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.23
        recognizer.allowableMovement = 9
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onChange(context.converter.localLocation)
        default: onChange(nil)
        }
    }
}
