import Foundation
import AlbumistCore

extension TripFlight {
    /// A view of `points`: where it looks (on the ground), from how far, in which direction.
    struct View: Sendable {
        var target: GeoCoordinate
        var distance: Double
        var heading: Double
    }

    /// The last picture of the film (`finaleView`): where it looks, from how far, how tilted, and whether home is in it.
    struct Finale: Sendable {
        var target: GeoCoordinate
        var distance: Double
        var pitch: Double
        var showsHome: Bool
    }

    /// The whole trip north up in the upper part of the screen, tilted in 3D, big: home only when the trip with home is
    /// at most `finaleHomeFactor` farther away (else the way home leaves the picture).
    static func finaleView(stops: [Stop], home: GeoCoordinate?, lens: FilmLens) -> Finale {
        let points = stops.map(\.coordinate)
        let trip = finaleFraming(points, lens: lens)
        if let home {
            let withHome = finaleFraming(points + [home], lens: lens)
            if withHome.distance <= trip.distance * finaleHomeFactor { return Finale(target: withHome.target, distance: withHome.distance,
                                                                                         pitch: withHome.pitch, showsHome: true) }
        }
        return Finale(target: trip.target, distance: trip.distance, pitch: trip.pitch, showsHome: false)
    }

    /// `points` in `finaleBand`, with the tilt for the distance that takes (`finalePitch(at:)`).
    static func finaleFraming(_ points: [GeoCoordinate], lens: FilmLens) -> (target: GeoCoordinate, distance: Double, pitch: Double) {
        let center = GeoMath.centroid(points) ?? points[0]
        var pitch = finalePitchNear
        var view = framing(Framing(points: points, center: center, heading: 0, pitch: pitch, band: finaleBand, smallest: smallestFinaleDistance),
                           lens: lens)
        for _ in 0..<4 {
            let wanted = finalePitch(at: view.distance)
            guard abs(wanted - pitch) > 0.1 else { break }
            pitch = wanted
            view = framing(Framing(points: points, center: center, heading: 0, pitch: pitch, band: finaleBand, smallest: smallestFinaleDistance),
                           lens: lens)
        }
        return (view.target, view.distance, pitch)
    }

    /// The last picture's tilt: `finalePitchNear` up to `finaleNearDistance`, `finalePitchFar` from `finaleFarDistance`.
    static func finalePitch(at distance: Double) -> Double {
        let x = (log(max(distance, 1)) - log(finaleNearDistance)) / (log(finaleFarDistance) - log(finaleNearDistance))
        return finalePitchNear + (finalePitchFar - finalePitchNear) * FlightPace.smoothstep(x)
    }

    /// The nearest view from `smallest` on, looking in `heading`, that shows all `points` inside `band`, moved along
    /// the heading so that they sit in the middle of the band's height.
    struct Framing {
        var points: [GeoCoordinate]
        var center: GeoCoordinate
        var heading: Double
        var pitch: Double
        var band: Band
        /// The view is never closer than this.
        var smallest: Double
    }

    static func framing(_ framing: Framing, lens: FilmLens) -> View {
        let points = framing.points, center = framing.center, heading = framing.heading, pitch = framing.pitch, band = framing.band
        var distance = framing.smallest
        var target = center
        for _ in 0..<160 {
            target = center
            for _ in 0..<4 {
                let camera = Self.camera(looking: target, height: 0, distance: distance, pitch: pitch, heading: heading)
                let spots = points.compactMap { lens.project($0, camera: camera) }
                guard spots.count == points.count, let top = spots.map(\.y).min(), let bottom = spots.map(\.y).max() else { break }
                let move = (band.middle * lens.height - (top + bottom) / 2) * distance * FilmLens.extentPerDistance / lens.height
                target = AzimuthalEquidistantProjection(center: target).unproject(x: move * sin(heading * .pi / 180),
                                                                                    y: move * cos(heading * .pi / 180))
            }
            let camera = Self.camera(looking: target, height: 0, distance: distance, pitch: pitch, heading: heading)
            let inside = points.allSatisfy { point in
                guard let spot = lens.project(point, camera: camera) else { return false }
                return spot.x >= band.left * lens.width && spot.x <= band.right * lens.width
                    && spot.y >= band.top * lens.height && spot.y <= band.bottom * lens.height
            }
            if inside { break }
            distance *= 1.06
        }
        return View(target: target, distance: distance, heading: heading)
    }

    /// Apple's camera looking at `target`, `height` metres above sea level, from `distance` metres: Apple's camera aims
    /// at sea level (measured 2.12.2026), so it looks at the point behind and below the place, and from farther away.
    /// The tilt stays under Apple's cap for that distance.
    static func camera(looking target: GeoCoordinate, height: Double, distance: Double, pitch: Double, heading: Double) -> FilmCamera {
        var tilt = pitch
        var appleDistance = distance + height / cos(tilt * .pi / 180)
        for _ in 0..<3 {
            let cap = FilmLens.maximumPitch(at: appleDistance) - pitchBelowApple
            guard tilt > cap else { break }
            tilt = cap
            appleDistance = distance + height / cos(tilt * .pi / 180)
        }
        let shift = height * tan(tilt * .pi / 180)
        let center = abs(shift) < 0.01 ? target
            : AzimuthalEquidistantProjection(center: target).unproject(x: shift * sin(heading * .pi / 180), y: shift * cos(heading * .pi / 180))
        return FilmCamera(center: center, distance: max(appleDistance, 50), pitch: tilt, heading: heading)
    }

    // MARK: Legs

    /// The flight from `a` to `b`, rising until both show at its top with `topMargin` (blind check 6, S1), and its
    /// heading: along the way (`nil`), or north all the way when its top lies beyond Apple's globe border
    /// (`FilmLens.headingLimit`), where Apple keeps the picture north up.
    static func legPath(from a: Stop, fromWidth: Double, to b: Stop, toWidth: Double, lens: FilmLens,
                        pitch: PitchPlan) -> (path: FlightPath, heading: Double?) {
        var rho = firstRho
        while true {
            let path = FlightPath(from: a.coordinate, width: fromWidth, to: b.coordinate, width: toWidth, rho: rho)
            let heading: Double? = path.highestWidth / FilmLens.extentPerDistance > FilmLens.headingLimit * 0.95 ? 0 : nil
            if rho >= largestRho { return (path, heading) }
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
}

extension TripFlight {
    /// The film's stops: each station's main place (the one it is named after), at its photos' altitude.
    public static func stops(of film: TripFilm, geometry: TripGeometry) -> [Stop] {
        film.stations.map { station in
            guard geometry.places.indices.contains(station.mainPlaceIndex) else { return Stop(coordinate: station.coordinate) }
            let place = geometry.places[station.mainPlaceIndex]
            return Stop(coordinate: place.coordinate, height: place.altitude ?? 0)
        }
    }
}
