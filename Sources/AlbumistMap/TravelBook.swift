import Foundation

/// The travel album that opens and closes the trip film (A185; Fuchs 23.12.2026, 04:48: „Top! Mach“ to the opening, 05:26 „Passt!“ to the
/// way into the real map and to the new ending): a linen book on a wooden table. Its sizes are those of the accepted drafts
/// (`film-update-2026-12-22/einstieg`, `album4.html` and `schluss.html`), in the book's own points: a page is 620 wide and 900 tall.
///
/// x runs to the right with 0 at the spine, y up with 0 on the open pages, z towards the reader with 0 in the middle of the page.
/// Everything here is worked out without a screen, so it is tested on Linux; the app only draws it (`TravelBookRenderer`).
public enum TravelBook {
    public static let pageWidth = 620.0
    public static let pageHeight = 900.0
    /// The cover stands out this far over the pages: to the side, and above and below together.
    public static let coverOver = 12.0
    public static let coverTall = 24.0
    public static let coverThick = 5.0
    /// The table under the book.
    public static let table = -16.0
    /// The pieces a page is bent in.
    public static let leafPieces = 48
    /// The gap a leaf keeps to the paper under it, so the two never flicker.
    static let leafGap = 0.35
    static let stackStep = 0.55

    /// One leaf while it turns: from 0 (on the right) to 1 (on the left).
    public struct Leaf: Hashable, Sendable {
        public var turned: Double
        /// How high it lies before and after.
        public var right: Double
        public var left: Double

        public init(turned: Double, right: Double, left: Double) {
            self.turned = turned
            self.right = right
            self.left = left
        }

        /// The leaf from the spine to its edge, `leafPieces` + 1 points (x and y); its lower corner runs a little behind, `lag` points
        /// high at each. The paper bends as it is pulled up by its edge, and lies flat at both ends.
        public var curve: [SIMD3<Float>] {
            let angle = turned * .pi
            let bend = sin(angle) * 0.95, step = TravelBook.pageWidth / Double(TravelBook.leafPieces)
            let floor = right + (left - right) * turned
            var x = 1.5, y = floor
            return (0...TravelBook.leafPieces).map { piece in
                let share = Double(piece) / Double(TravelBook.leafPieces)
                let point = SIMD3(Float(x), Float(y), Float(bend * 3 * share))
                let direction = angle + bend * (0.55 - 1.25 * share) * (1 - 0.25 * sin(angle))
                x += cos(direction) * step
                y = max(y + sin(direction) * step, floor)
                return point
            }
        }
    }

    /// How high leaf `index` of `count` lies on the right before it turns, and on the left after.
    static func rest(_ index: Int, of count: Int) -> (right: Double, left: Double) {
        let low = table + 8, high = -1.2
        return (0.6 + Double(count - 1 - index) * stackStep, low + Double(index + 1) * (high - low) / Double(max(count, 1)) + leafGap)
    }

    /// The upper face of the closed book's cover over `leaves` leaves.
    static func closed(_ leaves: Int) -> Double { Double(leaves) * stackStep + 1.2 }

    /// A piece of paper that springs up: 0 before, past 1 a little, then still at 1.
    static func spring(_ x: Double) -> Double { x <= 0 ? 0 : 1 - exp(-x * 4.6) * cos(x * 8.5) }

    static func smooth(_ from: Double, _ to: Double, _ x: Double) -> Double {
        guard to > from else { return x >= to ? 1 : 0 }
        return FlightPace.smoothstep((x - from) / (to - from))
    }

    static func mix(_ a: Double, _ b: Double, _ share: Double) -> Double { a + (b - a) * share }
}
