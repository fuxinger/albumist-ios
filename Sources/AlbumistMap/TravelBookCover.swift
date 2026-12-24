import Foundation

/// The photo on the album's cover (A204, E30-142): the start page's large photo becomes it. It lies in a shallow place in the linen, over the
/// gold words. All numbers are those of the accepted draft (`startseite-buehne-2026-12-23/album/weg.html`), in the book's points.
public enum TravelBookCover {
    public static let width = 400.0
    public static let height = 499.5
    /// Its width for its height: the start page's photo is cut the same way.
    public static var shape: Double { width / height }
    /// Its upper edge, from the cover's middle.
    static let top = -334.0
    /// How much the photo shines by itself once the cover lies there; at the first moment it is the start page's photo, all by itself.
    static let shines = 0.42

    /// The start page's stage: the photo as wide as the screen, from its very top.
    public struct Stage: Hashable, Sendable {
        /// The screen's size in points.
        public var width: Double
        public var height: Double

        public init(width: Double, height: Double) { (self.width, self.height) = (width, height) }

        /// How high the photo is on the screen; the page below begins before its lower edge.
        public var photoHeight: Double { width / TravelBookCover.shape }

        /// Straight above the closed album over `leaves` leaves, exactly so near that the photo on its cover lies point for point on the stage.
        func view(leaves: Int) -> TravelBookView {
            let half = height / 2 * TravelBookCover.width / width
            return TravelBookView(distance: half / tan(TravelBookView.draftLens / 2 * .pi / 180), tilt: 0, turn: 0,
                                  x: (TravelBook.pageWidth + TravelBook.coverOver) / 2, z: TravelBookCover.top + half,
                                  y: TravelBook.closed(leaves) + TravelBook.coverThick)
        }
    }

    /// The photo's picture, as many points wide as the screen. Its last row reaches over the photo's lower edge where that lies between two rows,
    /// so every point of it stays a point of the screen (the iPhone SE: 936.6 rows).
    public struct Photo: Hashable, Sendable {
        public let columns: Int
        public let rows: Int

        public init(columns: Int, rows: Int) { (self.columns, self.rows) = (max(columns, 1), max(rows, 1)) }

        /// Cut for a screen so many points wide.
        public init(columns: Int) { self.init(columns: columns, rows: Int((Double(columns) / TravelBookCover.shape - 0.02).rounded(.up))) }

        /// Its height in the book's points.
        var tall: Double { TravelBookCover.width * Double(rows) / Double(columns) }
    }

    /// What the shader knows of it (`TravelBookValues.cover`): whether it is there, how deep it lies, how much it shines by itself, and how
    /// high its picture is. `way`: the way from the stage to the album in the draft's seconds; nil: the album lies there already.
    static func look(_ photo: Photo?, way: Double? = nil) -> SIMD4<Float> {
        guard let photo else { return SIMD4() }
        let deep = way.map { TravelBook.smooth(0.1, 0.8, $0) } ?? 1
        let itself = way.map { TravelBook.mix(1, shines, TravelBook.smooth(0.2, 1.5, $0)) } ?? shines
        return SIMD4(1, Float(deep), Float(itself), Float(photo.tall))
    }
}
