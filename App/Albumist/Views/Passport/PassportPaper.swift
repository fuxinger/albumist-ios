import SwiftUI
import AlbumistMap

/// A page's paper: a soft shade towards the spine, the fine waves and, on the overview, the rosette of a real passport, and a
/// little grain. Drawn here, no pictures. The lines fade out where small print stands. With "Increase Contrast" only the plain page.
struct PassportPaper: View {
    enum Pattern: Equatable {
        /// The overview: a rosette behind the numbers and petrol waves.
        case rosette
        /// Map, stamps and the last page: sand-coloured waves.
        case waves
        /// A country's page: waves in its ink.
        case country(PassportStamp.Ink, number: Int)
        /// The back of a page: nothing.
        case plain
    }

    var pattern: Pattern
    /// The spine is on the right: the back of a turning page.
    var mirrored = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        Canvas { context, size in
            let page = Path(CGRect(origin: .zero, size: size))
            let near = CGPoint(x: mirrored ? size.width : 0, y: 0), far = CGPoint(x: mirrored ? size.width * 0.86 : size.width * 0.14, y: 0)
            context.fill(page, with: .linearGradient(Gradient(colors: [PassportStyle.edge, PassportStyle.paper]), startPoint: near, endPoint: far))
            if contrast != .increased {
                context.drawLayer { lines in
                    pattern(in: &lines, dark: dark)
                    fade(&lines, size: size)
                }
                context.opacity = dark ? 0.05 : 0.07
                if dark { context.addFilter(.colorInvert()) }
                context.fill(page, with: .tiledImage(PassportTexture.grain))
            }
        }
        .overlay {
            // The fold: darker where the page goes into the spine.
            LinearGradient(stops: [.init(color: fold(dark ? 0.55 : 0.2), location: 0), .init(color: fold(dark ? 0.15 : 0.06), location: 0.4),
                                   .init(color: fold(0), location: 1)], startPoint: .leading, endPoint: .trailing)
                .frame(width: 28)
                .scaleEffect(x: mirrored ? -1 : 1)
                .frame(maxWidth: .infinity, alignment: mirrored ? .trailing : .leading)
                .environment(\.layoutDirection, .leftToRight)
        }
        .accessibilityHidden(true)
    }

    private func fold(_ strength: Double) -> Color {
        scheme == .dark ? .black.opacity(strength) : Color(red: 0.27, green: 0.18, blue: 0.08).opacity(strength)
    }

    /// Quiet paper behind the small print. Whether its colour or the lines behind it failed Apple's audit twice is not known (`PassportPrint`).
    private func fade(_ lines: inout GraphicsContext, size: CGSize) {
        var end = CGFloat(PassportPrint.quietBelow)
        if case .country = pattern { end = CGFloat(PassportPrint.quietBelowOnCountry) }
        let start = end - CGFloat(PassportPrint.fade)
        lines.blendMode = .destinationOut
        lines.fill(Path(CGRect(x: 0, y: start, width: size.width, height: size.height - start)),
                   with: .linearGradient(Gradient(colors: [.clear, .black]), startPoint: CGPoint(x: 0, y: start), endPoint: CGPoint(x: 0, y: end)))
    }

    private func pattern(in context: inout GraphicsContext, dark: Bool) {
        let thin = StrokeStyle(lineWidth: 0.55)
        switch pattern {
        case .plain:
            break
        case .rosette:
            context.stroke(PassportLines.waves(phase: 2), with: .color(PassportStyle.petrol.opacity(dark ? 0.11 : 0.09)), style: thin)
            context.stroke(PassportLines.rosette, with: .color(PassportStyle.petrol.opacity(dark ? 0.16 : 0.12)), style: StrokeStyle(lineWidth: 0.6))
        case .waves:
            context.stroke(PassportLines.waves(phase: 5), with: .color(PassportStyle.line.opacity(dark ? 0.12 : 0.15)), style: thin)
        case .country(let ink, let number):
            context.stroke(PassportLines.waves(phase: Double(number)), with: .color(PassportStyle.color(ink).opacity(dark ? 0.16 : 0.13)), style: thin)
        }
    }
}

/// The lines of the paper, in points of the page.
private enum PassportLines {
    /// Pairs of waves over the whole page, each a little different from the one above it.
    static func waves(phase: Double) -> Path {
        var path = Path()
        let width = PassportStyle.page.width, height = PassportStyle.page.height
        for line in 0..<Int(height / 8) + 1 {
            for turned in [0, Double.pi] {
                for step in 0...Int(width / 3) + 1 {
                    let x = Double(step) * 3, angle = x / 180 * 2 * Double.pi
                    let small = turned == 0 ? sin(5 * angle + phase * 2) : sin(3 * angle - phase)
                    let point = CGPoint(x: x, y: Double(line) * 8 + 4 + 2.7 * sin(2 * angle + Double(line % 9) * 0.7 + phase + turned) + 1.1 * small)
                    if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
            }
        }
        return path
    }

    /// Three rings of fine loops, right of the middle of the page.
    static let rosette: Path = {
        var path = Path()
        for ring in 0..<3 {
            let radius = 150 - Double(ring) * 34
            for step in 0...900 {
                let angle = Double(step) / 900 * 2 * Double.pi
                let loop = radius + (9 - Double(ring) * 2) * sin(24 * angle + Double(ring)) + 4 * sin(7 * angle)
                let point = CGPoint(x: 320 + loop * cos(angle), y: 240 + loop * sin(angle))
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        return path
    }()
}
