#if ALBUMIST_OWNER
import Foundation

/// The room a photo's page has on the screen, in points: the whole screen, and between which heights the thread may lie, under the round buttons
/// and over the place's name.
struct VoyageRoom: Hashable, Sendable {
    /// The black between two photos while they pass.
    static let gap = 12.0

    var width: Double
    var height: Double
    var top: Double
    var foot: Double

    /// From one photo to the next.
    var step: Double { width + Self.gap }
    var isSound: Bool { [width, height, top, foot].allSatisfy(\.isFinite) && width > 0 && height > 0 && top >= 0 && foot > top + 40 && foot <= height }
}

/// How the thread lies in one photo while nothing moves (A299): it comes from the older trip on the left and goes on to the newer one on the
/// right; in the newest it has its one free end. In shares of the page's width, from the edge it comes in at. At the edges it runs level, so it
/// goes from photo to photo without a corner.
struct VoyageLay: Hashable, Sendable {
    struct Knot: Hashable, Sendable {
        var x: Double
        var y: Double
        var width: Double
    }

    /// So many knots has every way, so its fibres stay the same whatever photo it lies in.
    static let knots = 21
    /// How wide it is at the page's edges, where the next photo's thread goes on.
    static let edge = 3.6

    let ways: [Knot]

    /// Ways through a photo.
    static let passing: [VoyageLay] = [
        // As in the lake of the draft: it sinks and rises again.
        through { 0.36 * pow(sin(.pi * pow($0, 1.15)), 2) } width: { 4.0 + 1.0 * sin(2 * .pi * ($0 - 0.42)) },
        // A lazy wave.
        through { -0.27 * sin(2 * .pi * $0) * sin(.pi * $0) } width: { 3.6 - 0.8 * sin(.pi * $0) },
        // As in the northern lights: down first, then a long rise.
        through { 0.30 * sin(2 * .pi * pow($0, 1.12)) * sin(.pi * $0) - 0.05 * pow(sin(.pi * $0), 2) } width: { 3.6 + 1.0 * $0 * sin(.pi * $0) },
        // A shallow arch.
        through { -0.24 * pow(sin(.pi * pow($0, 0.86)), 2) } width: { 3.6 - 0.7 * sin(.pi * $0) }
    ]

    /// Ways into the newest photo, where the thread ends: over to the right, then it curls.
    static let curls = [Curl(long: 1.60, wave: 0.55, turns: 4.30, from: 0.38), Curl(long: 1.48, wave: 0.50, turns: 3.90, from: 0.40),
                        Curl(long: 1.72, wave: 0.60, turns: 4.70, from: 0.40)]
    /// Smaller ones, for a photo where only little room is left beside what stands in front.
    static let tight = [Curl(long: 1.30, wave: 0.62, turns: 5.10, from: 0.52), Curl(long: 1.02, wave: 0.70, turns: 5.00, from: 0.40),
                        Curl(long: 1.44, wave: 0.70, turns: 5.30, from: 0.60)]
    static let ending = (curls + tight).map(\.lay)

    /// The other way round, up for down.
    var turned: VoyageLay { VoyageLay(ways: ways.map { Knot(x: $0.x, y: -$0.y, width: $0.width) }) }

    private static func through(_ height: (Double) -> Double, width: (Double) -> Double) -> VoyageLay {
        VoyageLay(ways: (0..<knots).map { index in
            let share = Double(index) / Double(knots - 1), inside = min(1, 4 * min(share, 1 - share))
            return Knot(x: share, y: height(share), width: edge + (width(share) - edge) * inside)
        })
    }

    /// A curve that bends more and more, as silk does that lies down.
    struct Curl: Hashable, Sendable {
        /// In page widths.
        var long: Double
        var wave: Double
        /// How far it has turned at its end, in radians.
        var turns: Double
        /// Where along it the curl begins.
        var from: Double

        /// The page is pulled up (`share`, 0 to 1): the curl opens until its end hangs down. `isTurned`: it lies the other way round.
        func loosened(_ share: Double, isTurned: Bool) -> Curl {
            var open = self
            open.long += (1.02 - long) * share
            open.turns += ((isTurned ? -1.7 : 1.7) - turns) * share
            return open
        }

        var lay: VoyageLay {
            let fine = 20, count = (VoyageLay.knots - 1) * fine
            var ways = [Knot(x: 0, y: 0, width: edge)], x = 0.0, y = 0.0
            for index in 0..<count {
                let share = (Double(index) + 0.5) / Double(count), curl = max(0, (share - from) / (1 - from))
                let heading = -wave * sin(.pi * min(1, share / (from + 0.1))) * (share < from + 0.1 ? 1 : 0) + turns * pow(curl, 1.25)
                x += cos(heading) * long / Double(count)
                y += sin(heading) * long / Double(count)
                if (index + 1) % fine == 0 { ways.append(Knot(x: x, y: y, width: edge + 1.2 * sin(.pi * min(1, share * 0.62)) * min(1, share * 3))) }
            }
            return VoyageLay(ways: ways)
        }
    }
}

/// How the thread answers the finger: it tightens between two photos, runs through the fingers, swings a little when it is let go and comes to rest.
struct VoyageSway: Hashable, Sendable {
    /// How tight it is: 0 as it lies in the photo, 1 straight.
    private(set) var pull = 0.0
    private var pullSpeed = 0.0
    /// How far it lags behind the photos, in points.
    private(set) var lag = 0.0
    private var lagSpeed = 0.0
    /// The finger on the screen, and how firmly it holds the thread.
    private(set) var finger = SIMD2<Double>(0, 0)
    private(set) var hold = 0.0
    private var holdSpeed = 0.0

    var rests: Bool {
        abs(pull) < 0.002 && abs(pullSpeed) < 0.02 && abs(lag) < 0.05 && abs(lagSpeed) < 0.5 && abs(hold) < 0.002 && abs(holdSpeed) < 0.02
    }

    /// Goes on by `seconds`. `place`: which photo is seen, 3.5 is halfway between two; `speed`: photos a second.
    mutating func goesOn(by seconds: Double, place: Double, speed: Double, touch: SIMD2<Double>?) {
        let between = abs(place - place.rounded()), tight = sin(.pi * min(1, between * 1.6) / 2) * 0.62
        if let touch { finger = hold < 0.02 ? touch : finger + (touch - finger) * min(1, seconds * 22) }
        // In small steps of their own length: the same swing on every screen.
        var left = min(max(seconds, 0), 0.1)
        while left > 0 {
            let step = min(left, 1.0 / 240)
            left -= step
            Spring(stiff: 95, damped: 7.4).moves(&pull, &pullSpeed, to: tight, step)
            Spring(stiff: 120, damped: 11).moves(&lag, &lagSpeed, to: min(max(-speed * 7, -16), 16), step)
            Spring(stiff: 130, damped: 20).moves(&hold, &holdSpeed, to: touch == nil ? 0 : 1, step)
        }
    }

    mutating func rest() { self = VoyageSway() }

    private struct Spring {
        var stiff: Double
        var damped: Double

        func moves(_ value: inout Double, _ speed: inout Double, to aim: Double, _ step: Double) {
            speed += ((aim - value) * stiff - speed * damped) * step
            value += speed * step
        }
    }
}

/// The one thread through all photos, as much of it as is seen: a piece for each page.
struct VoyageThread: Hashable, Sendable {
    /// So many points lie between two knots, and between two pages.
    static let pieces = 16
    static let gapPieces = 8
    static var points: Int { (VoyageLay.knots - 1) * pieces + gapPieces + 1 }
    static var freePoints: Int { (VoyageLay.knots - 1) * pieces + 1 }
    static let spin = SilkYarn.Spin(width: 4.8)
    /// What a page takes of the thread, in half widths: its fibres go on where those of the page before it end.
    static var length: Double { Double(points - 1) * nominalStep / (nominalWidth / 2) }
    static var freeLength: Double { Double(freePoints - 1) * nominalStep / (nominalWidth / 2) }
    static let nominalWidth = 3.8
    static let nominalStep = 1.6

    /// From one page's sheen to the next one's.
    static let shimmer = 607.0

    struct Page: Hashable, Sendable {
        /// Which photo, the oldest trip's is 0.
        var number: Int
        var rest: VoyageRest
    }

    struct Piece: Hashable, Sendable {
        var number: Int
        var way: SilkWay
    }

    /// The fibres of page `number`: they hang on the page alone, not on the way the thread takes in its photo.
    static func yarn(for number: Int, isFree: Bool) -> SilkYarn {
        let count = isFree ? freePoints : points
        let way = SilkWay(points: (0..<count).map { SilkPoint(x: Double($0) * nominalStep, y: 0, width: nominalWidth) })
        return SilkYarn(along: way, spin: spin, from: Double(number) * length)
    }

    /// The thread on the screen: `pages` next to each other from the oldest on, `place` is in the middle of the screen. `rise`: the page is pulled up.
    static func pieces(of pages: [Page], at place: Double, _ sway: VoyageSway, _ rise: VoyageRise? = nil, in room: VoyageRoom) -> [Piece] {
        guard !pages.isEmpty else { return [] }
        let up = rise?.photoUp ?? 0, loose = VoyageFall.loose(rise?.share ?? 0)
        var knots: [SilkPoint] = [], counts: [Int] = []
        for (index, page) in pages.enumerated() {
            let left = (Double(page.number) - place) * room.step, rest = page.rest.loosened(loose), last = rest.count - 1
            if index > 0 { counts.append(gapPieces) }
            counts += Array(repeating: Self.pieces, count: last)
            let end = page.rest.isFree ? SIMD2(room.width * 0.66, rest[0].y + (room.foot - room.top) * 0.10) : SIMD2(rest[last].x, rest[last].y)
            for (number, knot) in rest.enumerated() {
                let share = Double(number) / Double(last), inside = page.rest.isFree ? share : sin(.pi * share)
                let taut = SIMD2(rest[0].x + (end.x - rest[0].x) * share, rest[0].y + (end.y - rest[0].y) * share)
                var place = SIMD2(knot.x, knot.y) + (taut - SIMD2(knot.x, knot.y)) * sway.pull
                place += SIMD2(left + sway.lag * inside, -up)
                // Through the fingers: the thread close to it comes over, a little.
                let away = place - sway.finger, near = exp(-(away.x * away.x) / 9_800) * exp(-(away.y * away.y) / 48_000)
                place.y -= away.y * near * 0.5 * sway.hold
                var moved = knot
                (moved.x, moved.y) = (place.x, place.y)
                knots.append(moved)
            }
        }
        if let last = pages.last, !last.rest.isFree, var next = knots.last {
            // It goes on out of the screen.
            next.x += VoyageRoom.gap
            knots.append(next)
            counts.append(gapPieces)
        }
        let whole = SilkWay(through: knots, pieces: counts).points
        var from = 0
        return pages.map { page in
            let count = page.rest.isFree ? freePoints : points
            defer { from += count - 1 }
            var made = Array(whole[from..<(from + count)])
            if page.rest.isBehind { for index in made.indices { made[index].hidden = 1 } }
            if let seen = page.rest.seen { for index in seen.indices where index < made.count { made[index].alpha *= seen[index] } }
            var way = SilkWay(points: made)
            if page.rest.isFree { way = way.tapered(over: 34, after: rise.map { VoyageFall.grown($0.share) * 400 } ?? 0) }
            return Piece(number: page.number, way: way.shimmering(from: Double(page.number) * shimmer))
        }
    }
}
#endif
