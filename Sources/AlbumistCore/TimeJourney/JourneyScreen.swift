import Foundation

/// Where everything of the journey stands on a screen (A195), in points from its upper left corner: from the draft, which was drawn
/// for the iPhone 18 Pro (402 × 874) and the iPhone SE (375 × 667).
public struct JourneyLayout: Hashable, Sendable {
    public var width: Double
    public var height: Double
    /// The safe area above and below.
    public var top: Double
    public var bottom: Double
    /// The height of the last line with its button: it grows with the type size, and everything above it moves up.
    public var foot: Double
    /// One of the accessibility type sizes: the button takes the whole width.
    public var isLargest: Bool

    public init(width: Double, height: Double, top: Double, bottom: Double, foot: Double = 44, isLargest: Bool = false) {
        self.width = width
        self.height = height
        self.top = top
        self.bottom = bottom
        self.foot = max(44, foot)
        self.isLargest = isLargest
    }

    public var isSmall: Bool { height < 700 }

    // MARK: Photos

    /// The one in front, upright 3:4.
    public var frontWidth: Double { min(width * 0.756, height * 0.354) }
    public var frontHeight: Double { frontWidth * 4 / 3 }
    /// The middle of the photos.
    public var middleY: Double { top + 46 + frontHeight / 2 }
    public static let corner: Double = 22

    /// The frame of a photo: the one in front, wide when the photo is; those passing by are always upright.
    public func frame(_ number: Int, isWide: Bool) -> (width: Double, height: Double) {
        if number > 0 { return (frontWidth * 0.553, frontWidth * 0.553 * 4 / 3) }
        guard isWide else { return (frontWidth, frontHeight) }
        let wide = min(width - 36, frontHeight * 1.5)
        return (wide, wide * 2 / 3)
    }

    // MARK: Words and line, from the lower edge up

    /// The foot stands so far above the lower edge.
    public var footBottom: Double { isLargest ? max(16, bottom) : max(12, bottom + 4) }
    /// The line of lights.
    public var lineY: Double { height - footBottom - foot - (isLargest ? 84 : 68) }
    /// The lower edge of the place's name; the year stands on it.
    public var wordsBottom: Double { lineY - 54 }
    public var digitSize: Double { isSmall ? 74 : 88 }
    public var digitHeight: Double { isSmall ? 72 : 84 }
    public static let inset: Double = 24
    /// The upper edge of the year with two lines of places under it, at the accessibility sizes.
    public var wordsTop: Double { wordsBottom - digitHeight - 104 }

    /// The dark that rises from below, over the whole height as (opacity, where): the words stand on it and not on a photo. At the
    /// accessibility sizes the words stand higher, over the photo, and the dark begins above them.
    public var fog: [(opacity: Double, at: Double)] {
        let (start, words, full) = isLargest ? ((wordsTop - 80) / height, wordsTop / height, (wordsTop / height + 1) / 2) : (0.51, 0.677, 0.833)
        return [(0, max(0, start)), (0.72, max(0, words)), (0.96, full), (0.96, 1)]
    }

    // MARK: Reading

    /// The middle of the ring of lights around the number, and what stays free in it. At the accessibility sizes the words need all the room
    /// between the clock and the foot (`readingHeight`).
    public var ringY: Double { isLargest ? top + 8 + readingHeight / 2 : height * (isSmall ? 0.348 : 0.394) }
    public var ringFree: Double { isSmall ? 128 : 146 }
    public var readingHeight: Double { height - footBottom - foot - 16 - (top + 8) }

    public var room: JourneyLights.Room {
        JourneyLights.Room(width: width, height: height, centreX: width / 2, centreY: ringY, free: ringFree, line: lineY, inset: Self.inset)
    }
}

/// The large year as a counter: four digits that roll from one year to the next, also over the years without a trip.
public struct JourneyDigits: Hashable, Sendable {
    /// One digit, the one after it, and how far it has rolled there (0…1).
    public struct Digit: Hashable, Sendable {
        public var shown: Int
        public var next: Int
        public var rolled: Double
    }

    public let digits: [Digit]

    /// `year` with a fraction on the way to the next one; `still`: it changes at once.
    public init(year: Double, still: Bool = false) {
        let whole = year.rounded(.down)
        let value = still ? year.rounded() : whole + JourneyFlight.step(0.25, 0.75, year - whole)
        digits = [1_000.0, 100, 10, 1].map { unit in
            let digit = Int(value / unit) % 10, part = value.truncatingRemainder(dividingBy: unit) / unit
            // A higher digit rolls only while the ones below it go from 9 to 0.
            let rolled = max(0, (part - (1 - 1 / unit)) * unit)
            return Digit(shown: digit, next: (digit + 1) % 10, rolled: rolled)
        }
    }
}

/// While the library is read: how long it still takes, said in words that never go up again.
public struct JourneyReading: Hashable, Sendable {
    public enum Left: Hashable, Sendable, Comparable {
        case soon
        case minutes(Int)
    }

    /// Reading a photo's time and place, finding the trips over it, and the first photos to show: usual seconds on an iPhone.
    static let perPhoto = 0.003
    static let perPhotoAfter = 0.001
    static let after = 9.0

    public private(set) var said: Left?

    public init() {}

    /// `read` of `total` photos after `seconds`. The iPhone's own pace counts as soon as there is one.
    public mutating func report(read: Int, of total: Int, seconds: Double) {
        guard total > 0 else { return }
        let pace = read >= 500 && seconds >= 3 ? seconds / Double(read) : Self.perPhoto
        let left = Double(max(0, total - read)) * pace + Double(total) * Self.perPhotoAfter + Self.after
        let now: Left = left < 40 ? .soon : .minutes(max(1, Int((left / 60).rounded())))
        said = min(said ?? now, now)
    }
}

/// When „Deine Zeitreise“ comes by itself: once, with the first analysis („Spielt genau einmal; ‚Noch einmal ansehen‘ in den
/// Einstellungen“).
public enum JourneyOccasion: String, Hashable, Sendable {
    /// It has not been shown on this iPhone.
    case owed
    /// Its flight began.
    case shown
    /// The first analysis had none (too few years), it was left before the flight, or the first analysis was over before this version.
    case spent

    public init(kept: String?, analysedBefore: Bool) {
        self = kept.flatMap(Self.init(rawValue:)) ?? (analysedBefore ? .spent : .owed)
    }

    /// Whether a run that starts now shows it. `subjects`: Albumist looks for what a photo shows (`AnalysisPipeline.wantsLabels`);
    /// without that no photo can be chosen.
    public func comes(firstAnalysis: Bool, wholeLibrary: Bool, subjects: Bool, onScreen: Bool) -> Bool {
        self == .owed && firstAnalysis && wholeLibrary && subjects && onScreen
    }
}
