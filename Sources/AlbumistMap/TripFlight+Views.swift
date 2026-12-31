import Foundation
import AlbumistCore

extension TripFlight {
    /// A view of `points`: where it looks (on the ground), from how far, in which direction.
    struct View: Sendable {
        var target: GeoCoordinate
        var distance: Double
        var heading: Double
    }

    /// The last picture of the film (`finaleView`): where it looks, from how far, how tilted, whether home is in it,
    /// and whether the whole trip sits above the closing titles.
    struct Finale: Sendable {
        var target: GeoCoordinate
        var distance: Double
        var pitch: Double
        var showsHome: Bool
        /// False across nearly half the globe, where no picture has the whole trip above the titles (`globeView`).
        var fits = true
    }

    /// The whole trip north up in the upper part of the screen (`band`), tilted in 3D, big: home only when the trip with
    /// home is at most `finaleHomeFactor` farther away (else the way home leaves the picture).
    static func finaleView(stops: [Stop], home: GeoCoordinate?, lens: FilmLens, band: Band = finaleBand, vias: [GeoCoordinate] = []) -> Finale {
        // The big trip: also the places its legs run through (`FilmRoute.Leg.vias`), so the whole line shows.
        let places = stops.map(\.coordinate)
        let trip = finaleFraming(places, line: vias, lens: lens, band: band)
        if let home {
            var withHome = finaleFraming(places + [home], line: vias, lens: lens, band: band)
            withHome.showsHome = true
            if withHome.fits, withHome.distance <= trip.distance * finaleHomeFactor { return withHome }
        }
        return trip
    }

    /// `places` and the points of the `line` between them in `band` (`finaleBand`), with the tilt for the distance that takes
    /// (`finalePitch(at:)`); the globe with the trip's middle when no picture up to `farthestFinaleDistance` has them all in the band.
    /// The middle is that of the places alone: a leg by road is 31 points of the line and pulled the picture to itself, so that a far last
    /// place lay outside it (Z821).
    static func finaleFraming(_ places: [GeoCoordinate], line: [GeoCoordinate] = [], lens: FilmLens, band: Band = finaleBand) -> Finale {
        let center = GeoMath.centroid(places) ?? places[0], points = places + line
        func framed(_ pitch: Double) -> View? {
            framing(Framing(points: points, center: center, heading: 0, pitch: pitch, band: band, smallest: smallestFinaleDistance,
                            farthest: farthestFinaleDistance), lens: lens)
        }
        var pitch = finalePitchNear
        var view = framed(pitch)
        for _ in 0..<4 {
            let wanted = finalePitch(at: view?.distance ?? farthestFinaleDistance)
            guard abs(wanted - pitch) > 0.1, let next = framed(wanted) else { break }
            pitch = wanted
            view = next
        }
        guard let view else { return globeView(places, line: line, center: center, lens: lens) }
        return Finale(target: view.target, distance: view.distance, pitch: pitch, showsHome: false)
    }

    /// No picture has the whole trip above the closing titles (a trip across nearly half the globe, second check
    /// 2.12.2026, `docs/KNOWN_LIMITATIONS.md`): the Earth looking at the trip's middle, from as near as all its places
    /// are on the screen, at most from `farthestFinaleDistance`. Where even that does not show the last one (upright the Earth
    /// is then wider than the screen; ends nearly opposite lie behind its rim; several places near each other pull the middle
    /// to themselves, Z821), the picture turns from the middle towards the last place just until that one is on the screen.
    ///
    /// The glide under the closing titles comes up to `exp(-endGlideRate * Glide.slowing)` closer (`Glide`): the Earth's
    /// rim comes in, and a place just on the screen slips behind it (second check 2.12.2026, round 3, Z90: München–
    /// Auckland showed no end of the trip from a second after the last picture on). So a place counts as on the screen
    /// only when it is there from the glide's nearest point too.
    static func globeView(_ places: [GeoCoordinate], line: [GeoCoordinate] = [], center: GeoCoordinate, lens: FilmLens) -> Finale {
        let nearest = exp(-endGlideRate * Glide.slowing)
        func shows(_ point: GeoCoordinate, from target: GeoCoordinate, _ distance: Double) -> Bool {
            [distance, distance * nearest].allSatisfy { gliding in
                let camera = Self.camera(looking: target, height: 0, distance: gliding, pitch: finalePitch(at: distance), heading: 0)
                return lens.shows(point, camera: camera, margin: globeMargin)
            }
        }
        var distance = smallestFinaleDistance
        while distance < farthestFinaleDistance {
            if places.allSatisfy({ shows($0, from: center, distance) }), line.allSatisfy({ shows($0, from: center, distance) }) { break }
            distance = min(distance * 1.06, farthestFinaleDistance)
        }
        var target = center
        if let last = places.last, !shows(last, from: center, distance) {
            let projection = AzimuthalEquidistantProjection(center: center)
            let end = projection.project(last)
            var low = 0.0, high = 1.0
            for _ in 0..<30 {
                let share = (low + high) / 2
                let moved = projection.unproject(x: end.x * share, y: end.y * share)
                if shows(last, from: moved, distance) { high = share } else { low = share }
            }
            target = projection.unproject(x: end.x * high, y: end.y * high)
        }
        return Finale(target: target, distance: distance, pitch: finalePitch(at: distance), showsHome: false, fits: false)
    }

    /// The last picture's tilt: `finalePitchNear` up to `finaleNearDistance`, `finalePitchFar` from `finaleFarDistance`.
    static func finalePitch(at distance: Double) -> Double {
        let x = (log(max(distance, 1)) - log(finaleNearDistance)) / (log(finaleFarDistance) - log(finaleNearDistance))
        return finalePitchNear + (finalePitchFar - finalePitchNear) * FlightPace.smoothstep(x)
    }

    /// Where to look for a view of `points` in `band`: from `center` along `heading`, tilted by `pitch`, from `smallest`
    /// to `farthest` metres away.
    struct Framing {
        var points: [GeoCoordinate]
        var center: GeoCoordinate
        var heading: Double
        var pitch: Double
        var band: Band
        /// The view is never closer than this ...
        var smallest: Double
        /// ... and never farther.
        var farthest: Double
    }

    /// The nearest view from `smallest` on that shows all `points` inside `band`, the target moved along the heading so
    /// that they sit in the middle of the band's height; if no such view up to `farthest` has them in the middle, the
    /// nearest that has them inside; `nil` when none does.
    ///
    /// On the globe (second check 2.12.2026, S1) a move by the flat map's scale overshot: a place slipped behind the
    /// horizon and the search returned the last, moved view, 224,000 km away, the trip on the far side of the Earth. Now
    /// each distance closes in on the move that centres the trip in the band (`centredTarget`), and only a view whose
    /// places are all inside counts.
    static func framing(_ framing: Framing, lens: FilmLens) -> View? {
        var distance = framing.smallest
        var offCentre: View?
        while true {
            if let found = framing.centredTarget(at: distance, lens: lens) {
                let view = View(target: found.target, distance: distance, heading: framing.heading)
                if found.centred { return view }
                if offCentre == nil { offCentre = view }
            }
            if distance >= framing.farthest { return offCentre }
            distance = min(distance * 1.06, framing.farthest)
        }
    }

    /// Apple's camera looking at `target` on the ground there, `height` metres above sea level, from `distance` metres.
    /// Apple's 3D map puts the point it looks at on the ground under the centre it is given (measured on the Mac,
    /// 2.12.2026: aimed at sea level under three places in the Dolomites, as the fourth recording did, each landed about
    /// 80 % down the screen; aimed at the place itself, about in the middle; the rest `FilmAim` fine-tunes). The tilt
    /// stays under Apple's cap for that distance and fades out before Apple turns the Earth flat (`FilmLens.tiltShare(at:)`);
    /// the distance stays within Apple's reach (`FilmLens.farthestDistance`, which the film's plan keeps under).
    static func camera(looking target: GeoCoordinate, height: Double, distance: Double, pitch: Double, heading: Double) -> FilmCamera {
        let distance = min(max(distance, 50), FilmLens.farthestDistance)
        let tilt = min(pitch, FilmLens.maximumPitch(at: distance) - pitchBelowApple) * FilmLens.tiltShare(at: distance)
        return FilmCamera(center: target, distance: distance, pitch: tilt, heading: heading, aim: height)
    }

    // MARK: Legs

    /// The flight from `a` to `b`, rising until both show at its top with `topMargin` (blind check 6, S1), never as far
    /// as Apple's map stops (`FilmLens.farthestDistance`; across nearly half the globe an end may then be off the
    /// picture at the top), and its heading: along the way (`nil`), or north all the way when its top lies beyond Apple's
    /// globe border (`FilmLens.headingLimit`), where Apple keeps the picture north up. Since Fable's idea 2 only the flight
    /// from home and a leg of `cruiseLongest` or more (`cruisePath`).
    static func legPath(from a: Stop, to b: Stop, widths: (from: Double, to: Double), lens: FilmLens,
                        pitch: PitchPlan) -> (path: FlightPath, heading: Double?) {
        func made(_ rho: Double) -> FlightPath { FlightPath(from: a.coordinate, width: widths.from, to: b.coordinate, width: widths.to, rho: rho) }
        var rho = firstRho
        while true {
            let path = underApplesReach(rho: rho, made)
            let heading: Double? = path.highestWidth / FilmLens.extentPerDistance > FilmLens.headingLimit * 0.95 ? 0 : nil
            if rho >= largestRho || path.rho < rho { return (path, heading) }
            // The flight as it will fly (its pace sets when it passes the top, and so the camera's direction there).
            let flight = FilmFlight(role: .leg, path: path, pace: FlightPace(endRatio: 0.06, topShare: path.apexShare), start: 0, duration: 1,
                                    fromHeight: a.height, toHeight: b.height, heading: heading, pitch: pitch)
            let top = path.apexShare.map { flight.pace.time(atShare: $0) } ?? 0.5
            let camera = flight.camera(at: top)
            if lens.shows(a.coordinate, height: a.height, camera: camera, margin: topMargin),
               lens.shows(b.coordinate, height: b.height, camera: camera, margin: topMargin) {
                return (path, heading)
            }
            rho += rhoStep
        }
    }

    /// The cruise from `a` to `b` (Fable 2.12.2026, idea 2 „Reiseflug: Strecke machen, dann näher“): the camera rises
    /// only to `cruiseHeight` times the leg, glides there along the line while the land runs under it and the target
    /// comes into view ahead, and comes down to it (`FlightPath`, `cruise`). `nil` for a leg too short to glide (the
    /// camera only zooms) or of `cruiseLongest` or more: those keep Build 58's arc (`legPath`).
    /// `way`: on the big trip, the length of the leg's way through its places (`FilmRoute.Leg.length`): the camera cruises
    /// as over a straight leg that long (`FlightPath`, `way`), as high and at its pace, so the way through them shows and
    /// the ground runs no faster. As high as the way reached (its two farthest points), it needed 25 s for the test
    /// trip's first leg (204 km through nine places) at that ground speed (`FilmBigTripTests`, 12.12.2026).
    static func cruisePath(from a: Stop, to b: Stop, width: Double, way: Double? = nil) -> FlightPath? {
        let distance = GeoMath.distance(a.coordinate, b.coordinate)
        guard distance < cruiseLongest else { return nil }
        let path = FlightPath(from: a.coordinate, width: width, to: b.coordinate, width: width, rho: cruiseRho,
                              cruise: cruiseHeight * max(distance, way ?? 0) * FilmLens.extentPerDistance, way: way)
        return path.glideShares == nil ? nil : path
    }
}

extension FilmFlight {
    /// The fastest the camera zooms on this flight: d ln(distance) a second, looked at `rate` times a second.
    func fastestZoom(rate: Double = 60) -> Double {
        let step = 1 / rate
        var fastest = 0.0
        var t = start
        var before = camera(at: t).distance
        while t < end {
            t += step
            let now = camera(at: min(t, end)).distance
            fastest = max(fastest, abs(log(now / before)) * rate)
            before = now
        }
        return fastest
    }

    /// The fastest the ground in the middle of the picture runs over the screen on this flight, in screen heights a
    /// second (Fable, Schritt 7: „Tempo am Boden gedeckelt“), looked at `rate` times a second.
    func fastestGround(lens: FilmLens, rate: Double = 30) -> Double {
        let step = 1 / rate
        var fastest = 0.0
        var t = start
        while t < end {
            let now = camera(at: t), next = camera(at: t + step)
            if let spot = lens.project(now.center, height: now.aim, camera: next) {
                fastest = max(fastest, hypot(spot.x - lens.width / 2, spot.y - lens.height / 2) / step / lens.height)
            }
            t += step
        }
        return fastest
    }
}

extension TripFlight {
    /// `made(rho)`, or, where its top lies as high as Apple's map goes (`FilmLens.farthestDistance`) or higher, the
    /// highest flight under it (the top rises with ρ). Also the rise to the last picture (second check 2.12.2026,
    /// round 3, Z91: five places in Europe, then Sydney, asked for 44,000 km and stood at the film's 36,000 km for 2.4 s).
    static func underApplesReach(rho: Double, _ made: (Double) -> FlightPath) -> FlightPath {
        func peak(_ path: FlightPath) -> Double { path.highestWidth / FilmLens.extentPerDistance }
        let path = made(rho)
        guard peak(path) >= FilmLens.farthestDistance else { return path }
        var low = 0.1, high = rho
        for _ in 0..<40 {
            let middle = (low + high) / 2
            if peak(made(middle)) < FilmLens.farthestDistance { low = middle } else { high = middle }
        }
        return made(low)
    }

    /// The stops of `stations` (the new film's, `FilmJourney`), optionally carrying each stop's exact lead-photo GPS spot and whether
    /// that photo shows a sight.
    public static func stops(
        of stations: [TripFilmStation],
        geometry: TripGeometry,
        leadCoordinates: [GeoCoordinate?] = [],
        sights: [Bool] = []
    ) -> [Stop] {
        stations.enumerated().map { index, station in
            let lead = leadCoordinates.indices.contains(index) ? leadCoordinates[index] : nil
            let sight = sights.indices.contains(index) && sights[index]
            guard geometry.places.indices.contains(station.mainPlaceIndex) else {
                return Stop(coordinate: station.coordinate, leadCoordinate: lead, showsSight: sight)
            }
            let place = geometry.places[station.mainPlaceIndex]
            return Stop(coordinate: place.coordinate, height: place.altitude ?? 0, leadCoordinate: lead, showsSight: sight)
        }
    }
}

extension TripFlight.Framing {
    /// The camera looking from `distance` at the point `shift` metres from `center` along the heading (negative: back).
    func camera(shift: Double, distance: Double) -> FilmCamera {
        let heading = heading * .pi / 180
        let target = AzimuthalEquidistantProjection(center: center).unproject(x: shift * sin(heading), y: shift * cos(heading))
        return TripFlight.camera(looking: target, height: 0, distance: distance, pitch: pitch, heading: self.heading)
    }

    /// How far (points) the middle of the places' height lies below the band's middle through `camera`, and whether all
    /// of them are inside the band; `nil` when one is behind the horizon or so near it that the globe squeezes it
    /// (seen less than `TripFlight.aboveHorizon` degrees above it).
    func look(_ camera: FilmCamera, lens: FilmLens) -> (below: Double, inside: Bool)? {
        let eye = CameraFrame(camera).eye
        let grazing = sin(TripFlight.aboveHorizon * .pi / 180)
        var top = Double.infinity, bottom = -Double.infinity, inside = true
        for point in points {
            let ground = Vector3.onEarth(point, height: 0)
            guard (eye - ground).normalized.dot(ground.normalized) >= grazing, let spot = lens.project(point, camera: camera) else { return nil }
            top = min(top, spot.y)
            bottom = max(bottom, spot.y)
            inside = inside && spot.x >= band.left * lens.width && spot.x <= band.right * lens.width
                && spot.y >= band.top * lens.height && spot.y <= band.bottom * lens.height
        }
        return ((top + bottom) / 2 - band.middle * lens.height, inside)
    }

    /// From `distance`, the target that has all places inside the band, as near the band's middle as a move of at most
    /// `TripFlight.longestMove(at:)` and the horizon allow, and whether they are in its middle (within
    /// `TripFlight.centredBy` of the height); `nil` if no look on the way has them inside. The places rise on the screen
    /// as the target moves back along the heading; the move to the middle is found by bisection, as a move that takes a
    /// place behind the horizon gives nothing to compare, and every look on the way counts.
    func centredTarget(at distance: Double, lens: FilmLens) -> (target: GeoCoordinate, centred: Bool)? {
        guard let first = look(camera(shift: 0, distance: distance), lens: lens) else { return nil }
        var best: (shift: Double, off: Double)?
        func note(_ shift: Double, _ seen: (below: Double, inside: Bool)) {
            if seen.inside, abs(seen.below) < best?.off ?? .infinity { best = (shift, abs(seen.below)) }
        }
        note(0, first)
        if abs(first.below) > TripFlight.centredWithin {
            let direction = first.below > 0 ? -1.0 : 1.0
            // The look after moving the target by `move`, if the places are still in sight and short of the middle.
            func short(_ move: Double) -> (below: Double, inside: Bool)? {
                guard let seen = look(camera(shift: direction * move, distance: distance), lens: lens) else { return nil }
                note(direction * move, seen)
                return (seen.below > 0) == (first.below > 0) && abs(seen.below) > TripFlight.centredWithin ? seen : nil
            }
            var low = 0.0, high = TripFlight.longestMove(at: distance), steps = 0
            if short(high) == nil {
                while high - low > 1, steps < 48 {
                    let move = (low + high) / 2
                    if short(move) != nil { low = move } else { high = move }
                    steps += 1
                }
            }
        }
        return best.map { (camera(shift: $0.shift, distance: distance).center, $0.off <= TripFlight.centredBy * lens.height) }
    }
}
