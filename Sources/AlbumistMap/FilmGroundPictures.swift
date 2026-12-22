import Foundation
import AlbumistCore

/// A picture of the ground taken before the film flies there, with the film's own camera a little farther away (the same
/// tilt and direction, so mountains stand as in the flight), and when the film needs it.
///
/// Why (Fuchs 22.12.2026: „immer noch Zuviel graue. Wie lässt sich das endlich optimieren?“): while the camera zooms,
/// Apple's map throws away the tiles of one zoom level before the next ones are there and shows bare grey for a frame or
/// more, even with everything loaded before (recording 50943558792: nine times, every time in a flight). The film's
/// flights therefore show these pictures over Apple's map, under its photos and lines.
public struct FilmGroundShot: Hashable, Sendable {
    public var camera: FilmCamera
    /// The picture's area in points: about the screen's, or larger where the camera glides along.
    public var lens: FilmLens
    /// The film's seconds from when on it covers the whole screen, ...
    public var from: Double
    /// ... from when to when it shows at all: a nearer one already lies in the middle of the one before while it grows, and
    /// stays in the middle of the next one until it is small (`TripFlight.groundSmallest`), so the middle of the picture is
    /// always sharp (Fuchs 22.12.2026: „Besonders das raus und rein zoomen und die Übergänge“) ...
    public var fadesFrom: Double
    public var until: Double
    /// ... and until when the flight needs it: from then on it goes as soon as Apple's map stands drawn (`FilmGroundCover`).
    public var flies: Double
    /// It lies under the ones before it: the camera climbs, and they were taken from nearer.
    public var under: Bool

    public init(camera: FilmCamera, lens: FilmLens, from: Double, until: Double, fadesFrom: Double? = nil, flies: Double? = nil,
                under: Bool = false) {
        self.camera = camera
        self.lens = lens
        self.from = from
        self.until = until
        self.fadesFrom = fadesFrom ?? from
        self.flies = flies ?? until
        self.under = under
    }

    /// Metres of ground per point of the picture, as a measure: smaller is nearer and sharper.
    public var coarseness: Double { camera.distance / lens.height }
}

extension TripFlight {
    /// The pictures cover flights only from this far up: nearer, houses stand up in Apple's map and a flat picture of them
    /// would lean the wrong way.
    static let groundFrom = 1_500.0
    /// Going down, the flight ends here: from here to the ground Apple's own map stood sharp at every landing (recording
    /// 50943558792), sharper than any picture that grows with the zoom.
    static let groundLands = 4_000.0
    /// How much larger than taken a picture may show where it covers the screen alone: little while the camera glides, more
    /// the faster it zooms, as a nearer one then lies in its middle.
    static let groundScale = 1.7
    static let groundScalePerZoom = 0.45
    static let groundLargestScale = 3.0
    /// Where Apple's map and a picture go into one another the picture is one from the film's own camera, or nearly: taken from
    /// farther away, hills and houses lie elsewhere in it and show twice (recording 50990025634, at 1.2 to 2.2 times).
    static let groundEdgeScale = 1.08
    static let groundLateScale = 1.35
    /// From farther up than this, hills and houses lie where the flat ground has them, to a point or two.
    static let groundStandsUp = 40_000.0
    /// The middle of going over to Apple's map after the flight (`FilmGroundCover`), if it stands drawn at once.
    static let groundHandsOver = FilmGroundCover.settles + FilmGroundCover.leaves / 2
    /// This long after a flight's start and before its end a picture may show at its largest: the one from the film's own
    /// camera lies in its middle.
    static let groundAround = 0.4
    /// A picture this much coarser or finer than the one before lies around it or in its middle.
    static let groundNests = 1.3
    /// A nearer picture lies in the middle of the one around it while it shows at least this large (of its own size).
    static let groundSmallest = 0.5
    /// The coarser one is as good alone once it shows no larger than this.
    static let groundSharp = 1.15
    static let groundLongestAhead = 16
    /// The work a picture is: its area to this power (the snapshotter takes 0.5 s for a screen, 1.3 for three of them; more
    /// than its area, as larger ones also lie unpacked longer).
    static let groundPower = 1.1
    /// Gliding (`GroundMoment.scale` up to here) two pictures may cover the screen side by side.
    static let groundGlides = 2.0
    static let groundStep = 1.0 / 20
    static let groundMargin = 1.03
    private static let groundShortest = 10
    /// The pictures' areas in screens: its own with the strip at the foot, a wider one, along the way, and all round.
    private static let groundShapes = [(1.0, 1.1), (1.25, 1.35), (1.5, 1.5), (1.1, 2.1), (1.75, 1.75)]
    private static let groundWider = [1.03, 1.1, 1.25, 1.35, 1.5, 1.7, 2.0, 2.4, 2.9, 3.5, 4.3]

    /// The pictures of the ground for all of the film's flights, in the order the film needs them: each covers the screen as
    /// long as it can, then the next one does; and each shows longer than that in the middle of a coarser one.
    public func groundShots() -> [FilmGroundShot] {
        guard edition == .journey, !calm else { return [] }
        let moments = groundMoments()
        var picks: [GroundPick] = [], index = 0
        while index < moments.count {
            let before = picks.last.flatMap { $0.last + 1 >= index ? $0 : nil }
            guard moments[index] != nil, let best = bestShot(from: index, of: moments, beside: before) else { index += 1; continue }
            picks.append(best)
            // The next one takes over at the last moment this one covers: no gap in between.
            index = best.last + 1 < moments.count && moments[best.last + 1] != nil ? max(best.last, index + 1) : best.last + 1
        }
        return picks.indices.map { shot($0, of: picks, moments: moments) }
    }

    /// Pick `index` with its times: how long before it covers the screen it already shows, and how long after.
    private func shot(_ index: Int, of picks: [GroundPick], moments: [GroundMoment?]) -> FilmGroundShot {
        let pick = picks[index], from = Double(pick.first) * Self.groundStep, until = Double(max(pick.last, pick.first + 1)) * Self.groundStep
        var shot = FilmGroundShot(camera: pick.camera, lens: pick.lens, from: from, until: until,
                                  flies: min((moments[min(pick.last, moments.count - 1)] ?? moments[pick.first])?.flies ?? until, until))
        if index > 0, picks[index - 1].last + 1 >= pick.first {
            let before = picks[index - 1], ratio = pick.coarseness / before.coarseness, softly = Int((FilmGroundCover.fade / Self.groundStep).rounded())
            shot.under = ratio > Self.groundNests
            let liesWithin = ratio < 1 / Self.groundNests
            var first = pick.first
            // In the middle of the one before: as long as that one shows larger than taken. Else only as long as it takes to come.
            while first > 0, pick.first - first < (liesWithin ? Self.groundLongestAhead : softly), let earlier = moments[first - 1],
                  let place = place(pick, at: earlier.camera), place.scale >= Self.groundSmallest,
                  liesWithin ? (self.place(before, at: earlier.camera)?.scale ?? 0) > Self.groundSharp || pick.first - first < softly
                      : groundPlace(pick.camera, taken: pick.lens, at: earlier.camera) != nil { first -= 1 }
            shot.fadesFrom = Double(first) * Self.groundStep
        }
        if index + 1 < picks.count, picks[index + 1].first <= pick.last + 1 {
            let next = picks[index + 1]
            var last = next.first
            // Side by side the two cover the screen until the next one does alone.
            while last < pick.last + 40, last < moments.count, let later = moments[last],
                  groundPlace(next.camera, taken: next.lens, at: later.camera) == nil { last += 1 }
            if next.coarseness / pick.coarseness > Self.groundNests {
                let softly = Int((FilmGroundCover.fade / Self.groundStep).rounded())
                while last + 1 < moments.count, let later = moments[last + 1], let place = place(pick, at: later.camera),
                      place.scale >= Self.groundSmallest, shows(pick, place),
                      last - next.first < softly || (self.place(next, at: later.camera)?.scale ?? 0) > Self.groundSharp { last += 1 }
            }
            shot.until = Double(last) * Self.groundStep
        }
        return shot
    }

    private struct GroundMoment {
        var time: Double
        var camera: FilmCamera
        var scale: Double
        /// When its flight ends.
        var flies: Double
    }

    private struct GroundPick {
        var camera: FilmCamera
        var lens: FilmLens
        /// The first and the last moment it covers.
        var first: Int
        var last: Int
        var coarseness: Double { camera.distance / lens.height }
    }

    /// The film's cameras in its flights, every `groundStep`, and as long after each as a picture may stay; nil in between.
    private func groundMoments() -> [GroundMoment?] {
        let speeds = (0...Int(duration / Self.groundStep)).map { groundSpeed(at: Double($0) * Self.groundStep) }
        let stays = Int(((FilmGroundCover.longestStay + FilmGroundCover.leaves) / Self.groundStep).rounded(.up))
        var flights: [(start: Double, end: Double)?] = Array(repeating: nil, count: speeds.count), start = 0
        while start < speeds.count {
            var end = start
            while end < speeds.count, (speeds[end] == nil) == (speeds[start] == nil) { end += 1 }
            // A short turn at a stop is no flight.
            if speeds[start] != nil, end - start >= Self.groundShortest {
                // Where the camera climbs on beyond any picture, they are gone before.
                let climbsOn = end < speeds.count && camera(at: Double(end) * Self.groundStep).distance > FilmLens.headingLimit
                let flies = climbsOn ? max(end - stays, start) : end
                for index in start..<min(end + stays, speeds.count) { flights[index] = (Double(start) * Self.groundStep, Double(flies) * Self.groundStep) }
            }
            start = end
        }
        return speeds.indices.map { index in
            let time = Double(index) * Self.groundStep
            // Landing close, the last one still goes softly where the camera is already lower than any picture is taken from.
            guard let flight = flights[index], canShowGround(at: time) || (time >= flight.end && lands(at: time) && frame(at: time).mapShows)
            else { return nil }
            let camera = camera(at: time), sinceStart = time - flight.start, toHandOver = flight.end + Self.groundHandsOver - time
            var scale = Self.groundLargestScale
            // Beside its start and its end the one from the film's own camera lies in the middle: around it a little more is fine.
            if sinceStart > Self.groundAround, toHandOver > Self.groundAround {
                scale = min(Self.groundScale + Self.groundScalePerZoom * zoomSpeed(at: time), scale)
            }
            if camera.distance < Self.groundStandsUp {
                // Where Apple's map is not drawn yet, the pictures go a little later.
                if toHandOver < 0 { scale = Self.groundLateScale }
                if sinceStart < FilmGroundCover.fade / 2 + 1e-6 || abs(toHandOver) <= Self.groundStep / 2 + 1e-6 { scale = Self.groundEdgeScale }
            }
            return GroundMoment(time: time, camera: camera, scale: scale, flies: flight.end)
        }
    }

    /// The picture that covers the screen longest from the moment `index` on, for the work it takes; as long as the one before
    /// still shows, with that one beside it.
    private func bestShot(from index: Int, of moments: [GroundMoment?], beside: GroundPick?) -> GroundPick? {
        var best: GroundPick?, most = 0.0
        let power = Self.groundPower
        for ahead in stride(from: 0, through: 120, by: 5) {
            guard index + ahead < moments.count, let then = moments[index + ahead] else { break }
            for (wide, tall) in Self.groundShapes {
                let taken = FilmLens(width: lens.width * wide, height: lens.height * tall)
                for wider in Self.groundWider {
                    let camera = Self.groundCamera(then.camera, wider: wider * tall)
                    var last = index - 1
                    while last + 1 < moments.count, let next = moments[last + 1] {
                        if let place = groundPlace(camera, taken: taken, at: next.camera) {
                            guard place.scale <= next.scale else { break }
                        } else {
                            guard let beside, together(beside, GroundPick(camera: camera, lens: taken, first: index, last: index), at: next) else { break }
                        }
                        last += 1
                    }
                    let worth = Double(last - index) / pow(wide * tall, power)
                    if worth > most { best = GroundPick(camera: camera, lens: taken, first: index, last: last); most = worth }
                }
            }
        }
        return best
    }

    /// Where the picture lies, with a little more than the screen covered: the film turns its camera at a stop by a few
    /// points (`FilmAim`), and a corner must not come bare.
    private func groundPlace(_ shot: FilmCamera, taken: FilmLens, at camera: FilmCamera) -> FilmGroundPlace? {
        var wider = camera
        wider.distance *= Self.groundMargin
        guard FilmGroundPlace(shot: shot, taken: taken, camera: wider, lens: lens) != nil else { return nil }
        return FilmGroundPlace(shot: shot, taken: taken, camera: camera, lens: lens)
    }

    /// Whether the two pictures side by side cover the screen, both sharp enough: every point of its edge lies in one of them
    /// (then every point inside does too: where neither reaches, a wedge would be open to the edge).
    private func together(_ one: GroundPick, _ other: GroundPick, at moment: GroundMoment) -> Bool {
        guard moment.scale <= Self.groundGlides, let first = place(one, at: moment.camera), let second = place(other, at: moment.camera),
              max(first.scale, second.scale) <= moment.scale else { return false }
        return Self.groundEdges.allSatisfy { x, y in
            max(first.opacity(x: x * lens.width, y: y * lens.height, taken: one.lens),
                second.opacity(x: x * lens.width, y: y * lens.height, taken: other.lens)) > 0.98
        }
    }

    /// Whether anything of the pick still lies on the screen: gliding, the film leaves it behind.
    private func shows(_ pick: GroundPick, _ place: FilmGroundPlace) -> Bool {
        for size in [1, 0.5] {
            for (x, y) in Self.groundEdges {
                let at = (x: 0.5 + (x - 0.5) * size, y: 0.5 + (y - 0.5) * size)
                if place.opacity(x: at.x * lens.width, y: at.y * lens.height, taken: pick.lens) > 0.02 { return true }
            }
        }
        return false
    }

    private static let groundEdges: [(Double, Double)] = stride(from: -0.02, through: 1.03, by: 0.13).flatMap { at in
        [(at, -0.02), (at, 1.02), (-0.02, at), (1.02, at)]
    }

    /// Where the pick lies, also where the screen reaches beyond it.
    private func place(_ pick: GroundPick, at camera: FilmCamera) -> FilmGroundPlace? {
        FilmGroundPlace(shot: pick.camera, taken: pick.lens, camera: camera, lens: lens, beyond: .infinity)
    }

    /// The film's camera `wider` times farther away, tilted no more than Apple's map tilts there.
    private static func groundCamera(_ camera: FilmCamera, wider: Double) -> FilmCamera {
        var camera = camera
        camera.distance *= wider
        camera.pitch = min(camera.pitch, max(FilmLens.maximumPitch(at: camera.distance) - 1, 0))
        return camera
    }

    /// How fast the camera zooms at `time`, in halvings or doublings per second, while it flies over a map that shows, high
    /// enough for pictures of the ground (`groundFrom`) and not yet landing (`groundLands`); nil else.
    func groundSpeed(at time: Double) -> Double? {
        guard canShowGround(at: time) else { return nil }
        let step = 0.05, now = camera(at: time)
        let before = camera(at: time - step), after = camera(at: time + step)
        let rises = log2(after.distance / before.distance) / (2 * step)
        let along = GeoMath.distance(before.center, after.center) / (now.distance * FilmLens.extentPerDistance) / (2 * step)
        if now.distance < Self.groundLands, rises < 0.15, lands(at: time) { return nil }
        return abs(rises) > 0.15 || along > 0.05 ? abs(rises) : nil
    }

    /// How fast the camera zooms at `time`, in halvings or doublings per second.
    private func zoomSpeed(at time: Double) -> Double {
        abs(log2(camera(at: time + 0.05).distance / camera(at: time - 0.05).distance)) / 0.1
    }

    /// Whether the camera came down to where it is from above `groundLands` within the last seconds.
    private func lands(at time: Double) -> Bool {
        stride(from: 0.0, through: 4, by: 0.25).contains { camera(at: time - $0).distance > max(camera(at: time).distance * 1.3, Self.groundLands) }
    }

    private func canShowGround(at time: Double) -> Bool {
        (Self.groundFrom...FilmLens.headingLimit).contains(camera(at: time).distance) && frame(at: time).mapShows
    }
}
