import Foundation

/// Which part of a photo the start page's stage shows (A204, E30-142), by the people in it: a photo in landscape format loses
/// much at its sides, and the people in it stay; and no face may lie under the words at the stage's foot. All in shares of the
/// photo's width and height from its upper left corner; decided here and tested on Linux, the app only finds the faces.
public struct TravelStageCrop: Hashable, Sendable {
    public struct Face: Hashable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            (self.x, self.y, self.width, self.height) = (x, y, width, height)
        }

        var area: Double { max(width, 0) * max(height, 0) }
        var midX: Double { x + width / 2 }
        var midY: Double { y + height / 2 }
    }

    /// The middle of the part that is shown, as far as the photo reaches.
    public let x: Double
    public let y: Double
    /// The part itself.
    public let left: Double
    public let top: Double
    public let width: Double
    public let height: Double

    /// `aspect`: the photo's width for its height, `shape`: the stage's. `usual`: where a cover's middle lies without anybody in it
    /// (`CoverLoader.focus`). `air`: so much of the photo stays out of sight at each side, for the photo to answer a tilt (A220).
    public init(aspect: Double, shape: Double, usual: (x: Double, y: Double), faces: [Face], air: Double = 0) {
        let aspect = aspect.isFinite && aspect > 0 ? aspect : shape, air = min(max(air, 0), 0.2)
        width = min(shape / aspect, 1) * (1 - 2 * air)
        height = min(aspect / shape, 1) * (1 - 2 * air)
        let seen = faces.filter { $0.area > 0 }
        x = shape < aspect ? Self.middle(of: seen, within: width) ?? usual.x : usual.x
        y = usual.y
        left = min(max(x - width / 2, air), 1 - air - width)
        top = min(max(y - height / 2, air), 1 - air - height)
    }

    /// The middle of all the faces where they fit in `width`; else the largest one's, with those beside it that still fit: a
    /// group too wide for the stage keeps the people in front, not the gap between two of them.
    private static func middle(of faces: [Face], within width: Double) -> Double? {
        var kept: ClosedRange<Double>?
        for face in faces.sorted(by: { ($0.area, $1.x) > ($1.area, $0.x) }) {
            let own = face.x...(face.x + face.width)
            guard let now = kept else {
                kept = own
                continue
            }
            let both = min(now.lowerBound, own.lowerBound)...max(now.upperBound, own.upperBound)
            if both.upperBound - both.lowerBound <= width { kept = both }
        }
        return kept.map { ($0.lowerBound + $0.upperBound) / 2 }
    }

    /// A face that is shown lies under the words, which begin at `words` (a share of the shown part's height): its middle is below
    /// their upper edge.
    public func hidesFace(_ faces: [Face], under words: Double) -> Bool {
        faces.contains { face in
            face.area > 0 && face.midX > left && face.midX < left + width && face.midY < top + height && face.midY > top + words * height
        }
    }
}
