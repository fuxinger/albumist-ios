import SwiftUI
import AlbumistCore

/// A place on a small map (A159 point 13: „Andere Orte“ showed each place by its name only): the land round it with its
/// borders, drawn from the offline map like the travel atlas (`LocatorWindow`, `AtlasOutlines`), and the place as a dot
/// in the middle. Nothing loads from the network, so it looks the same with „Orte online genauer bestimmen“ on or off.
/// Hidden from VoiceOver: the row beside it names the place.
struct PlaceLocatorMap: View {
    let center: GeoCoordinate
    @Environment(AppModel.self) private var model
    /// Drawn at once when the atlas already loaded them (no frame of water alone), else as soon as they are loaded.
    @State private var outlines: [AtlasOutlines.Country] = AtlasOutlines.shared.countries
    /// As large as a list row's picture, growing a little with the text, never past two rows of text.
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 48

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(PlaceLocatorStyle.water))
            let window = LocatorWindow(center: center)
            var borders = Path()
            for country in outlines {
                var land = Path()
                for ring in country.rings {
                    for piece in window.pieces(ring, side: Double(size.width)) {
                        guard let first = piece.first else { continue }
                        land.move(to: CGPoint(x: first.x, y: first.y))
                        for point in piece.dropFirst() { land.addLine(to: CGPoint(x: point.x, y: point.y)) }
                        land.closeSubpath()
                    }
                }
                guard !land.isEmpty else { continue }
                // Each country on its own: a hole in it (a lake, Lesotho in South Africa) stays a hole, and a country
                // over another (a disputed area) is land all the same.
                context.fill(land, with: .color(PlaceLocatorStyle.land), style: FillStyle(eoFill: true))
                borders.addPath(land)
            }
            context.stroke(borders, with: .color(PlaceLocatorStyle.ground), lineWidth: 0.75)
            let dot = CGRect(x: size.width / 2 - 5, y: size.height / 2 - 5, width: 10, height: 10)
            context.fill(Path(ellipseIn: dot.insetBy(dx: -2, dy: -2)), with: .color(PlaceLocatorStyle.ground))
            context.fill(Path(ellipseIn: dot), with: .color(Theme.accent))
        }
        .frame(width: min(side, 64), height: min(side, 64))
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .accessibilityHidden(true)
        .task { outlines = await AtlasOutlines.shared.load(from: model.worldMap) }
    }
}

/// The small map's colours: land as in the travel atlas, water a light blue, and the borders and the dot's ring in the
/// row's own ground, so they part land from land and the dot from the land in light and dark.
enum PlaceLocatorStyle {
    static let land = Color(uiColor: .systemGray4)
    static let water = Color(uiColor: .systemBlue).opacity(0.14)
    static let ground = Color(uiColor: .secondarySystemGroupedBackground)
}
