#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistMap

/// The landscape from exactly above (`oben` in `welt/paket.json`), without clouds and without the line: the double page of the album that
/// closes the film, so that the film ends in the world it flew over (E30-201), not on Apple's picture of it.
struct OwnWorldAbove: Codable, Hashable, Sendable {
    var file: String
    /// Where its corners lie, latitude and longitude: north west, north east, south east, south west.
    var corners: [[Double]]

    enum CodingKeys: String, CodingKey { case file = "datei", corners = "ecken" }

    /// Four corners on the earth in their order, and the picture is no trapezium: it lies on a map as it is.
    var isRight: Bool {
        guard corners.count == 4, corners.allSatisfy({ $0.count == 2 && abs($0[0]) <= 85 && abs($0[1]) <= 180 }),
              let sheet = TravelBookSheet(places: places), let lie = lie(on: sheet) else { return false }
        return lie.across.x > 0 && lie.down.y > 0 && abs(lie.across.y) < lie.across.x / 4 && abs(lie.down.x) < lie.down.y / 4
            && lie.strays < 0.01 * min(lie.across.x, lie.down.y)
    }

    private var places: [GeoCoordinate] { corners.map { GeoCoordinate(latitude: $0[0], longitude: $0[1]) } }

    /// Every one of `stops` lies in it.
    func shows(_ stops: [GeoCoordinate]) -> Bool {
        guard let sheet = TravelBookSheet(places: places), let lie = lie(on: sheet) else { return false }
        return stops.allSatisfy { stop in
            let at = sheet.point(stop), part = lie.part(x: at.x, z: at.z)
            return (0...1).contains(part.x) && (0...1).contains(part.y)
        }
    }

    /// How it lies on the album's double page, in the book's points: its middle, and the way along its upper and down its left edge. The
    /// landscape's own map is turned against the page's by a little (0.2 degrees on Bora Bora: 2 points from one edge to the other).
    struct Lie: Hashable, Sendable {
        var middle: SIMD2<Double>
        var across: SIMD2<Double>
        var down: SIMD2<Double>
        /// How far its corners lie from there.
        var strays: Double

        /// What of the picture lies at a point of the page: 0 ... 1 across and down.
        func part(x: Double, z: Double) -> SIMD2<Double> {
            let off = SIMD2(x, z) - middle, whole = across.x * down.y - across.y * down.x
            return SIMD2((off.x * down.y - off.y * down.x) / whole, (across.x * off.y - across.y * off.x) / whole) + 0.5
        }
    }

    func lie(on sheet: TravelBookSheet) -> Lie? {
        guard corners.count == 4, corners.allSatisfy({ $0.count == 2 }) else { return nil }
        let at = places.map { place -> SIMD2<Double> in
            let point = sheet.point(place)
            return SIMD2(point.x, point.z)
        }
        let middle = (at[0] + at[1] + at[2] + at[3]) / 4, across = (at[1] + at[2] - at[0] - at[3]) / 2, down = (at[3] + at[2] - at[0] - at[1]) / 2
        guard across.x * down.y - across.y * down.x > 1e-6 else { return nil }
        let aside = at[0] - (middle - across / 2 - down / 2)
        return Lie(middle: middle, across: across, down: down, strays: (aside * aside).sum().squareRoot())
    }

    // MARK: The page

    /// A picture row by row from the north west, 4 bytes a point (red, green, blue, unused).
    struct Picture: Sendable {
        let width: Int
        let height: Int
        let rgba: [UInt8]

        init?(width: Int, height: Int, rgba: [UInt8]) {
            guard width > 1, height > 1, rgba.count == width * height * 4 else { return nil }
            (self.width, self.height, self.rgba) = (width, height, rgba)
        }

        /// The colour all along its edge, if it is one: the open sea around an island.
        var sea: SIMD3<Double>? {
            var edge: [SIMD3<Double>] = []
            func take(_ column: Int, _ row: Int) {
                let at = 4 * (row * width + column)
                edge.append(SIMD3(Double(rgba[at]), Double(rgba[at + 1]), Double(rgba[at + 2])))
            }
            for column in stride(from: 0, to: width, by: 4) { take(column, 0); take(column, height - 1) }
            for row in stride(from: 0, to: height, by: 4) { take(0, row); take(width - 1, row) }
            let middle = edge.reduce(.zero, +) / Double(edge.count)
            let far = edge.count { colour in
                let off = colour - middle
                return max(abs(off.x), abs(off.y), abs(off.z)) > OwnWorldAbove.calm
            }
            return Double(far) < 0.02 * Double(edge.count) ? middle : nil
        }
    }

    /// The sea counts as one colour while it differs by less than this (of 255).
    static let calm = 20.0
    /// The picture goes over into the sea around it on this part of its width.
    static let soft = 0.1

    /// The double page, `wide` by `tall`, with the picture where it belongs. A page that reaches farther gets the sea of its edge there; if
    /// there is land at the edge, the page would show a wrong country: nil, and Apple's picture stays.
    static func page(_ picture: Picture, _ lie: Lie, wide: Int, tall: Int) -> Picture? {
        let step = SIMD2(TravelBookSheet.width / Double(wide), TravelBookSheet.height / Double(tall))
        func part(_ column: Double, _ row: Double) -> SIMD2<Double> {
            lie.part(x: column * step.x - TravelBookSheet.width / 2, z: row * step.y - TravelBookSheet.height / 2)
        }
        let corners = [part(0, 0), part(Double(wide), 0), part(Double(wide), Double(tall)), part(0, Double(tall))]
        let isWhole = corners.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) }
        let sea = isWhole ? .zero : picture.sea
        guard let sea else { return nil }
        let size = SIMD2(Double(picture.width), Double(picture.height)), start = corners[0]
        let right = part(1, 0) - start, below = part(0, 1) - start
        let made = [UInt8](unsafeUninitializedCapacity: wide * tall * 4) { page, count in
            picture.rgba.withUnsafeBufferPointer { source in
                for row in 0..<tall {
                    for column in 0..<wide {
                        let at = start + right * (Double(column) + 0.5) + below * (Double(row) + 0.5), to = 4 * (row * wide + column)
                        let rim = min(at.x, 1 - at.x, at.y, 1 - at.y)
                        var colour = sea
                        if rim > 0 {
                            // Four looks a point: the picture is up to twice as fine as the page.
                            colour = .zero
                            for look in Self.looks {
                                colour += Self.colour(source, picture.width, picture.height, (at + right * look.x + below * look.y) * size - 0.5) / 4
                            }
                            if !isWhole, rim < Self.soft {
                                let share = rim / Self.soft, clear = share * share * (3 - 2 * share)
                                colour = sea + (colour - sea) * clear
                            }
                        }
                        page[to] = UInt8(min(max(colour.x.rounded(), 0), 255))
                        page[to + 1] = UInt8(min(max(colour.y.rounded(), 0), 255))
                        page[to + 2] = UInt8(min(max(colour.z.rounded(), 0), 255))
                        page[to + 3] = 255
                    }
                }
            }
            count = wide * tall * 4
        }
        return Picture(width: wide, height: tall, rgba: made)
    }

    private static let looks = [SIMD2(-0.25, -0.25), SIMD2(0.25, -0.25), SIMD2(-0.25, 0.25), SIMD2(0.25, 0.25)]

    /// The picture between its points.
    @inline(__always)
    private static func colour(_ source: UnsafeBufferPointer<UInt8>, _ width: Int, _ height: Int, _ at: SIMD2<Double>) -> SIMD3<Double> {
        let x = min(max(at.x, 0), Double(width - 1)), y = min(max(at.y, 0), Double(height - 1))
        let column = min(Int(x), width - 2), row = min(Int(y), height - 2), aside = x - Double(column), down = y - Double(row)
        @inline(__always) func point(_ column: Int, _ row: Int) -> SIMD3<Double> {
            let at = 4 * (row * width + column)
            return SIMD3(Double(source[at]), Double(source[at + 1]), Double(source[at + 2]))
        }
        let upper = point(column, row) * (1 - aside) + point(column + 1, row) * aside
        let lower = point(column, row + 1) * (1 - aside) + point(column + 1, row + 1) * aside
        return upper * (1 - down) + lower * down
    }
}
#endif
