#if ALBUMIST_OWNER
import Foundation

/// What the silk does while nobody touches the start page (A299): now and then a light comes out of the older trips, runs along it through the photo and
/// goes on with it; and where the silk ends, in the newest trip, it glows up and fades („Das Mystische, ruhige“, „Evtl kann der Punkt dann einmal hell
/// aufleuchten“, Fuchs, 2 January 2027).
struct VoyageBreath: Hashable, Sendable {
    /// Which trip's page it runs through.
    var page: Int
    /// Seconds since it set out.
    var time = 0.0
    /// 1: all of it. Whoever touches the page puts it out.
    var much = 1.0

    /// So long the page lies still before the first one comes, and before each of the next; after so many it rests until someone touches it again.
    static let waits = 2.6, pause = 9.0, most = 8
    /// So long its way takes, and all of it until the silk's end has faded.
    static let runs = 3.8, takes = 7.2
    /// The first opening ends with a light that has just arrived: the page goes on with it from there.
    static let told = runs + 0.2
    /// So long it takes to go out under a finger.
    static let goesOut = 0.3

    var isOver: Bool { time >= Self.takes || much <= 0 }

    /// Where the light is on its way through the page, 0 to 1, and how strong; nil: there is none. Where the silk ends it comes to rest.
    func run(isFree: Bool) -> (at: Double, strength: Double)? {
        let way = time / Self.runs
        guard way > 0, way < 1, much > 0 else { return nil }
        guard isFree else { return (way, 0.9 * much * VoyageGlobe.smooth(way, 0, 0.1)) }
        return (1 - pow(1 - way, 1.3), 0.9 * much * VoyageGlobe.smooth(way, 0, 0.1) * (1 - VoyageGlobe.smooth(way, 0.90, 1)))
    }

    /// How much the silk's end glows up as the light arrives there, 0 to 1.
    var flare: Double {
        let since = time - Self.runs
        return much * VoyageGlobe.smooth(since, -0.34, 0.06) * exp(-pow(max(since - 0.06, 0) / 0.95, 1.25))
    }

    /// The silk's one free end: it glows faintly all the time, for there the next trip goes on. `seen`: how much of it is there.
    static func ember(at spot: SIMD2<Double>, _ flare: Double = 0, seen: Double = 1) -> SilkSpark {
        SilkSpark(place: spot, reach: 9 + 14 * flare, strength: seen * (0.13 + 0.77 * flare))
    }
}

extension VoyageRow {
    /// The own light of the silk that lies in this page. `part`: which points of the whole way those are. It is brighter the tighter it is, most where a
    /// finger holds it, and a breath's light runs along it.
    func glow(_ way: SilkWay, _ part: ClosedRange<Int>, of page: Page, _ sway: VoyageSway, held: Double) -> SilkGlow {
        var made = SilkGlow(much: 1 + 0.45 * sway.tight)
        if let breath, breath.page == page.number, let run = breath.run(isFree: page.rest.isFree) {
            made.runs.append(.init(at: way.along(part, run.at), strength: run.strength))
        }
        if held > 0.01, let index = part.min(by: { abs(way.points[$0].x - sway.finger.x) < abs(way.points[$1].x - sway.finger.x) }) {
            // Alike to both sides.
            let at = way.along(index...index, 0)
            made.runs += [true, false].map { SilkGlow.Run(at: at, strength: 0.5 * held, isForward: $0) }
        }
        return made
    }

    /// The silk's free end, and the tip that runs in, until it has the photo. `seen`: how much of this page's silk is there.
    func lights(_ page: Page, end: SIMD2<Double>, tip: SIMD2<Double>? = nil, seen: Double = 1) -> [SilkSpark] {
        let isThere = page.rest.isFree && page.grown ?? 1 >= 1, flare = breath.map { $0.page == page.number ? $0.flare : 0 } ?? 0
        var made = isThere ? VoyageBreath.ember(at: end, flare, seen: seen) : SilkSpark(place: tip ?? end, reach: 0, strength: 0)
        if tip != nil { (made.reach, made.strength) = (max(made.reach, ahead.reach), max(made.strength, ahead.strength)) }
        return made.strength > 0.002 ? [made] : []
    }
}

extension SilkWay {
    /// For a light: how far along the whole silk, 0 to 1, the place is that lies at `share` of this stretch of it.
    func along(_ part: ClosedRange<Int>, _ share: Double) -> Double {
        let gone = depths, whole = gone[gone.count - 1], from = gone[max(part.lowerBound, 0)], until = gone[min(part.upperBound, gone.count - 1)]
        return whole > 0 ? (from + (until - from) * share) / whole : 0
    }
}
#endif
