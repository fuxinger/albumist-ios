#if ALBUMIST_OWNER
import Foundation

/// The light of the silk in the first opening (A299): the full stop lights up as the silk touches it („Evtl kann der Punkt dann einmal hell aufleuchten“,
/// Fuchs, 2 January 2027), and that light runs back along the silk, under the screen and on into the first photo. In every photo it runs on towards the
/// person, as time does, and out of there its tip carries it to the next one.
extension VoyageFilm {
    /// It hardly breathes.
    private func breath(_ time: Double) -> Double { isCalm ? 1 : 1 + 0.10 * sin(2 * .pi * time / 5.2) }

    /// When the silk touches the end of the sentence.
    private static let touches = 6.62

    /// While the words stand: from the full stop back to the person.
    func glow(ofWords time: Double) -> SilkGlow {
        let way = (time - Self.touches - 0.35) / 3.5
        guard !isCalm, way > 0, way < 1 else { return SilkGlow(much: breath(time)) }
        return SilkGlow(much: breath(time), runs: [.init(at: 1 - way, strength: VoyageGlobe.smooth(way, 0, 0.07) * (1 - VoyageGlobe.smooth(way, 0.9, 1)),
                                                         isForward: false)])
    }

    /// The full stop: it flares up once, warm and soft, and glows on.
    func touched(at stop: SIMD2<Double>, time: Double) -> SilkSpark? {
        guard !isCalm else { return SilkSpark(place: stop, reach: 15, strength: 0.14 * VoyageGlobe.smooth(time, 1.5, 2.5)) }
        let since = time - Self.touches, comes = VoyageGlobe.smooth(since, -0.16, 0.10)
        guard comes > 0 else { return nil }
        let flares = exp(-pow(max(since - 0.06, 0) / 0.95, 1.25))
        let reach = (13 + 16 * VoyageGlobe.smooth(since, -0.1, 0.9) * flares) * stage.width / 402
        return SilkSpark(place: stop, reach: reach, strength: comes * (0.14 + 0.86 * flares))
    }

    /// While a photo stands: out of its depth to the person. The very first one comes out of the dark with the light that was in the full stop.
    func glow(of act: Act, at time: Double) -> SilkGlow {
        let scene = act.scene, calm = SilkGlow(much: breath(since + time))
        guard !isCalm, scene.kind != .quick else { return calm }
        if scene.isFirst, time < scene.from + 3.6 {
            let way = (time - scene.from - 0.05) / 3.1
            guard way > 0, way < 1 else { return calm }
            return SilkGlow(much: calm.much, runs: [.init(at: 1 - way, strength: VoyageGlobe.smooth(way, 0, 0.06) * (1 - VoyageGlobe.smooth(way, 0.88, 1)),
                                                          isForward: false)])
        }
        // It is with the person as the photo begins to draw back; the two years of one place, and the newest trip, have it when they come to rest.
        let from = scene.isFirst ? scene.from + 5.0 : scene.stands - 0.15, until: Double = switch scene.kind {
        case .calm, .quick: scene.leaves + 0.05
        case .again: from + 2.4
        case .arrival: score.grows + 0.2
        }
        let way = (time - from) / max(until - from, 1e-6)
        guard way > 0, way < 1 else { return calm }
        let strength = VoyageGlobe.smooth(way, 0, 0.14) * (1 - VoyageGlobe.smooth(way, 0.94, 1))
        return SilkGlow(much: calm.much, runs: [.init(at: 0.02 + 0.98 * way, strength: strength)])
    }

    /// The tip that runs ahead has a light with it; as it catches the next photo, that flares up and is gone.
    func tip(of act: Act, _ way: SilkWay, at time: Double) -> SilkSpark? {
        let scene = act.scene, catches = scene.from + scene.runs, share = stage.width / 402
        guard !isCalm, !scene.isFirst, time > scene.from, time < catches + 0.9, let tip = way.points.first else { return nil }
        let runs = VoyageGlobe.smooth(time, scene.from, scene.from + 0.16), flares = VoyageGlobe.smooth(time, catches - 0.10, catches + 0.04)
        let goes = 1 - VoyageGlobe.smooth(time, catches + 0.04, catches + 0.85), isQuick = scene.kind == .quick
        return SilkSpark(place: tip.spot, reach: (9 + 9 * flares) * share, strength: runs * goes * (0.26 + (isQuick ? 0.14 : 0.34) * flares))
    }
}
#endif
