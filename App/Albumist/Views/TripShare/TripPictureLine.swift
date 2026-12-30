import SwiftUI
import AlbumistCore
import AlbumistMap

/// The line of a trip on its picture to share, with its dots and names, or the outline of its country: the one place that says how it looks.
/// The red thread of the app is being drawn anew (A261); it takes this view's place and gets the same `TripPictureDrawing`.
struct TripPictureLine: View, Animatable {
    var drawing: TripPictureDrawing
    /// How much of the line is there, 0 ... 1; the dots and names come with its end.
    var drawn = 1.0

    nonisolated var animatableData: Double {
        get { drawn }
        set { drawn = newValue }
    }

    var body: some View {
        let shown = min(max(drawn, 0), 1)
        Canvas { context, _ in
            let land = Self.outline(drawing)
            context.fill(land, with: .color(FilmStyle.warm.opacity(0.13)), style: FillStyle(eoFill: true))
            context.stroke(land, with: .color(FilmStyle.warm.opacity(0.75)), style: StrokeStyle(lineWidth: 1.1, lineJoin: .round))
            let line = Self.line(drawing).trimmedPath(from: 0, to: shown)
            context.drawLayer { glow in
                glow.addFilter(.blur(radius: 3))
                glow.stroke(line, with: .color(FilmStyle.warm.opacity(0.28)), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
            }
            context.stroke(line, with: .color(FilmStyle.warmWhite), style: StrokeStyle(lineWidth: drawing.lineWidth, lineCap: .round, lineJoin: .round))
            context.opacity = drawing.line.isEmpty ? 1 : max(0, shown * 2 - 1)
            for dot in drawing.dots {
                if dot.glows { context.fill(Self.circle(dot, 10), with: .color(FilmStyle.warm.opacity(0.28))) }
                context.fill(Self.circle(dot, dot.radius), with: .color(FilmStyle.warm))
                context.stroke(Self.circle(dot, dot.radius), with: .color(Color(red: 0.10, green: 0.07, blue: 0.05).opacity(0.55)), lineWidth: 1)
            }
            for name in drawing.names {
                let text = context.resolve(Text(verbatim: name.text).font(Font(TripShareFonts.name(name.size))).foregroundStyle(FilmStyle.warmWhite))
                let room = CGSize(width: 1_000, height: 100)
                context.draw(text, at: CGPoint(x: name.start.x, y: name.start.y - text.firstBaseline(in: room)), anchor: .topLeading)
            }
        }
        .accessibilityHidden(true)
    }

    private static func circle(_ dot: TripPictureDrawing.Dot, _ radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: dot.middle.x - radius, y: dot.middle.y - radius, width: 2 * radius, height: 2 * radius))
    }

    private static func point(_ point: TripPictureDrawing.Point) -> CGPoint { CGPoint(x: point.x, y: point.y) }

    private static func outline(_ drawing: TripPictureDrawing) -> Path {
        var path = Path()
        for ring in drawing.outline {
            path.addLines(ring.map(point))
            path.closeSubpath()
        }
        return path
    }

    private static func line(_ drawing: TripPictureDrawing) -> Path {
        var path = Path()
        for step in drawing.line {
            switch step {
            case .move(let to): path.move(to: point(to))
            case .line(let to): path.addLine(to: point(to))
            case .curve(let to, let first, let second): path.addCurve(to: point(to), control1: point(first), control2: point(second))
            }
        }
        return path
    }
}
