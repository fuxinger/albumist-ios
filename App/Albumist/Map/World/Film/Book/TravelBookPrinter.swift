import UIKit
import MetalKit
import AlbumistCore
import AlbumistMap

/// Prints what is on the album's paper: its pages, the cover's words, the letters of the trip's name, the small photos. Off the main thread.
struct TravelBookPrinter: Sendable {
    let press: TravelBookPress

    /// A page as the player hands it over, with its photos.
    struct Page: Sendable {
        var plan: TravelBookPage
        var title: String
        var when: String
        var photos: [AssetID: UIImage]
    }

    /// Of a page's own points (`TravelBookPage.width`), so many become a point of its picture: about what the largest iPhone shows of it.
    static let share = 0.85

    nonisolated private static func serif(_ size: CGFloat, _ weight: UIFont.Weight = .semibold) -> UIFont {
        let font = UIFont.systemFont(ofSize: size, weight: weight)
        return font.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? font
    }

    /// UIKit draws into `context`, which counts from the top.
    nonisolated private static func uikit(_ context: CGContext, _ draw: () -> Void) {
        UIGraphicsPushContext(context)
        draw()
        UIGraphicsPopContext()
    }

    /// How a line is written: `space` between its letters as a share of their size; smaller where it would be wider than `room`.
    private struct Line {
        let size: CGFloat
        var space: CGFloat = 0
        let colour: UIColor
        let room: CGFloat
    }

    /// One line around `middle` with its letters standing on `base`.
    nonisolated private static func write(_ text: String, _ line: Line, middle: CGFloat, base: CGFloat) {
        func made(_ size: CGFloat) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [.font: serif(size), .foregroundColor: line.colour, .kern: line.space * size])
        }
        let wide = made(line.size).size().width, fits = wide > line.room ? line.size * line.room / wide : line.size, text = made(fits)
        text.draw(at: CGPoint(x: middle - text.size().width / 2, y: base - serif(fits).ascender))
    }

    // MARK: Pages

    @concurrent
    func page(_ page: Page) async -> (any MTLTexture)? {
        let share = Self.share, wide = TravelBookPage.width, tall = TravelBookPage.height
        return try? press.drawn(Int(wide * share), Int(tall * share)) { context in
            context.scaleBy(x: share, y: share)
            Self.uikit(context) {
                UIColor(red: 0.914, green: 0.875, blue: 0.788, alpha: 1).setFill()
                UIRectFill(CGRect(x: 0, y: 0, width: wide, height: tall))
                if page.plan.hasTitle {
                    Self.write(page.title, Line(size: 118, colour: UIColor(red: 0.227, green: 0.169, blue: 0.114, alpha: 1), room: 1_060), middle: wide / 2,
                               base: 232)
                    Self.write(page.when, Line(size: 44, space: 0.07, colour: UIColor(red: 0.478, green: 0.384, blue: 0.278, alpha: 1), room: 1_060),
                               middle: wide / 2, base: 312)
                }
                for print in page.plan.prints { Self.draw(print, page.photos[print.photo], context) }
            }
        }
    }

    /// A photo with its white rim and its shadow on the page; one that did not come leaves the rim's paper.
    nonisolated private static func draw(_ print: TravelBookPrint, _ photo: UIImage?, _ context: CGContext) {
        context.saveGState()
        context.translateBy(x: print.x, y: print.y)
        context.rotate(by: print.turn)
        let place = CGRect(x: -print.width / 2, y: -print.height / 2, width: print.width, height: print.height)
        context.saveGState()
        // The shadow of Core Graphics counts in the picture's own points, whatever the scale.
        let dark = UIColor(red: 0.16, green: 0.10, blue: 0.04, alpha: 0.45).cgColor
        context.setShadow(offset: CGSize(width: 0, height: 9 * share), blur: 22 * share, color: dark)
        UIColor(red: 0.984, green: 0.973, blue: 0.945, alpha: 1).setFill()
        context.fill(place.insetBy(dx: -TravelBookPage.rim, dy: -TravelBookPage.rim))
        context.restoreGState()
        if let photo { fill(place, with: photo, context) }
        context.restoreGState()
    }

    /// The photo's middle part of the place's shape (`TravelBookPages.window`), drawn upright.
    nonisolated static func fill(_ place: CGRect, with photo: UIImage, _ context: CGContext) {
        let window = TravelBookPages.window(photo: photo.size.width / max(photo.size.height, 1), place: place.width / max(place.height, 1))
        let wide = place.width / window.width, tall = place.height / window.height
        context.saveGState()
        context.clip(to: place)
        photo.draw(in: CGRect(x: place.minX - window.left * wide, y: place.minY - window.top * tall, width: wide, height: tall))
        context.restoreGState()
    }

    /// The same for a video's picture, which is upright already.
    nonisolated static func fill(_ place: CGRect, with picture: CGImage, _ context: CGContext) {
        let window = TravelBookPages.window(photo: Double(picture.width) / Double(max(picture.height, 1)), place: place.width / max(place.height, 1))
        let wide = place.width / window.width, tall = place.height / window.height
        context.saveGState()
        context.clip(to: place)
        TravelBookPress.put(picture, in: CGRect(x: place.minX - window.left * wide, y: place.minY - window.top * tall, width: wide, height: tall), of: context)
        context.restoreGState()
    }

    // MARK: Photos

    /// Up to `columns` * `rows` photos in one picture, each cell `side` wide; the parts of the picture they lie in, by photo.
    struct Sheet: @unchecked Sendable {
        let texture: any MTLTexture
        let parts: [SIMD4<Float>]
    }

    @concurrent
    func grid(_ photos: [UIImage], aspects: [Double], columns: Int, rows: Int, side: Int) async -> Sheet? {
        guard !photos.isEmpty else { return nil }
        let wide = columns * side, tall = rows * side
        let places = photos.indices.prefix(columns * rows).map { index -> CGRect in
            let aspect = max(aspects.indices.contains(index) ? aspects[index] : 1, 0.2)
            return CGRect(x: Double(index % columns * side), y: Double(index / columns * side), width: Double(side) * min(1, aspect),
                          height: Double(side) * min(1, 1 / aspect))
        }
        let drawn = try? press.drawn(wide, tall) { context in
            Self.uikit(context) { for (place, photo) in zip(places, photos) { Self.fill(place, with: photo, context) } }
        }
        return drawn.map { Sheet(texture: $0, parts: places.map { place in
            // Half a point inside, so a neighbour never shows at the edge.
            SIMD4(Float((place.minX + 0.5) / Double(wide)), Float((place.minY + 0.5) / Double(tall)), Float((place.width - 1) / Double(wide)),
                  Float((place.height - 1) / Double(tall)))
        }) }
    }

    /// One photo `width` by `height` points large.
    @concurrent
    func photo(_ photo: UIImage, width: Int, height: Int) async -> (any MTLTexture)? {
        try? press.drawn(width, height) { context in
            Self.uikit(context) { Self.fill(CGRect(x: 0, y: 0, width: width, height: height), with: photo, context) }
        }
    }

    /// The film's last picture but for the places' marks, which come into it last (`TravelBookFarewellPlayer.take`).
    @concurrent
    func last(_ picture: TravelBookStill.Picture) async -> TravelBookPress.Draft? { try? press.draft(picture.width, picture.height) { picture.draw(in: $0) } }

    // MARK: The cover

    /// The photo on the cover, point for point as it was cut (`TravelBookRequest.cover`), in its own strong colours (Display P3).
    @concurrent
    func cover(_ photo: CGImage) async -> (any MTLTexture)? {
        try? press.drawn(photo.width, photo.height, colours: CGColorSpace.displayP3) { context in
            context.interpolationQuality = .none
            TravelBookPress.put(photo, in: CGRect(x: 0, y: 0, width: photo.width, height: photo.height), of: context)
        }
    }

    /// The gold on the cover, white on black: the album's name and the years of its trips (430 by 144 of the book's points).
    @concurrent
    func title(_ name: String, years: String) async -> (any MTLTexture)? {
        try? press.drawn(1_290, 432, isColour: false) { context in
            Self.uikit(context) {
                UIColor.black.setFill()
                UIRectFill(CGRect(x: 0, y: 0, width: 1_290, height: 432))
                Self.write(name, Line(size: 190, colour: .white, room: 1_200), middle: 645, base: 206)
                Self.write(years, Line(size: 54, space: 0.18, colour: .white, room: 1_000), middle: 645, base: 388)
            }
        }
    }

    struct Letters: @unchecked Sendable {
        let texture: any MTLTexture
        let name: [TravelBookWord]
        let date: TravelBookWord?
    }

    /// The trip's name and its time as pieces of paper: a picture of all of them, white on black, and where each stands in its line.
    @concurrent
    func letters(_ name: String, when: String) async -> Letters? {
        let wide = 2_048, tall = 1_024, probe = Self.serif(100)
        func width(_ text: String) -> Double { Double((text as NSString).size(withAttributes: [.font: probe]).width) / 100 }
        let lines = TravelBookName.lines(name, width: width)
        guard !lines.isEmpty else { return nil }
        // As large as all of them fit.
        var size = lines.count > 1 ? 170.0 : 200.0
        var laid: (pieces: [Piece], words: [TravelBookWord])?
        while laid == nil, size > 30 {
            laid = Self.laid(lines.map { Row(text: $0, size: size) } + [Row(text: when, size: min(80, size * 0.5), space: 0.08)], wide: wide, tall: tall)
            size *= 0.85
        }
        guard let laid, laid.words.count == lines.count + 1 else { return nil }
        let drawn = try? press.drawn(wide, tall, isColour: false) { context in
            Self.uikit(context) {
                UIColor.black.setFill()
                UIRectFill(CGRect(x: 0, y: 0, width: wide, height: tall))
                for piece in laid.pieces {
                    let look: [NSAttributedString.Key: Any] = [.font: Self.serif(piece.size), .foregroundColor: UIColor.white]
                    (piece.text as NSString).draw(at: CGPoint(x: piece.x, y: piece.y), withAttributes: look)
                }
            }
        }
        return drawn.map { Letters(texture: $0, name: Array(laid.words.prefix(lines.count)), date: when.isEmpty ? nil : laid.words.last) }
    }

    private struct Piece: Sendable {
        var text: String, x: Double, y: Double, size: Double
    }

    private struct Row: Sendable {
        let text: String
        let size: Double
        var space = 0.0
    }

    /// Where every piece of the lines lies in a picture `wide` by `tall`; nil when they do not all fit.
    nonisolated private static func laid(_ lines: [Row], wide: Int, tall: Int) -> (pieces: [Piece], words: [TravelBookWord])? {
        var x = 0.0, y = 0.0, row = 0.0, pieces: [Piece] = [], words: [TravelBookWord] = []
        for line in lines {
            let font = serif(line.size), rim = (line.size * 0.12).rounded(.up) + 2, high = (font.ascender - font.descender).rounded(.up) + 2 * rim
            var left = 0.0, letters: [TravelBookWord.Letter] = []
            for piece in TravelBookName.pieces(line.text) {
                let long = Double((piece as NSString).size(withAttributes: [.font: font]).width)
                if !piece.allSatisfy(\.isWhitespace) {
                    let room = long.rounded(.up) + 2 * rim + 2
                    if x + room > Double(wide) { (x, y, row) = (0, y + row, 0) }
                    guard room <= Double(wide), y + high <= Double(tall) else { return nil }
                    pieces.append(Piece(text: piece, x: x + rim, y: y + rim, size: line.size))
                    let part = SIMD4(Float(x / Double(wide)), Float(y / Double(tall)), Float(room / Double(wide)), Float(high / Double(tall)))
                    letters.append(TravelBookWord.Letter(left: left / line.size, width: long / line.size, part: part, wide: room / line.size,
                                                         tall: high / line.size, foot: (rim - font.descender) / line.size))
                    (x, row) = (x + room, max(row, high))
                }
                left += long + line.space * line.size
            }
            words.append(TravelBookWord(letters: letters, width: max((left - line.space * line.size) / line.size, 0.01)))
        }
        return (pieces, words)
    }
}

extension TravelBookCover.Photo {
    init(of picture: any MTLTexture) { self.init(columns: picture.width, rows: picture.height) }
}
