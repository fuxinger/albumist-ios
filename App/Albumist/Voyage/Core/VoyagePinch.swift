#if ALBUMIST_OWNER
import Foundation

/// Two fingers come together over the photo (A299; „Ich führe zwei Finger zusammen: Ich entferne mich vom Foto und entdecke, wo diese Reise auf der Welt
/// stattgefunden hat“, Fuchs' script). The photo is always as large as they are apart, so it sinks to the earth under them, and apart again it rises.
struct VoyagePinch: Hashable, Sendable {
    /// How high the photo's page is, in points.
    var height: Double
    /// So far the page was pulled up when the fingers came.
    var from = 0.0

    /// So far it is pulled up while the fingers are `scale` times as far apart as when they came.
    func way(at scale: Double) -> Double {
        guard height > 0, from < height else { return from }
        return height * VoyageSink.share(at: VoyageSink.scale(from / height) * scale)
    }

    /// They let go: where the page goes by itself, and how. `speed`: how quickly they came together or apart, in `scale` a second.
    func lets(go scale: Double, speed: Double) -> RunOut {
        let now = way(at: scale), step = 0.02, quick = speed.isFinite ? min(max(speed, -6), 6) : 0
        // It goes where they were about to take it a quarter of a second later: a short quick pinch is enough.
        let aim = way(at: max(scale + quick * 0.25, 0))
        let rest = VoyageRise.rest(at: aim, from: min(from, height / 2), height: height)
        return RunOut(from: now, to: rest, speed: (way(at: max(scale + quick * step, 0)) - now) / step)
    }

    /// The page goes on as quick as the fingers were and comes to rest softly. It never runs past its end.
    struct RunOut: Hashable, Sendable {
        var from: Double
        var to: Double
        /// Of the page, in points a second.
        var speed = 0.0

        private static let pace = 8.0

        func way(after time: Double) -> Double {
            let off = from - to, most = -Self.pace * off, quick = off > 0 ? max(speed, most) : min(speed, most)
            return to + (off + (quick + Self.pace * off) * time) * exp(-Self.pace * time)
        }

        func isOver(after time: Double) -> Bool { time > 0.1 && abs(way(after: time) - to) < 0.4 }
    }
}

extension VoyageSink {
    /// How far the page is pulled up when the photo is so large: the other way round than `scale`.
    static func share(at scale: Double) -> Double {
        let gone = 1 - pow(min(max(scale, 0), 1), 0.8)
        return (gone + (gone * gone + 0.21 * gone).squareRoot()) / 2.1
    }
}
#endif
