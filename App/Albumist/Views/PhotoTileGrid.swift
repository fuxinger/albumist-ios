import SwiftUI
import AlbumistCore

/// Square photo tiles in as many equal columns as fit, three on an iPhone held upright, close together as in Fotos: the hits of the search,
/// an album's photos and a country's. Its rounded corners are where the photos end (`TileBlock`).
struct PhotoTileGrid<Content: View>: View {
    /// How many tiles `content` has.
    var count: Int
    @ViewBuilder var content: Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: PhotoTiles.minimum), spacing: PhotoTiles.spacing)], spacing: PhotoTiles.spacing) {
            content
        }
        .clipShape(PhotoTilesOutline(count: count))
    }
}

private enum PhotoTiles {
    static let minimum: CGFloat = 96
    static let spacing: CGFloat = 3
}

private struct PhotoTilesOutline: Shape {
    var count: Int

    func path(in rect: CGRect) -> Path {
        let radius = Theme.Radius.tile
        return TileBlock(count: count, width: rect.width, minimum: PhotoTiles.minimum, spacing: PhotoTiles.spacing).parts
            .reduce(into: Path()) { path, part in
                let corners = RectangleCornerRadii(topLeading: part.roundsTop ? radius : 0, bottomLeading: part.roundsBottomLeft ? radius : 0,
                                                   bottomTrailing: part.roundsBottomRight ? radius : 0, topTrailing: part.roundsTop ? radius : 0)
                let place = CGRect(x: rect.minX, y: rect.minY + part.top, width: part.width, height: part.bottom - part.top)
                path.addRoundedRect(in: place, cornerRadii: corners, style: .continuous)
            }
    }
}
