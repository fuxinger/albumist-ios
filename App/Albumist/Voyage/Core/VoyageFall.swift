#if ALBUMIST_OWNER
import Foundation

/// The thread while the photo is pulled up (A299): its free end opens and runs down to the newest trip's place on the earth. From an older photo,
/// where the thread goes on to the next one, it comes out of the dark under the photo.
struct VoyageFall: Hashable, Sendable {
    static let points = 6 * stretch + 1
    private static let stretch = 48

    /// How far the curl has opened, and how much of the way down is there, both while the page is pulled up (`share`, 0 to 1).
    /// First it opens, else the thread would have to turn back on itself.
    static func loose(_ share: Double) -> Double { VoyageGlobe.smooth(share, 0, 0.34) }
    static func grown(_ share: Double) -> Double { VoyageGlobe.smooth(share, 0.15, 0.78) }

    /// Under the clock and the buttons the thread is lost, once the earth is up.
    static func lost(_ way: SilkWay, _ share: Double, in room: VoyageRoom) -> SilkWay {
        way.lost(above: room.top - 38, whole: room.top + 28, by: VoyageGlobe.smooth(share, 0.55, 0.9))
    }

    /// The fibres go on where those of the newest page end.
    static func yarn(after number: Int) -> SilkYarn {
        let way = SilkWay(points: (0..<points).map { SilkPoint(x: Double($0) * VoyageThread.nominalStep, y: 0, width: VoyageThread.nominalWidth) })
        return SilkYarn(along: way, spin: VoyageThread.spin, from: Double(number) * VoyageThread.length + VoyageThread.freeLength)
    }

    /// - Parameters:
    ///   - end: the free end's way on the screen; nil: an older trip's photo is seen.
    ///   - spot: the newest trip's place on the earth, where it is on the screen now.
    static func way(from end: SilkWay?, number: Int, to spot: SIMD2<Double>, _ rise: VoyageRise, in room: VoyageRoom) -> SilkWay? {
        let grown = grown(rise.share)
        guard grown > 0 else { return nil }
        let start = end.flatMap(Start.init) ?? Start(place: SIMD2(room.width * 0.63, rise.height * 0.80 - rise.photoUp), heading: SIMD2(0, 1), width: 4.4)
        let line = spot - start.place, far = (line * line).sum().squareRoot(), side = SIMD2(-line.y, line.x) / max(far, 1)
        func along(_ share: Double, beside: Double, width: Double) -> SilkPoint {
            let place = start.place + line * share + side * beside * far
            return SilkPoint(x: place.x, y: place.y, width: width)
        }
        let first = start.place + start.heading * far * 0.09
        let knots = [SilkPoint(x: start.place.x, y: start.place.y, width: start.width), SilkPoint(x: first.x, y: first.y, width: start.width + 0.5),
                     along(0.30, beside: -0.055, width: 6.0), along(0.50, beside: -0.02, width: 6.2), along(0.70, beside: 0.045, width: 5.2),
                     along(0.88, beside: 0.03, width: 3.9), SilkPoint(x: spot.x, y: spot.y, width: 3.0)]
        var way = SilkWay(through: knots, pieces: Array(repeating: stretch, count: knots.count - 1)).grown(grown)
        let seen = end?.points.last?.alpha ?? 0
        if seen < 1 { way = way.comingOut(from: seen, over: 90) }
        return way.shimmering(from: Double(number) * VoyageThread.shimmer + (end?.length ?? 0))
    }

    private struct Start {
        var place: SIMD2<Double>
        var heading: SIMD2<Double>
        var width: Double

        init(place: SIMD2<Double>, heading: SIMD2<Double>, width: Double) { (self.place, self.heading, self.width) = (place, heading, width) }

        init?(_ way: SilkWay) {
            guard let last = way.points.last, way.points.count > 8 else { return nil }
            let before = way.points[way.points.count - 9], line = SIMD2(last.x - before.x, last.y - before.y), far = (line * line).sum().squareRoot()
            // As wide as the thread is there while nothing ends: its last bit may still be thin.
            self.init(place: SIMD2(last.x, last.y), heading: far > 0.01 ? line / far : SIMD2(0, 1), width: max(last.width, VoyageLay.edge + 1.1))
        }
    }
}

private extension SilkWay {
    /// Out of the dark, or from behind a person.
    func comingOut(from seen: Double, over length: Double) -> SilkWay {
        var points = points, gone = 0.0
        for index in points.indices {
            if index > 0 { gone += hypot(points[index].x - points[index - 1].x, points[index].y - points[index - 1].y) }
            guard gone < length else { break }
            points[index].alpha *= seen + (1 - seen) * VoyageGlobe.smooth(gone, 0, length)
        }
        return SilkWay(points: points)
    }
}
#endif
