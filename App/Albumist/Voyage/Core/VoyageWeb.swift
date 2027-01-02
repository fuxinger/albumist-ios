#if ALBUMIST_OWNER
import Foundation
import AlbumistCore

/// The thread on the earth (A299): one quiet piece of silk. It comes out of the distance, goes from the trip before to the trip one is looking at, and
/// on towards the next one, or it ends there. Through five places it crossed itself over Europe („das Durcheinander des Fadens auf der Welt. Das muss
/// besser werden“, Fuchs, 2 January 2027). Every other place is a small light.
struct VoyageWeb: Hashable, Sendable {
    struct Point: Hashable, Sendable {
        /// On a ball of radius 1.
        var place: SIMD3<Double>
        /// Over the ground, in radii of the earth.
        var lift = 0.0
        /// How much of it is there: its ends are lost in the distance.
        var alpha = 1.0
        /// How much of the thread lies before it, in radii of the earth.
        var along = 0.0
    }

    /// A region that was seen, and how bright its light is, 0 to 1.
    struct Stop: Hashable, Sendable {
        var place: SIMD3<Double>
        var light: Double
    }

    /// Up to this trip's place, from the trip before (`isTurned`: from the next one); empty: there is no trip.
    let comes: [Point]
    /// From there on towards the next trip (`isTurned`: towards the one before); empty: this is the newest one's, and the silk ends here.
    let goes: [Point]
    /// Where this trip was; nil: there is none.
    let here: SIMD3<Double>?
    /// Every region, the newest first.
    let stops: [Stop]
    /// The photo hangs over its place, and `comes` leads to its left end, `goes` to its right one. Clockwise around the place, from above, the right one has
    /// to lie before the left one, or the silk crosses itself under the photo (so it did for 45 of 100 older trips at random). Else it is laid backwards.
    let isTurned: Bool

    /// Places closer than this are one region, in degrees.
    static let region = 3.0
    /// So far it is still seen before the trip before, and after this one, in radii of the earth.
    private static let tails = (comes: 0.95, goes: 0.5)

    /// - Parameters:
    ///   - places: where the trips were, the oldest first; nil: nobody knows.
    ///   - number: which of them one is looking at; nil: the newest one that has a place.
    init(through places: [GeoCoordinate?], at number: Int? = nil) {
        let known = places.enumerated().compactMap { number, place in
            place.flatMap { $0.latitude.isFinite && $0.longitude.isFinite && abs($0.latitude) <= 90 ? (number: number, place: VoyageGlobe.vector($0)) : nil }
        }
        stops = Self.stops(of: known.map(\.place))
        guard let middle = number.map({ number in known.firstIndex { $0.number == number } }) ?? known.indices.last else {
            (comes, goes, here, isTurned) = ([], [], nil, false)
            return
        }
        let here = known[middle].place
        func isElsewhere(_ place: SIMD3<Double>, than other: SIMD3<Double>) -> Bool { VoyageGlobe.angle(place, other) > Self.region * .pi / 180 }
        self.here = here
        // The trips before it, each in another region than the next one; opposite each other on the earth there is no way between them.
        let first = known[..<middle].last { isElsewhere($0.place, than: here) && VoyageGlobe.angle($0.place, here) < .pi - 0.02 }
        let second = first.flatMap { first in known[..<middle].last { $0.number < first.number && isElsewhere($0.place, than: first.place) } }
        let next = known[(middle + 1)...].first { isElsewhere($0.place, than: here) }
        var way: [Point]
        if let first {
            let bow = Self.bow(from: first.place, until: here), back = VoyageGlobe.unit(bow[0].place - bow[1].place)
            way = Self.tail(from: first.place, back, Self.tails.comes, towards: second?.place, most: 0.9).dropFirst().reversed() + bow
        } else {
            // The first trip of all: it comes out of the west.
            let west = VoyageGlobe.cross(here, SIMD3(0, 0, 1)), isPole = (west * west).sum() < 1e-6
            way = Self.tail(from: here, isPole ? SIMD3(1, 0, 0) : VoyageGlobe.unit(west), Self.tails.comes, towards: nil, most: 0).reversed()
        }
        let on = VoyageGlobe.unit(way[way.count - 1].place - way[way.count - 2].place)
        let after = next.map { Self.tail(from: here, on, Self.tails.goes, towards: $0.place, most: 1.5) } ?? []
        var rest = after
        isTurned = !rest.isEmpty && Self.lies(way.reversed(), around: here) < Self.lies(rest, around: here)
        if isTurned { (way, rest) = (rest.reversed(), way.reversed()) }
        Self.measure(&way, from: 0)
        Self.measure(&rest, from: way[way.count - 1].along)
        (comes, goes) = (way, rest)
    }

    /// Where a silk lies that begins at a place, on the whole: as an angle from the north, clockwise, 0 to a whole turn.
    private static func lies(_ way: [Point], around here: SIMD3<Double>) -> Double {
        let east = VoyageGlobe.unit(SIMD3(-here.y, here.x, 1e-9)), north = VoyageGlobe.cross(here, east)
        let sum = way.reduce(SIMD2(0.0, 0.0)) { sum, point in
            guard (0.02...0.5).contains(VoyageGlobe.angle(point.place, here)) else { return sum }
            let on = SIMD2((point.place * east).sum(), (point.place * north).sum())
            return sum + on / max(hypot(on.x, on.y), 1e-9)
        }
        let angle = atan2(sum.x, sum.y)
        return angle < 0 ? angle + 2 * .pi : angle
    }

    /// A region stands where its newest trip was. The last ones shine most, and where one was often it is brighter too.
    private static func stops(of places: [SIMD3<Double>]) -> [Stop] {
        var stops: [(place: SIMD3<Double>, often: Int)] = []
        for here in places.reversed() {
            if let known = stops.firstIndex(where: { VoyageGlobe.angle($0.place, here) < region * .pi / 180 }) { stops[known].often += 1 } else {
                stops.append((here, 1))
            }
        }
        return stops.enumerated().map { number, stop in
            Stop(place: stop.place, light: min(0.30 + 0.45 * exp(-Double(number) / 5) + 0.08 * Double(min(stop.often - 1, 4)), 1))
        }
    }

    /// From one place to the other in one quiet bow, to the north of the shortest way or, where it runs north, to the west of it; over the middle it hangs a
    /// little in the air.
    private static func bow(from: SIMD3<Double>, until: SIMD3<Double>) -> [Point] {
        let wide = VoyageGlobe.angle(from, until), count = max(24, Int((wide * 150).rounded()))
        var side = VoyageGlobe.unit(VoyageGlobe.cross(from, until))
        let middle = VoyageGlobe.unit(from + until), west = VoyageGlobe.cross(middle, SIMD3(0, 0, 1))
        if abs(side.z) > 0.3 ? side.z < 0 : (side * west).sum() < 0 { side = -side }
        let bend = min(0.10, wide * 0.20), high = min(0.07, wide * 0.12)
        return (0...count).map { step in
            let share = Double(step) / Double(count), over = sin(.pi * share)
            let on = (from * sin((1 - share) * wide) + until * sin(share * wide)) / sin(wide)
            return Point(place: VoyageGlobe.unit(on + side * bend * over), lift: high * over * over)
        }
    }

    /// From a place on into the distance, `heading` on the ground there, until it is lost. It turns towards another place as it goes, by `most` at most.
    private static func tail(from place: SIMD3<Double>, _ heading: SIMD3<Double>, _ far: Double, towards other: SIMD3<Double>?, most: Double) -> [Point] {
        let count = max(Int((far * 150).rounded()), 8), step = far / Double(count)
        var here = place, on = VoyageGlobe.unit(heading - here * (heading * here).sum()), turn = 0.0
        if let other {
            let way = VoyageGlobe.unit(other - here * (other * here).sum()), left = VoyageGlobe.cross(here, on)
            turn = min(max(atan2((way * left).sum(), (way * on).sum()), -most), most)
        }
        var made = [Point(place: here)]
        for index in 1...count {
            let next = here * cos(step) + on * sin(step)
            on = VoyageGlobe.unit(on * cos(step) - here * sin(step))
            here = VoyageGlobe.unit(next)
            // It lies in slow waves, as silk does.
            let left = VoyageGlobe.cross(here, on), by = turn / Double(count) + 0.9 * step * cos(Double(index) * step * 7.5)
            on = on * cos(by) + left * sin(by)
            made.append(Point(place: here, alpha: 1 - VoyageGlobe.smooth(Double(index) / Double(count), 0.1, 1)))
        }
        return made
    }

    private static func measure(_ points: inout [Point], from: Double) {
        for index in points.indices {
            let before = index > 0 ? points[index - 1] : nil
            points[index].along = before.map { $0.along + VoyageGlobe.angle($0.place, points[index].place) * (1 + points[index].lift) } ?? from
        }
    }
}

/// The earth as it stands under the page, and the thread on it: for whoever lays the silk there.
struct VoyageGround: Hashable, Sendable {
    /// In points of the page once it is up.
    var globe: VoyageGlobe
    var web: VoyageWeb
    /// From there on the words stand, in points of the page.
    var foot: Double
    /// The thread's free end, while it hangs in the air over the earth in the hand.
    var loose = VoyageLoose()

    /// Where the trip was that one is looking at.
    var spot: VoyageGlobe.Sight? { web.here.map(globe.sight(on:)) }
}
#endif
