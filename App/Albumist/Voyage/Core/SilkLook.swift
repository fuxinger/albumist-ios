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
    /// The one warm glint that runs along it when a place is found again: where, how wide, how strong.
    var gold: Gold?

    struct Gold: Hashable, Sendable {
        var place: SIMD2<Double>
        var reach: Double
        var strength: Double
    }
}

/// A soft shadow on whatever the thread lies on: how far beside it, how wide, how dark, and along which part of the way (shares, 0 to 1).
struct SilkShadow: Hashable, Sendable {
    var beside: SIMD2<Double>
    var spread = 1.5
    var dark = 0.45
    var part = 0.0...1.0
}

/// Where the picture lies that says what stands in front of the thread: on the screen, and which part of it (shares).
struct SilkCoverPlace: Hashable, Sendable {
    /// Left, top, width, height.
    var place: SIMD4<Double>
    var part = SIMD4<Double>(0, 0, 1, 1)
}

/// The screen a thread is drawn on: its size in points and how many pixels a point has.
struct SilkScreen: Hashable, Sendable {
    var width: Double
    var height: Double
    var scale: Double
}

extension SilkValues {
    /// Everything in pixels, as the chip draws it. `points`: how many the way has.
    init(_ light: SilkLight, on screen: SilkScreen, points: Int, solid: Double = 1, cover: SilkCoverPlace? = nil) {
        let scale = screen.scale
        self.init()
        self.screen = SIMD4(Float((screen.width * scale).rounded()), Float((screen.height * scale).rounded()), Float(scale), Float(points))
        self.light = SIMD4(Float(light.around), Float(light.lamp), Float(max(1, light.reach * scale)), Float(light.glint))
        lamp = SIMD4(Float(light.place.x * scale), Float(light.place.y * scale), Float(solid), cover == nil ? 0 : 1)
        if let glint = light.gold {
            gold = SIMD4(Float(glint.place.x * scale), Float(glint.place.y * scale), Float(max(1, glint.reach * scale)), Float(glint.strength))
        }
        if let cover {
            coverPlace = SIMD4<Float>(cover.place * scale)
            coverPart = SIMD4<Float>(cover.part)
        }
    }

    /// The same picture for one of its shadows.
    func casting(_ shade: SilkShadow, points: Int) -> SilkValues {
        var made = self
        let last = Double(max(0, points - 1))
        made.shadow = SIMD4(Float(shade.beside.x), Float(shade.beside.y), Float(shade.spread), Float(shade.dark))
        made.shadowPart = SIMD4(Float((shade.part.lowerBound * last).rounded()), Float((shade.part.upperBound * last).rounded()), 0, 0)
        return made
    }
}

extension SilkWay {
    /// The way as the chip reads it: place, width and blur; then alpha, light, what is hidden and how far its fibres have turned.
    var forTheChip: [SIMD4<Float>] {
        points.flatMap { point in
            [SIMD4(Float(point.x), Float(point.y), Float(point.width), Float(point.blur)),
             SIMD4(Float(point.alpha), Float(point.light), Float(point.hidden), Float(point.turn))]
        }
    }
}

/// How the thread kept up with the screen while it moved (A299): only counts and times, for the report. The aims were set before the first
/// measurement: no late picture, nothing drawn at rest, at most 2 ms of the graphics chip for a picture.
struct SilkPace: Hashable, Codable, Sendable {
    static let chipLimit = 2.0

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

    mutating func drewOnce() { still += 1 }

    var line: String {
        func number(_ value: Double) -> String { String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value) }
        let every = Double(max(1, pictures)), chipEvery = Double(max(1, chipPictures))
        return "silk \(pictures) pictures, late \(late), longest \(number(longest)) ms at a beat of \(number(beat)) ms, "
            + "app \(number(work / every))/\(number(mostWork)) ms, chip \(number(chip / chipEvery))/\(number(mostChip)) ms, single \(still)"
    }
}
#endif
