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
    /// The album (A185, Fuchs 23.12.2026: „evtl ein zuklappendes Album das sich in Bilder und Videos auflöst und davon fliegt“, then
    /// „Passt!“): the light runs as in `lightRun`, then the map becomes the album's page, the album closes and comes apart into photos that
    /// fly into the evening, and the favourite photos land over the closing titles (`TravelBookFarewell`, `TripFlight.farewell`).
    case album

    /// The light runs along the whole line as the camera has risen over the trip.
    public var runsLight: Bool { self != .closingTitles }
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

/// A stop's photo at the end (`TripFlight.standing`): how wide it is, where its middle stands from its place (points, x to
/// the right, y down), and how far its stem leans from upright (radians, to the right).
public struct FilmStand: Hashable, Sendable {
    public var side: Double
    public var x: Double
    public var y: Double
    public var lean: Double

    /// The app makes one too: where a photo is on the screen as it leaves its stem (Fable's version 2, `FilmLineup`).
    public init(side: Double, x: Double, y: Double, lean: Double) {
        self.side = side
        self.x = x
        self.y = y
        self.lean = lean
    }

    /// How far its middle stands from its place.
    public var rise: Double { hypot(x, y) }
}

extension TripFlight {
    // MARK: Fable's idea 9, in seconds from when the camera leaves the last stop (its photo going back into its place)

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
    /// below the screen's top as Build 58's places did (clear of the film's buttons), and above the closing titles
    /// (`titles`, `lowestPlace(titles:)`).
    static func standingBand(stops: Int, lens: FilmLens, titles: Double? = nil) -> Band {
        var band = finaleBand
        let height = max(lens.height, 1)
        band.top += (stemHeight + standingLimit(stops: stops)) / height
        if let titles { band.bottom = max(min(band.bottom, lowestPlace(titles: titles) / height), band.top + smallestBand) }
        return band
    }

    /// Fable: „bis die ganze Reise im oberen Bildteil liegt“, the closing titles' lines under it. Their dark band
    /// (`FilmEndBand` in the app) begins at `titles` (points from the screen's top, measured in the app: it depends on
    /// the name's lines, the text size and the buttons) and fades in over 120 points, eased: `titlesReach` points in it
    /// is still under a tenth as dark as behind the words. So the lowest place, its soft shadow `footBelow` under it,
    /// stands no lower than that, from the light's start to the film's end (blind critique 3.12.2026, finding 1: the
    /// band lay over the lower places, and with a name on two lines Paris stood on the line „MAI 2025“).
    static func lowestPlace(titles: Double) -> Double { titles + titlesReach - footBelow }
    static let titlesReach = 20.0
    static let footBelow = 8.0
    /// Titles taller than the screen leaves room for (the largest text on a small iPhone): the trip keeps at least this
    /// share of the screen's height, its lower places in their band.
    static let smallestBand = 0.2

    /// How low the lowest place stands on the screen (points) seen from any of `cameras`.
    static func lowestPlace(stops: [Stop], cameras: [FilmCamera], lens: FilmLens) -> Double {
        cameras.flatMap { camera in stops.compactMap { lens.project($0.coordinate, camera: camera)?.y } }.max() ?? 0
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
        // The big trip: a leg through places as long as its way through them (`FilmRoute.Leg.way`).
        let lengths = legs.map { route.legs[$0].way }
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
        guard ending.runsLight, let run = runTime, t >= run.lowerBound, t <= run.upperBound + Self.runLightOut,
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

    /// How strongly stop `index`'s mark shows at `t` over a ground that draws the trip's line itself (Fuchs 29.12.2026: „Der Zielpunkt war auch
    /// immer Random auf der Karte“). The film's marks lie over everything: the dot of a place behind a mountain lay on the forest in front of
    /// it. There the line alone shows the way and where it ends: no dot, and a photo that has gone back into its place goes out on it. Once the
    /// light runs along the whole trip, seen from above, the photos stand on their places as in every film. `softly`: the photo went back into the
    /// ground's own light (`FilmSoftLanding`), which marks the place instead.
    public func markOnDrawnLine(_ index: Int, softly: Bool = false, at t: Double) -> Double {
        guard visits.indices.contains(index), t >= visits[index].closed else { return 0 }
        let back = runTime.map { Self.ramp(t, from: $0.lowerBound - Self.markFade, seconds: Self.markFade) } ?? 0
        guard !softly else { return back }
        return max(1 - Self.ramp(t, from: visits[index].closed, seconds: Self.markFade), back)
    }

    static let markFade = 0.5

    /// How far stop `index`'s photo stands up at `t`: 0 lying in its place, 1 on its stem, a little over 1 as it springs.
    func lift(_ index: Int, at t: Double) -> Double {
        guard ending.runsLight, pops.indices.contains(index), t >= pops[index] else { return 0 }
        return Self.spring(t - pops[index])
    }

    /// Stop `index`'s photo at `lift` (`FilmMarker.lift`). Lying (0) it is the round photo on its place; standing (1) it
    /// is `standingSide` wide, its lower edge `stemHeight` from the place on the stem leaning `leans[index]`; springing
    /// (over 1) a little bigger and farther.
    public func standing(_ index: Int, lift: Double) -> FilmStand {
        Self.stand(side: standingSide, lean: leans.indices.contains(index) ? leans[index] : 0, lift: lift)
    }

    /// A photo `side` wide standing at `lift` on a stem leaning `lean` (`standing`).
    static func stand(side: Double, lean: Double, lift: Double) -> FilmStand {
        let rise = lift * (stemHeight + side / 2)
        return FilmStand(side: roundSide + (side - roundSide) * lift, x: rise * sin(lean), y: -rise * cos(lean), lean: lean)
    }

    // MARK: Leaning stems

    /// A photo standing straight up can cover a nearby place's foot or photo, or stand off the screen's edge (blind
    /// critique 3.12.2026, finding 2: with 14 stops two photos stood on a neighbour's foot, the line ran into a stranger's
    /// photo, and they looked stacked). Such a photo leans on its stem, to the side that clears it, as little as clears
    /// it: these steps, in degrees from upright, the first that clears best; farther than `steepLean` only where nothing
    /// less clears (Fable's 14 places in Tuscany and Umbria: one photo of 14).
    static let leanSteps = [0.0, 15, -15, 30, -30, 45, -45, 60, -60]
    static let steepLean = 45.0
    /// A photo keeps this far (points) off another place's foot (its dot is 6 points wide each way), off another photo,
    /// and off the screen's edges ...
    static let footClearance = 6.0
    static let photoGap = 2.0
    static let edgeGap = 4.0
    /// ... and leans only to clear more than this many points of it per 15 degrees, beyond `steepLean` `steepCost` more.
    static let leanCost = 0.3
    static let steepCost = 3.0

    /// Each stop's lean (radians, `standing`) for photos `side` wide, seen from `cameras` (as `standingSide`): each in turn
    /// the step that clears best, the others leaning as they do so far, until no photo leans otherwise (a few rounds).
    static func leans(stops: [Stop], side: Double, cameras: [FilmCamera], lens: FilmLens) -> [Double] {
        let views = cameras.map { camera in stops.map { lens.project($0.coordinate, camera: camera) } }
        var leans = Array(repeating: 0.0, count: stops.count)
        for _ in 0..<6 {
            var changed = false
            for index in stops.indices {
                let costs = leanSteps.map { step in
                    let lean = step * .pi / 180
                    return views.reduce(abs(step) / 15 * leanCost + (abs(step) > steepLean ? steepCost : 0)) { sum, view in
                        sum + clash(index, lean: lean, leans: leans, view: view, sizes: (side: side, width: lens.width))
                    }
                }
                guard let best = costs.indices.min(by: { costs[$0] < costs[$1] }) else { continue }
                let lean = leanSteps[best] * .pi / 180
                if lean != leans[index] {
                    leans[index] = lean
                    changed = true
                }
            }
            if !changed { break }
        }
        return leans
    }

    /// How many points stop `index`'s photo, leaning `lean`, stands too near another place's foot, photo or stem, or the
    /// screen's edge, in `view` (each stop's place on the screen); a covered foot counts thrice, a photo twice, the edge
    /// ten times (a photo never leans off the screen). `sizes`: the photos' side and the screen's width, in points.
    static func clash(_ index: Int, lean: Double, leans: [Double], view: [(x: Double, y: Double)?], sizes: (side: Double, width: Double)) -> Double {
        guard let place = view[index] else { return 0 }
        let side = sizes.side
        let reach = stemHeight + side / 2, radius = side / 2
        func middle(_ at: (x: Double, y: Double), _ lean: Double) -> (x: Double, y: Double) {
            (at.x + reach * sin(lean), at.y - reach * cos(lean))
        }
        func stemTop(_ at: (x: Double, y: Double), _ lean: Double) -> (x: Double, y: Double) {
            (at.x + stemHeight * sin(lean), at.y - stemHeight * cos(lean))
        }
        let photo = middle(place, lean)
        var sum = 0.0
        for other in view.indices where other != index {
            guard let foot = view[other] else { continue }
            sum += 3 * max(radius + footClearance - hypot(photo.x - foot.x, photo.y - foot.y), 0)
            let theirs = middle(foot, leans[other])
            sum += 2 * max(side + photoGap - hypot(photo.x - theirs.x, photo.y - theirs.y), 0)
            // Its photo over their stem, and their photo over its stem.
            sum += max(radius + 1 - distance(photo, from: foot, to: stemTop(foot, leans[other])), 0)
            sum += max(radius + 1 - distance(theirs, from: place, to: stemTop(place, lean)), 0)
        }
        let edges = [radius + edgeGap - photo.x, photo.x + radius + edgeGap - sizes.width]
        return sum + 10 * edges.map { max($0, 0) }.reduce(0, +)
    }

    /// How far `point` is from the line from `a` to `b`.
    static func distance(_ point: (x: Double, y: Double), from a: (x: Double, y: Double), to b: (x: Double, y: Double)) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = dx * dx + dy * dy
        let share = length > 0 ? min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / length, 0), 1) : 0
        return hypot(point.x - (a.x + share * dx), point.y - (a.y + share * dy))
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
        guard ending.runsLight else { return [1, 1, 1] }
        if let farewell { return TravelBookFarewell.titles.map { Self.ramp(t, from: farewell + $0, seconds: Self.endRowFade) } }
        return [1, Self.ramp(t, from: endCardTime + Self.endRowGap, seconds: Self.endRowFade),
                Self.ramp(t, from: endCardTime + 2 * Self.endRowGap, seconds: Self.endRowFade)]
    }
}
