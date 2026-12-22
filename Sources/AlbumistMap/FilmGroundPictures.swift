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
    /// It was taken from the film's own camera where the pictures and Apple's map go into one another: no coarser one lies over it.
    public var meets: Bool

    public init(camera: FilmCamera, lens: FilmLens, from: Double, until: Double, fadesFrom: Double? = nil, flies: Double? = nil,
                under: Bool = false, meets: Bool = false) {
        self.camera = camera
        self.lens = lens
        self.from = from
        self.until = until
        self.fadesFrom = fadesFrom ?? from
        self.flies = flies ?? until
        self.under = under
        self.meets = meets
    }

    /// Metres of ground per point of the picture, as a measure: smaller is nearer and sharper.
    public var coarseness: Double { camera.distance / lens.height }
}

/// A picture as `TripFlight.groundShots` picks it: from where, how large, and in which moments it covers the screen.
private struct FilmGroundPick {
    /// Whether it covers the screen, or lies over the ones that do where Apple's map and they go into one another: as the flight
    /// sets off, as it lands, and where the map comes late.
    enum Role { case covers, setsOff, lands, landsLate }

    var camera: FilmCamera
    var lens: FilmLens
    /// The first and the last moment it covers.
    var first: Int
    var last: Int
    var role = Role.covers
    var coarseness: Double { camera.distance / lens.height }

    /// Whether it lies under the one before: it was taken from farther away.
    func lies(under before: FilmGroundPick) -> Bool {
        before.role == .setsOff || role == .covers && coarseness / before.coarseness > TripFlight.groundNests
    }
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
    /// Where Apple's map and the pictures go into one another, one from the film's own camera then lies over them, taken from
    /// hardly farther away: from farther, hills and houses lie elsewhere in it and show twice (recording 51004133288, at 1.4 to
    /// 1.8 times the distance: Florence and Montepulciano for 0.15 s). It leaves the screen's edges to the one around it.
    static let groundMeets = 1.05
    private static let groundMeetsShape = (1.25, 1.1)
    /// From farther up than this, hills and houses lie where the flat ground has them, to a point or two.
    static let groundStandsUp = 40_000.0
    /// The middle of going over to Apple's map after the flight (`FilmGroundCover`), if it stands drawn at once and if it comes late.
    static let groundHandsOver = FilmGroundCover.settles + FilmGroundCover.leaves / 2
    static let groundHandsOverLate = FilmGroundCover.longestStay + FilmGroundCover.leaves / 2
    /// Coming down faster than this (halvings a second) each of the two has its own picture; else one between them fits both.
    static let groundFastLanding = 1.2
    /// This long after a flight's start and before its end a picture may show at its largest: the one from the film's own
    /// camera lies over it.
    static let groundAround = 0.4
    /// A picture this much coarser or finer than the one before lies around it or in its middle.
    static let groundNests = 1.3
    /// A nearer picture lies in the middle of the one around it while it shows at least this large (of its own size).
    static let groundSmallest = 0.5
    /// Landing, the one that meets Apple's map comes smaller, so it is there wholly before the map shows through: in 3D the camera
    /// sinks by a tenth in 0.05 s.
    static let groundLandsSmallest = 0.36
    /// A picture comes small in the middle or from beyond the screen's edge, and leaves the same way, so two never go into one
    /// another all over the screen; this many moments at most.
    static let groundLongestBeside = 60
    /// The work a picture is: its area to this power (the snapshotter takes 0.5 s for a screen, 1.3 for three of them; more
    /// than its area, as larger ones also lie unpacked longer).
    static let groundPower = 1.1
    /// Gliding (`GroundMoment.scale` up to here) two pictures may cover the screen side by side.
    static let groundGlides = 2.0
    static let groundStep = 1.0 / 20
    /// The moments a picture takes to come or go.
    static let groundSoftly = Int((FilmGroundCover.fade / groundStep).rounded())
    static let groundMargin = 1.03
    /// The pictures' areas in screens: its own with the strip at the foot, a wider one, along the way, and all round.
    private static let groundShapes = [(1.0, 1.1), (1.25, 1.35), (1.5, 1.5), (1.1, 2.1), (1.75, 1.75)]
    private static let groundWider = [1.03, 1.1, 1.25, 1.35, 1.5, 1.7, 2.0, 2.4, 2.9, 3.5, 4.3]

    /// The pictures of the ground for all of the film's flights, in the order the film needs them: each covers the screen as
    /// long as it can, then the next one does; and each shows longer than that in the middle of a coarser one. `fans`: the stops
    /// whose photos lie over the map as the fan (`fans(_:photos:)`): the flight after one sets off turned (`openCamera`).
    public func groundShots(fans: Set<Int> = []) -> [FilmGroundShot] {
        guard edition == .journey, !calm else { return [] }
        let way = FilmGroundWay(self, fans: fans), moments = way.moments()
        var picks: [FilmGroundPick] = [], index = 0
        while index < moments.count {
            let before = picks.last.flatMap { $0.last + 1 >= index ? $0 : nil }
            guard moments[index] != nil, let best = bestShot(from: index, of: moments, beside: before) else { index += 1; continue }
            picks.append(best)
            // The next one takes over at the last moment this one covers: no gap in between.
            index = best.last + 1 < moments.count && moments[best.last + 1] != nil ? max(best.last, index + 1) : best.last + 1
        }
        picks = meeting(picks, way, moments: moments)
        return picks.indices.map { shot($0, of: picks, moments: moments) }
    }

    /// The picks with those from the film's own camera where the pictures come over Apple's map and where they go again.
    private func meeting(_ picks: [FilmGroundPick], _ way: FilmGroundWay, moments: [FilmGroundWay.Moment?]) -> [FilmGroundPick] {
        let (wide, tall) = Self.groundMeetsShape
        func pick(at index: Int, _ role: FilmGroundPick.Role, first: Int, last: Int) -> FilmGroundPick? {
            guard moments.indices.contains(index), let then = moments[index], then.camera.distance < Self.groundStandsUp else { return nil }
            let taken = seen.picture(wide, tall)
            return FilmGroundPick(camera: Self.groundCamera(then.camera, wider: Self.groundMeets), lens: taken, first: first, last: last, role: role)
        }
        var met: [FilmGroundPick] = []
        for (index, one) in picks.enumerated() {
            var one = one
            let isFirst = one.first == 0 || moments[one.first - 1] == nil
            if isFirst, let start = pick(at: one.first + Self.groundSoftly / 2, .setsOff, first: one.first, last: one.first) {
                met.append(start)
                one.first += 1
                one.last = max(one.last, one.first)
            }
            met.append(one)
            // The flight's last one: Apple's map takes over a moment after it.
            guard index + 1 == picks.count || picks[index + 1].first > one.last + 1, let flies = moments[one.last]?.flies else { continue }
            func lands(after seconds: Double, _ role: FilmGroundPick.Role) {
                let hands = min(Int(((flies + seconds) / Self.groundStep).rounded()), one.last)
                guard Double(hands) * Self.groundStep > flies, let lands = pick(at: hands, role, first: hands, last: one.last) else { return }
                // One that covers only from then on would lie there for nothing.
                if let before = met.last, before.first >= hands, before.role == .covers, !isFirst { met.removeLast() }
                if met.last.map({ $0.first < hands }) ?? true { met.append(lands) }
            }
            if way.zoomSpeed(at: Int(((flies + Self.groundHandsOver) / Self.groundStep).rounded())) > Self.groundFastLanding {
                lands(after: Self.groundHandsOver, .lands)
                lands(after: Self.groundHandsOverLate, .landsLate)
            } else {
                lands(after: (Self.groundHandsOver + Self.groundHandsOverLate) / 2, .lands)
            }
        }
        return met
    }

    /// Pick `index` with its times: how long before it covers the screen it already shows, and how long after.
    private func shot(_ index: Int, of picks: [FilmGroundPick], moments: [FilmGroundWay.Moment?]) -> FilmGroundShot {
        let pick = picks[index], from = Double(pick.first) * Self.groundStep, until = Double(max(pick.last, pick.first + 1)) * Self.groundStep
        var shot = FilmGroundShot(camera: pick.camera, lens: pick.lens, from: from, until: until,
                                  flies: min((moments[min(pick.last, moments.count - 1)] ?? moments[pick.first])?.flies ?? until, until),
                                  meets: pick.role != .covers)
        if index > 0, picks[index - 1].last + 1 >= pick.first {
            shot.under = pick.lies(under: picks[index - 1])
            var first = pick.first
            // Over the one before: from when it shows small in its middle or comes in from the edge. Under it: as long as it takes to
            // come. The one for a late map: when that is late.
            let late = Int(((Self.groundHandsOverLate - FilmGroundCover.longestStay) / Self.groundStep).rounded(.down)) + Self.groundSoftly
            let ahead = shot.under ? Self.groundSoftly : pick.role == .landsLate ? late : Self.groundLongestBeside
            while first > 0, pick.first - first < ahead, let earlier = moments[first - 1],
                  shot.under ? groundPlace(pick.camera, taken: pick.lens, at: earlier.camera) != nil : stays(pick, at: earlier.camera) { first -= 1 }
            shot.fadesFrom = Double(first) * Self.groundStep
        }
        if index + 1 < picks.count, picks[index + 1].first <= pick.last + 1 {
            let next = picks[index + 1]
            var last = next.first
            // Side by side the two cover the screen until the next one does alone.
            while last < pick.last + 40, last < moments.count, let later = moments[last],
                  groundPlace(next.camera, taken: next.lens, at: later.camera) == nil { last += 1 }
            // Over the next one: until it is small in its middle or beyond the edge.
            while next.lies(under: pick), last + 1 < moments.count, last - next.first < Self.groundLongestBeside, let later = moments[last + 1],
                  stays(pick, at: later.camera) { last += 1 }
            shot.until = Double(last) * Self.groundStep
        }
        return shot
    }

    /// The picture that covers the screen longest from the moment `index` on, for the work it takes; as long as the one before
    /// still shows, with that one beside it.
    private func bestShot(from index: Int, of moments: [FilmGroundWay.Moment?], beside: FilmGroundPick?) -> FilmGroundPick? {
        var best: FilmGroundPick?, most = 0.0
        let power = Self.groundPower
        for ahead in stride(from: 0, through: 120, by: 5) {
            guard index + ahead < moments.count, let then = moments[index + ahead] else { break }
            for (wide, tall) in Self.groundShapes {
                let taken = seen.picture(wide, tall)
                for wider in Self.groundWider {
                    let camera = Self.groundCamera(then.camera, wider: wider * tall)
                    var last = index - 1
                    while last + 1 < moments.count, let next = moments[last + 1] {
                        if let place = groundPlace(camera, taken: taken, at: next.camera) {
                            guard place.scale <= next.scale else { break }
                        } else {
                            guard let beside, together(beside, FilmGroundPick(camera: camera, lens: taken, first: index, last: index), at: next) else { break }
                        }
                        last += 1
                    }
                    let worth = Double(last - index) / pow(wide * tall, power)
                    if worth > most { best = FilmGroundPick(camera: camera, lens: taken, first: index, last: last); most = worth }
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
        guard FilmGroundPlace(shot: shot, taken: taken, camera: wider, lens: seen) != nil else { return nil }
        return FilmGroundPlace(shot: shot, taken: taken, camera: camera, lens: seen)
    }

    /// Whether the two pictures side by side cover the screen, both sharp enough: every point of its edge lies in one of them
    /// (then every point inside does too: where neither reaches, a wedge would be open to the edge).
    private func together(_ one: FilmGroundPick, _ other: FilmGroundPick, at moment: FilmGroundWay.Moment) -> Bool {
        guard moment.scale <= Self.groundGlides, let first = place(one, at: moment.camera), let second = place(other, at: moment.camera),
              max(first.scale, second.scale) <= moment.scale else { return false }
        return Self.groundEdges.allSatisfy { x, y in
            max(first.opacity(x: x * lens.width, y: y * lens.height, taken: one.lens),
                second.opacity(x: x * lens.width, y: y * lens.height, taken: other.lens)) > 0.98
        }
    }

    /// Whether the pick still shows beside another one: not too small, not far larger than taken (the camera comes down again: the
    /// picture from up there would lie there at hundreds of times its size), and on the screen.
    private func stays(_ pick: FilmGroundPick, at camera: FilmCamera) -> Bool {
        guard let place = place(pick, at: camera) else { return false }
        let smallest = pick.role == .lands || pick.role == .landsLate ? Self.groundLandsSmallest : Self.groundSmallest
        return (smallest...Self.groundLargestScale).contains(place.scale) && shows(pick, place)
    }

    /// Whether anything of the pick still lies on the screen: gliding, the film leaves it behind.
    private func shows(_ pick: FilmGroundPick, _ place: FilmGroundPlace) -> Bool {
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
    private func place(_ pick: FilmGroundPick, at camera: FilmCamera) -> FilmGroundPlace? {
        FilmGroundPlace(shot: pick.camera, taken: pick.lens, camera: camera, lens: seen, beyond: .infinity)
    }

    /// The screen as Apple's map shows it: the pictures lie on that map, and Apple takes them with the same lens.
    private var seen: FilmLens { lens.apple }

    /// The film's camera `wider` times farther away, tilted no more than Apple's map tilts there.
    private static func groundCamera(_ camera: FilmCamera, wider: Double) -> FilmCamera {
        var camera = camera
        camera.distance *= wider
        camera.pitch = min(camera.pitch, max(FilmLens.maximumPitch(at: camera.distance) - 1, 0))
        return camera
    }
}
