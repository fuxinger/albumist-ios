import Foundation
import AlbumistCore

/// Which country has its colour on the globe of „Deine Welt“ (E30-111), and how far a new colour has come.
public struct EarthColours: Hashable, Sendable {
    /// What the shader reads for one country.
    public struct Ink: Hashable, Sendable {
        /// Where the colour starts, and how far it has come from there; nil: the whole country has it.
        public var start: GeoCoordinate?
        public var reach: Double?
    }

    /// A colour on its way.
    struct Run: Hashable, Sendable {
        var start: GeoCoordinate
        var whole: Double
        /// Below zero it still waits.
        var passed: Double
    }

    private var full: Set<String> = []
    private var runs: [String: Run] = [:]

    public init(full: Set<String> = []) {
        self.full = full
    }

    /// The countries that show colour now, those on the way too.
    public var codes: Set<String> { full.union(runs.keys.filter { runs[$0]!.passed > 0 }) }
    public var isRunning: Bool { !runs.isEmpty }

    /// Exactly these countries, at once.
    public mutating func set(_ codes: Set<String>) { (full, runs) = (codes, [:]) }

    /// `visit`'s country gets its colour from where its first trip was, `after` seconds from now. `whole`: how far its land reaches
    /// from there (`EarthStory.whole`).
    public mutating func start(_ visit: EarthStory.Visit, whole: Double, after: Double = 0) {
        full.remove(visit.code)
        runs[visit.code] = Run(start: visit.place, whole: whole, passed: -after)
    }

    /// A country's colour without its way there (Reduce Motion).
    public mutating func show(_ code: String) { (runs[code], _) = (nil, full.insert(code)) }

    /// Everything on its way is there.
    public mutating func finish() { set(full.union(runs.keys)) }

    /// Moves on by `seconds`; whether a colour is still on its way.
    @discardableResult
    public mutating func advance(by seconds: Double) -> Bool {
        for (code, run) in runs {
            let passed = run.passed + max(0, seconds)
            if passed > 0, EarthStory.reach(after: passed, whole: run.whole) == nil {
                full.insert(code)
                runs[code] = nil
            } else {
                runs[code]?.passed = passed
            }
        }
        return isRunning
    }

    /// Nil: paper, no colour.
    public func ink(_ code: String) -> Ink? {
        if let run = runs[code] {
            guard run.passed > 0, let reach = EarthStory.reach(after: run.passed, whole: run.whole) else { return nil }
            return Ink(start: run.start, reach: reach)
        }
        return full.contains(code) ? Ink() : nil
    }
}
