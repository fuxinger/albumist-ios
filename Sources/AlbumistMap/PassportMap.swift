import Foundation
import AlbumistCore

/// Where things stand on the passport's world map (E30-109), in points of the page: what a visit fills, the country's number, the
/// ring around a country too small to see, and the frame of the Europe view. The app only paints it.
public struct PassportMap: Sendable {
    public typealias Point = NaturalEarthProjection.Point

    public struct Land: Sendable, Equatable {
        /// What a visit fills.
        public var rings: [[Point]]
        /// The country's other land far away (French Guiana), drawn as land nobody visited.
        public var farRings: [[Point]]
        /// The middle of its largest piece: its number, or the ring around it.
        public var middle: Point
        /// In square points.
        public var area: Double
        /// Around the land people know, without the Azores or Svalbard: the Europe view stays close.
        var left: Double, top: Double, right: Double, bottom: Double

        /// Too small to see as a filled land when the map is drawn `zoom` times as large: a ring stands around it (Malta, Qatar).
        public func isSmall(zoom: Double = 1) -> Bool { area * zoom * zoom < 16 }
    }

    /// A country's mark on the map as shown, in points of the page from the top left.
    public struct Mark: Sendable, Equatable {
        public var code: String
        /// The ring around a small country; nil where the land itself is seen.
        public var ring: Point?
        /// The middle of its number; nil where no place is free: the list below the map has every number and its ink.
        public var number: Point?
        public static let ringRadius = 5.2
    }

    /// A part of the page the map shows.
    public struct Frame: Sendable, Equatable {
        public var x: Double, y: Double, width: Double, height: Double
    }

    public let projection: NaturalEarthProjection
    /// By code, only countries a visit can fill.
    public let lands: [String: Land]

    /// `territories`: lands with a code of their own that the shapes have as a part of another country (`CountryOutline.territories`).
    public init(shapes: [AtlasShape], territories: [String: [[GeoCoordinate]]] = [:], width: Double, height: Double) {
        let projection = NaturalEarthProjection(width: width, height: height)
        self.projection = projection
        var rings = territories
        for shape in shapes where !shape.isNeutral && !shape.code.isEmpty { rings[shape.code, default: []] += shape.rings }
        lands = rings.compactMapValues { all in
            let near = CountryOutline.filled(all)
            let own = Set(near.map { $0.first })
            return Land(rings: projection.rings(near), farRings: projection.rings(all.filter { !own.contains($0.first) }),
                        known: projection.rings(CountryOutline.mainLand(near)))
        }
    }

    /// The whole map.
    public var world: Frame { Frame(x: 0, y: 0, width: projection.width, height: projection.height) }

    /// The Europe view: every visited country of Europe and home, three points of sea around them, in the page's proportions. nil
    /// without a country there, or when they already fill the map (Russia).
    public func europe(visited: [String], home: String?) -> Frame? {
        let near = visited.filter { Continent.forCountryCode($0) == .europe }.compactMap { lands[$0.uppercased()] }
        guard !near.isEmpty else { return nil }
        let homeLand = home.flatMap { Continent.forCountryCode($0) == .europe ? lands[$0.uppercased()] : nil }
        let all = near + (homeLand.map { [$0] } ?? [])
        var left = (all.map(\.left).min() ?? 0) - 3, top = (all.map(\.top).min() ?? 0) - 3
        var width = (all.map(\.right).max() ?? 0) + 3 - left, height = (all.map(\.bottom).max() ?? 0) + 3 - top
        let proportion = projection.width / projection.height
        // No closer than a quarter of the map: a trip to Vienna alone still shows Austria among its neighbours.
        let least = projection.width / 6
        if width < least { (left, width) = (left - (least - width) / 2, least) }
        if width / height < proportion {
            // More of the land in the east than of the sea in the west would hide Portugal behind the edge: a little more on the left.
            let wider = height * proportion
            (left, width) = (left - (wider - width) * 0.6, wider)
        } else {
            let higher = width / proportion
            (top, height) = (top - (higher - height) / 2, higher)
        }
        return width < projection.width * 0.41 ? Frame(x: left, y: top, width: width, height: height) : nil
    }

    /// A country on its way to a mark: its size as shown, its middle on the page.
    private struct Seen {
        var mark: Mark
        var area: Double
        var digits: Int
        var place: Point
    }

    /// Around its middle.
    private struct Box {
        var x: Double, y: Double, width: Double, height: Double
        func meets(_ other: Box) -> Bool { abs(x - other.x) * 2 < width + other.width && abs(y - other.y) * 2 < height + other.height }
    }

    /// The rings and numbers of the visited countries in `frame`, the numbers `size` points high. A number stands on its land where
    /// it has room, else beside it, and never over another number or ring: with thirty countries some have none.
    public func marks(_ numbers: [(code: String, number: Int)], in frame: Frame, size: Double) -> [Mark] {
        let zoom = projection.width / frame.width
        var seen: [Seen] = numbers.compactMap { entry in
            guard let land = lands[entry.code.uppercased()] else { return nil }
            let place = Point(x: (land.middle.x - frame.x) * zoom, y: (land.middle.y - frame.y) * zoom)
            guard (0...projection.width).contains(place.x), (0...projection.height).contains(place.y) else { return nil }
            return Seen(mark: Mark(code: entry.code, ring: land.isSmall(zoom: zoom) ? place : nil), area: land.area * zoom * zoom,
                        digits: String(entry.number).count, place: place)
        }
        var taken = seen.compactMap { $0.mark.ring }.map { Box(x: $0.x, y: $0.y, width: 2 * Mark.ringRadius, height: 2 * Mark.ringRadius) }
        // The large lands first: their number has only one good place.
        for index in seen.indices.sorted(by: { seen[$0].area > seen[$1].area }) {
            let (area, place) = (seen[index].area, seen[index].place)
            let width = Double(seen[index].digits) * size * 0.64 + 1, height = size * 0.8
            let away = (seen[index].mark.ring != nil ? Mark.ringRadius : min(9, (area / .pi).squareRoot())) + 1.5
            let beside = [(away + width / 2, 0), (-away - width / 2, 0), (0, -away - height / 2), (0, away + height / 2)]
            let places = area < 90 ? beside : [(0, 0)] + beside
            let free = places.map { Box(x: place.x + $0.0, y: place.y + $0.1, width: width, height: height) }.first { box in
                box.x - width / 2 > 0 && box.x + width / 2 < projection.width && box.y - height / 2 > 0 && box.y + height / 2 < projection.height
                    && !taken.contains { $0.meets(box) }
            }
            guard let free else { continue }
            taken.append(free)
            seen[index].mark.number = Point(x: free.x, y: free.y)
        }
        return seen.map(\.mark)
    }
}

extension PassportMap.Land {
    /// nil for a country without a ring (an atoll the map's steps left out).
    fileprivate init?(rings: [[PassportMap.Point]], farRings: [[PassportMap.Point]], known: [[PassportMap.Point]]) {
        func area(_ ring: [PassportMap.Point]) -> Double {
            abs(zip(ring, ring.dropFirst() + ring.prefix(1)).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }) / 2
        }
        let sized = rings.map { ($0, area($0)) }
        guard let main = sized.max(by: { $0.1 < $1.1 })?.0, let first = main.first else { return nil }
        var twice = 0.0, x = 0.0, y = 0.0
        for (a, b) in zip(main, main.dropFirst() + main.prefix(1)) {
            // From the ring's first point: the products stay small, so a tiny island keeps its middle.
            let cross = (a.x - first.x) * (b.y - first.y) - (b.x - first.x) * (a.y - first.y)
            twice += cross
            x += (a.x + b.x - 2 * first.x) * cross
            y += (a.y + b.y - 2 * first.y) * cross
        }
        let all = known.joined()
        let box = (all.map(\.x).min() ?? 0, all.map(\.y).min() ?? 0, all.map(\.x).max() ?? 0, all.map(\.y).max() ?? 0)
        self.init(rings: rings, farRings: farRings,
                  middle: abs(twice) < 1e-9 ? first : PassportMap.Point(x: first.x + x / (3 * twice), y: first.y + y / (3 * twice)),
                  area: sized.reduce(0) { $0 + $1.1 }, left: box.0, top: box.1, right: box.2, bottom: box.3)
    }
}
