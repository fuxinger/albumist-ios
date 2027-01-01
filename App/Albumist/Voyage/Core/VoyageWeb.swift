#if ALBUMIST_OWNER
import Foundation
import AlbumistCore

/// The thread on the earth from trip to trip (A299), in order however many there are (Fuchs 31.12.2026: „Man muss schauen das der Faden nicht zu
/// unordentlich aussieht“). Only the last trips hang on it; every place before is a small red knot. Tried with 10, 30 and 80 trips from free data:
/// ways between all of them were a tangle from 30 on, also when they were fainter and ran side by side.
struct VoyageWeb: Hashable, Sendable {
    struct Point: Hashable, Sendable {
        /// On a ball of radius 1.
        var place: SIMD3<Double>
        /// Over the ground, in radii of the earth.
        var lift: Double
        /// How much of the thread lies before it, in radii of the earth.
        var along = 0.0
    }

    /// The thread, its newest end last. In pieces only where a way would lead to the other side of the earth.
    let thread: [[Point]]
    /// Every region that was seen, on a ball of radius 1; the newest first.
    let stops: [SIMD3<Double>]

    /// Places closer than this are one stop, in degrees.
    static let region = 3.0
    /// So many ways the thread has.
    static let ways = 5

    /// `places`: where the trips were, the oldest first.
    init(through places: [GeoCoordinate], ways: Int = Self.ways) {
        let (stops, order) = Self.stops(of: places)
        (self.stops, thread) = (stops, Self.thread(order.prefix(ways + 1).reversed().map { stops[$0] }))
    }

    /// The regions, and in which order they were seen, the newest first. A region stands where its newest trip was.
    private static func stops(of places: [GeoCoordinate]) -> (stops: [SIMD3<Double>], order: [Int]) {
        var stops: [SIMD3<Double>] = [], order: [Int] = []
        for place in places.reversed() where place.latitude.isFinite && place.longitude.isFinite && abs(place.latitude) <= 90 {
            let here = VoyageGlobe.vector(place), known = stops.firstIndex { VoyageGlobe.angle($0, here) < region * .pi / 180 }
            if known == nil { stops.append(here) }
            let stop = known ?? stops.count - 1
            if order.last != stop { order.append(stop) }
        }
        return (stops, order)
    }

    /// One thread through all stops, round at each: every way bends a little to its left, so there and back lie side by side.
    private static func thread(_ stops: [SIMD3<Double>]) -> [[Point]] {
        var pieces: [[Point]] = [Array(stops.prefix(1)).map { Point(place: $0, lift: 0) }]
        for (from, until) in zip(stops, stops.dropFirst()) {
            let wide = VoyageGlobe.angle(from, until)
            // Opposite each other there is no shortest way.
            guard wide < .pi - 1e-3 else {
                pieces.append([Point(place: until, lift: 0)])
                continue
            }
            let side = VoyageGlobe.unit(VoyageGlobe.cross(from, until)), bend = min(0.07, wide * 0.17), high = min(0.07, wide * 0.13)
            // A long way has more knots: it stays on the ball between them.
            let knots = max(2, Int((wide / 0.35).rounded(.up)))
            for step in 1..<knots {
                let share = Double(step) / Double(knots), over = sin(.pi * share)
                let on = (from * sin((1 - share) * wide) + until * sin(share * wide)) / sin(wide)
                pieces[pieces.count - 1].append(Point(place: VoyageGlobe.unit(on + side * bend * over), lift: high * over))
            }
            pieces[pieces.count - 1].append(Point(place: until, lift: 0))
        }
        return pieces.filter { $0.count > 1 }.map { measured(rounded($0)) }
    }

    private static func measured(_ points: [Point]) -> [Point] {
        var made = points
        for index in made.indices.dropFirst() {
            made[index].along = made[index - 1].along + VoyageGlobe.angle(made[index - 1].place, made[index].place) * (1 + made[index].lift)
        }
        return made
    }

    /// A smooth way through all knots (Catmull and Rom's with the root of the distances: no loop, no corner), a point about every half degree.
    private static func rounded(_ knots: [Point]) -> [Point] {
        let all = [knots[0].mirrored(at: knots[1])] + knots + [knots[knots.count - 1].mirrored(at: knots[knots.count - 2])]
        var made: [Point] = []
        for index in 1..<(all.count - 2) {
            let four = Array(all[(index - 1)...(index + 2)]), far = VoyageGlobe.angle(four[1].place, four[2].place)
            let count = max(4, Int((far * 110).rounded()))
            for step in 0..<count { made.append(between(four, Double(step) / Double(count))) }
        }
        return made + knots.suffix(1)
    }

    private static func between(_ four: [Point], _ share: Double) -> Point {
        var times = [0.0]
        for (one, next) in zip(four, four.dropFirst()) {
            times.append(times[times.count - 1] + max(1e-3, VoyageGlobe.angle(one.place, next.place).squareRoot()))
        }
        let time = times[1] + (times[2] - times[1]) * share
        var row = four.map { SIMD4($0.place, $0.lift) }
        for level in 1...3 {
            row = (0..<(4 - level)).map { index in
                // The last level lies between the two middle knots, the ones before reach one knot further.
                let from = level == 3 ? times[1] : times[index], until = level == 3 ? times[2] : times[index + level], part = (time - from) / (until - from)
                return row[index] * (1 - part) + row[index + 1] * part
            }
        }
        return Point(place: VoyageGlobe.unit(SIMD3(row[0].x, row[0].y, row[0].z)), lift: max(0, row[0].w))
    }
}

private extension VoyageWeb.Point {
    func mirrored(at next: Self) -> Self { Self(place: place * 2 - next.place, lift: 0) }
}
#endif
