import Foundation

/// When a free film counts (E30-28 (1), Fuchs 2.12.2026): after about ten seconds of real playing, not at the tap on
/// "Film abspielen", so a mis-tap costs none of the three free films. The film decides at its start whether it plays
/// (`FilmGate.decide`); only once this clock is due does it take its slot (`FreeFilmLedger.admit`), and the app saves
/// it right then. Pauses and the time in the background do not count; closing the film, switching to another app,
/// locking the iPhone or a crash before then use nothing (nothing was saved); afterwards they change nothing. A film
/// played to its end before ten seconds counts too (`isDue(at:finished:)`), so a short film is not free for ever. A
/// film played again gets a clock of its own, and a trip that holds a slot never takes a second one
/// (`FreeFilmLedger.frees`). Pure logic, so every case is tested on Linux; the app only says when the film plays and
/// when it stands still, in the screen's clock (seconds).
public struct FilmWatchClock: Hashable, Sendable {
    /// Seconds of playing after which the film takes its free film. Change here only.
    public static let claimAfter = 10.0

    /// Seconds played before the current stretch.
    public private(set) var playedBefore = 0.0
    /// The screen's time the current stretch of playing began; nil while the film stands still.
    public private(set) var since: Double?

    public init() {}

    /// Whether the film plays now.
    public var isPlaying: Bool { since != nil }

    /// The film plays from `now` on (it started, or goes on after a pause or the background). Twice in a row changes
    /// nothing: the stretch keeps its first start.
    public mutating func play(at now: Double) {
        guard since == nil else { return }
        since = now
    }

    /// The film stands still from `now` on (paused, the app left the screen, the film closed). Twice in a row changes
    /// nothing. A clock that went back (an earlier `now`) adds nothing and takes nothing away.
    public mutating func stop(at now: Double) {
        guard let start = since else { return }
        playedBefore += max(0, now - start)
        since = nil
    }

    /// Seconds played until `now`, pauses and the background not counted; never less than before.
    public func played(at now: Double) -> Double {
        guard let start = since else { return playedBefore }
        return playedBefore + max(0, now - start)
    }

    /// Whether the film has played long enough to take its free film, or played to its end (`finished`).
    public func isDue(at now: Double, finished: Bool = false) -> Bool {
        finished || played(at: now) >= Self.claimAfter
    }

    /// How much longer the film has to play until it is due (0 once it is): the app asks again after about this long.
    public func remaining(at now: Double) -> Double {
        max(0, Self.claimAfter - played(at: now))
    }
}
