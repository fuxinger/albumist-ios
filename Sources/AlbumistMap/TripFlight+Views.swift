import Foundation
import AlbumistCore

extension TripFlight {
    /// A view of `points`: where it looks (on the ground), from how far, in which direction.
    struct View: Sendable {
        var target: GeoCoordinate
        var distance: Double
        var heading: Double
    }

    /// Home and the first stop from high up, the first way running up the screen; or, without home, the whole trip.
    static func openingView(stops: [Stop], home: GeoCoordinate?, lens: FilmLens) -> View {
        let first = stops[0].coordinate
        if let home {
            let way = FlightPath(from: home, width: 1, to: first, width: 1, rho: 1)
            let heading = way.bearing(along: 0.5)
            let houseDistance = MapHome.houseMinimumWidthMeters * 1.25 / lens.widthPerDistance
            return framing(Framing(points: [home, first], center: way.point(along: 0.5), heading: heading, pitch: openingPitch,
                                   band: openingBand, smallest: max(openingDistance, houseDistance)), lens: lens)
        }
        let points = stops.map(\.coordinate)
        let heading = stops.count > 1 ? FlightPath.bearing(from: first, to: stops[1].coordinate) : 0
        return framing(Framing(points: points, center: GeoMath.centroid(points) ?? first, heading: heading, pitch: openingPitch,
                               band: openingBand, smallest: openingDistanceWithoutHome), lens: lens)
    }

    /// The whole trip (and home) north up in the upper part of the screen.
    static func finaleView(stops: [Stop], home: GeoCoordinate?, lens: FilmLens) -> View {
        var points = stops.map(\.coordinate)
        var smallest = smallestFinaleDistance
        if let home {
            points.append(home)
            smallest = max(smallest, MapHome.houseMinimumWidthMeters * 1.25 / lens.widthPerDistance)
        }
        return framing(Framing(points: points, center: GeoMath.centroid(points) ?? points[0], heading: 0, pitch: finalePitch,
                               band: finaleBand, smallest: smallest), lens: lens)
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

    /// The leg from `a` to `b`, rising until both show at its top with `topMargin` (blind check 6, S1).
    static func legPath(from a: Stop, to b: Stop, width: Double, lens: FilmLens, pitch: PitchPlan) -> FlightPath {
        var rho = firstRho
        while true {
            let path = FlightPath(from: a.coordinate, width: width, to: b.coordinate, width: width, rho: rho)
            if rho >= largestRho { return path }
            // The flight as it will fly (its pace sets when it passes the top, and so the camera's direction there).
            let flight = FilmFlight(path: path, pace: FlightPace(endRatio: 0.06, topShare: path.apexShare), start: 0, duration: 1,
                                fromHeight: a.height, toHeight: b.height, heading: nil, pitch: pitch)
            let top = path.apexShare.map { flight.pace.time(atShare: $0) } ?? 0.5
            let camera = flight.camera(at: top)
            if lens.shows(a.coordinate, height: a.height, camera: camera, margin: topMargin),
               lens.shows(b.coordinate, height: b.height, camera: camera, margin: topMargin) {
                return path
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
