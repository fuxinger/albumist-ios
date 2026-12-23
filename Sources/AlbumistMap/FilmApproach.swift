import Foundation

/// The combined film's name of the place the camera flies to (Fuchs 4.12.2026, 20:13: „Einen dezenten Zielnamen bereits
/// während geeigneter Anflüge erproben“; one reviewer's script: „Ab ~2,5 s vor Landung erscheint „San Quirico d'Orcia“
/// klein über dem Zielpunkt“): small above the place's point on the map and going with it, from shortly before the
/// landing until its photo begins to grow. The flight's line (`FilmLegLine`) has gone by then: one line at a time.
public struct FilmApproach: Hashable, Sendable {
    public var stop: Int
    public var opacity: Double
}

extension TripFlight {
    /// The name comes this long before the landing, the flight's line going `approachGap` before it; it fades in and out
    /// this fast; where it could stand less than `approachShortest`, it does not come.
    static let approachLead = 2.2
    static let approachGap = 0.2
    static let approachFade = 0.4
    static let approachOut = 0.3
    static let approachShortest = 1.2

    /// Whether the film names the place it flies to: the combined film, not its calm version.
    var namesLandings: Bool { combined && !calm }

    /// The name at `t` (`approachWindow`), nil while none shows.
    public func approach(at t: Double) -> FilmApproach? {
        guard namesLandings else { return nil }
        for stop in visits.indices.dropFirst() {
            guard let window = Self.approachWindow(stop, visits: visits, jumps: jumps, named: true), window.contains(t) else { continue }
            let opacity = Self.ramp(t, from: window.lowerBound, seconds: Self.approachFade)
                * (1 - Self.ramp(t, from: window.upperBound - Self.approachOut, seconds: Self.approachOut))
            return FilmApproach(stop: stop, opacity: opacity)
        }
        return nil
    }

    /// When stop `stop`'s name shows in a film that names its landings (`named`): at each landing after the first (the
    /// first place's photo opens the film), not at a side place passed (its postcard says it), not after a time jump (its
    /// veil says where), from the last photo back in its place on at the earliest; nil where it does not show.
    static func approachWindow(_ stop: Int, visits: [Visit], jumps: [FilmJump], named: Bool) -> ClosedRange<Double>? {
        guard named, stop > 0, visits.indices.contains(stop), visits[stop].pass == nil, !jumps.contains(where: { $0.to == stop }) else {
            return nil
        }
        let visit = visits[stop]
        let start = max(visit.arrival - approachLead, visits[stop - 1].closed)
        // Where the name then stands large over the map (`Visit.largeName`), the small one goes as that comes.
        let end = visit.show == nil ? visit.open : visit.arrival + FilmShowcase.approachGoes
        return end - start >= approachShortest ? start...end : nil
    }

    /// How long before stop `next`'s landing the flight's line goes (`legLine`): before the name comes, where it does.
    static func legLineLead(before next: Int, visits: [Visit], jumps: [FilmJump], named: Bool) -> Double {
        approachWindow(next, visits: visits, jumps: jumps, named: named) != nil ? approachLead + approachGap : legLineLead
    }
}
