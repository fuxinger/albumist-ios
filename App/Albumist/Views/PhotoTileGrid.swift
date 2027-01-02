import SwiftUI
import AlbumistCore

/// Square photo tiles in as many equal columns as fit, three on an iPhone held upright, close together as in Fotos: the hits of the search,
/// an album's photos and a country's. Its rounded corners are where the photos end (`TileBlock`).
struct PhotoTileGrid<Content: View>: View {
    /// How many tiles `content` has.
    var count: Int
    /// The margins of its page, over which it goes where photos reach from edge to edge (`photoColumns`).
    var margin: CGFloat = Theme.Spacing.l
    @ViewBuilder var content: Content
    @Environment(\.photoColumns) private var columns

    var body: some View {
        if let columns {
            let gap = CGFloat(PhotoColumns.gap)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: columns.count), spacing: gap) { content }
                .padding(.horizontal, -margin)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: PhotoTiles.minimum), spacing: PhotoTiles.spacing)], spacing: PhotoTiles.spacing) {
                content
            }
            .clipShape(PhotoTilesOutline(count: count))
        }
    }
}

extension EnvironmentValues {
    /// Photos reach from one edge of the screen to the other, in so many columns („Neue Startseite“, Fuchs 2.1.2027: „immer von ganz links nach ganz
    /// rechts über den vollen Bildschirm“); nil: in their page's margins, as they always were.
    @Entry var photoColumns: PhotoColumns?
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
