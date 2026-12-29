import AlbumistCore

/// What the iPhone was busy with while the last trip film played, for the diagnostics report: at the photos it came to 30 pictures a second
/// instead of 60, in the flights of a long trip to 36 (Fuchs' iPhone, builds 115 and 117, neither hot nor saving power), and the report did
/// not say what held them up. Counts and times only.
public struct FilmWorkMeasurement: Codable, Hashable, Sendable {
    /// What a frame drew. Shadows, prints and Apple's map are not drawn by the app itself and have no time of their own: they show in the
    /// difference between two of these.
    public enum Scene: String, CaseIterable, Codable, Sendable {
        /// Apple's map alone, flying; the same under the pictures of the ground, which cover it.
        case map, ground
        /// A stop: its photo fills the screen, or lies as a print or a fan over the map.
        case photo, fan
        /// The first photo of the fan swings (`FilmSwing`), drawn in full or, where the iPhone does not keep up, coarser (`FilmSwingPace`).
        case swing, coarser
    }

    public struct Share: Codable, Hashable, Sendable {
        /// Seconds, the times between two frames, and those the eye sees as a hitch (`FilmMeasurement.hitch`).
        public var played = 0.0
        public var intervals = 0
        public var hitches = 0
        /// How long the app's main thread worked, seconds, the longest between two frames in milliseconds.
        public var busy = 0.0
        public var longestBusy = 0
    }

    public var scenes: [String: Share] = [:]
    /// The swinging photo's pictures, how long the graphics chip took for them and how long the main thread waited for it, seconds; the
    /// longest of each in milliseconds.
    public var pictures = 0
    public var timed = 0
    public var chip = 0.0
    public var longestChip = 0
    public var waited = 0.0
    public var longestWait = 0
    /// How often it got coarser, whether that was of no use and taken back, and how many hundredths of its full width it has at the end.
    public var steps = 0
    public var isOfNoUse = false
    public var share = 100
    /// The photos with depth that do not swing (`photo`): their pictures, and how long the main thread waited until the screen had room for one,
    /// seconds and the longest in milliseconds. Nil in a measurement kept by a build before it.
    public var still: Waits?

    public struct Waits: Codable, Hashable, Sendable {
        public var pictures = 0
        public var waited = 0.0
        public var longest = 0
    }

    public init() {}

    public var lines: [String] {
        func milliseconds(_ sum: Double, _ count: Int) -> String {
            count > 0 ? String((sum / Double(count) * 10_000).rounded() / 10) : "-"
        }
        let shown = Scene.allCases.map { scene in
            guard let counts = scenes[scene.rawValue], counts.played > 0 else { return "\(scene.rawValue) -" }
            return "\(scene.rawValue) \(DiagnosticNumbers.whole(Double(counts.intervals) / counts.played)) a second in "
                + "\(FilmMeasurement.seconds(counts.played)) s, hitches \(counts.hitches), main thread "
                + "\(DiagnosticNumbers.whole(counts.busy / counts.played * 100)) % (longest \(counts.longestBusy) ms)"
        }
        return [
            "map film work: " + shown.joined(separator: "; "),
            "map film swing: pictures \(pictures), on the graphics chip \(milliseconds(chip, timed)) ms (longest \(longestChip)), waited for it "
                + "\(milliseconds(waited, pictures)) ms (longest \(longestWait)); coarser \(steps) times\(isOfNoUse ? ", of no use" : ""), "
                + "at the end \(share) %",
        ] + (still.map { still in
            ["map film photo: pictures \(still.pictures), waited for the screen \(milliseconds(still.waited, still.pictures)) ms (longest \(still.longest))"]
        } ?? [])
    }
}

/// Whether the swinging photo is drawn with fewer points: only where the iPhone measurably does not keep up with it, and only as long as that
/// helps. Until then, and on every iPhone that keeps up, nothing changes.
public struct FilmSwingPace: Hashable, Sendable {
    /// So many of the last frames that drew it are looked at.
    public static let counted = 24
    /// More than so many of them late: about three quarters of the screen's pace or less.
    static let mostLate = 12
    /// With fewer points the graphics chip saves time only where it needs some: this share of the time a frame has.
    static let worth = 0.25
    /// The shares of its full width and height, one after the other.
    static let shares = [1, 0.82, 0.67]
    /// Never fewer than so many of its points for one of the screen's: by eye the same on a moving photo.
    static let fewestPoints = 2.0

    /// How much of its full width and height it is drawn with.
    public private(set) var share = 1.0
    public private(set) var steps = 0
    /// Coarser did not help: something else holds the iPhone up, and it is drawn in full again until the film ends.
    public private(set) var isOfNoUse = false
    private var last: [Bool] = []
    private var chip: [Double] = []
    /// How many of the last frames were late before the first step.
    private var before: Int?

    public init() {}

    /// A picture of it took the graphics chip so long, seconds.
    public mutating func took(_ seconds: Double) {
        guard seconds > 0, seconds.isFinite else { return }
        chip = chip.suffix(Self.counted - 1) + [seconds]
    }

    /// A frame that drew it came `gap` seconds after the one before; `period`: the time the screen gives a frame; `scale`: the screen's own
    /// points for one of the app's.
    public mutating func drew(gap: Double, period: Double, scale: Double) {
        guard !isOfNoUse, period > 0, gap.isFinite else { return }
        last.append(gap > FilmMeasurement.lateFrames * period)
        guard last.count == Self.counted else { return }
        let late = last.count { $0 }
        if let before, late > before * 3 / 4 {
            (share, isOfNoUse) = (1, true)
        } else if late > Self.mostLate, median(chip) >= Self.worth * period,
                  let next = Self.shares.first(where: { $0 < share && $0 * scale >= Self.fewestPoints - 1e-9 }) {
            (share, before, steps) = (next, late, steps + 1)
        }
        (last, chip) = ([], [])
    }

    private func median(_ values: [Double]) -> Double { values.isEmpty ? 0 : values.sorted()[values.count / 2] }
}

/// Counts it all from frame to frame (`FilmWorkMeasurement`): the app tells it when its main thread wakes and rests, what a frame shows and
/// what the swinging photo took.
public struct FilmWork: Hashable, Sendable {
    public private(set) var measured = FilmWorkMeasurement()
    public private(set) var pace = FilmSwingPace()
    private var woke: Double?
    private var busy = 0.0
    private var last: Double?
    private var shown: FilmWorkMeasurement.Scene?
    private var hasSwung = false

    public init() {}

    /// The main thread begins to work, or has done all there was, at `now` seconds.
    public mutating func wakes(at now: Double) { if woke == nil { woke = now } }

    public mutating func rests(at now: Double) {
        if let woke, now > woke, (now - woke).isFinite { busy += now - woke }
        woke = nil
    }

    /// The swinging photo was drawn; the main thread waited so long for the graphics chip.
    public mutating func swung(waited: Double) {
        hasSwung = true
        measured.pictures += 1
        guard waited > 0, waited.isFinite else { return }
        measured.waited += waited
        measured.longestWait = max(measured.longestWait, Self.milliseconds(waited))
    }

    /// A photo that does not swing was drawn; the main thread waited so long until the screen had room for the picture.
    public mutating func photoDrawn(waited: Double) {
        var still = measured.still ?? .init()
        still.pictures += 1
        if waited > 0, waited.isFinite {
            still.waited += waited
            still.longest = max(still.longest, Self.milliseconds(waited))
        }
        measured.still = still
    }

    public mutating func took(chip seconds: [Double]) {
        for one in seconds where one > 0 && one.isFinite {
            pace.took(one)
            measured.timed += 1
            measured.chip += one
            measured.longestChip = max(measured.longestChip, Self.milliseconds(one))
        }
    }

    /// The frame for `screen` (the display link's time) begins, at `now`: what the one before took belongs to what that one showed.
    public mutating func frame(at screen: Double, now: Double, period: Double, scale: Double) {
        let isAwake = woke != nil
        rests(at: now)
        if isAwake { woke = now }
        defer { (last, shown, hasSwung, busy) = (screen, nil, false, 0) }
        guard let last, let before = shown, screen > last else { return }
        let gap = min(screen - last, 1), swung = hasSwung && (before == .fan || before == .photo)
        let key = swung ? (pace.share < 1 ? .coarser : .swing) : before
        var counts = measured.scenes[key.rawValue] ?? .init()
        counts.played += gap
        counts.intervals += 1
        if gap > max(FilmMeasurement.hitch, 3 * period) { counts.hitches += 1 }
        counts.busy += min(busy, gap)
        counts.longestBusy = max(counts.longestBusy, Self.milliseconds(busy))
        measured.scenes[key.rawValue] = counts
        guard swung else { return }
        pace.drew(gap: gap, period: period, scale: scale)
        (measured.steps, measured.isOfNoUse, measured.share) = (pace.steps, pace.isOfNoUse, Self.hundredths(pace.share))
    }

    /// What this frame shows; nil: nothing that is counted here.
    public mutating func shows(_ scene: FilmWorkMeasurement.Scene?) { shown = scene }

    /// The film stands: the time until the next frame does not count.
    public mutating func paused() { (last, shown, hasSwung, busy, woke) = (nil, nil, false, 0, nil) }

    private static func milliseconds(_ seconds: Double) -> Int { Int((min(max(seconds, 0), 1_000) * 1_000).rounded()) }
    private static func hundredths(_ share: Double) -> Int { Int((share * 100).rounded()) }
}
