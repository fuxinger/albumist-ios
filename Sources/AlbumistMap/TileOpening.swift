import Foundation

/// How the globe and the passport open out of their tiles on the start page and go back into them (A197, „Auf dem Tisch“, E30-145). The
/// tile's picture grows around the thing that lies on it until that has its place on the opened page; what is seen is first that picture, then
/// the whole screen, and the table gives way to the opened page's own ground. The globe turns and grows as one drawn earth; the passport is
/// taken from the table, straightened, and its cover turns over to the left. Going back is the same way backwards, a little quicker.
public struct TileOpening: Hashable, Sendable {
    public typealias Point = EarthView.Point

    /// On the screen, in points.
    public struct Rect: Hashable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            (self.x, self.y, self.width, self.height) = (x, y, width, height)
        }

        public var maxX: Double { x + width }
        public var maxY: Double { y + height }
        var corners: [Point] { [Point(x: x, y: y), Point(x: maxX, y: y), Point(x: maxX, y: maxY), Point(x: x, y: maxY)] }
    }

    /// What is seen of the grown picture, with its round corners.
    public struct Window: Hashable, Sendable {
        public var rect: Rect
        public var top: Double
        public var bottom: Double
    }

    public static let globeSeconds = 0.86, passSeconds = 1.35
    /// Going back takes this part of the way there; with Reduce Motion iOS fades the pages.
    public static let back = 0.8
    /// The passport's cover turns over from here on, for this part of the way.
    public static let lidStart = 0.46, lidLength = 0.52
    /// Until here the passport is on its way from the table to its place.
    static let flight = 0.52
    /// The corners of the tile, and of an iPhone's screen without a home button.
    static let corner = 22.0, screenCorner = 55.0

    /// The tile's picture where it is on the screen.
    public var tile: Rect
    public var screen: TileTable.Size
    /// The screen has round corners.
    public var isRound: Bool

    public init(tile: Rect, screen: TileTable.Size, isRound: Bool) {
        (self.tile, self.screen, self.isRound) = (tile, screen, isRound)
    }

    /// The whole picture is in sight between the bars: only then it can grow out of the page.
    public func isInSight(top: Double, bottom: Double) -> Bool {
        tile.width > 0 && tile.height > 0 && tile.x >= 0 && tile.maxX <= screen.width && tile.y >= top && tile.maxY <= screen.height - bottom
    }

    /// Slow, quick, slow.
    public static func smooth(_ t: Double) -> Double {
        let t = min(1, max(0, t))
        return t < 0.5 ? 4 * t * t * t : 1 - pow(2 - 2 * t, 3) / 2
    }

    /// How far `t` is between `start` and `start + length`.
    static func part(_ t: Double, from start: Double, length: Double) -> Double { min(1, max(0, (t - start) / length)) }

    // MARK: The globe

    public struct Globe: Hashable, Sendable {
        public var view: EarthView
        /// The tile's picture, grown.
        public var picture: Rect
        public var window: Window
        /// The opened page's ground over the picture, 0…1.
        public var ground: Double
        /// 1: the earth in the tile's colours, 0: in those of the opened globe.
        public var small: Double
    }

    /// `part`: 0 on the tile, 1 open. `from`: the earth on the tile, `to`: on the opened page, both on the screen.
    public func globe(_ part: Double, from: EarthView, to: EarthView) -> Globe {
        let way = Self.smooth(part)
        var view = from.toward(to, at: way)
        // An earth just before Apple's map comes over it is rolled out (`EarthView.flat`): round again at once on its way back, for small it
        // would lie there as a sheet.
        view.flat = to.flat * EarthView.smooth(0.65, 1, way)
        let picture = grown(around: from.centre, to: view.centre, size: view.radius / from.radius)
        return Globe(view: view, picture: picture, window: window(of: picture, way: way), ground: Self.part(way, from: 0.22, length: 0.34),
                     small: 1 - Self.part(way, from: 0.15, length: 0.7))
    }

    // MARK: The passport

    public struct Pass: Hashable, Sendable {
        public var picture: Rect
        public var window: Window
        public var ground: Double
        /// The table without the passport over the tile's picture: its own is on its way.
        public var gone: Double
        /// The app's own book, 0…1: it takes the place of the drawn one.
        public var book: Double
        /// Where the four corners of its cover are.
        public var cover: TileQuad

        /// The corners a whole view has to be laid onto so that the closed book in it, at `place`, comes to lie there; all on the screen.
        public func corners(of view: Rect, holding place: Rect) -> TileQuad {
            let way = cover.way(from: TileTable.Size(width: place.width, height: place.height))
            var whole = cover
            whole.corners = view.corners.map { way.point($0.x - place.x, $0.y - place.y) }
            return whole
        }
    }

    /// `cover`: the drawn cover's corners on the screen; `place`: where the closed book lies on the opened page.
    public func pass(_ part: Double, cover: TileQuad, place: Rect) -> Pass {
        let way = Self.smooth(part / Self.flight), middle = cover.middle
        let upper = max(cover.corners[0].distance(to: cover.corners[1]), 1)
        let size = exp(log(max(place.width, 1) / upper) * way)
        let now = Point(x: middle.x + (place.x + place.width / 2 - middle.x) * way, y: middle.y + (place.y + place.height / 2 - middle.y) * way)
        let picture = grown(around: middle, to: now, size: size)
        var flying = cover
        flying.corners = zip(cover.corners, place.corners).map { from, to in
            let lying = Point(x: now.x + (from.x - middle.x) * size, y: now.y + (from.y - middle.y) * size)
            return Point(x: lying.x + (to.x - lying.x) * way, y: lying.y + (to.y - lying.y) * way)
        }
        return Pass(picture: picture, window: window(of: picture, way: way), ground: Self.part(way, from: 0.3, length: 0.45),
                    gone: Self.part(part, from: 0.13, length: 0.07), book: Self.part(part, from: 0.06, length: 0.07), cover: flying)
    }

    // MARK: Both

    /// The picture `size` times as large, what was at `middle` now at `target`.
    private func grown(around middle: Point, to target: Point, size: Double) -> Rect {
        Rect(x: target.x - (middle.x - tile.x) * size, y: target.y - (middle.y - tile.y) * size, width: tile.width * size, height: tile.height * size)
    }

    /// The picture as far as it is on the screen, and in the second half more and more the whole screen.
    private func window(of picture: Rect, way: Double) -> Window {
        let open = Self.smooth((way - 0.5) / 0.5), round = min(1, way * 1.6), screenCorner = isRound ? Self.screenCorner : 0
        func inset(_ free: Double) -> Double { max(0, free) * (1 - open) }
        let left = inset(picture.x), top = inset(picture.y), right = inset(screen.width - picture.maxX), bottom = inset(screen.height - picture.maxY)
        return Window(rect: Rect(x: left, y: top, width: max(0, screen.width - left - right), height: max(0, screen.height - top - bottom)),
                      top: Self.corner + (screenCorner - Self.corner) * round, bottom: screenCorner * round)
    }
}

extension TileQuad {
    public var middle: Point { Point(x: corners.map(\.x).reduce(0, +) / 4, y: corners.map(\.y).reduce(0, +) / 4) }

    /// The corners, moved.
    public func moved(byX x: Double, y: Double) -> TileQuad {
        var moved = self
        moved.corners = corners.map { Point(x: $0.x + x, y: $0.y + y) }
        return moved
    }
}
