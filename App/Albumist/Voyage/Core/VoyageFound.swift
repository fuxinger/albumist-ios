#if ALBUMIST_OWNER
import Foundation

/// What was found in a photo (A299), in shares of the whole of it: who stands in it, and what is in front. The page shows one part of the photo and the
/// first opening's stage another one; both get their own view of it from here.
struct VoyageFound: Hashable, Sendable {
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

    /// One part of the photo as it is seen on a page of so many points. `horizon`: in shares of the part; `words`: half the width of the words under it.
    func view(_ window: SIMD4<Double>, width: Double, height: Double, horizon: [Double] = [], words: Double = 150) -> VoyagePath.View {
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
                               front: front.flatMap { VoyageFront($0, part: part(window), shape: height / max(width, 1)) },
                               horizon: horizon.map { $0 * height }, words: words)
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
