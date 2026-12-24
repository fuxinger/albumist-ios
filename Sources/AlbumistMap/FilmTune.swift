import Foundation

/// The film's music: one real recording by a band, cut only where its bars begin, so that it fits a film of any length and still lands its great
/// entrance on the picture it belongs to. Josh Woodward, „History Repeats (Instrumental)“, CC BY 4.0: its author has to be named.
///
/// Bars count from that entrance: -18 ... -9 play quietly, -8 ... -1 hold their breath (almost only the note that leads into the entrance),
/// 0 ... 17 are the full band, 23 ... 26 end the piece with its last chord at 27.
public enum FilmTune {
    public static let title = "History Repeats (Instrumental)"
    public static let author = "Josh Woodward"
    public static let address = "https://www.joshwoodward.com"
    public static let licence = FilmSound.Licence.attribution4
    public static let file = "film-music"
    /// The file holds the recording from here on (its seconds).
    public static let offset = 100.0

    static let first = -18, breath = -8, entrance = 0, full = 18, ending = 23, chord = 27
    static let beats = 4

    /// Where each bar begins in the recording (seconds), measured by its strokes: the band plays without a click, bars last 1.46 to 1.51 s.
    private static let starts: [Double] = [
        100.828, 102.310, 103.787, 105.264, 106.743, 108.220, 109.702, 111.183, 112.646, 114.125,
        115.606, 117.086, 118.565, 120.042, 121.549, 123.014, 124.494, 125.989,
        127.452, 128.931, 130.410, 131.906, 133.391, 134.898, 136.353, 137.854, 139.336, 140.801, 142.256, 143.759, 145.210, 146.690, 148.145, 149.640,
        151.143, 152.622, 154.104, 155.577, 157.050, 158.524, 159.997, 161.470, 162.949, 164.428, 165.907, 167.386
    ]
    static let bar = 1.4795
    static var beat: Double { bar / Double(beats) }
    /// The recording is silent from here on.
    static let end = 177.0

    /// The place in the recording `beat` beats into `bar`.
    static func time(_ bar: Int, beat: Int = 0) -> Double {
        let index = min(max(bar - first, 0), starts.count - 1)
        guard beat > 0, index + 1 < starts.count else { return starts[index] }
        return starts[index] + (starts[index + 1] - starts[index]) * Double(beat) / Double(beats)
    }

    /// The bar that plays at `time`.
    static func bar(at time: Double) -> Int { (starts.lastIndex { $0 <= time + 1e-6 } ?? 0) + first }

    // MARK: Which bar may follow which

    /// A bar that plays next: from its `beat` on, where one beat more or less brings the entrance onto the picture.
    struct Step: Hashable, Sendable {
        var bar: Int
        var beat = 0
        /// How much a listener would mind (0: the piece simply goes on).
        var cost = 0.0
    }

    /// Before the bar at `bar` would begin: what may play instead, and that bar itself. The seams were chosen by the chords (measured, every
    /// one leads to the next as elsewhere in the piece) and the first two are those of the accepted draft.
    static func steps(before bar: Int, to goal: Goal) -> [Step] {
        let goesOn = bar != entrance && bar != full && bar < chord ? [Step(bar: bar)] : []
        let steps = goesOn + (bar > first && bar <= entrance ? quiet(before: bar) : seams(before: bar))
        guard goal == .chord, bar <= full, bar > first else { return steps }
        // Best out of a bar that leads home.
        return steps + onAnyBeat(of: ending, cost: [4, 8, 12, 16].contains(bar) ? 1 : bar > 0 ? 2.5 : 3)
    }

    /// One beat more or less brings the entrance onto the picture.
    private static func onAnyBeat(of bar: Int, cost: Double) -> [Step] {
        (0..<beats).map { Step(bar: bar, beat: $0, cost: cost + ($0 > 0 ? 0.35 : 0)) }
    }

    /// The quiet part and the breath before the entrance.
    private static func quiet(before bar: Int) -> [Step] {
        guard bar > breath else {
            let into = (breath..<entrance).filter { $0 != bar }.flatMap { onAnyBeat(of: $0, cost: 0.5 + ([-6, -4, -3].contains($0) ? 0.2 : 0)) }
            return into + (bar == breath ? [Step(bar: -12, cost: 1)] : bar == -10 ? [Step(bar: -12, cost: 1.5)] : [])
        }
        let on = (bar..<entrance).dropFirst().flatMap { onAnyBeat(of: $0, cost: 2) }
        // The breath may last while the map loads, but it is not taken twice without need.
        return on + (bar == entrance || bar == -4 ? [Step(bar: breath, cost: 6)] : [])
    }

    /// The full band: round and round, or back into the quiet part.
    private static func seams(before bar: Int) -> [Step] {
        switch bar {
        case full: [Step(bar: 2, cost: 1)]
        case 10: [Step(bar: 2, cost: 2)]
        case 5, 9, 13, 17:
            [Step(bar: -15, cost: bar == 17 ? 1 : 1.5), Step(bar: -13, cost: 2)] + [breath, -7, -5, -1].flatMap { onAnyBeat(of: $0, cost: 3) }
        default: []
        }
    }

    /// What the music heads for.
    public enum Goal: String, Hashable, Sendable {
        /// The full band comes in.
        case entrance
        /// The piece's last chord.
        case chord

        var bar: Int { self == .entrance ? FilmTune.entrance : FilmTune.chord }
    }
}

/// The cheapest way through the bars to a goal, for every bar and every number of beats left (worked out once).
struct FilmTuneWay: Sendable {
    static let entrance = FilmTuneWay(.entrance), chord = FilmTuneWay(.chord)
    static func to(_ goal: FilmTune.Goal) -> FilmTuneWay { goal == .entrance ? entrance : chord }

    /// More beats than this are not planned ahead: the way is looked for again at every bar anyway.
    static let most = 360
    let goal: FilmTune.Goal
    /// `costs[beats left][bar - first]`: before that bar would begin.
    private var costs: [[Double]] = []

    private init(_ goal: FilmTune.Goal) {
        self.goal = goal
        let bars = FilmTune.first...FilmTune.chord
        // With nothing left the goal's bar begins now: on its own way that is what the piece does anyway, elsewhere it is a hard cut.
        costs.append(bars.map { $0 == goal.bar ? 0 : 8 })
        let steps = bars.map { FilmTune.steps(before: $0, to: goal) }
        for left in 1...Self.most {
            costs.append(bars.map { bar in steps[bar - FilmTune.first].map { self.cost(of: $0, before: bar, left: left) }.min() ?? 1_000 })
        }
    }

    private func cost(of step: FilmTune.Step, before bar: Int, left: Int) -> Double {
        let after = left - (FilmTune.beats - step.beat)
        guard after >= 0, step.bar < goal.bar || goal == .entrance else { return 1_000 }
        return step.cost + Self.shape(step, before: bar, left: left, goal: goal) + costs[after][step.bar + 1 - FilmTune.first]
    }

    /// What the piece should be like on its way to an entrance: the full band until about a quarter of a minute before, then quiet, then two
    /// to eight bars of breath.
    private static func shape(_ step: FilmTune.Step, before bar: Int, left: Int, goal: FilmTune.Goal) -> Double {
        guard goal == .entrance else { return step.bar < FilmTune.breath || step.bar >= 0 ? 0 : 0.4 }
        if step.bar >= 0 { return left <= 24 ? 1.5 : left <= 56 ? 0.25 : 0 }
        if step.bar < FilmTune.breath { return left > 64 ? 0.3 : 0 }
        let enters = bar <= FilmTune.breath || bar > 0
        return (left > 32 ? 0.4 : 0) + (enters && step.bar == -1 ? 1.5 : 0)
    }

    /// The bar to play when the bar at `bar` would begin and `left` beats are left; nil: the goal begins now.
    func next(before bar: Int, left: Int) -> FilmTune.Step? {
        guard left > 0 else { return nil }
        let left = min(left, Self.most)
        return FilmTune.steps(before: bar, to: goal).min { cost(of: $0, before: bar, left: left) < cost(of: $1, before: bar, left: left) }
    }

    /// All the bars from there to the goal, and how long the recording plays until it (seconds, at its own pace).
    func way(before bar: Int, left: Int) -> (steps: [FilmTune.Step], seconds: Double) {
        var bar = bar, left = min(left, Self.most), steps: [FilmTune.Step] = [], seconds = 0.0
        while let step = next(before: bar, left: left) {
            steps.append(step)
            seconds += FilmTune.time(step.bar + 1) - FilmTune.time(step.bar, beat: step.beat)
            left -= FilmTune.beats - step.beat
            bar = step.bar + 1
        }
        return (steps, seconds)
    }

    /// How good that way is.
    func price(before bar: Int, left: Int) -> Double { costs[min(max(left, 0), Self.most)][bar - FilmTune.first] }
}
