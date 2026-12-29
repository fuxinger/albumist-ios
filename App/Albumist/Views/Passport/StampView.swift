import SwiftUI
import AlbumistMap

/// A country's stamp in its ink, a little worn (draft 3, E30-109). Only a picture: whoever shows it says what it is.
struct StampView: View {
    var code: String
    /// The month of the first visit there, and its year in the calendar all passports have.
    var month: Date
    var year: Int
    /// Nil: the passport asks whether the user was there (`init(asked:)`).
    var number: Int?
    /// Only a change of planes, counted by the user.
    var isStopover = false
    /// Its size against the passport's page.
    var scale: CGFloat = 1
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(country: Passport.Country, scale: CGFloat = 1) {
        code = country.code
        month = country.firstMonth
        year = country.firstDay.year
        number = country.number
        isStopover = country.isStopover
        self.scale = scale
    }

    /// The pale stamp of „Warst du hier?“ (E30-173), not pressed yet: as it would look, its ink only a hint.
    init(asked country: TravelCount.OpenCountry, scale: CGFloat = 1) {
        code = country.code
        month = country.firstDay.middleOfMonth
        year = country.firstDay.year
        number = nil
        isStopover = country.reason == .planes
        self.scale = scale
    }

    var body: some View {
        let stamp = PassportStamp(country: code), size = stamp.size
        Canvas { context, _ in
            context.scaleBy(x: scale, y: scale)
            StampPainter.paint(stamp, drawing: stamp.drawing(texts, seed: code), wornBy: contrast == .increased ? nil : PassportTexture.ink(for: code),
                               outline: outline(on: stamp), in: &context)
        }
        .frame(width: size.width * scale, height: size.height * scale)
        .rotationEffect(.degrees(stamp.tilt))
        .opacity(number == nil ? contrast == .increased ? 0.45 : 0.24 : 1)
        .blendMode(contrast == .increased ? .normal : scheme == .dark ? .screen : .multiply)
        .accessibilityHidden(true)
    }

    private func outline(on stamp: PassportStamp) -> Path? {
        stamp.form == .circle ? PassportGeography.shared.outlines[code] : nil
    }

    private var texts: StampDrawing.Texts {
        let locale = Locale(identifier: PassportStyle.words.language == .german ? "de_DE" : "en_US")
        return StampDrawing.Texts(
            arrival: isStopover ? String(localized: "TRANSIT", comment: "Rubber stamp in the passport: only a change of planes")
                : String(localized: "EINREISE", comment: "Rubber stamp in the passport: arrival"),
            country: PassportStyle.shortCountryName(code).uppercased(with: locale),
            month: month.formatted(.dateTime.month(.abbreviated).locale(locale)).replacingOccurrences(of: ".", with: "").uppercased(with: locale),
            year: String(year), number: number.map(String.init) ?? "?",
            numberTitle: String(localized: "LAND", comment: "Rubber stamp: the word above the country's number (LAND 4 NR.; English NO. 4)"),
            numberNote: PassportStyle.words.language == .german ? "NR." : "")
    }
}

/// Strokes and writes a `StampDrawing`.
@MainActor
enum StampPainter {
    /// `outline`: the country in a square of 1 by 1, on the round stamp alone.
    static func paint(_ stamp: PassportStamp, drawing: StampDrawing, wornBy wear: Image?, outline: Path?, in context: inout GraphicsContext) {
        let ink = GraphicsContext.Shading.color(PassportStyle.color(stamp.ink)), size = stamp.size
        context.drawLayer { layer in
            for line in drawing.lines {
                var path = Path()
                path.addLines(line.points.map { CGPoint(x: $0.x, y: $0.y) })
                if line.isClosed { path.closeSubpath() }
                layer.stroke(path, with: ink, style: StrokeStyle(lineWidth: line.width, lineCap: .round, lineJoin: .round,
                                                                 dash: line.isDashed ? [3, 3] : []))
            }
            if let outline, let spot = drawing.outline {
                let place = CGAffineTransform(translationX: spot.center.x - spot.side / 2, y: spot.center.y - spot.side / 2)
                    .scaledBy(x: spot.side, y: spot.side)
                layer.fill(outline.applying(place), with: ink, style: FillStyle(eoFill: true))
            }
            for words in drawing.words { write(words, with: ink, in: layer) }
            if let wear {
                // What the rubber did not print: cut out of the ink, so the paper shows.
                layer.blendMode = .destinationIn
                layer.fill(Path(CGRect(x: -4, y: -4, width: size.width + 8, height: size.height + 8)), with: .tiledImage(wear))
            }
        }
    }

    private struct Letter {
        var text: GraphicsContext.ResolvedText
        var width: Double
        var baseline: Double
    }

    private static func write(_ words: StampDrawing.Words, with ink: GraphicsContext.Shading, in context: GraphicsContext) {
        let font = Font.system(size: words.size, weight: .heavy), free = CGSize(width: 1_000, height: 1_000)
        func resolved(_ text: String) -> GraphicsContext.ResolvedText {
            var text = context.resolve(Text(verbatim: text).font(font))
            text.shading = ink
            return text
        }
        let letters = words.text.map { resolved(String($0)) }.map { Letter(text: $0, width: $0.measure(in: free).width + words.tracking,
                                                                           baseline: $0.firstBaseline(in: free)) }
        let natural = letters.reduce(0) { $0 + $1.width }, fit = words.placement.fit(natural: natural)
        var middles: [Double] = [], at = -natural / 2
        for letter in letters {
            middles.append((at + letter.width / 2) * fit.across * fit.size)
            at += letter.width
        }
        let places: [StampDrawing.LetterPlace] = switch words.placement {
        case .straight(let x, let y, _): middles.map { StampDrawing.LetterPlace(x: x + $0, y: y, angle: 0) }
        case .arc: words.placement.letterPlaces(at: middles)
        }
        for (letter, place) in zip(letters, places) {
            var spot = context
            spot.translateBy(x: place.x, y: place.y)
            spot.rotate(by: .radians(place.angle))
            spot.scaleBy(x: fit.across * fit.size, y: fit.size)
            spot.draw(letter.text, at: CGPoint(x: 0, y: -letter.baseline), anchor: .top)
        }
    }
}
