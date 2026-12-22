import SwiftUI
import AlbumistCore

/// The photos of the card "Deine ersten Alben" (draft E1; A159, point 1): one per album. Up to four albums: one large cover
/// on the left, two smaller ones stacked on the right (with a fourth the lower right one is split in two); five to ten: two
/// rows of equal tiles, so the photos themselves say how many albums there are. 4 pt apart, the outer corners round, the
/// inner ones nearly square. Each tile is a `CoverPhoto` (sharp from the device or its calm placeholder); a tile whose photo
/// is not sharp tries its album's next ones. With none the calm placeholder. Decorative for VoiceOver: the card says what it
/// is.
struct StarterSetMosaic: View {
    private let albums: [[AssetID]]
    private let aspectRatio: CGFloat

    /// `albums`: per album its photos to try, best first (`StarterCovers.make`). `aspectRatio` of the whole mosaic: the
    /// draft's 337 × 124 pt; ten tiles in it are nearly square.
    init(albums: [[AssetID]], aspectRatio: CGFloat = 337.0 / 132.0) {
        self.albums = albums.map { Array($0.prefix(CoverLoader.attempts)) }
        self.aspectRatio = max(aspectRatio, 0.1)
    }

    private static let gap: CGFloat = 4
    private static let outerRadius: CGFloat = 16
    private static let innerRadius: CGFloat = 4

    var body: some View {
        Color.clear
            .aspectRatio(aspectRatio, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                GeometryReader { proxy in
                    if let rows = StarterCovers.rows(albums.count) {
                        self.rows(rows, in: proxy.size)
                    } else {
                        tiles(in: proxy.size)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Self.outerRadius, style: .continuous))
            .accessibilityHidden(true)
    }

    private func album(_ index: Int) -> [AssetID] { albums.indices.contains(index) ? albums[index] : [] }

    /// Five to ten albums: rows of equal tiles over the whole width.
    private func rows(_ rows: [Int], in size: CGSize) -> some View {
        let gap = Self.gap
        let height = max((size.height - gap * CGFloat(rows.count - 1)) / CGFloat(max(rows.count, 1)), 1)
        return VStack(spacing: gap) {
            ForEach(Array(rows.enumerated()), id: \.offset) { row, count in
                let width = max((size.width - gap * CGFloat(count - 1)) / CGFloat(max(count, 1)), 1)
                let first = rows[..<row].reduce(0, +)
                HStack(spacing: gap) {
                    ForEach(0..<count, id: \.self) { column in
                        tile(album(first + column), width: width, height: height)
                    }
                }
            }
        }
    }

    @ViewBuilder private func tiles(in size: CGSize) -> some View {
        let count = min(albums.count, 4)
        let gap = Self.gap
        let bigWidth = count >= 2 ? ((size.width - gap) * 0.64).rounded() : size.width
        let sideWidth = max(size.width - gap - bigWidth, 1)
        let halfHeight = max((size.height - gap) / 2, 1)
        HStack(spacing: gap) {
            tile(album(0), width: bigWidth, height: size.height)
            if count == 2 {
                tile(album(1), width: sideWidth, height: size.height)
            } else if count >= 3 {
                VStack(spacing: gap) {
                    tile(album(1), width: sideWidth, height: halfHeight)
                    if count == 3 {
                        tile(album(2), width: sideWidth, height: halfHeight)
                    } else {
                        let quarterWidth = max((sideWidth - gap) / 2, 1)
                        HStack(spacing: gap) {
                            tile(album(2), width: quarterWidth, height: halfHeight)
                            tile(album(3), width: quarterWidth, height: halfHeight)
                        }
                    }
                }
            }
        }
    }

    private func tile(_ ids: [AssetID], width: CGFloat, height: CGFloat) -> some View {
        CoverPhoto(ids: ids, aspectRatio: width / max(height, 1), cornerRadius: Self.innerRadius)
            .frame(width: width, height: height)
    }
}
