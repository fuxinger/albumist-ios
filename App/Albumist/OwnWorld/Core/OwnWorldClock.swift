#if ALBUMIST_OWNER
import Foundation

/// Keeps the page's clock on the film's: the page runs by itself from the last order on (`welt.spiele`, `welt.halt`), and gets a new one
/// only when the film stands still, sets off, changes its pace or the two have come apart.
struct OwnWorldClock: Sendable {
    enum Order: Hashable, Sendable {
        case halt(Double)
        /// The film's `time` is on the screen at `now` (the screen's clock) and runs on `pace` times as fast.
        case play(time: Double, now: Double, pace: Double)
    }

    /// So far (seconds) the two may be apart: half a picture.
    static let tolerance = 1.0 / 120

    private var last: Order?
    private var before: Double?
    /// How often the page had to be set right while it ran, and the most it was off (seconds), for the report.
    private(set) var corrections = 0
    private(set) var farthest = 0.0

    /// The film shows `time` at `now`: what to tell the page; nil while it is right as it is.
    mutating func order(time: Double, now: Double, isRunning: Bool, pace: Double) -> Order? {
        let stands = !isRunning || before == time
        before = time
        guard !stands else {
            guard last != .halt(time) else { return nil }
            last = .halt(time)
            return last
        }
        if case .play(let from, let since, let known) = last, known == pace {
            let off = abs(from + (now - since) * known - time)
            guard off > Self.tolerance else { return nil }
            corrections += 1
            farthest = max(farthest, off)
        }
        last = .play(time: time, now: now, pace: pace)
        return last
    }

    /// The film's time that is on the screen at `now` by the last order.
    func time(at now: Double) -> Double? {
        switch last {
        case .halt(let time): time
        case .play(let time, let since, let pace): time + (now - since) * pace
        case nil: nil
        }
    }

    /// The page is a new one, or its flight: it knows nothing.
    mutating func forget() { last = nil }
}
#endif
