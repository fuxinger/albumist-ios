#if ALBUMIST_OWNER
import Foundation

/// The first opening's stage (A299): the photos stand one after the other, as large as the screen is wide, from its top edge down to the words: „Die
/// Bilder sind zu klein. Sollten viel größer sein. Schrift weiter runter“ (Fuchs, 2 January 2027). In each of them the thread comes from far away, runs
/// towards the person, past the words, and leaves under the screen's corner, thick and out of focus.
struct VoyageStage: Hashable, Sendable {
    var width: Double
    var height: Double
    /// Where the photos stand, in points.
    var top: Double
    var photo: Double

    init(width: Double, height: Double) {
        (self.width, self.height) = (width, height)
        (top, photo) = (0, max(height * 0.82, 40))
    }

    /// The point around which a photo draws back into the dark.
    var middle: SIMD2<Double> { SIMD2(width / 2, top + 0.54 * photo) }

    /// One point of the draft's screen for the words under a photo: the small iPhone has less room there.
    var unit: Double { min(width / 402, (height - top - photo) / 157.3) }

    /// How far down the line of the years lies, where the page has not said so.
    var line: Double { 0.944 * height }

    /// The thread's side: where it leaves the photo and goes down beside the words.
    enum Side: Hashable, Sendable {
        case left, right

        var other: Side { self == .left ? .right : .left }
    }

    /// Where the photos stand: left, top, width, height.
    var place: SIMD4<Double> { SIMD4(0, top, width, photo) }

    /// From here on a photo is lost in the dark at its foot, in shares of its height.
    static let melts = 0.834
    /// How much of the photo melts into the dark, in points: at its left, its top, its right and its foot. Everywhere else it fills the screen.
    var edges: SIMD4<Double> { SIMD4(0, 0, 0, (1 - Self.melts) * photo) }

    /// How the thread of a photo lies.
    struct Lie: Hashable, Sendable {
        /// In the photo, from far away to its edge, and from there past the words to the person: both in points of the screen.
        var inside: [SilkPoint]
        var near: [SilkPoint]
        var side: Side
        /// Something stands in front of it in the photo.
        var isBehind = false
        /// What speaks against it (`VoyagePath`).
        var cost = 0.0

        var run: SilkRun { SilkRun(inside + near.dropFirst()) }
    }

    /// The thread in a photo (`VoyagePath`), and from there under the words towards the person.
    func laid(_ view: VoyagePath.View, also other: VoyagePath.View? = nil, side: Side, turn: Int) -> Lie {
        let isRight = side == .right
        let path = VoyagePath(through: isRight ? view : view.mirrored, also: isRight ? other : other?.mirrored, turn: turn), entry = path.points[0]
        // It swings out around the words, further where they are long.
        let out = view.side / width, from = entry.x / width, clear = 0.5 + (view.words + 20) / width
        let low = [Self.at(max(from + (out - from) * 0.70, clear), 0.828, 6.3, 0), Self.at(out, 0.872, 7.9, 0), Self.at(out - 0.036, 0.922, 10.8, 0.3),
                   Self.at(out - 0.17, 0.966, 15.5, 1.1), Self.at(out - 0.42, 0.997, 22, 3), Self.at(0.229, 1.030, 31, 7), Self.at(-0.075, 1.088, 42, 12.5),
                   Self.at(-0.24, 1.132, 47, 14)]
        // Out of the photo without a corner: where it comes across, it turns in a wide round, and that begins in the photo already.
        let earlier = path.points[10], first = SIMD2(low[0].x * width, low[0].y * height - top)
        func way(_ one: SIMD2<Double>, _ other: SIMD2<Double>) -> SIMD2<Double> { (other - one) / max(hypot(other.x - one.x, other.y - one.y), 1e-6) }
        let goes = way(SIMD2(earlier.x, earlier.y), SIMD2(entry.x, entry.y)), leads = way(SIMD2(entry.x, entry.y), first)
        let round = Int(min(max((1 - goes.x * leads.x - goes.y * leads.y) * 46, 0), 34))
        let before = [22, 10, 0].map { path.points[round + $0] }.map { SilkPoint(x: $0.x, y: top + $0.y, width: $0.width) }
        let knots = before + low.map { SilkPoint(x: $0.x * width, y: $0.y * height, width: $0.width, blur: $0.blur) }, pieces = SilkWay.pieces(through: knots)
        let leaves = SilkWay(through: knots, pieces: pieces).points.dropFirst(pieces[0] + pieces[1] + 1)
        var far = SilkWay(points: path.points.dropFirst(round).reversed().map { point in
            var made = point
            made.y += top
            return made
        }).evened()
        // It comes out from behind something, or it is lost in the distance.
        if !path.isHiddenFar { far = far.fading(over: 54) }
        // Where the two meet it turns in a round.
        let seam = far.points.count - 1, all = SilkWay.rounded(far.points + leaves, at: seam, over: 96)
        var (inside, near) = (Array(all[...seam]), Array(all[seam...]))
        inside = VoyageUnder.shaded(inside, in: isRight ? view : view.mirrored, top: top)
        if !isRight {
            for index in near.indices { near[index].x = width - near[index].x }
            for index in inside.indices { inside[index].x = width - inside[index].x }
        }
        return Lie(inside: inside.map(Self.lit), near: near.map(Self.lit), side: side, isBehind: view.front.map { !$0.isGround } ?? false, cost: path.cost)
    }

    /// Fine silk in the photo is as bright as the photo. Close by it lies in the dark, and only the lamp shows it.
    static func lit(_ point: SilkPoint) -> SilkPoint {
        var made = point
        made.light *= (1 - 0.70 * VoyageGlobe.smooth(point.width, 5.5, 9)) * (1 - 0.25 * VoyageGlobe.smooth(point.width, 16, 40))
        return made
    }

    private static func at(_ x: Double, _ y: Double, _ width: Double, _ blur: Double) -> SilkPoint { SilkPoint(x: x, y: y, width: width, blur: blur) }

    // MARK: Into the start page

    /// The newest photo as the start page shows it, seen on the stage: smaller and higher, until it has grown.
    struct Growth: Hashable, Sendable {
        /// Points of the page in points of the stage, and where its corner is.
        var scale: Double
        var left: Double
        var top: Double

        /// `share`: 0 on the stage, 1 the page itself.
        func grown(_ share: Double) -> Growth {
            Growth(scale: scale + (1 - scale) * share, left: left * (1 - share), top: top * (1 - share))
        }

        func place(_ point: SilkPoint) -> SilkPoint {
            var made = point
            (made.x, made.y, made.width) = (left + point.x * scale, top + point.y * scale, point.width * scale)
            return made
        }

        /// Left, top, width, height.
        func place(_ part: SIMD4<Double>) -> SIMD4<Double> { SIMD4(left + part.x * scale, top + part.y * scale, part.z * scale, part.w * scale) }
    }

    /// Which parts of the photo the stage and the page show, in shares of the photo: with them the page lies on the stage point for point.
    /// `pageHeight`: how high the photo is on the page, in points.
    func growth(stage: CGRect, page: CGRect, pageHeight: Double) -> Growth {
        guard stage.width > 0, stage.height > 0, page.width > 0, page.height > 0, pageHeight > 0 else { return Growth(scale: 1, left: 0, top: 0) }
        // Points of the stage for the whole photo's width, and the page's for it.
        let small = width / stage.width, large = width / page.width, tall = photo / stage.height
        return Growth(scale: small / large, left: (page.minX - stage.minX) * small, top: top + (page.minY - stage.minY) * tall)
    }
}

extension VoyageFront {
    /// Left for right.
    var turned: VoyageFront? {
        var turned = part
        for row in 0..<rows { for column in 0..<columns { turned[row * columns + column] = part[row * columns + columns - 1 - column] } }
        return VoyageFront(columns: columns, rows: rows, part: turned, isGround: isGround)
    }
}
#endif
