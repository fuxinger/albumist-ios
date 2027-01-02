#if ALBUMIST_OWNER
import Foundation

/// What was found in a photo (A299), in shares of the whole of it: who stands in it, and what is in front. The page shows one part of the photo and the
/// first opening's stage another one; both get their own view of it from here.
struct VoyageFound: Codable, Hashable, Sendable {
    /// Which part of the photo its picture in the chip's memory holds: left, top, width, height.
    var picture = SIMD4<Double>(0, 0, 1, 1)
    /// Faces, and whole persons, also from behind.
    var faces: [SIMD4<Double>] = []
    var people: [SIMD4<Double>] = []
    /// What stands in front, over that picture.
    var front: VoyageFront.Full?

    /// A part of the photo in shares of its picture.
    func part(_ window: SIMD4<Double>) -> SIMD4<Double> {
        SIMD4((window.x - picture.x) / picture.z, (window.y - picture.y) / picture.w, window.z / picture.z, window.w / picture.w)
    }

    /// One part of the photo as it is seen on a page of so many points. `lines`: its horizon and the end of its sky, in shares of the part; `words`: half
    /// the width of the words under it; `melts`: from where on it is lost in the dark at its foot, in shares of its height.
    func view(_ window: SIMD4<Double>, width: Double, height: Double, lines: (horizon: [Double], sky: [Double]) = ([], []), words: Double = 150,
              melts: Double = 1) -> VoyagePath.View {
        func placed(_ box: SIMD4<Double>) -> VoyageBox {
            let left = (box.x - window.x) / window.z * width, top = (box.y - window.y) / window.w * height
            return VoyageBox(left: left, top: top, right: left + box.z / window.z * width, foot: top + box.w / window.w * height)
        }
        func isSeen(_ box: VoyageBox) -> Bool { box.right > 0 && box.left < width && box.foot > 0 && box.top < height }
        let faces = faces.map(placed).filter(isSeen)
        // Those from behind, whose face nobody knows.
        let others = people.map(placed).filter(isSeen).filter { person in
            !faces.contains { person.holds(($0.left + $0.right) / 2, ($0.top + $0.foot) / 2, air: 0) }
        }
        let who = faces.map { VoyageBox.person(face: $0.left, $0.top, width: $0.right - $0.left, height: $0.foot - $0.top) }
            + others.map(VoyageBox.person(whole:))
        return VoyagePath.View(width: width, height: height, people: who.map { .init(head: $0.head, body: $0.body) },
                               front: front.flatMap { VoyageFront($0, part: part(window), shape: height / max(width, 1)) }?.melting(from: melts),
                               horizon: lines.horizon.map { $0 * height }, sky: lines.sky.map { $0 * height }, words: words)
    }

    /// Where the far side begins (`VoyageGlance.horizon`), or where the sky ends, found in one part of the photo and seen in another one.
    static func line(_ line: [Double], of one: SIMD4<Double>, in other: SIMD4<Double>) -> [Double] {
        guard line.count > 1, one != other else { return line }
        let last = Double(line.count - 1)
        return line.indices.map { number in
            let place = min(max((other.x + other.z * Double(number) / last - one.x) / one.z, 0), 1) * last, index = min(Int(place), line.count - 2)
            let here = line[index] + (line[index + 1] - line[index]) * (place - Double(index))
            return (one.y + here * one.w - other.y) / other.w
        }
    }

    /// Of a photo in landscape format the page shows only a part: the one where there is most to see. `map`: how much one looks at each place; `wide`:
    /// the part's width in shares of the photo's. The part's middle; nil: no part is better than the one in the middle.
    static func middle(of map: VoyageFront.Full, wide: Double) -> Double? {
        guard map.isSound, wide > 0, wide < 0.98 else { return nil }
        var sums = [0.0]
        for column in 0..<map.columns { sums.append(sums[column] + (0..<map.rows).reduce(0) { $0 + Double(map.part[$1 * map.columns + column]) }) }
        guard let whole = sums.last, whole > 0 else { return nil }
        /// All up to a place.
        func until(_ share: Double) -> Double {
            let at = min(max(share, 0), 1) * Double(map.columns), index = min(Int(at), map.columns - 1)
            return (sums[index] + (sums[index + 1] - sums[index]) * (at - Double(index))) / whole
        }
        func held(_ middle: Double) -> Double { until(middle + wide / 2) - until(middle - wide / 2) }
        let places = stride(from: wide / 2, through: 1 - wide / 2, by: 0.01), best = places.max { held($0) < held($1) } ?? 0.5
        return held(best) > held(0.5) + 0.05 ? best : nil
    }

    /// The part of a photo its picture has to hold: what the page shows and a little more beside it, so that a photo only a little aside still fills
    /// the screen; and what the stage shows, where it stands there first. `spare`: in shares of the page's width.
    static func picture(page: SIMD4<Double>, spare: Double, stage: SIMD4<Double>? = nil) -> SIMD4<Double> {
        var left = max(page.x - spare * page.z, 0), right = min(page.x + (1 + spare) * page.z, 1), top = page.y, foot = page.y + page.w
        if let stage { (left, right, top, foot) = (min(left, stage.x), max(right, stage.x + stage.z), min(top, stage.y), max(foot, stage.y + stage.w)) }
        return SIMD4(left, top, right - left, foot - top)
    }
}
#endif
