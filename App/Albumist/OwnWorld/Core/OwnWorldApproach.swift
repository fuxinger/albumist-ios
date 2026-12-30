#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistMap

/// Where a person stood with the phone and how it was held, as the rules found it out (`LandingVerdict`).
struct OwnWorldPose: Hashable, Sendable {
    var place: GeoCoordinate
    /// Metres above the sea.
    var eye: Double
    /// Degrees from the true north.
    var direction: Double
    var camera: LandingCamera
    /// The upright photo's width as a share of its height.
    var shape: Double

    /// The tangent of half the angle the photo's width covers.
    var halfWidth: Double { min(shape, 1) / 2 / camera.focal }
}

/// The way of the film's camera from its flight to the very spot where a photo was taken, and out again (A272, Fuchs 30.12.2026: „Ja, so
/// einbauen“). Long before, and slowly, it goes round the place until it sees it from behind the person; then it glides down over their shoulder
/// and comes to rest, like a feather. While the photo is there it stands quite still, only the picture comes a little closer; then it draws back
/// and up into the film's own flight. All of it is reckoned once, before the film starts, and tried against the ground: where it would touch it or
/// have to hurry, the film ends softly in that photo.
struct OwnWorldApproach: Sendable {
    /// The film's times.
    struct Times: Hashable, Sendable {
        /// The camera begins to go round the place, and leaves its flight.
        var turns: Double
        var leaves: Double
        var stands: Double
        var goes: Double
        /// It is back on its flight, and looks its way again.
        var back: Double
        var settles: Double

        /// - Parameter before: when the photo before has let the camera go; nil: the photo there is a card, and the map behind it out of focus.
        /// Nil where the film has no time for it.
        init?(_ flight: TripFlight, stop: Int, before: Double? = nil) {
            guard flight.visits.indices.contains(stop) else { return nil }
            let visit = flight.visits[stop], first = stop == 0, start = flight.start
            // The film opens close above its first stop: there the photo waits a little.
            stands = visit.open + (first ? OwnWorldApproach.later : 0)
            goes = visit.closed - OwnWorldApproach.before
            turns = first ? start - 1_000 : before ?? flight.visits[stop - 1].open + OwnWorldApproach.unseen
            // Out of the photo before it goes up first, and only then across.
            leaves = max(stands - OwnWorldApproach.coming, turns + OwnWorldApproach.rising, start)
            back = min(goes + OwnWorldApproach.leaving, flight.duration)
            settles = flight.visits.indices.contains(stop + 1) ? flight.visits[stop + 1].open : min(back + 2, flight.duration)
            guard stands - leaves >= OwnWorldApproach.shortest, back - goes >= OwnWorldApproach.shortest, goes - stands >= 2.5 else { return nil }
        }
    }

    /// Why the film does not fly there after all.
    enum Problem: String, Codable, Sendable {
        case noTime = "no time", cut = "a cut on the way", ground = "the ground is in the way", hurry = "too fast"
    }

    /// Seconds: the way in and out at most, and at least; the photo begins to go so long before its place in the film ends; so long after a card
    /// began to grow the map behind it is out of focus; so much later than at the others the film stands at its first stop; and so long it rises
    /// out of a photo before it sets off for the next.
    static let coming = 7.0, leaving = 4.6, shortest = 3.6, before = 0.5, unseen = 1.4, later = 1.5, rising = 1.5
    /// The photo is that much wider than the screen as the camera comes to rest, and as it goes.
    static let widths = (stands: 1.002, goes: 1.041)
    /// Metres from the eye to the point its row names, at the photo's spot: near, for the page loads its finest maps around that point.
    static let near = 60.0
    /// Metres above the spot from which on it no longer slows down with its height, but for coming to rest.
    static let settling = 40.0
    /// The eye stays so many metres above the ground on its way, less only close to the spot.
    static let clearance = 35.0
    /// Degrees a second the camera turns at most, and how many of its heights above the ground it goes in a second (seen through a narrow lens).
    /// The film Fuchs said yes to reaches 12 and 3.3.
    static let turn = 45.0, haste = 4.0

    let times: Times
    let pose: OwnWorldPose
    let first: Int
    private let plain: OwnWorldEye.Plain
    private let screen: OwnWorldEye.Screen
    /// The film's own rows, gone round the place.
    private let flight: [OwnWorldTrack.Row]
    /// The eye at every one of them, on the film's own flight, and on this way before it minds the ground.
    private let own: [OwnWorldEye]
    private var eyes: [OwnWorldEye]

    /// Every so many rows the ground's height is asked for.
    private static let stride = 6

    init(_ pose: OwnWorldPose, times: Times, track: OwnWorldTrack, lens: FilmLens) {
        (self.pose, self.times) = (pose, times)
        (plain, screen) = (OwnWorldEye.Plain(pose.place), OwnWorldEye.Screen(lens))
        first = max(Int(((times.turns - track.start) * OwnWorldTrack.rate).rounded(.up)), 0)
        let last = min(Int((times.settles - track.start) * OwnWorldTrack.rate), track.rows.count - 1)
        let plain = plain, screen = screen
        flight = Self.round(Array(track.rows[first...max(first, last)]), pose, times) { [first] in track.start + Double(first + $0) / OwnWorldTrack.rate }
        own = flight.map { OwnWorldEye($0, on: plain, screen: screen) }
        eyes = own
        glide(track.start)
    }

    // MARK: The way

    /// 0 to 1, setting off and coming to rest without a jerk.
    private static func ease(_ time: Double, _ from: Double, _ till: Double) -> Double {
        let part = min(max((time - from) / max(till - from, 0.01), 0), 1)
        return part * part * part * (part * (part * 6 - 15) + 10)
    }

    /// The same, but never faster than half as fast again as on the whole.
    private static func calm(_ time: Double, _ from: Double, _ till: Double) -> Double {
        let part = min(max((time - from) / max(till - from, 0.01), 0), 1)
        return part * part * (3 - 2 * part)
    }

    /// 0 at both ends, with its speed, and 1 between them: room above the ground.
    private static func arch(_ share: Double) -> Double {
        let part = min(max(share, 0), 1)
        return part * part * part * (1 - part) * (1 - part) * 28.935
    }

    private func time(_ index: Int, _ start: Double) -> Double { start + Double(first + index) / OwnWorldTrack.rate }

    /// The camera keeps looking at the same place, and goes round it until it looks the way the photo does.
    private static func round(_ flight: [OwnWorldTrack.Row], _ pose: OwnWorldPose, _ times: Times, time: (Int) -> Double) -> [OwnWorldTrack.Row] {
        guard let begins = flight.first?.heading, let ends = flight.last?.heading else { return flight }
        // The short way round, from where it looks at either end.
        let headings = (comes: begins + FilmCamera.turn(from: begins, to: pose.direction), goes: ends + FilmCamera.turn(from: ends, to: pose.direction))
        return flight.enumerated().map { index, row in
            let time = time(index), comes = time <= times.stands
            let share = comes ? calm(time, times.turns, times.stands - 1.5) : 1 - calm(time, times.goes + 0.5, times.settles)
            var row = row
            row.heading += ((comes ? headings.comes : headings.goes) - row.heading) * share
            return row
        }
    }

    /// The camera that shows the photo as wide as the screen.
    private func standing(at time: Double) -> OwnWorldEye {
        let radians = Double.pi / 180, share = Self.ease(time, times.stands - 0.8, times.goes + 0.4)
        let width = Self.widths.stands + (Self.widths.goes - Self.widths.stands) * share
        return OwnWorldEye(spot: SIMD3(0, 0, pose.eye), heading: pose.direction * radians, pitch: (90 + pose.camera.pitch) * radians,
                           roll: pose.camera.roll * radians, slope: pose.halfWidth / width * screen.height / screen.width, distance: Self.near)
    }

    /// How much of the photo's camera there is at one moment, in each part of it.
    private struct Shares {
        var across = 0.0, down = 0.0, tilt = 0.0, field = 0.0, lean = 0.0, arch = 0.0
    }

    /// Nil: the camera is on its own flight.
    private func shares(at time: Double) -> Shares? {
        guard time > times.leaves, time < times.back else { return nil }
        if time < times.stands {
            let from = times.leaves, till = times.stands, middle = (from + till) / 2
            return Shares(across: Self.ease(time, from, till - 0.3), down: Self.ease(time, from + 0.4, till), tilt: Self.ease(time, from, till - 0.4),
                          field: Self.ease(time, from, till - 0.5), lean: Self.ease(time, middle, till - 0.2), arch: Self.arch((time - from) / (till - from)))
        }
        guard time > times.goes else { return Shares(across: 1, down: 1, tilt: 1, field: 1, lean: 1) }
        let from = times.goes, till = times.back, middle = (from + till) / 2
        return Shares(across: 1 - Self.ease(time, from, till), down: 1 - Self.ease(time, from, till - 0.4), tilt: 1 - Self.ease(time, from + 0.2, till),
                      field: 1 - Self.ease(time, from, till - 0.4), lean: 1 - Self.ease(time, from, middle), arch: Self.arch((till - time) / (till - from)))
    }

    private mutating func glide(_ start: Double) {
        func mix(_ from: Double, _ till: Double, _ part: Double) -> Double { from + (till - from) * part }
        for index in eyes.indices {
            let time = time(index, start), own = own[index]
            guard let share = shares(at: time) else { continue }
            var eye = standing(at: time)
            // The nearer the ground, the slower: every second it loses the same part of its height.
            let steps = log(1 + max(own.spot.z - eye.spot.z, 1) / Self.settling)
            func left(_ share: Double) -> Double { (exp(steps * (1 - share)) - 1) / (exp(steps) - 1) }
            eye.spot.x = own.spot.x * left(share.across)
            eye.spot.y = own.spot.y * left(share.across)
            eye.spot.z += (own.spot.z - eye.spot.z) * left(share.down)
            eye.heading = own.heading
            eye.pitch = mix(own.pitch, eye.pitch, share.tilt)
            eye.roll = mix(own.roll, eye.roll, share.lean)
            eye.slope = exp(mix(log(own.slope), log(eye.slope), share.field))
            eye.distance = exp(mix(log(own.distance), log(eye.distance), share.down))
            eyes[index] = eye
        }
    }

    // MARK: Over the ground

    /// Where the ground's height has to be known, the photo's own spot first.
    var places: [GeoCoordinate] {
        [pose.place] + Swift.stride(from: 0, to: eyes.count, by: Self.stride).map { plain.place(SIMD2(eyes[$0].spot.x, eyes[$0].spot.y)) }
    }

    struct Failure: Error, Hashable {
        var problem: Problem
        var most = Most()
    }

    /// How fast it gets: degrees a second, and heights above the ground a second.
    struct Most: Hashable, Sendable {
        var turn = 0.0
        var haste = 0.0
    }

    /// The film with this way in it. `heights`: metres above the sea at `places`.
    func flown(_ track: OwnWorldTrack, heights: [Double]) -> Result<OwnWorldTrack, Failure> {
        guard heights.count == places.count, heights.allSatisfy(\.isFinite) else { return .failure(Failure(problem: .ground)) }
        guard !jumps(track.start) else { return .failure(Failure(problem: .cut)) }
        guard let (rows, most) = way(track.start, heights) else { return .failure(Failure(problem: .ground)) }
        guard most.turn <= Self.turn, most.haste <= Self.haste else { return .failure(Failure(problem: .hurry, most: most)) }
        var flown = track
        return flown.fly(rows, from: first) ? .success(flown) : .failure(Failure(problem: .cut, most: most))
    }

    /// Nil: the ground is in the way.
    func way(_ start: Double, _ heights: [Double]) -> (rows: [OwnWorldTrack.Row], most: Most)? {
        guard let lifts = lifts(heights, start) else { return nil }
        var way = eyes, rows = flight
        for index in way.indices {
            let time = time(index, start)
            guard let share = shares(at: time) else { continue }
            way[index].spot.z += share.arch * (time < times.stands ? lifts.comes : lifts.goes)
            rows[index] = way[index].row(on: plain, screen: screen)
        }
        return (rows, most(way, heights, start))
    }

    private struct Lifts {
        var comes = 0.0, goes = 0.0
    }

    /// So many metres the way has to arch higher to stay clear of the ground; nil: it never would.
    private func lifts(_ heights: [Double], _ start: Double) -> Lifts? {
        // The eye stands above the ground as it is drawn, or the picture would be black.
        guard pose.eye > heights[0] + 1 else { return nil }
        var lifts = Lifts()
        for (number, height) in heights.dropFirst().enumerated() {
            let index = number * Self.stride, eye = eyes[index], away = hypot(eye.spot.x, eye.spot.y), time = time(index, start)
            // Coming from the photo before the film itself flies lower than that.
            let need = height + min(0.8 + away * 0.3, Self.clearance, (own[index].spot.z - height) * 0.5) - eye.spot.z
            // Close to the spot the ground is the one the person stood on.
            guard need > 0, away > 3, let arch = shares(at: time)?.arch else { continue }
            guard arch > 0.02, need / arch < 700 else { return nil }
            if time < times.stands { lifts.comes = max(lifts.comes, need / arch) } else { lifts.goes = max(lifts.goes, need / arch) }
        }
        return lifts
    }

    private func most(_ way: [OwnWorldEye], _ heights: [Double], _ start: Double) -> Most {
        var most = Most()
        for index in way.indices.dropFirst() {
            let one = way[index - 1], two = way[index], turned = (one.ahead * two.ahead).sum()
            most.turn = max(most.turn, acos(min(turned, 1)) * 180 / .pi * OwnWorldTrack.rate)
            guard shares(at: time(index, start)) != nil else { continue }
            let step = two.spot - one.spot, speed = (step * step).sum().squareRoot() * OwnWorldTrack.rate
            let above = two.spot.z - heights[min(1 + index / Self.stride, heights.count - 1)]
            most.haste = max(most.haste, speed / max(above, 25) * (0.5 / max(two.slope, 0.5)))
        }
        return most
    }

    /// The film cuts where nothing shows of the map; a way through that would jump.
    private func jumps(_ start: Double) -> Bool {
        own.indices.dropFirst().contains { index in
            let step = own[index].spot - own[index - 1].spot
            return shares(at: time(index, start)) != nil && (step * step).sum().squareRoot() > max(80, abs(own[index].spot.z - pose.eye) * 0.1)
        }
    }
}
#endif
