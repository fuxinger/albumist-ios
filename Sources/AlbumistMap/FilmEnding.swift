import Foundation
import AlbumistCore

/// How the trip film ends (`TripFlight.ending`).
public enum FilmEnding: Hashable, Sendable {
    /// Build 58: the camera rises to the whole trip, the closing titles come as it gets there.
    case closingTitles
    /// Fable's idea 9 „Finale: Lichtlauf, die Fotos springen auf“ (FABLE-IDEEN.md, Phase 2, Schritt 4; Fuchs 3.12.2026,
    /// 16:31: „Erst den Anfang für alle. Dann das Ende für alle“): the camera rises to the whole trip, a light runs along
    /// the whole line, and where it reaches a stop the stop's small photo springs up on a fine stem with a shadow; then
    /// the closing titles' lines come, and „Album ansehen“, „Nochmal“, „Fertig“.
    case lightRun
}

/// The light running along the whole line at the end (`FilmEnding.lightRun`): where it is, the bright stretch behind it,
/// and how strongly it shines.
public struct FilmRun: Hashable, Sendable {
    /// A place on the line: a leg of `TripFlight.route` and the share of its way (`FilmRoute.Leg.point(along:)`).
    public struct Spot: Hashable, Sendable {
        public var leg: Int
        public var along: Double

        public init(leg: Int, along: Double) {
            self.leg = leg
            self.along = along
        }
    }

    /// The light.
    public var head: Spot
    /// Where the bright stretch behind the light begins, and where its brighter half begins.
    public var tail: Spot
    public var middle: Spot
    /// 0 ... 1: up as the light starts at the first stop, out once it has reached the last.
    public var light: Double
}

extension TripFlight {
    // MARK: Fable's idea 9, in seconds from when the last photo is back in its place

    /// „0 bis 2,5 s steigt die Kamera, bis die ganze Reise im oberen Bildteil liegt (wie Build 58).“ A wider trip rises at
    /// the same pace (path length per second, `FlightPath.pathLength`) from higher up, at most `longestRise`.
    static let riseSeconds = 2.5
    /// A rise of path length 3.9 takes 2.5 s: Tuscany's (the film demo's trip, from 2 km to the whole trip: 3.75) takes
    /// Fable's 2.5 s, from Copenhagen to Paris (5.1) 3.3 s.
    static let risePace = 1.55
    static let longestRise = 3.5
    /// „2,5 bis 4,5 s läuft ein Licht die ganze Linie entlang“: gathering speed at the first stop, slowing to the last
    /// (Fable's risk „alles in höchstens 2 s“, also with 14 stops). It comes up as it starts and goes out at the end.
    static let runSeconds = 2.0
    static let runLightIn = 0.15
    static let runLightOut = 0.35
    /// The bright stretch behind the light, as a share of the whole line.
    static let runTrail = 0.15
    /// „4,5 bis 6 s kommen die Zeilen des Abspanns, dann „Album ansehen“, „Nochmal“, „Fertig““: the time, the name and the
    /// numbers, each `endRowGap` after the one before, each in `endRowFade`; the buttons once all three are there.
    static let endRowGap = 0.45
    static let endRowFade = 0.6
    static let endRowsSeconds = 2 * endRowGap + endRowFade

    /// The small round photo of a stop on the map after its visit, in points (`FilmPictures.roundSide` in the app).
    public static let roundSide = 34.0
    /// „springt ihr kleines Foto auf, auf feinem Stiel mit Schatten“: it stands this high above its place (points) ...
    public static let stemHeight = 22.0

    /// ... and this big (Fable's risk „14 Fotos überlappen; Größe nach Anzahl“): up to 6 stops 44 points, up to 9 stops
    /// 38, more as on the map; never smaller than on the map, and never more than `nearestShare` of how far apart the
    /// nearest two stops lie on the screen: the nearest two overlap by a sliver at most (Fable's test: „Kein Foto verdeckt
    /// ein anderes zu mehr als einem Drittel“).
    static func standingLimit(stops: Int) -> Double { stops <= 6 ? 44 : stops <= 9 ? 38 : roundSide }
    static let nearestShare = 1.2

    /// The whole trip at the end lies lower than in Build 58 (`finaleBand`) by its standing photos, which stay as far
    /// below the screen's top as Build 58's places did (clear of the film's buttons).
    static func standingBand(stops: Int, lens: FilmLens) -> Band {
        var band = finaleBand
        band.top += (stemHeight + standingLimit(stops: stops)) / max(lens.height, 1)
        return band
    }

    /// How big the standing photos are (`standingLimit`), seen from `cameras` (the last picture as the light runs and as
    /// the film ends: the glide moves a little away).
    static func standingSide(stops: [Stop], cameras: [FilmCamera], lens: FilmLens) -> Double {
        var nearest = Double.infinity
        for camera in cameras {
            let points = stops.compactMap { lens.project($0.coordinate, camera: camera) }
            for (index, a) in points.enumerated() {
                for b in points[(index + 1)...] { nearest = min(nearest, hypot(a.x - b.x, a.y - b.y)) }
            }
        }
        return min(standingLimit(stops: stops.count), max(roundSide, nearestShare * nearest))
    }

    /// The share of the line from the first stop to the last that lies before each stop (0 for the first, 1 for the
    /// last), on the ground; the legs from and back home are no part of it.
    static func runShares(route: FilmRoute, firstLeg: Int, stops: Int) -> [Double] {
        let legs = route.legs.indices.filter { $0 >= firstLeg && $0 < firstLeg + stops - 1 }
        let lengths = legs.map { GeoMath.distance(route.legs[$0].from, route.legs[$0].to) }
        let total = lengths.reduce(0, +)
        var shares = [0.0]
        var reached = 0.0
        for length in lengths {
            reached += length
            shares.append(total > 0 ? reached / total : 1)
        }
        return shares
    }

    /// When the light reaches each stop, its photo springing up there: the light's share of the way is
    /// `smoothstep` of the run's time.
    static func pops(shares: [Double], run: ClosedRange<Double>) -> [Double] {
        shares.map { run.lowerBound + (run.upperBound - run.lowerBound) * inverse(FlightPace.smoothstep, min(max($0, 0), 1)) }
    }

    /// The light at `t`: nil before it starts and once it has gone out, and in every other film.
    func run(at t: Double) -> FilmRun? {
        guard ending == .lightRun, let run = runTime, t >= run.lowerBound, t <= run.upperBound + Self.runLightOut,
              runShares.count >= 2 else { return nil }
        let share = FlightPace.smoothstep((t - run.lowerBound) / (run.upperBound - run.lowerBound))
        let light = Self.ramp(t, from: run.lowerBound, seconds: Self.runLightIn)
            * (1 - Self.ramp(t, from: run.upperBound, seconds: Self.runLightOut))
        return FilmRun(head: spot(share), tail: spot(max(share - Self.runTrail, 0)), middle: spot(max(share - Self.runTrail / 2, 0)),
                       light: light)
    }

    /// The place on the line at `share` of the way from the first stop to the last.
    func spot(_ share: Double) -> FilmRun.Spot {
        let firstLeg = home == nil ? 0 : 1
        for index in 1..<runShares.count where share <= runShares[index] || index == runShares.count - 1 {
            let from = runShares[index - 1], to = runShares[index]
            let along = to > from ? (share - from) / (to - from) : 1
            return FilmRun.Spot(leg: firstLeg + index - 1, along: min(max(along, 0), 1))
        }
        return FilmRun.Spot(leg: firstLeg, along: 0)
    }

    /// How far stop `index`'s photo stands up at `t`: 0 lying in its place, 1 on its stem, a little over 1 as it springs.
    func lift(_ index: Int, at t: Double) -> Double {
        guard ending == .lightRun, pops.indices.contains(index), t >= pops[index] else { return 0 }
        return Self.spring(t - pops[index])
    }

    /// A stop's photo at `lift` (`FilmMarker.lift`): how wide it is, and how far its middle stands above its place
    /// (points). Lying (0) it is the round photo on its place; standing (1) it is `standingSide` wide, its lower edge
    /// `stemHeight` above the place; springing (over 1) a little bigger and higher.
    public func standing(lift: Double) -> (side: Double, rise: Double) {
        (Self.roundSide + (standingSide - Self.roundSide) * lift, lift * (Self.stemHeight + standingSide / 2))
    }

    /// A damped spring from 0 to 1, starting at rest: up in 0.3 s, about 10 % over, settled within 0.6 s.
    static func spring(_ x: Double) -> Double {
        guard x > 0 else { return 0 }
        let damping = 0.6, frequency = 13.0
        let decay = damping * frequency, wave = frequency * (1 - damping * damping).squareRoot()
        return 1 - exp(-decay * x) * (cos(wave * x) + decay / wave * sin(wave * x))
    }

    /// The closing titles' three lines (the time, the name, the numbers) at `t`: one after the other at the light run's
    /// end, all at once with the card in every other film.
    func endRows(at t: Double) -> [Double] {
        guard ending == .lightRun else { return [1, 1, 1] }
        return [1, Self.ramp(t, from: endCardTime + Self.endRowGap, seconds: Self.endRowFade),
                Self.ramp(t, from: endCardTime + 2 * Self.endRowGap, seconds: Self.endRowFade)]
    }
}
