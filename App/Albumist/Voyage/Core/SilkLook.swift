#if ALBUMIST_OWNER
import Foundation

/// How the light falls on a thread: some everywhere, and a lamp that can stand somewhere or wander along it.
struct SilkLight: Hashable, Sendable {
    var around = 1.0
    var lamp = 0.0
    var place = SIMD2<Double>(0, 0)
    var reach = 100.0
    /// A glint over the whole thread.
    var glint = 0.0
    /// So much of its hard gleam is gone: fine threads over dark ground are of one red, whichever way they run.
    var matt = 0.0
    /// The one warm glint that runs along it when a place is found again: where, how wide, how strong.
    var gold: Gold?
    /// The iPhone is tilted: how far the light stands beside its usual place, −1 to 1 to the right and to the foot. So its sheen wanders.
    var aside = SIMD2<Double>(0, 0)

    struct Gold: Hashable, Sendable {
        var place: SIMD2<Double>
        var reach: Double
        var strength: Double
    }
}

/// A soft shadow on whatever the thread lies on: how far beside it where it is as wide as `SilkPoint.near`, how wide, how dark, and along which part of
/// the way (shares, 0 to 1). Every point says itself whether anything is under it, and how high it hangs there (`SilkPoint.casts`, `lifted`).
struct SilkShadow: Hashable, Sendable {
    var beside: SIMD2<Double>
    var spread = 1.5
    var dark = 0.45
    var part = 0.0...1.0
}

/// The screen a thread is drawn on: its size in points and how many pixels a point has.
struct SilkScreen: Hashable, Sendable {
    var width: Double
    var height: Double
    var scale: Double
    /// It shows the wide colours (Display P3), as the photos on it have them.
    var isWide = false
}

extension SilkValues {
    /// Everything in pixels, as the chip draws it. `points`: how many the way has. `solid`: how solid the whole thread is, made of many fibres.
    init(_ light: SilkLight, on screen: SilkScreen, points: Int, solid: Double = 1, cover: VoyagePicture.Cover? = nil) {
        let scale = screen.scale
        self.init()
        self.screen = SIMD4(Float((screen.width * scale).rounded()), Float((screen.height * scale).rounded()), Float(scale), Float(points))
        self.light = SIMD4(Float(light.around), Float(light.lamp), Float(max(1, light.reach * scale)), Float(light.glint))
        lamp = SIMD4(Float(light.place.x * scale), Float(light.place.y * scale), Float(SilkRun.veil(solid)), cover == nil ? 0 : 1)
        if light.aside != .zero { from = Self.from(light.aside) }
        if let glint = light.gold {
            gold = SIMD4(Float(glint.place.x * scale), Float(glint.place.y * scale), Float(max(1, glint.reach * scale)), Float(glint.strength))
        }
        if let cover {
            coverPlace = SIMD4<Float>(cover.place * scale)
            coverPart = SIMD4<Float>(cover.part)
            shadowPart.z = cover.other == nil ? 0 : Float(cover.blend)
        }
        (table.z, table.w) = (screen.isWide ? 1 : 0, Float(light.matt))
    }

    /// Where the light comes from, one long.
    private static func from(_ aside: SIMD2<Double>) -> SIMD4<Float> {
        let way = SIMD3(-0.62 + 0.42 * aside.x, -0.52 + 0.36 * aside.y, 0.58), one = way / (way * way).sum().squareRoot()
        return SIMD4(Float(one.x), Float(one.y), Float(one.z), 0)
    }

    /// The same picture for the gleam around it. `part`: the points that are drawn. `isAlone`: nothing lies under the silk's own sheet, so the light
    /// covers what is there instead of adding to it.
    func gleaming(of part: ClosedRange<Int>, isAlone: Bool) -> SilkValues {
        var made = self
        (made.shadowPart.x, made.shadowPart.y, made.glow.w) = (Float(part.lowerBound), Float(part.upperBound), isAlone ? 1 : 0)
        return made
    }

    /// The same picture for its shadow. `part`: the points that are drawn, `solid`: how solid the thread is that throws it.
    func casting(_ shade: SilkShadow, of part: ClosedRange<Int>, solid: Double = 1) -> SilkValues {
        var made = self
        func at(_ share: Double) -> Float { Float((Double(part.lowerBound) + share * Double(part.upperBound - part.lowerBound)).rounded()) }
        made.shadow = SIMD4(Float(shade.beside.x), Float(shade.beside.y), Float(shade.spread), Float(shade.dark * solid))
        (made.shadowPart.x, made.shadowPart.y) = (at(shade.part.lowerBound), at(shade.part.upperBound))
        return made
    }
}

extension SilkPoint {
    /// So wide is silk close by; its shadow falls as far beside it as `SilkShadow.beside` says.
    static let near = 5.0

    /// Its shadow: how far beside it, in measures of `SilkShadow.beside`, how much wider than itself, in points, and how much of it there is.
    struct Under: Hashable, Sendable {
        var beside: Double
        var soft: Double
        var much: Double
    }

    /// What is fine is far away, and so is its shadow from it; what hangs high throws a wide and faint one far beside it.
    var under: Under {
        let size = min(max(width / Self.near, 0.22), 1.6)
        return Under(beside: size * (1 + lifted), soft: 0.8 * size * lifted, much: casts / (1 + 0.28 * lifted))
    }
}

extension SilkWay {
    /// The way as the chip reads it: place, width and blur; then alpha, light, what is hidden and how far its fibres have turned; then its shadow, and
    /// how much light comes from it.
    func forTheChip(_ glow: SilkGlow = SilkGlow(much: 0)) -> [SIMD4<Float>] {
        var made: [SIMD4<Float>] = []
        made.reserveCapacity(points.count * 3)
        for (point, shine) in zip(points, shining(glow)) {
            let under = point.under
            made.append(SIMD4(Float(point.x), Float(point.y), Float(point.width), Float(point.blur)))
            made.append(SIMD4(Float(point.alpha), Float(point.light), Float(point.hidden), Float(point.turn)))
            made.append(SIMD4(Float(under.beside), Float(under.soft), Float(under.much), Float(shine)))
        }
        return made
    }

    /// A stretch of it that is drawn at once, with as many fibres as its thickest place needs.
    struct Piece: Hashable, Sendable {
        /// From one of its points to another one.
        var from: Int
        var until: Int
        /// Which of the yarn's bundles it is made of (`SilkYarn.Bundle.all`).
        var bundle: Int
    }

    /// What is drawn of it between two of its points; not what is beside the screen, nor what is not there yet. A later stretch lies over an earlier
    /// one where the thread crosses itself.
    func pieces(of part: ClosedRange<Int>, on screen: SilkScreen, each: Int = 20) -> [Piece] {
        let first = max(part.lowerBound, 0), last = min(part.upperBound, points.count - 1)
        guard first < last else { return [] }
        return stride(from: first, to: last, by: each).compactMap { from in
            let until = min(from + each, last)
            var most = 0.0, low = SIMD2(Double.infinity, .infinity), high = SIMD2(-Double.infinity, -.infinity), isThere = false
            for point in points[from...until] {
                // So far its loose fibres stand off.
                let reach = 1.4 * point.width + 2 * point.blur + 3, spot = SIMD2(point.x, point.y)
                (low, high) = (pointwiseMin(low, spot - reach), pointwiseMax(high, spot + reach))
                most = max(most, SilkYarn.fibres(width: point.width, blur: point.blur))
                isThere = isThere || point.alpha > 0.002
            }
            guard isThere, high.x > 0, high.y > 0, low.x < screen.width, low.y < screen.height else { return nil }
            return Piece(from: from, until: until, bundle: SilkYarn.Bundle.holding(most))
        }
    }
}

/// The time a movement has taken, as the person saw it. While the iPhone had other things to do and showed nothing new (the first keyboard after a start
/// takes a moment), the movement stood still: it goes on from there, and nobody misses how the thread tightens.
struct SilkClock: Hashable, Sendable {
    /// Between two pictures never more than this goes by, in seconds.
    static let most = 0.1

    private(set) var seconds = 0.0
    private var last: Double?

    /// The next picture is seen at `time`.
    mutating func goes(to time: Double) {
        if let last { seconds += min(max(time - last, 0), Self.most) }
        last = time
    }
}

/// How the thread kept up with the screen while it moved (A299): only counts and times, for the report. The aims were set before the first
/// measurement: no late picture, nothing drawn at rest, at most 2 ms of the graphics chip for a picture.
struct SilkPace: Hashable, Codable, Sendable {
    private(set) var pictures = 0
    /// Pictures that came at least half a beat of the screen too late.
    private(set) var late = 0
    /// The longest wait between two pictures, the beat of the screen, both in milliseconds.
    private(set) var longest = 0.0
    private(set) var beat = 0.0
    /// The app's own work and the chip's for a picture: the sum and the most, in milliseconds.
    private(set) var work = 0.0
    private(set) var mostWork = 0.0
    private(set) var chip = 0.0
    private(set) var mostChip = 0.0
    private(set) var chipPictures = 0
    /// Single pictures, drawn when the thread was shown or its page laid out: at rest there are no more.
    private(set) var still = 0
    /// Those that were drawn because the hand that holds the iPhone moved.
    private(set) var tilted = 0
    private var last: Double?

    /// The screen asks for a picture at `time` and shows a new one every `beat` seconds.
    mutating func beats(at time: Double, every beat: Double) {
        pictures += 1
        self.beat = beat * 1_000
        if let last {
            let gap = time - last
            longest = max(longest, gap * 1_000)
            if beat > 0, gap > beat * 1.5 { late += 1 }
        }
        last = time
    }

    /// The thread came to rest: the time until it moves again is no wait.
    mutating func rests() { last = nil }

    mutating func worked(_ seconds: Double) {
        work += seconds * 1_000
        mostWork = max(mostWork, seconds * 1_000)
    }

    mutating func drew(_ seconds: Double) {
        guard seconds >= 0, seconds.isFinite else { return }
        chipPictures += 1
        chip += seconds * 1_000
        mostChip = max(mostChip, seconds * 1_000)
    }

    mutating func drewOnce(tilted isTilted: Bool = false) { if isTilted { tilted += 1 } else { still += 1 } }

    var line: String {
        func number(_ value: Double) -> String { String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value) }
        let every = Double(max(1, pictures)), chipEvery = Double(max(1, chipPictures))
        return "silk \(pictures) pictures, late \(late), longest \(number(longest)) ms at a beat of \(number(beat)) ms, "
            + "app \(number(work / every))/\(number(mostWork)) ms, chip \(number(chip / chipEvery))/\(number(mostChip)) ms, single \(still), tilted \(tilted)"
    }
}
#endif
