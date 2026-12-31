#if ALBUMIST_OWNER
import Foundation

/// In which order a photo's points come out of the landscape: the sky and what is far first, what lies before the feet last. What belongs together
/// comes together: flowers before the lens, a person with the ground under them, a tree with the sky behind it.
struct OwnWorldRevealOrder {
    /// When a point comes; what the landscape does not know; the photo's sky.
    let field: OwnWorldField
    /// The second of them.
    let near: [Float]

    /// Nil where the photo shows nothing but sky.
    init?(_ photo: OwnWorldRevealPhoto, over sight: OwnWorldSight) {
        let width = photo.colours.width, height = photo.colours.height, count = width * height
        let isSky = (0..<count).map(sight.isSky), far = sight.metres.map { Foundation.log($0) }
        let land = OwnWorldOrder((0..<count).lazy.filter { !isSky[$0] }.map { far[$0] })
        guard land.sorted.count > count / 50 else { return nil }
        // By the distance, and as much by how many points are farther away.
        let last = land.value(at: 1 - 0.01), first = land.value(at: 0.03)
        let plain = (0..<count).map { isSky[$0] ? 0 : min(max((last - min(far[$0], last)) / (last - first + 0.001), 0), 1) }
        let ranks = OwnWorldOrder((0..<count).lazy.filter { !isSky[$0] }.map { plain[$0] })
        var order = (0..<count).map { isSky[$0] ? 0 : 0.12 + 0.88 * (0.45 * plain[$0] + 0.55 * ranks.share(under: plain[$0].nextUp)) }
        order = Self.field(order, width).blurred(10 * OwnWorldReveal.scale).points.map(\.x)
        near = Self.near(photo, far: far, order: &order)
        Self.moving(photo, order: &order)
        Self.trees(photo, isSky: isSky, near: near, order: &order)
        // The photo's sky keeps a little away from its ridge, so that no edge of a mountain comes into the sky while the camera still glides.
        let sky = photo.kinds.map { SIMD4(repeating: $0.x > 0.5 ? 1 : 0) }.worn(1).blurred(5 * OwnWorldReveal.scale)
        let near = near
        field = OwnWorldField(width: width, height: height, points: (0..<count).map { SIMD4(min(max(order[$0], 0), 1), near[$0], sky.points[$0].x, 0) })
    }

    private static func field(_ values: [Float], _ width: Int) -> OwnWorldField {
        OwnWorldField(width: width, height: values.count / width, points: values.map { SIMD4(repeating: $0) })
    }

    /// Flowers and rocks before the lens that the landscape does not have there: one piece, together with what it borders on, a little later further
    /// down. Where the landscape falls away at the same edge, it knows that ground, and all stays as it is.
    private static func near(_ photo: OwnWorldRevealPhoto, far: [Float], order: inout [Float]) -> [Float] {
        let width = photo.colours.width, height = photo.colours.height, near = photo.near, none = [Float](repeating: 0, count: near.count)
        guard near.count(where: { $0 }) * 100 > near.count else { return none }
        let step = Int(0.025 * Double(width))
        let tops = (0..<width).map { column in (0..<height).first { near[$0 * width + column] } }
        let edges = tops.enumerated().compactMap { column, top -> Bool? in
            guard let top, top > step else { return nil }
            return far[(top - step) * width + column] - far[min(top + step, height - 1) * width + column] > Foundation.log(2.5)
        }
        guard !edges.isEmpty, edges.count(where: { $0 }) * 2 < edges.count else { return none }
        let mask = field(near.map { $0 ? 1 : 0 }, width), around = mask.grown(3)
        let border = near.indices.filter { !near[$0] && around.points[$0].x > 0 }
        let when = min(max(border.reduce(0) { $0 + order[$1] } / Float(max(border.count, 1)), 0.62), 0.8)
        let line = OwnWorldField(width: width, height: 1, points: tops.map { SIMD4(repeating: Float($0 ?? height)) }).blurred(0.03 * Double(width))
        let soft = mask.blurred(Double(width) * 7 / 828)
        for point in order.indices {
            let below = (Float(point / width) - line.points[point % width].x) / (0.6 * Float(height)), share = soft.points[point].x
            order[point] = order[point] * (1 - share) + min(0.95, when + 0.25 * min(max(below, 0), 1)) * share
        }
        return mask.blurred(3 * OwnWorldReveal.scale).points.map(\.x)
    }

    /// People, cars and boats: whole, and with the ground they stand on.
    private static func moving(_ photo: OwnWorldRevealPhoto, order: inout [Float]) {
        let width = photo.colours.width, height = photo.colours.height
        let found = OwnWorldPieces(photo.kinds.points.map { $0.w > 0.45 }, width: width, height: height)
        for piece in found.areas.indices where found.areas[piece] >= 17 {
            let mask = field(found.pieces.map { $0 == piece ? 1 : 0 }, width), wide = mask.grown(3)
            let ground = OwnWorldOrder(order.indices.filter { wide.points[$0].x > 0 && mask.points[$0].x == 0 }.map { order[$0] })
            guard !ground.sorted.isEmpty else { continue }
            let when = min(ground.value(at: 0.5), 0.8), soft = wide.blurred(7 * OwnWorldReveal.scale)
            for point in order.indices { order[point] += (when - order[point]) * soft.points[point].x }
        }
    }

    /// A tree that stands before the landscape's sky comes with it.
    private static func trees(_ photo: OwnWorldRevealPhoto, isSky: [Bool], near: [Float], order: inout [Float]) {
        let width = photo.colours.width, height = photo.colours.height
        let found = OwnWorldPieces(photo.kinds.points.indices.map { photo.kinds.points[$0].z > 0.5 && !photo.near[$0] }, width: width, height: height)
        let inside = field(isSky.map { $0 ? 1 : 0 }, width).worn(3)
        var before = [Int](repeating: 0, count: found.areas.count)
        for point in order.indices where found.pieces[point] >= 0 && inside.points[point].x > 0 { before[found.pieces[point]] += 1 }
        guard before.contains(where: { Double($0) > 0.0012 * Double(order.count) }) else { return }
        let whole = found.pieces.map { $0 >= 0 && Double(before[$0]) > 0.0012 * Double(order.count) ? 1 : Float(0) }
        let mask = field(whole, width).grown(1).blurred(3 * OwnWorldReveal.scale)
        for point in order.indices { order[point] = order[point] * (1 - mask.points[point].x) + 0.1 * mask.points[point].x }
    }
}
#endif
