import Foundation

/// One sound of the trip film: what plays, when, how loud and from which side.
public struct FilmSoundCue: Hashable, Sendable, Identifiable {
    public enum Source: Hashable, Sendable {
        case clip(FilmSound)
        /// The user's own recording from this stop (`FilmOwnSound`).
        case own(stop: Int)
    }

    /// The album runs before the film on a clock of its own (`TravelBookClock`), and so does its sound.
    public enum Clock: String, Hashable, Sendable { case album, film }

    /// What a sound belongs to.
    public enum Group: String, CaseIterable, Hashable, Sendable { case book, memory, land, photos, way, air, places, sheets }

    public struct Point: Hashable, Sendable {
        public var time: Double
        public var level: Double
    }

    public var id = 0
    public var source: Source
    public var group: Group
    public var clock = Clock.film
    public var start: Double
    /// A bed goes on until here on its clock, so it lasts while the film waits; nil: it sounds once.
    public var end: Double?
    /// dB, as in the draft (`FilmSound.level` is what the files have).
    public var level: Double
    public var fadeIn = 0.0
    public var fadeOut = 0.0
    /// -1 left ... 1 right.
    public var pan = 0.0
    /// A bed that swells: dB on top of `level` at times of its clock.
    public var swell: [Point] = []

    /// The loudest any sound of the film is (dB, the cover that falls shut): the app's players only turn down, so that is their full volume.
    public static let loudest = -17.0

    /// How loud it is at `time` of its clock, as a share of `loudest`; a bed is silent outside its time.
    public func gain(at time: Double) -> Double {
        guard let end else { return time >= start ? full : 0 }
        guard time >= start, time < end else { return 0 }
        let coming = fadeIn > 0 ? sin(min((time - start) / fadeIn, 1) * .pi / 2) : 1
        let going = fadeOut > 0 ? sin(min((end - time) / fadeOut, 1) * .pi / 2) : 1
        return full * coming * coming * going * going * pow(10, Self.level(swell, at: time) / 20)
    }

    private var full: Double { pow(10, (level - Self.loudest) / 20) }

    /// The level at `time` on the straight lines between `points` (in time order); 0 without any.
    static func level(_ points: [Point], at time: Double) -> Double {
        guard let first = points.first, let last = points.last else { return 0 }
        guard time > first.time else { return first.level }
        guard time < last.time, let next = points.firstIndex(where: { $0.time > time }) else { return last.level }
        let from = points[next - 1], to = points[next]
        return from.level + (to.level - from.level) * (time - from.time) / (to.time - from.time)
    }

    /// How much of a sound that comes once is heard left and right (the draft's law: in the middle a little less than whole on both sides).
    public var sides: (left: Double, right: Double) { (cos((pan + 1) * .pi / 4) * 1.2, sin((pan + 1) * .pi / 4) * 1.2) }
}

/// How the film's sounds and its music come together, as in the accepted draft: the whole at -18 LUFS, the music under the sounds.
public enum FilmSoundMix {
    /// The highest peak the film has (dB of full scale); a limiter holds it.
    public static let peak = -1.5
    /// The draft had the sounds 2 dB above the music, and both together 5.46 dB louder (measured with the files the app has).
    static let sounds = 2.0, whole = 5.46

    /// What the limiter raises everything by before it holds the peak (dB).
    public static let gain = FilmSoundCue.loudest - FilmSound.level + sounds + whole - peak
    /// The music's own volume on the way there: its file lies at -15 LUFS.
    public static let music = pow(10, (loudestMusic + whole - peak - gain) / 20)
    /// The loudest the music is (dB), its full volume.
    static let loudestMusic = -7.0
}
