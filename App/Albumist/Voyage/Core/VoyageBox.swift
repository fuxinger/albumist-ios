#if ALBUMIST_OWNER
import Foundation

/// What the thread must not lie on: people. In points of the page.
struct VoyageBox: Hashable, Sendable {
    var left: Double
    var top: Double
    var right: Double
    var foot: Double

    init(left: Double, top: Double, right: Double, foot: Double) { (self.left, self.top, self.right, self.foot) = (left, top, right, foot) }

    /// A face with its hair and chin, and the body under it: about three faces wide and seven high.
    static func person(face x: Double, _ y: Double, width: Double, height: Double) -> (head: VoyageBox, body: VoyageBox) {
        let head = VoyageBox(left: x - width * 0.25, top: y - height * 0.45, right: x + width * 1.25, foot: y + height * 1.2)
        return (head, VoyageBox(left: x - width * 0.9, top: y + height, right: x + width * 1.9, foot: y + height * 7))
    }

    /// Someone seen from behind or far away: no face is known, only where the whole person stands.
    static func person(whole box: VoyageBox) -> (head: VoyageBox, body: VoyageBox) {
        let neck = box.top + min((box.foot - box.top) * 0.2, (box.right - box.left) * 0.8)
        return (VoyageBox(left: box.left, top: box.top, right: box.right, foot: neck), VoyageBox(left: box.left, top: neck, right: box.right, foot: box.foot))
    }

    func holds(_ x: Double, _ y: Double, air: Double) -> Bool { x > left - air && x < right + air && y > top - air && y < foot + air }
}
#endif
