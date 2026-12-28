import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// The film of every trip of a library written outside the app, above all of the real photo timelines of A140 (`ALBUMIST_WORLDS_FILMS=1`;
/// Fuchs 28.12.2026: „Ich will auf jeden Fall den Film darin gerechnet haben. Da muss ein Prüfprogramm existieren sonst dauert das ewig.“):
/// planned as the app plans it (`FilmRequest(journey:)`, `FilmJourneyProfile.directed`), flown picture by picture and measured in the units of
/// the limits that made-up trips keep (`FilmAnywhereTests`, `FilmBigTripTests`, `FilmLandsAtPhotoTests`). Which limit holds is the harness's
/// question, so a stricter one needs no new run of the app.
///
/// Not in it: what only an iPhone shows (Apple's map, its roads, photos that load late). Numbers only, never a title, a place or a day.
extension WorldExportTests {
    static let films = environment["ALBUMIST_WORLDS_FILMS"] == "1"

    struct FilmReport {
        /// Trips on the map; those that are no film are photo stories of one place.
        var trips = 0
        var films: [FilmMoves] = []
        /// The first film itself, for the faults planted into it (`WorldExportTests+FilmCases`); not in the file.
        var first: Film?

        var json: [String: Any] { ["trips": trips, "films": films.map(\.json)] }
    }

    /// Every trip the map shows, as `WorldMapData` and `StartTravel` hand it to its film. Every other one with houses in 3D at its high point,
    /// where the camera goes lower; every third on the small iPhone.
    static func filmReport(of observed: Observed, trips: [Trip]) -> FilmReport {
        let snapshot = observed.snapshot, facts = observed.facts
        let counted = MapInput.countedTrips(shown: snapshot?.proposals ?? [], dismissed: snapshot?.dismissed ?? [])
        let input = MapInput(facts: facts, trips: trips, homeSettings: observed.home, detectedHome: observed.detectedHome, calendar: Fixture.calendar,
                             now: observed.clock, countedTrips: counted)
        let made = MapSummary.make(input), own = Dictionary(grouping: facts.filter { $0.tripID != nil }) { $0.tripID! }
        let today = MapSummary.exactHomeToday(input)
        var report = FilmReport(trips: made.summary.trips.count)
        for (index, trip) in made.summary.trips.enumerated() where TripFilm(geometry: trip.geometry).kind == .film {
            let lens = index % 3 == 2 ? FilmLens(width: 375, height: 667) : FilmLens(width: 402, height: 874, below: 14)
            let film = Film(trip, facts: own[trip.id] ?? [], drawn: made.drawn, lens: lens, detailed: index % 2 == 0)
            report.films.append(FilmMoves(film, trip: index, home: today))
            if report.first == nil { report.first = film }
        }
        return report
    }

    /// A trip's film, planned as the app does.
    struct Film {
        let journey: FilmJourney
        let flight: TripFlight
        /// Every point it flies to or draws.
        let points: [GeoCoordinate]

        init(_ trip: MapTrip, facts: [AssetFacts], drawn: DrawnPhotos, lens: FilmLens, detailed: Bool) {
            var photos = TripPhotos.collect(geometry: trip.geometry, ownFacts: facts)
            photos.locations = TripPhotos.locations(of: facts, drawn: drawn)
            photos.looks = TripPhotos.looks(of: facts)
            journey = FilmJourney(geometry: trip.geometry, photos: photos, choices: 3)
            let direction = journey.direction, places = journey.vias(geometry: trip.geometry)
            var stops = TripFlight.stops(of: journey.stations, geometry: trip.geometry, leadCoordinates: journey.leadCoordinates, sights: journey.sights)
            if detailed, let high = direction.highlight, stops.indices.contains(high) { stops[high].hasDetailed3D = true }
            let vias = photos.locations.isEmpty ? places : journey.routeWaypoints(geometry: trip.geometry, photos: photos)
            flight = TripFlight(stops: stops, home: trip.home?.coordinate, lens: lens, calm: false, bloom: FilmDirection.bloom, pairs: journey.pairs,
                                opening: .album, ending: .album, titles: nil, legLines: true, highlight: direction.highlight, lineupPhotos: true,
                                wholeFirst: nil, ride: true, passing: direction.passing,
                                postcardLengths: Dictionary(uniqueKeysWithValues: direction.passing.map { ($0, 12) }), combined: true,
                                longerCaptions: false, beginning: FilmDirection.beginning, vias: vias, places: places, roads: [], edition: .journey)
            points = stops.flatMap { [$0.coordinate, $0.focusCoordinate] } + vias.flatMap { $0 }
        }
    }

    /// What a film's camera does. Per frame of 60 a second, in points of the screen, where nothing else is said.
    struct FilmMoves {
        /// By code, so that the harness needs no list of its own.
        private(set) var values: [String: Double] = [:]

        var json: [String: Double] { values.mapValues { $0.isFinite ? ($0 * 1_000).rounded() / 1_000 : -1 } }

        /// `flown`: the camera at a time, if it is not the film's own (a planted fault, `WorldExportTests+FilmCases`).
        init(_ film: Film, trip: Int, home: GeoCoordinate?, flown: ((Double) -> FilmCamera)? = nil) {
            let flight = film.flight, flown = flown ?? flight.camera(at:)
            values = ["trip": Double(trip), "stops": Double(flight.stops.count), "passed": Double(flight.passing.count),
                      "seconds": flight.duration, "whole": flight.duration - flight.start, "wide": flight.lens.width]
            camera(flight, flown: flown)
            places(film, home: home, flown: flown)
            photos(film, flown: flown)
        }

        /// How the camera moves (`FilmAnywhereTests.checkMoves`, `FilmBigTripTests.limits`, `FilmEvenCameraTests`).
        private mutating func camera(_ flight: TripFlight, flown: (Double) -> FilmCamera) {
            var tally = FilmTally(flight), camera = flown(0)
            for frame in 0..<max(Int(flight.duration * FilmTally.rate), 0) {
                let time = Double(frame) / FilmTally.rate, next = flown(time + 1 / FilmTally.rate)
                guard next.distance.isFinite, next.pitch.isFinite, next.heading.isFinite, next.center.isPlausible else {
                    values["lost"] = time
                    return
                }
                tally.note(from: camera, to: next, frame: frame)
                camera = next
            }
            values.merge(tally.values) { _, new in new }
        }

        /// How far the ground under five spots of the screen moves from one camera to the next (`FilmEvenCameraTests.steps`).
        fileprivate static func steps(from camera: FilmCamera, to next: FilmCamera, lens: FilmLens) -> [(x: Double, y: Double)] {
            [(0.5, 0.5), (0.15, 0.17), (0.85, 0.17), (0.15, 0.82), (0.85, 0.82)].compactMap { spot in
                let x = spot.0 * lens.width, y = spot.1 * lens.height
                guard let ground = lens.ground(x: x, y: y, camera: camera, height: camera.aim),
                      let at = lens.project(ground, height: camera.aim, camera: next) else { return nil }
                return (at.x - x, at.y - y)
            }
        }

        /// The fastest the ground runs through the middle of the screen while the camera stands over a place and its photo is not open yet:
        /// there the eye looks at the place. In widths of the screen a second, as camera people count.
        private static func pace(_ flight: TripFlight, flown: (Double) -> FilmCamera, from start: Double, to end: Double) -> Double {
            let apple = flight.lens.apple, step = 1.0 / 30
            return stride(from: start + step, to: end - step, by: step).map { time in
                guard flight.frame(at: time).mapShows,
                      let middle = steps(from: flown(time), to: flown(time + step), lens: apple).first else { return 0 }
                return hypot(middle.x, middle.y) / step / flight.lens.width
            }.max() ?? 0
        }

        fileprivate static func share(_ share: Double, of values: [Double]) -> Double {
            values.isEmpty ? 0 : values.sorted()[min(values.count - 1, Int(Double(values.count) * share))]
        }

        /// Where it lands, what its last picture shows, how near it comes to today's home, and how often it goes back at once.
        private mutating func places(_ film: Film, home: GeoCoordinate?, flown: (Double) -> FilmCamera) {
            let flight = film.flight, stops = flight.stops
            values["landing"] = stops.indices.filter { !flight.passing.contains($0) }.map { index in
                let center = flown(flight.visits[index].arrival - 1e-6).center
                return [stops[index].landing, stops[index].coordinate, stops[index].focusCoordinate].map { GeoMath.distance(center, $0) }.min() ?? 0
            }.max() ?? 0
            let last = flown(flight.duration)
            values["unseen"] = Double(stops.count { !flight.lens.shows($0.coordinate, height: 0, camera: last, margin: 0) })
            values["near_home"] = home.map { home in
                Double(film.points.count { GeoMath.distance($0, home) <= MapHome.maximumRoundingMeters })
            } ?? 0
            values["back"] = Double(stops.indices.dropLast(2).count { index in
                let there = GeoMath.distance(stops[index].coordinate, stops[index + 1].coordinate)
                return GeoMath.distance(stops[index].coordinate, stops[index + 2].coordinate) < min(5_000, there / 4)
            })
        }

        /// How long the photos stand and how long there is none.
        private mutating func photos(_ film: Film, flown: (Double) -> FilmCamera) {
            let flight = film.flight, landings = flight.visits.indices.filter { flight.visits[$0].pass == nil }.map { flight.visits[$0] }
            values["empty"] = Double(film.journey.best.count(where: \.isEmpty))
            values["shortest"] = landings.map { $0.fall - $0.full }.min() ?? 0
            values["arrives"] = landings.map { $0.open - $0.arrival }.min() ?? 0
            values["look_pace"] = landings.map { Self.pace(flight, flown: flown, from: $0.arrival, to: $0.open) }.max() ?? 0
            values["longest_way"] = zip(landings, landings.dropFirst()).map { $1.open - $0.closed }.max() ?? 0
            // A side place shows its photo as a postcard while the camera passes, so a long way between two landings is not always an empty one.
            let shown = flight.visits.map { $0.pass ?? $0.open...$0.closed }
            let gaps = shown.indices.dropLast().map { shown[$0 + 1].lowerBound - shown[$0].upperBound }
            values["no_photo"] = max(0, gaps.max() ?? 0)
            values["no_photo_km"] = gaps.indices.max { gaps[$0] < gaps[$1] }.map {
                GeoMath.distance(flight.stops[$0].coordinate, flight.stops[$0 + 1].coordinate) / 1_000
            } ?? 0
        }
    }
}

/// The most of a value, and when.
private struct FilmMost {
    var much = 0.0, at = 0.0

    /// Asks `counts` only where it would be the new most: where the map shows is slow to say.
    mutating func note(_ value: Double, _ time: Double, _ counts: () -> Bool) { if value > much, counts() { (much, at) = (value, time) } }
}

/// What a film's camera does from one picture to the next, added up over the film (`WorldExportTests.FilmMoves.camera`).
private struct FilmTally {
    static let rate = 60.0
    private let flight: TripFlight
    /// From here on it rises to show the whole trip: zoom and turn are the ending's own.
    private let rise: Double
    private var jolt = FilmMost(), jump = FilmMost(), zoom = FilmMost(), dive = FilmMost(), turn = FilmMost(), tip = FilmMost(), steep = 0.0
    private var paces: [Double] = [], changes: [Double] = [], busy = 0, seen = 0, isSeen = false
    private var before: [(x: Double, y: Double)] = []

    init(_ flight: TripFlight) {
        self.flight = flight
        rise = flight.shots.lazy.compactMap { shot -> Double? in
            if case .flight(let leg) = shot.shot, leg.role == .rise { leg.start } else { nil }
        }.first ?? flight.duration
    }

    mutating func note(from camera: FilmCamera, to next: FilmCamera, frame: Int) {
        let time = Double(frame) / Self.rate, flight = flight
        let shows = { [-1, 0, 1].allSatisfy { flight.frame(at: time + $0 / Self.rate).mapShows } }
        if frame % 6 == 0 { isSeen = flight.frame(at: time).mapShows }
        let now = WorldExportTests.FilmMoves.steps(from: camera, to: next, lens: flight.lens.apple)
        let zooms = abs(log(next.distance / camera.distance)) * Self.rate, tips = abs(next.pitch - camera.pitch) * Self.rate
        let turns = abs(FilmCamera.turn(from: camera.heading, to: next.heading)) * Self.rate
        if now.count == before.count {
            let change = zip(now, before).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0
            jolt.note(change, time, shows)
            if isSeen { changes.append(change) }
        }
        before = now
        steep = max(steep, next.pitch - FilmLens.maximumPitch(at: next.distance))
        jump.note(GeoMath.distance(camera.center, next.center) / (next.distance * FilmLens.extentPerDistance), time, shows)
        tip.note(tips, time, shows)
        if time < rise {
            if flight.openingDescent?.contains(time) == true { dive.note(zooms, time, shows) } else { zoom.note(zooms, time, shows) }
            turn.note(turns, time, shows)
        }
        guard isSeen else { return }
        seen += 1
        if let middle = now.first { paces.append(hypot(middle.x, middle.y) * Self.rate / flight.lens.height) }
        if [zooms > 0.7, turns > 5, tips > 8].count(where: \.self) >= 2 { busy += 1 }
    }

    var values: [String: Double] {
        var values = ["steep": steep, "busy": seen > 0 ? Double(busy) / Double(seen) : 0, "map_seconds": Double(seen) / Self.rate]
        for (code, one) in [("jolt", jolt), ("jump", jump), ("zoom", zoom), ("dive", dive), ("turn", turn), ("tip", tip)] {
            (values[code], values[code + "_at"]) = (one.much, one.at)
        }
        let share = WorldExportTests.FilmMoves.share
        (values["pace50"], values["pace95"], values["change95"]) = (share(0.5, paces), share(0.95, paces), share(0.95, changes))
        return values
    }
}
