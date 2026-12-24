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

    /// Sounds that belong together share a ceiling, so that a chance pile of them never booms.
    public enum Group: String, CaseIterable, Hashable, Sendable {
        case book, memory, land, photos, way, air, places, sheets

        /// The highest peak of all its sounds together (dB of full scale), as in the draft.
        public var ceiling: Double {
            switch self {
            case .book: -7
            case .memory: -13
            case .land, .air, .places: -10
            case .photos, .way: -12
            case .sheets: -9
            }
        }
    }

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

    /// How loud a bed is at `time` of its clock, as a factor for its file; 0 outside its time.
    public func gain(at time: Double) -> Double {
        guard let end else { return time >= start ? full : 0 }
        guard time >= start, time < end else { return 0 }
        let coming = fadeIn > 0 ? sin(min((time - start) / fadeIn, 1) * .pi / 2) : 1
        let going = fadeOut > 0 ? sin(min((end - time) / fadeOut, 1) * .pi / 2) : 1
        return full * coming * coming * going * going * pow(10, Self.level(swell, at: time) / 20)
    }

    private var full: Double { pow(10, (level - FilmSound.level) / 20) }

    /// The level at `time` on the straight lines between `points` (in time order); 0 without any.
    static func level(_ points: [Point], at time: Double) -> Double {
        guard let first = points.first, let last = points.last else { return 0 }
        guard time > first.time else { return first.level }
        guard time < last.time, let next = points.firstIndex(where: { $0.time > time }) else { return last.level }
        let from = points[next - 1], to = points[next]
        return from.level + (to.level - from.level) * (time - from.time) / (to.time - from.time)
    }
}
