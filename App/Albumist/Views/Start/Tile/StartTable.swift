import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// What a tile's drawing shows, and how its picture and the masks over its prints are named in the asset catalog.
enum StartTableDrawing: Equatable {
    case globe, pass
    /// The passport without a sheet: there is no stamp yet.
    case passEmpty
    /// The table without the passport, which is on its way (`PassportMomentShow`).
    case passGone

    func picture(wide: Bool) -> String {
        let language = PassportStyle.words.language == .german ? "De" : "En"
        let name = switch self {
        case .globe: "TableGlobe"
        case .pass: "TablePass" + language
        case .passEmpty: "TablePassEmpty" + language
        case .passGone: "TablePassGone"
        }
        return name + (wide ? "Wide" : "")
    }

    /// Where a photo is seen; without the sheet the prints are seen as with it.
    func mask(_ number: Int, wide: Bool) -> String {
        let name = switch self {
        case .globe: "TableGlobe"
        case .pass, .passEmpty: "TablePass"
        case .passGone: "TablePassGone"
        }
        return name + (wide ? "Wide" : "") + "Print\(number + 1)"
    }
}

/// The drawn table of a tile (A197, „Auf dem Tisch“, E30-145) with the user's own photos on its prints: each is laid onto the four corners
/// of its paper and multiplied with the drawing, so light and shadow lie on it, and only where nothing lies over it (`TileTable`, masks in
/// the asset catalog, `tools/tile_pictures.py`). `things`: what stands on the table besides, in the picture's units times `scale`.
struct StartTable<Things: View>: View {
    var drawing: StartTableDrawing
    var isWide: Bool
    /// By print; a print without one stays empty paper.
    var photos: [AssetID]
    @ViewBuilder var things: (_ scale: Double) -> Things

    var body: some View {
        let picture = TileTable.Picture(globe: drawing == .globe, wide: isWide), size = picture.size
        Color.clear
            .aspectRatio(size.width / size.height, contentMode: .fit)
            .overlay {
                GeometryReader { space in
                    let scale = Double(space.size.width) / size.width
                    ZStack(alignment: .topLeading) {
                        Image(drawing.picture(wide: isWide)).resizable()
                        ForEach(Array(zip(picture.prints, photos).enumerated()), id: \.offset) { number, given in
                            TablePhoto(id: given.1, print: given.0, scale: scale)
                                .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
                                .mask { Image(drawing.mask(number, wide: isWide)).resizable() }
                                .blendMode(.multiply)
                        }
                        things(scale)
                    }
                    .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
                    .compositingGroup()
                    .clipped()
                }
            }
            // The table is a picture: the same way round in every language, and no negative with Smart Invert.
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityIgnoresInvertColors()
            .accessibilityHidden(true)
    }
}

/// One photo on its paper: cut as every cover of the app (`CoverLoader.focus`), with a hairline to the paper's edge. The small preview Photos
/// keeps of a photo in iCloud is enough here; with nothing of it on the iPhone the paper stays empty.
private struct TablePhoto: View {
    var id: AssetID
    var print: TileTable.Print
    var scale: Double
    @State private var loaded: Loaded?
    @Environment(\.displayScale) private var displayScale

    private struct Loaded {
        var id: AssetID
        var image: UIImage
        var isScreenshot: Bool
    }

    private struct Wanted: Equatable {
        var id: AssetID
        var pixels: CGSize
    }

    var body: some View {
        let size = CGSize(width: print.size.width * scale, height: print.size.height * scale)
        let pixels = print.pixels(scale: scale, displayScale: displayScale)
        ZStack(alignment: .topLeading) {
            if let loaded, loaded.id == id {
                let focus = CoverLoader.focus(imageSize: loaded.image.size, screenshot: loaded.isScreenshot, target: size)
                let place = CoverLoader.placement(imageSize: loaded.image.size, focus: focus, filling: size)
                Image(uiImage: loaded.image).resizable().accessibilityIgnoresInvertColors()
                    .frame(width: place.width, height: place.height)
                    .offset(x: place.minX, y: place.minY)
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
                    .clipped()
                    .overlay { Rectangle().strokeBorder(.black.opacity(0.15), lineWidth: 1 / displayScale) }
                    .projectionEffect(ProjectionTransform(print.quad.scaled(by: scale), from: size))
                    .transition(.opacity)
            }
        }
        .task(id: Wanted(id: id, pixels: pixels)) {
            guard case .image(let image, let screenshot) = await ThumbnailCache.shared.cover(for: id, pixels: pixels), !Task.isCancelled else { return }
            withAnimation(loaded == nil ? .easeOut(duration: 0.25) : nil) { loaded = Loaded(id: id, image: image, isScreenshot: screenshot) }
        }
    }
}

extension TileTable.Print {
    /// How large its photo is asked for.
    func pixels(scale: Double, displayScale: CGFloat) -> CGSize {
        CGSize(width: (size.width * scale * Double(displayScale)).rounded(.up), height: (size.height * scale * Double(displayScale)).rounded(.up))
    }
}

extension ProjectionTransform {
    /// Lays a flat view of this size onto four corners.
    init(_ quad: TileQuad, from size: CGSize) {
        let way = quad.way(from: TileTable.Size(width: size.width, height: size.height))
        self.init()
        // x and y of a point times this matrix, the point before it as a row.
        m11 = CGFloat(way.a); m12 = CGFloat(way.b); m13 = CGFloat(way.g)
        m21 = CGFloat(way.c); m22 = CGFloat(way.d); m23 = CGFloat(way.h)
        m31 = CGFloat(way.e); m32 = CGFloat(way.f); m33 = 1
    }
}

/// The newest stamp on the sheet that looks out of the passport: the country and the year of its first visit in dark red, small, as pressed
/// by hand. A long name gets smaller, never cut. The whole stamp stands in the book (`StampView`).
struct TableStamp: View {
    var country: Passport.Country
    var isWide: Bool
    var scale: Double
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let field = CGSize(width: TileTable.Stamp.field.width * scale, height: TileTable.Stamp.field.height * scale)
        stamp
            .rotationEffect(.degrees(TileTable.Stamp.degrees))
            .position(x: TileTable.Stamp.middle.x * scale, y: TileTable.Stamp.middle.y * scale)
            .frame(width: field.width, height: field.height)
            .projectionEffect(ProjectionTransform(TileTable.stampField(wide: isWide).scaled(by: scale), from: field))
    }

    private var isGerman: Bool { PassportStyle.words.language == .german }

    private var stamp: some View {
        VStack(spacing: -0.5 * scale) {
            Text(verbatim: PassportStyle.shortCountryName(country.code).uppercased(with: Locale(identifier: isGerman ? "de_DE" : "en_US")))
                .font(.system(size: 8.2 * scale, weight: .heavy)).tracking(0.5 * scale)
                .minimumScaleFactor(0.2)
            Text(verbatim: String(country.firstDay.year))
                .font(.system(size: 8.8 * scale, weight: .heavy)).tracking(0.7 * scale)
        }
        .lineLimit(1)
        .padding(.horizontal, 4.5 * scale)
        .frame(width: TileTable.Stamp.size.width * scale, height: TileTable.Stamp.size.height * scale)
        .overlay {
            RoundedRectangle(cornerRadius: 3 * scale).strokeBorder(lineWidth: 1.05 * scale)
            RoundedRectangle(cornerRadius: 1.8 * scale).inset(by: 1.8 * scale)
                .strokeBorder(style: StrokeStyle(lineWidth: 0.5 * scale, dash: [2 * scale, scale]))
        }
        .foregroundStyle(contrast == .increased ? Color(red: 0.42, green: 0.04, blue: 0.03) : Color(red: 0.62, green: 0.16, blue: 0.12))
        .mask {
            if contrast == .increased { Rectangle() } else { Rectangle().fill(.image(PassportTexture.ink(for: country.code))) }
        }
        .dynamicTypeSize(.large)
    }
}
