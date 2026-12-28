import Foundation

/// How the film swings a photo a little, as if one stood there and took a step aside (Fuchs 22.12.2026: „Das Foto evtl ein bisschen
/// schwenken, so das es aussieht als wäre man dort?“, and to the strength of three sample photos: „Ja finde ich gut“). The camera goes to and
/// fro before the photo's depth (`FilmSwingLayers`) and keeps looking at the same thing in it.
///
/// Lengths are in distances of the nearest thing in the photo; the farthest lies `farthest` of them away.
public struct FilmSwing: Hashable, Sendable {
    /// The layers' size in points.
    public let width: Int
    public let height: Int
    let farthest: Double
    /// So far to each side, and down and up with it.
    let aside: Double
    let up: Double
    /// So much nearer while it goes to the right.
    static let ahead = 0.05
    /// How near the thing is it keeps looking at, 0 (farthest) to 1.
    let focus: Double
    /// So much larger the photo lies in its card: what comes in at the sides has to be there.
    public let zoom: Double
    /// Where one thing stands before another the photo has nothing between the two; not in a whole photo, whose depth never jumps
    /// (`FilmSwingLayers.init(whole:depth:point:)`).
    var tears = true
    /// From one side to the other in so many seconds.
    public static let seconds = 2.75
    /// How far away the photo's longer side was taken from, in that side's lengths: about an iPhone's main camera.
    static let lens = 1.15

    /// nil where the photo is not swung, but stays as it is (`FilmSwing.carries`). `depth`: as the model gives it, not stretched.
    public init?(_ layers: FilmSwingLayers, depth: [Float], people: Int = 0) {
        guard Self.carries(layers.quality, depth: depth, people: people) else { return nil }
        self.init(width: layers.width, height: layers.height, depth: FilmDepthWindows.stretched(depth))
    }

    /// The strength Fuchs has seen: upright photos a little more, they stand larger on the screen.
    init(width: Int, height: Int, depth: [Float]) {
        self.width = width
        self.height = height
        let upright = height > width
        (aside, up, farthest, zoom) = upright ? (0.10, 0.012, 5, 1.17) : (0.085, 0.012, 6, 1.15)
        focus = min(max((Self.share(0.1, of: depth) + Self.share(0.9, of: depth)) / 2, 0.25), 0.42)
    }

    /// Whether a photo can be swung without looking wrong (Fuchs: „Natürlich nur Bilder bei denen es passt“): not where fine things
    /// (a grille, twigs, wires) or many edges lie one behind the other, not where all is about equally far away (a page, a wall), and
    /// not with several people, whose faces would show every fault. Held against the 22 free photos of the film's proof: a balcony's
    /// grille before a house, a steep street full of wires and a harbour full of rigging stay calm.
    ///
    /// `depth`: as the model gives it, its largest value 1.
    static func carries(_ quality: FilmSwingLayers.Quality, depth: [Float], people: Int) -> Bool {
        quality.edges <= 0.06 && quality.hidden <= 0.25 && quality.busy <= 0.0072 && share(0.05, of: depth) <= 0.15 * share(0.95, of: depth) && people <= 2
    }

    /// The value below which `share` of a photo's points lie; every seventh is enough for that.
    static func share(_ share: Double, of depth: [Float]) -> Double {
        let some = stride(from: 0, to: depth.count, by: 7).map { depth[$0] }.sorted()
        return some.isEmpty ? 0 : Double(some[Int((Double(some.count - 1) * share).rounded())])
    }

    /// Where the camera is: aside, up and ahead.
    public struct Pose: Hashable, Sendable {
        public var x: Double
        public var y: Double
        public var z: Double

        /// How much it is off the photo's own place.
        public var way: Double { (x * x + y * y).squareRoot() }
    }

    /// `time`: seconds since the photo came. `strength`: how much of the swing there is, 0 is the photo as it was taken.
    public func pose(_ time: Double, strength: Double = 1) -> Pose {
        pose(side: -cos(.pi * max(time, 0) / Self.seconds), strength: strength)
    }

    /// The camera stands at `side` of its way, -1 (as far left as it goes) to 1.
    public func pose(side: Double, strength: Double) -> Pose {
        let much = min(max(strength, 0), 1)
        return Pose(x: aside * side * much, y: up * side * much, z: Self.ahead * (1 + side) / 2 * much)
    }

    /// How far what is `near` (0 to 1) goes aside each way in the photo, in shares of its width.
    public func goes(_ near: Double) -> Double { abs(goes(near, at: Pose(x: aside, y: 0, z: 0))) }

    /// ... and how far to the right, with the camera at `pose`.
    public func goes(_ near: Double, at pose: Pose) -> Double {
        moves(near, at: pose).x
    }

    /// Where the whole photo lies in a card of this size, from its upper left corner, for the card to show `window` of it (shares of
    /// the photo's width and height) around `focus`: a little larger where the swing would else bring its border into the card.
    public func lies(in card: (width: Double, height: Double), window: PhotoPair.Rect, focus: (x: Double, y: Double), strength: Double) -> PhotoPair.Rect {
        let aspect = Double(width) / Double(height), much = min(max(strength, 0), 1), side = Self.spare(zoom) * much, edge = Self.edge * much
        let wide = max(card.width / max(window.width, 1e-6), card.height * aspect / max(window.height, 1e-6),
                       card.width / (1 - 2 * side), card.height * aspect / (1 - 2 * edge)), high = wide / aspect
        func from(_ whole: Double, _ part: Double, _ place: Double, _ spare: Double, _ within: (Double, Double)) -> Double {
            // The card's part of the photo, as near to its focus as the window and the swing leave it.
            let share = part / whole, low = min(max(within.0, spare), 1 - spare - share), high = max(min(within.0 + within.1 - share, 1 - spare - share), low)
            return -min(max(place - share / 2, low), high) * whole
        }
        return PhotoPair.Rect(x: from(wide, card.width, focus.x, side, (window.x, window.width)),
                              y: from(high, card.height, focus.y, edge, (window.y, window.height)), width: wide, height: high)
    }

    /// So much of a photo stays outside its card at each side, and at the upper and the lower edge, while it swings.
    static func spare(_ zoom: Double) -> Double { (1 - 1 / max(zoom, 1)) / 2 }
    static let edge = 0.012

    /// What the shader needs to know for one picture (`FilmSwingMetal`): from a point of the drawn part, in shares of its width and
    /// height, the line on the photo that all depths lie on which could show there.
    public struct Lines: Hashable, Sendable {
        /// Rows of the matrix from the drawn point to the direction it is seen in; the fourth value of each: the camera's place.
        public var x: SIMD4<Float>
        public var y: SIMD4<Float>
        public var z: SIMD4<Float>
        /// The lens in shares of the photo's width and height, the farthest thing's nearness and how much more the nearest one has.
        public var lens: SIMD4<Float>
        /// The step between two things (2: there is none), how many steps the search takes; the size of a point of the layers.
        public var search: SIMD4<Float>
    }

    /// `photo`: where the whole photo lies, seen from the upper left corner of the drawn part, `size` in the same measure.
    public func lines(_ pose: Pose, photo: PhotoPair.Rect, size: (width: Double, height: Double)) -> Lines {
        let far = 1 / (focus * (1 - 1 / farthest) + 1 / farthest) - pose.z, yaw = atan2(-pose.x, far), pitch = atan2(-pose.y, far)
        let focal = Self.lens * Double(max(width, height)), scale = photo.width * focal / Double(width)
        // The view's own axes, turned back: first up and down, then to the side.
        let (cy, sy, cp, sp) = (cos(yaw), sin(yaw), cos(pitch), sin(pitch))
        func row(_ a: Double, _ b: Double, _ c: Double, _ place: Double) -> SIMD4<Float> {
            // From shares of the drawn part to the lens' own measure.
            SIMD4(Float(a * size.width / scale), Float(b * size.height / scale),
                  Float(c - a * (photo.midX / scale) - b * (photo.midY / scale)), Float(place))
        }
        let steps = min(max((focal * (1 - 1 / farthest) * pose.way + focal * 0.5 * pose.z) / 1.5, 6).rounded(.up), 64)
        return Lines(x: row(cy, -sy * sp, sy * cp, pose.x), y: row(0, cp, sp, pose.y), z: row(-sy, -cy * sp, cy * cp, pose.z),
                     lens: SIMD4(Float(focal / Double(width)), Float(focal / Double(height)), Float(1 / farthest), Float(1 - 1 / farthest)),
                     search: SIMD4(tears ? FilmSwingLayers.jump : 2, Float(steps), 1 / Float(width), 1 / Float(height)))
    }
}

extension FilmSwing.Lines {
    /// The shader's first step, here to test it: where on the photo (in shares) a point of the drawn part lies if that is `near`.
    func place(_ u: Double, _ v: Double, near: Double) -> (x: Double, y: Double) {
        let at = SIMD4<Float>(Float(u), Float(v), 1, 0)
        let dx = Double((x * at).sum()), dy = Double((y * at).sum()), dz = Double((z * at).sum()), gx = dx / dz, gy = dy / dz
        let nearness = Double(lens.z) + Double(lens.w) * near
        return (0.5 + Double(lens.x) * (gx + (Double(x.w) - gx * Double(z.w)) * nearness),
                0.5 + Double(lens.y) * (gy + (Double(y.w) - gy * Double(z.w)) * nearness))
    }
}
