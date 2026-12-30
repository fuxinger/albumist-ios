import Foundation

/// The measures of a trip's picture (A68, `BAUREGELN.md` of the draft): 405 by 540 points, three times as many pixels.
public enum TripPictureLayout {
    public static let width = 405.0, height = 540.0
    public static let scale = 3.0
    public static let margin = 24.0
    /// Where the name ends over the bottom edge when the numbers stand in a row and there is no photo.
    public static let rowTop = 104.0
    /// The small line over the name, with its gap.
    public static let kicker = 22.0

    /// The height of the numbers with the route or the outline beside them; with a photo and neither, the numbers stand in a row.
    public static func block(hasDrawing: Bool) -> Double { hasDrawing ? 192 : 104 }
    /// How far down the photo goes: a little under the block, where nothing of it is left.
    public static func photoHeight(hasDrawing: Bool) -> Double { height - block(hasDrawing: hasDrawing) + 36 }
}

/// Which part of a photo a trip's picture shows: as wide or as high as the frame, the faces over the words. In points of the picture.
public struct TripPicturePhoto: Equatable, Sendable {
    /// The photo's size on the picture and where its top left corner lies (never right of or under the frame's).
    public private(set) var width: Double, height: Double
    public private(set) var x: Double, y: Double
    /// Every face is wholly on the picture and over the words. Also true without a face.
    public private(set) var facesClear: Bool
    private let frame: Double

    /// Faces stay between these, over a picture with route and a name on one line; without a route the words stand lower.
    static let facesFrom = 55.0
    static func facesTo(frame: Double, title: Double) -> Double { frame - 36 - title - 73 }
    /// Where the eye goes first, without a face.
    static let focusAt = 150.0

    /// `aspect`: the photo's width over its height. `faces` and `focus` in the photo, 0 ... 1 from its top left corner. `frame`: how high the
    /// photo is on the picture; `title`: the height of the name's lines.
    public init(aspect: Double, faces: [FilmNormalizedRect] = [], focus: FilmNormalizedRect? = nil, frame: Double, title: Double) {
        let wide = TripPictureLayout.width, aspect = aspect.isFinite && aspect > 0 ? aspect : 1
        self.frame = frame
        // As wide as the frame, or as high where that is more.
        (width, height) = aspect >= wide / frame ? (frame * aspect, frame) : (wide, wide / aspect)
        (x, y) = (0, 0)
        facesClear = true
        let from = Self.facesFrom, to = Self.facesTo(frame: frame, title: title)
        // Boxes a little larger than the face: hair and chin.
        let boxes = faces.map { $0.expandedForFace() }
        guard !boxes.isEmpty else {
            let middle = focus.map { ($0.midX, $0.midY) } ?? (0.5, 0.5)
            place(x: wide / 2 - middle.0 * width, y: focus == nil ? (frame - height) / 2 : Self.focusAt - middle.1 * height)
            return
        }
        // All of them if they fit, else the largest ones that do.
        var kept = boxes.sorted { $0.area > $1.area }
        while kept.count > 1, !fits(kept, from: from, to: to) { kept.removeLast() }
        let left = (kept.map(\.x).min() ?? 0) * width, right = (kept.map(\.maxX).max() ?? 1) * width
        let top = (kept.map(\.y).min() ?? 0) * height, bottom = (kept.map(\.maxY).max() ?? 1) * height
        // A face high up under the top of the picture only where the photo has no more over it.
        place(x: wide / 2 - (left + right) / 2, y: min(to - bottom, max(from - top, (from + to) / 2 - (top + bottom) / 2)))
        facesClear = boxes.allSatisfy { box in
            box.x * width + x >= -0.5 && box.maxX * width + x <= wide + 0.5 && box.y * height + y >= -0.5 && box.maxY * height + y <= to + 0.5
        }
    }

    private func fits(_ boxes: [FilmNormalizedRect], from: Double, to: Double) -> Bool {
        let wide = (boxes.map(\.maxX).max() ?? 1) - (boxes.map(\.x).min() ?? 0), high = (boxes.map(\.maxY).max() ?? 1) - (boxes.map(\.y).min() ?? 0)
        return wide * width <= TripPictureLayout.width && high * height <= to - from
    }

    /// The corner there, or as near as the photo still fills the frame.
    private mutating func place(x: Double, y: Double) {
        self.x = min(0, max(TripPictureLayout.width - width, x))
        self.y = min(0, max(frame - height, y))
    }

    /// Moved with the finger, in points of the picture.
    public func moved(x dx: Double, y dy: Double) -> TripPicturePhoto {
        var moved = self
        moved.place(x: x + dx, y: y + dy)
        return moved
    }

    /// Whether there is anything to move.
    public var canMoveSideways: Bool { width > TripPictureLayout.width + 0.5 }
    public var canMoveUpAndDown: Bool { height > frame + 0.5 }
}
