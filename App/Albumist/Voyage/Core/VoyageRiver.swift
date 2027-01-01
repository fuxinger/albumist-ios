#if ALBUMIST_OWNER
import Foundation

/// A way that bends as evenly as it can, as a river does and silk that lies down (A299): its heading swings to and fro like a sine, so it never has a
/// corner, and its turns are round (the sine-generated curve of Langbein and Leopold, 1966).
struct VoyageRiver: Hashable, Sendable {
    /// How far its heading swings to either side of the straight way, in radians.
    var swing: Double
    /// Where in its swing it begins, and how far it swings until its end, both in half swings.
    var begins: Double
    var halves: Double
    /// Above 0 its turns grow along the way, as if it came nearer; below 0 they shrink.
    var nears = 0.0

    /// How far its swing has gone after a share of the way, 0 to 1.
    private func gone(_ share: Double) -> Double {
        guard abs(nears) > 0.01 else { return share }
        let much = abs(nears)
        return nears > 0 ? log(1 + much * share) / log(1 + much) : 1 - log(1 + much * (1 - share)) / log(1 + much)
    }

    /// Its heading beside the straight way.
    func aside(_ share: Double) -> Double { swing * sin(.pi * (begins + halves * gone(share))) }

    /// So many points at equal distances, from one place to another.
    func points(from: SIMD2<Double>, to: SIMD2<Double>, count: Int) -> [SIMD2<Double>] {
        var made = [SIMD2(0.0, 0.0)], spot = SIMD2(0.0, 0.0)
        made.reserveCapacity(count)
        for index in 1..<max(count, 2) {
            let heading = aside((Double(index) - 0.5) / Double(count - 1))
            spot += SIMD2(cos(heading), sin(heading))
            made.append(spot)
        }
        // Turned and drawn to the size it needs, never bent.
        let way = to - from, long = max((spot * spot).sum(), 1e-9), turn = SIMD2((way * spot).sum(), way.y * spot.x - way.x * spot.y) / long
        return made.map { from + SIMD2($0.x * turn.x - $0.y * turn.y, $0.x * turn.y + $0.y * turn.x) }
    }

    /// Where it sets out and where it arrives, and which way it goes there, in radians.
    struct Ends: Hashable, Sendable {
        var from: SIMD2<Double>
        var leaves: Double
        var to: SIMD2<Double>
        /// nil: it may end in any direction.
        var arrives: Double?
    }

    /// The rivers from one place to another that set out and arrive in the directions asked for. `swing`: how far they swing.
    static func leading(_ ends: Ends, swing: Double, nears: Double, halves most: ClosedRange<Double>) -> [VoyageRiver] {
        let straight = atan2(ends.to.y - ends.from.y, ends.to.x - ends.from.x)
        var made: [VoyageRiver] = []
        for isEarly in [true, false] {
            for other in ends.arrives == nil ? [0, 0.25, 0.5, 0.75] : [0.0, 1] {
                for round in 0..<3 {
                    // The straight way of a river that does not swing evenly to both sides is a little turned; twice is near enough.
                    var turned = 0.0, found: VoyageRiver?
                    for _ in 0..<3 {
                        let first = phase(ends.leaves - straight - turned, swing, isEarly: isEarly)
                        let last = ends.arrives.map { phase($0 - straight - turned, swing, isEarly: other == 0) } ?? first + 2 * other
                        let long = (last - first).truncatingRemainder(dividingBy: 2), halves = (long < 0 ? long + 2 : long) + 2 * Double(round)
                        let river = VoyageRiver(swing: swing, begins: first, halves: halves, nears: nears)
                        guard most.contains(halves) else { found = nil; break }
                        let raw = river.chord
                        turned = -raw
                        found = river
                    }
                    if let found { made.append(found) }
                }
            }
        }
        return made
    }

    /// Which way its end lies, seen from its beginning, beside the way its swing is measured from.
    private var chord: Double {
        var spot = SIMD2(0.0, 0.0)
        for index in 0..<48 {
            let heading = aside((Double(index) + 0.5) / 48)
            spot += SIMD2(cos(heading), sin(heading))
        }
        return atan2(spot.y, spot.x)
    }

    /// Where in its swing it has this heading, in half swings: as it swings one way, or on its way back.
    private static func phase(_ heading: Double, _ swing: Double, isEarly: Bool) -> Double {
        let part = asin(min(max(heading / max(swing, 1e-6), -1), 1)) / .pi
        return isEarly ? part : 1 - part
    }
}
#endif
