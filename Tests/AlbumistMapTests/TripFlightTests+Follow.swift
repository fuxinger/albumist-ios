import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Mac proof 2.12.2026 (run 46913002680): the map had drawn everything, and still each stop landed 102 to 368 points
/// above the middle (Fuchs, 16:09: "Die zweite Station ist sich zu weit oben. Sollte schon immer mittig sein"), though
/// under the cover the same views had shown each stop in the middle. While the camera flies, Apple's map aims far under
/// the ground it draws (about 400 to 1,160 m at the landings); the tests' map (`AppleMap`) aimed only where the film had
/// measured under the cover, so no test let Apple's height change while the map shows the film (gap closed here).
extension TripFlightTests {
    /// How far Apple's map aims off the ground it draws while it shows the film's camera, `flying` seconds after it began
    /// to (metres, negative: under the ground).
    enum Off: CustomStringConvertible {
        /// The same all the time.
        case steady(Double)
        /// Off more and more, up to this (as the line's end ran up the screen on the fifth recording).
        case growing(Double)
        /// This share of the distance it is given, at most 1,200 m (the farther away, the more off).
        case byDistance(Double)
        /// Right, then off by this at once, a second after the map began to show the film.
        case step(Double)
        /// Swinging around this by a third of it every 4 seconds.
        case swinging(Double)
        /// Off by these near each stop (the seventh proof's landings: 400 to 1,160 m under the ground), in between by
        /// all of them, weighted by how near each stop is.
        case perStop([Double])

        func metres(flying: Double, given: FilmCamera, stops: [TripFlight.Stop]) -> Double {
            switch self {
            case .steady(let metres): metres
            case .growing(let metres): metres * (1 - exp(-flying / 2.5))
            case .byDistance(let share): -min(share * given.distance, 1_200)
            case .step(let metres): flying >= 1 ? metres : 0
            case .swinging(let metres): metres * (1 + sin(2 * .pi * flying / 4) / 3)
            case .perStop(let offs): Self.near(given.center, offs: offs, stops: stops)
            }
        }

        /// The `offs` near `stops`, weighted by how near `point` is to each.
        static func near(_ point: GeoCoordinate, offs: [Double], stops: [TripFlight.Stop]) -> Double {
            let weighted = zip(stops, offs).map { stop, off in (weight: 1 / max(pow(GeoMath.distance(point, stop.coordinate), 2), 1), off: off) }
            return weighted.reduce(0) { $0 + $1.weight * $1.off } / weighted.reduce(0) { $0 + $1.weight }
        }

        /// How close to the middle each stop lands, in shares of the screen: within a hundredth; when Apple's height
        /// swings by 350 m a second, the correction follows a moment late.
        var landing: Double { if case .swinging = self { 0.03 } else { 0.01 } }
        /// Whether Apple's height changes at once.
        var isSudden: Bool { if case .step = self { true } else { false } }

        var description: String {
            switch self {
            case .steady(let metres): "steady \(Int(metres)) m"
            case .growing(let metres): "growing to \(Int(metres)) m"
            case .byDistance(let share): "\(share) of the distance under"
            case .step(let metres): "a step of \(Int(metres)) m"
            case .swinging(let metres): "swinging around \(Int(metres)) m"
            case .perStop(let offs): "\(offs.map(Int.init)) m near the stops"
            }
        }
    }

    /// Apple's map: it draws the ground between the stops with hills (`hills` metres high, none at the stops), and aims
    /// at that ground smoothed over `smoothing` metres around the centre it is given, off by `still` near each stop (as
    /// `FilmAim` measures under the cover) and, while it shows the film's camera, by `off` as well.
    struct FlyingMap {
        let flight: TripFlight
        var off: Off
        var still: [Double] = []
        var hills = 300.0
        var smoothing = 1_500.0
        /// Points the map draws the point the camera looks at off where it lies, where a point on the screen stands for
        /// more than 100 m of height (the third wow draft's Mac proof, run 46964459803: 2.5 to 15.8 points, 53 to 230 km
        /// away; negative: above the middle).
        var farOff = 0.0

        func ground(_ point: GeoCoordinate) -> Double {
            var weights = 0.0, sum = 0.0, nearest = Double.infinity
            for stop in flight.stops {
                let distance = GeoMath.distance(point, stop.coordinate)
                let weight = 1 / max(distance * distance, 1)
                weights += weight
                sum += weight * stop.height
                nearest = min(nearest, distance)
            }
            let wave = sin(.pi * nearest / 1_500)
            return sum / weights + hills * wave * wave
        }

        /// The ground Apple's height follows: the drawn ground averaged over `point` and four points `smoothing` around it.
        func smoothed(_ point: GeoCoordinate) -> Double {
            guard smoothing > 0 else { return ground(point) }
            let around = AzimuthalEquidistantProjection(center: point)
            let sides = [(1.0, 0.0), (-1, 0), (0, 1), (0, -1)].map { ground(around.unproject(x: $0.0 * smoothing, y: $0.1 * smoothing)) }
            return (ground(point) + sides.reduce(0, +)) / 5
        }

        func stillLift(_ point: GeoCoordinate) -> Double {
            zip(flight.stops, still).reduce(0) { sum, pair in
                let share = GeoMath.distance(point, pair.0.coordinate) / 3_000
                return sum + pair.1 * exp(-share * share)
            }
        }

        /// The camera the map takes for `given`, `flying` seconds after it began to show the film's camera (nil: the
        /// cover, a photo or the hidden map's views).
        func taken(_ given: FilmCamera, flying: Double?) -> FilmCamera {
            var camera = given
            camera.aim = smoothed(given.center) + stillLift(given.center)
                + (flying.map { off.metres(flying: $0, given: given, stops: flight.stops) } ?? 0)
            return camera
        }

        /// Points under the middle at which the map draws `point` on its ground through `camera` (`atSea`: a marker it
        /// has not lifted onto its ground yet).
        func below(_ point: GeoCoordinate, camera: FilmCamera, atSea: Bool = false) -> Double? {
            flight.lens.project(point, height: atSea ? 0 : ground(point), camera: camera).map { $0.y - flight.lens.height / 2 }
        }
    }

    /// What a film played against a `FlyingMap` showed.
    struct Flown {
        var playback: FilmPlayback
        /// Per stop, where it showed in the frame the film landed there (points from the top left).
        var landings: [Int: (x: Double, y: Double)] = [:]
        /// Per frame the map showed the film coming down to a stop (the last 40 % of a flight), how far under the middle
        /// it drew the point the camera looks at.
        var descents: [(t: Double, below: Double)] = []
        /// The most the correction moved the picture from one frame to the next, in points.
        var steepest = 0.0
        /// Frames where the camera given to the map was not `FilmAim`'s for the film's camera.
        var corrected = 0
        /// Times the camera given to the map jumped, or tilted beyond Apple's cap, while the map showed.
        var jumps: [Double] = []
        /// The film's waits at its reveals, each with the film time it waited at.
        var waits: [(at: Double, wait: FilmTimeline.Wait)] = []
    }

    /// Plays `flight` against `apple` at 60 frames a second, the map drawing each new picture in `seconds`
    /// (`FilmPlaybackTests.SlowMap`), as `FilmPlayer` does: under the cover the app measures the stop's marker
    /// (`FilmPlayback.measureAim`), and with `follows`, while the map shows the film's camera, the point it looks at
    /// (`FilmPlayback.measureFocus`), each through the camera the map took for the frame before; `atSea` says when (film
    /// time) the map draws the point the camera looks at still at sea level.
    static func playFlying(_ flight: TripFlight, apple: FlyingMap, follows: Bool = true, seconds: Double = 0.4,
                           atSea: (Double) -> Bool = { _ in false }) -> Flown {
        // Coming down: the last 40 % of each flight to a stop (a time jump's approach from where the map shows again).
        let descending = flights(flight).filter { $0.role != .rise && $0.role != .departure }.map { leg in
            (leg.role == .approach ? max(leg.start + 0.6 * leg.duration, leg.end - TripFlight.jumpApproach) : leg.start + 0.6 * leg.duration)...leg.end
        }
        let lens = flight.lens
        var flown = Flown(playback: FilmPlayback(flight))
        var map = FilmPlaybackTests.SlowMap(seconds: seconds)
        let first = flight.camera(at: flight.start)
        map.show(first, at: 0)
        var film = first, flyingSince: Double?, previous: FilmCamera?
        var now = 0.0
        while !flown.playback.isFinished && now < 900 {
            var drawn = map.drawn(at: now)
            let taken = apple.taken(map.camera ?? first, flying: flyingSince.map { now - $0 })
            if drawn, let stop = flown.playback.stopToAim, let below = apple.below(flight.stops[stop].coordinate, camera: taken),
               flown.playback.measureAim(stop: stop, below: below, height: lens.height, at: now) {
                drawn = false
            }
            if follows, flyingSince != nil, let drawn = apple.below(film.center, camera: taken, atSea: atSea(flown.playback.time)) {
                let below = drawn + (1 / FilmFollow.perMetre(taken, height: lens.height) > 100 ? apple.farOff : 0)
                if abs(below) <= lens.height / 2 { flown.playback.measureFocus(below: below, height: lens.height) }
            }
            let before = flown.playback.time, extra = flown.playback.follow.extra, wasFollowing = flown.playback.follow.isFollowing
            let waited = flown.playback.timeline.waits.count
            let frame = flown.playback.frame(at: now, drawn: drawn)
            if let wait = flown.playback.timeline.waits.last, flown.playback.timeline.waits.count > waited {
                flown.waits.append((flown.playback.time, wait))
            }
            let given = flown.playback.appleCamera, following = flown.playback.follow.isFollowing
            flyingSince = following ? flyingSince ?? now : nil
            let seen = apple.taken(given, flying: flyingSince.map { now - $0 })
            if given != flown.playback.aim.apple(frame.camera) { flown.corrected += 1 }
            for (index, visit) in flight.visits.enumerated() where before < visit.arrival && flown.playback.time >= visit.arrival {
                flown.landings[index] = lens.project(flight.stops[index].coordinate, height: apple.ground(flight.stops[index].coordinate), camera: seen)
            }
            if following, descending.contains(where: { $0.contains(flown.playback.time) }),
               let below = apple.below(frame.camera.center, camera: seen) {
                flown.descents.append((flown.playback.time, below))
            }
            if following, wasFollowing {
                flown.steepest = max(flown.steepest, Self.moved(flown.playback.follow.extra - extra, camera: frame.camera, lens: lens))
            }
            if mapShows(frame), let before = previous, !flown.playback.isVisiting, Self.jumped(from: before, to: given) {
                flown.jumps.append(flown.playback.time)
            }
            previous = mapShows(frame) && !flown.playback.isVisiting ? given : nil
            film = frame.camera
            map.show(given, at: now)
            now += 1.0 / 60
        }
        return flown
    }

    /// How far (points) a change of the correction by `change` metres moves the picture through `camera`.
    static func moved(_ change: Double, camera: FilmCamera, lens: FilmLens) -> Double {
        abs(change) * FilmFollow.focal(lens.height) * sin(camera.pitch * .pi / 180) / camera.distance
    }

    /// Whether the camera given to the map jumped from `before` to `given` (by a twentieth of the view, or zooming faster
    /// than 2.45 a second at 60 frames a second) or tilted beyond Apple's cap.
    static func jumped(from before: FilmCamera, to given: FilmCamera) -> Bool {
        let view = given.distance * FilmLens.extentPerDistance
        return GeoMath.distance(before.center, given.center) >= 0.05 * view || abs(log(given.distance / before.distance)) * 60 > 2.45
            || given.pitch > FilmLens.maximumPitch(at: given.distance) - 1
    }

    /// The film as the Mac proof plays it (three places in the Dolomites, at their heights, with home up to 300 km), and
    /// from 30 km on also the tests' trip without home. (Its first stop stands 2,200 m above the next: 2 km apart that is
    /// a cliff, `followsAtACliff`.)
    static func followed(_ km: Double, edition: FilmEdition = .today) -> [TripFlight] {
        let proof = TripFlight(stops: proofPlaces(km), home: km <= 300 ? home : nil, edition: edition)
        return km < 30 ? [proof] : [proof, TripFlight(stops: stops(km), home: nil, edition: edition)]
    }

    static let offs: [Off] = [.steady(-1_000), .growing(-1_200), .byDistance(0.27), .steady(300), .swinging(-700), .step(-800)]

    @Test("Each stop lands in the middle, and the line's end stays near it, while Apple's map aims off as the camera flies; smoothly",
          arguments: lengths, editions)
    func followsWhereAppleAims(km: Double, edition: FilmEdition) {
        // Legs shorter than any a film has (places closer than `TripFilm.smallestStationRadiusMeters` are one station):
        // the new film landing at 2 km (Fable 2.12.2026, idea 2) on the Mac proof's places 2 km apart, 1,000 m above and
        // under each other, Apple's height under the camera changes faster than the correction may slide
        // (`FilmFollow.fastestSlide`), and the stop between them lands up to 5 % off, its line's end up to 11 % on the way
        // down (Linux, 3.12.2026). From 8 km on, with the same places, each stop lands within the hundredth again; today's
        // film, landing at 3.8 km, everywhere.
        let shorterThanAny = edition == .journey && km * 1_000 < TripFilm.smallestStationRadiusMeters
        for flight in Self.followed(km, edition: edition) {
            let lens = flight.lens
            for off in Self.offs {
                let flown = Self.playFlying(flight, apple: FlyingMap(flight: flight, off: off, still: [0, 160, -353]))
                let label = "\(km) km, \(flight.stops.map { Int($0.height) }), \(off)"
                let landing = shorterThanAny ? 0.06 : off.landing, coming = shorterThanAny ? 0.12 : 0.06
                #expect(flown.playback.isFinished && flown.landings.count == flight.visits.count && flown.corrected > 0, "\(label)")
                for (index, spot) in flown.landings.sorted(by: { $0.key < $1.key }) {
                    #expect(abs(spot.x - lens.width / 2) < 0.01 * lens.width && abs(spot.y - lens.height / 2) < landing * lens.height,
                            "\(label): stop \(index) lands at \(Int(spot.x)),\(Int(spot.y))")
                }
                // Coming down, the line's end within 6 % of the middle (after a sudden change of Apple's the correction
                // takes a moment).
                let worst = flown.descents.max { abs($0.below) < abs($1.below) }
                #expect(off.isSudden || flown.descents.count > 100 && worst.map { abs($0.below) < coming * lens.height } ?? false,
                        "\(label): \(Int(worst?.below ?? 0)) points off at \(worst?.t ?? 0) s")
                // Never faster than a quarter of the screen a second (second check 2.12.2026, K2: not the constant against
                // itself), never a jump, never beyond Apple's tilt.
                #expect(flown.steepest <= 0.25 * lens.height / 60, "\(label): \(flown.steepest) points in a frame")
                #expect(flown.jumps.isEmpty, "\(label): the picture jumps at \(flown.jumps.prefix(3)) s")
            }
            // Without the correction the same map leaves the stops far off (the test gap of the seventh proof).
            let apple = FlyingMap(flight: flight, off: .steady(-1_000), still: [0, 160, -353])
            let plain = Self.playFlying(flight, apple: apple, follows: false)
            let worst = plain.landings.values.map { abs($0.y - lens.height / 2) }.max() ?? 0
            #expect(plain.corrected == 0 && worst > 0.2 * lens.height, "\(km) km: without the correction \(Int(worst)) points off")
        }
    }

    /// Moving the point Apple looks at along the line of sight moves it over other ground. Where Apple's ground climbs
    /// towards the camera steeper than the line of sight, each step asks for a larger one: the tests' trip 2 km apart,
    /// its first stop 2,200 m above the next (`FilmFollow.largestExtra`).
    @Test("At a cliff steeper than the line of sight the correction stays bounded and smooth, and no stop lands farther off than without it")
    func followsAtACliff() {
        for flight in [Self.film(2), TripFlight(stops: Self.stops(2), home: nil)] {
            for off in [Off.steady(300), .steady(-1_000), .growing(-1_200)] {
                let apple = FlyingMap(flight: flight, off: off, smoothing: 0)
                let flown = Self.playFlying(flight, apple: apple), plain = Self.playFlying(flight, apple: apple, follows: false)
                #expect(flown.playback.isFinished && flown.jumps.isEmpty && flown.corrected > 0, "\(off)")
                #expect(flown.steepest <= 0.25 * flight.lens.height / 60, "\(off)")
                for (index, spot) in flown.landings {
                    let before = plain.landings[index].map { abs($0.y - flight.lens.height / 2) } ?? 0
                    #expect(abs(spot.y - flight.lens.height / 2) <= before + 0.5, "\(off): stop \(index) \(spot.y), without \(before)")
                }
            }
        }
        // Readings that would ask for more than the largest correction ask for that (8 km away, a point on the screen
        // about 9 m: `FilmFollow.coarsest`), within `FilmFollow.patience`.
        var follow = FilmFollow()
        follow.begin()
        let camera = FilmCamera(center: Self.dolomites, distance: 8_000, pitch: 33, heading: 80, aim: 2_500)
        follow.gave(camera, aim: 0, extra: 0)
        follow.measured(below: -200, height: 810)
        for frame in 0...114 { _ = follow.advance(to: Double(frame) / 60, camera: camera, height: 810) }
        #expect(follow.readings == 1 && abs(follow.extra + FilmFollow.largestExtra) < 2, "\(follow.extra) m")
    }

    /// The map may draw a marker at sea level before it lifts it onto its ground (`FilmAim`, N2). The point the camera
    /// looks at, read then, gives Apple's height plus the ground's (second check 2.12.2026, M1: such a marker in the last
    /// 1.5 s before a landing put a stop at 2,500 m 473 to 661 points off the middle). Test gap: no test drew it low. Low
    /// for a third of a second in the middle of each flight and the last 1.5 s before each landing.
    @Test("A marker drawn at sea level for a moment moves nothing: each stop of the Mac proof's trip still lands in the middle",
          arguments: [30.0, 300])
    func aMarkerAtSeaLevelIsNotTaken(km: Double) {
        let flight = TripFlight(stops: Self.proofPlaces(km), home: km <= 300 ? Self.home : nil)
        let low = Self.flights(flight).flatMap { leg in
            let middle = leg.start + 0.5 * leg.duration
            return [middle...(middle + 0.3), (leg.end - 1.5)...leg.end]
        }
        for off in [Off.steady(-1_000), .steady(300), .growing(-1_200)] {
            let apple = FlyingMap(flight: flight, off: off, still: [0, 160, -353])
            let flown = Self.playFlying(flight, apple: apple) { time in low.contains { $0.contains(time) } }
            #expect(flown.playback.isFinished && flown.landings.count == flight.visits.count, "\(km) km, \(off)")
            // While the marker is low the correction holds its last reading: within 2 % of the screen also when Apple's
            // height still grows then (taken, the low marker put each stop 280 to 590 points off).
            for (index, spot) in flown.landings.sorted(by: { $0.key < $1.key }) {
                #expect(abs(spot.y - flight.lens.height / 2) < 0.02 * flight.lens.height, "\(km) km, \(off): stop \(index) at \(Int(spot.y))")
            }
        }
        // A reading a stop's height above the last one is not taken; Apple's own change, or one on low ground, is.
        #expect(FilmFollow.atSea(1_400, after: -1_000, ground: 2_500))
        #expect(!FilmFollow.atSea(-740, after: -1_000, ground: 2_500))
        #expect(!FilmFollow.atSea(1_400, after: nil, ground: 2_500))
        #expect(!FilmFollow.atSea(-700, after: -1_000, ground: 300))
    }

    @Test("Without readings, and in the calm version, the map gets the camera as before; a map that aims right gets almost none")
    func noReadingsNoCorrection() {
        let flight = Self.film(30)
        let plain = Self.playFlying(flight, apple: FlyingMap(flight: flight, off: .steady(-1_000)), follows: false)
        #expect(plain.playback.isFinished && plain.corrected == 0 && plain.playback.follow.readings == 0)
        let calm = TripFlight(stops: Self.stops(30), home: Self.home, calm: true)
        let still = Self.playFlying(calm, apple: FlyingMap(flight: calm, off: .steady(-1_000)))
        #expect(still.playback.isFinished && still.corrected == 0 && still.playback.follow.readings == 0)
        // Apple aims right at the ground it draws: readings, but the camera stays within a metre of `FilmAim`'s.
        let right = Self.playFlying(flight, apple: FlyingMap(flight: flight, off: .steady(0), smoothing: 0))
        #expect(right.playback.follow.readings > 300)
        #expect(right.landings.values.allSatisfy { abs($0.y - flight.lens.height / 2) < 0.002 * flight.lens.height })
    }

    @Test("A reading is taken only while the map shows the film's camera, close and tilted enough, and within Apple's heights")
    func whichReadingsCount() {
        let place = GeoCoordinate(latitude: 46.6930, longitude: 12.0856)
        let camera = FilmCamera(center: place, distance: 3_800, pitch: 33, heading: 70, aim: 1_494)
        var follow = FilmFollow()
        follow.measured(below: -120, height: 810)
        #expect(follow.readings == 0, "not following")
        follow.begin()
        follow.gave(camera, aim: 160, extra: 0)
        follow.measured(below: -120, height: 810)
        #expect(follow.readings == 1)
        // From the reading on, the correction moves towards it as a spring that never overshoots, and stays there (until
        // `FilmFollow.patience` without another reading: `aCorrectionNoReadingConfirmsLetsGo`).
        var extras: [Double] = []
        for frame in 0...90 { extras.append(follow.advance(to: Double(frame) / 60, camera: camera, height: 810)) }
        let wanted = FilmAim.reading(below: -120, camera: camera, height: 810, lift: 160).map { $0 - 160 } ?? 0
        #expect(wanted < -400 && abs(extras[90] - wanted) < 0.01 * abs(wanted))
        #expect(zip(extras, extras.dropFirst()).allSatisfy { $1 <= $0 + 1e-9 && $1 >= wanted - 1e-9 })
        // Too far (a point on the screen 230 m), too flat, or beyond any height of Apple's (8 km under the ground): not
        // taken; the first two count as too coarse.
        let others = [FilmCamera(center: place, distance: 200_000, pitch: 33, heading: 70, aim: 1_494),
                      FilmCamera(center: place, distance: 3_800, pitch: 5, heading: 70, aim: 1_494),
                      FilmCamera(center: place, distance: 30_000, pitch: 33, heading: 70, aim: 1_494)]
        for (other, below) in zip(others, [-120.0, -120, -300]) {
            var untaken = FilmFollow()
            untaken.begin()
            untaken.gave(other, aim: 0, extra: 0)
            untaken.measured(below: below, height: 810)
            #expect(untaken.readings == 0 && untaken.coarse == (other.distance == 30_000 ? 0 : 1),
                    "\(other.distance) m, \(other.pitch)°, \(below) points")
        }
        // Hidden: everything starts again; a frame after a long hitch counts as a short one.
        follow.hide()
        #expect(!follow.isFollowing && follow.extra == 0)
        follow.begin()
        follow.gave(camera, aim: 0, extra: 0)
        follow.measured(below: -120, height: 810)
        _ = follow.advance(to: 10, camera: camera, height: 810)
        let afterHitch = follow.advance(to: 12, camera: camera, height: 810)
        #expect(afterHitch < 0 && afterHitch > -0.24 * 810 / 30 / (FilmFollow.focal(810) * sin(33 * .pi / 180) / 3_800) - 1e-6)
    }
}
