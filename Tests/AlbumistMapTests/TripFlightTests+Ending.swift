import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Fable's idea 9 „Finale: Lichtlauf, die Fotos springen auf“ (FABLE-IDEEN.md, Phase 2, Schritt 4; Fuchs 3.12.2026,
/// 16:31: „Erst den Anfang für alle. Dann das Ende für alle“), second by second as Fable wrote it, from when the camera
/// leaves the last stop: it rises to the whole trip in 2.5 s, a light runs along the whole line in 2 s and each stop's
/// small photo springs up on its stem as the light reaches it, the closing titles' lines come until 6 s, then the
/// buttons.
@Suite("Trip flight: the end, idea 9")
struct TripFlightEndingTests {
    static let tuscany = TripFlightCruiseTests.tuscany
    /// The film demo's iPhone (`FilmLens`, the Mac proof's simulator).
    static let lens = FilmLens(width: 390, height: 844)
    static let small = FilmLens(width: 375, height: 667)
    /// The film demo's trips, and Fable's test: „Aufnahmen mit 4, 8 und 14 Stationen“.
    static let trips: [[TripFlight.Stop]] = [tuscany, TripFlightJumpTests.farTrip, TripFlightOpeningTests.city,
                                             TripFlightTests.stops(100, count: 4), TripFlightTests.stops(30, count: 8),
                                             TripFlightTests.stops(30, count: 14), TripFlightTests.stops(9, count: 14)]

    /// Fable's test trips as the Mac proof plays them (`FilmProofTests.roundTrip`): public places in Tuscany and Umbria,
    /// 25 to 48 km apart, no mountains; and the blind critique's sum (3.12.2026): Tuscany's first five places and Rome.
    static let roundTrip: [TripFlight.Stop] = [
        stop(43.7687, 11.2531, 50), stop(43.9335, 10.9170, 67), stop(43.8429, 10.5027, 19), stop(43.5485, 10.3106, 3),
        stop(43.4020, 10.8607, 531), stop(43.3183, 11.3314, 322), stop(43.0925, 11.7808, 605), stop(43.2757, 11.9881, 494),
        stop(43.1107, 12.3908, 493), stop(42.7810, 12.4067, 410), stop(42.7185, 12.1107, 325), stop(42.4207, 12.1077, 326),
        stop(42.6355, 11.6705, 313), stop(42.7635, 11.1124, 10),
    ]
    static let probes: [[TripFlight.Stop]] = [
        [stop(43.7687, 11.2531, 50), stop(43.4677, 11.0432, 324), stop(43.3183, 11.3314, 322), stop(43.0925, 11.7808, 605)],
        Array(roundTrip.prefix(8)), roundTrip, Array(tuscany.prefix(5)) + [stop(41.9028, 12.4964, 21)],
    ]
    /// Where the closing titles' band begins on the film demo's iPhone (Mac proof 47183886355: the first line, the
    /// time, at 491 points with a name on one line, at 450 with „Kopenhagen und / Paris“; the band 120 points above it).
    static let oneLine = 371.0
    static let twoLines = 330.0

    static func stop(_ latitude: Double, _ longitude: Double, _ height: Double) -> TripFlight.Stop {
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: latitude, longitude: longitude), height: height)
    }

    static func film(_ stops: [TripFlight.Stop] = tuscany, lens: FilmLens = lens, titles: Double? = nil) -> TripFlight {
        TripFlight(stops: stops, home: nil, lens: lens, opening: .signature, ending: .lightRun, titles: titles, edition: .journey)
    }

    /// The flight up from the last stop.
    static func rise(_ flight: TripFlight) throws -> FilmFlight {
        try #require(TripFlightTests.flights(flight).first { $0.role == .rise })
    }

    /// A round photo on the screen: its middle and radius (points).
    struct Round {
        var x: Double
        var y: Double
        var radius: Double
    }

    /// Every stop's photo at `t` as the film shows it: over its place on the map, standing up as far as it has sprung.
    static func photos(_ flight: TripFlight, at t: Double) throws -> [Round] {
        let camera = flight.camera(at: t)
        let markers = flight.frame(at: t).markers
        return try flight.stops.indices.map { index in
            let point = try #require(flight.lens.project(flight.stops[index].coordinate, camera: camera))
            let stand = flight.standing(index, lift: markers[index].lift)
            return Round(x: point.x + stand.x, y: point.y + stand.y, radius: stand.side / 2)
        }
    }

    /// The share of the smaller of two round photos that the other covers.
    static func covered(_ a: Round, _ b: Round) -> Double {
        let d = hypot(a.x - b.x, a.y - b.y)
        let small = min(a.radius, b.radius), large = max(a.radius, b.radius)
        if d >= small + large { return 0 }
        if d <= large - small { return 1 }
        let lens = small * small * acos((d * d + small * small - large * large) / (2 * d * small))
            + large * large * acos((d * d + large * large - small * small) / (2 * d * large))
            - 0.5 * ((-d + small + large) * (d + small - large) * (d - small + large) * (d + small + large)).squareRoot()
        return lens / (.pi * small * small)
    }

    /// The share of the line from the first stop to the last before `spot`.
    static func share(_ spot: FilmRun.Spot, _ flight: TripFlight) -> Double {
        let lengths = flight.route.legs.map { GeoMath.distance($0.from, $0.to) }
        return (lengths.prefix(spot.leg).reduce(0, +) + lengths[spot.leg] * spot.along) / lengths.reduce(0, +)
    }

    @Test("Fable's times: the camera rises, the light runs for 2 s, the lines come in the 1.5 s after it, then the buttons")
    func fablesTimes() throws {
        let flight = Self.film()
        #expect(flight.ending == .lightRun)
        let rise = try Self.rise(flight)
        // „0 s“: the camera leaves the last stop as its photo goes back into its place.
        let zero = try #require(flight.visits.last).shrink
        // Fable's 2.5 s; since 22.12.2026 longer where the camera would rise faster than it fell onto the first stop.
        #expect(abs(rise.start - zero) < 1e-9 && rise.duration >= 2.5 && rise.duration < 3.6, "\(rise.duration) s")
        let run = try #require(flight.runTime), up = rise.end
        #expect(abs(run.lowerBound - up) < 1e-9 && abs(run.upperBound - (up + 2)) < 1e-9)
        #expect(abs(flight.endCardTime - (up + 2)) < 1e-9 && abs(flight.endButtonsTime - (up + 3.5)) < 1e-9)
        // The lines one after the other: the time with the card, then the name, then the numbers; all there 3.5 s after the rise.
        let first = flight.frame(at: up + 2)
        #expect(first.endCard == 0 && first.endRows == [1, 0, 0])
        let name = flight.frame(at: up + 2.8)
        #expect(name.endCard == 1 && name.endRows[1] > 0.5 && name.endRows[2] == 0)
        let all = flight.frame(at: up + 3.5)
        #expect(all.endRows == [1, 1, 1] && all.endButtons == 0)
        #expect(flight.frame(at: up + 4).endButtons == 1)
        // Nothing of it before the light: every photo lying in its place. The camera glides on under the titles as before.
        let before = flight.frame(at: run.lowerBound - 0.01)
        #expect(before.run == nil && before.markers.allSatisfy { $0.kind == .photo && $0.lift == 0 })
        #expect(abs(flight.duration - (rise.end + TripFlight.endGlideSeconds)) < 1e-9)
    }

    @Test("The camera rises to the whole trip in one smooth move, at most as fast as it fell onto the first stop", arguments: trips.indices)
    func risesSmoothly(trip: Int) throws {
        let stops = Self.trips[trip]
        let flight = Self.film(stops)
        let rise = try Self.rise(flight)
        #expect(rise.duration >= TripFlight.riseSeconds - 1e-9)
        var before = flight.camera(at: rise.start)
        var fastest = 0.0
        for t in stride(from: rise.start + 1.0 / 60, through: rise.end, by: 1.0 / 60) {
            let camera = flight.camera(at: t)
            #expect(camera.distance >= before.distance - 1e-6, "comes closer at \(t) s")
            let view = camera.distance * FilmLens.extentPerDistance
            #expect(GeoMath.distance(before.center, camera.center) < 0.05 * view, "the picture jumps at \(t) s")
            #expect(camera.pitch <= FilmLens.maximumPitch(at: camera.distance) - 1)
            fastest = max(fastest, abs(log(camera.distance / before.distance)) * 60)
            before = camera
        }
        // Until 22.12.2026 up to 3.7 (5.3 doublings a second). Longer than `longestRise` only where it would be faster than that.
        #expect(fastest <= TripFlight.longZoom * 1.01, "zooms \(fastest) a second")
        #expect(rise.duration <= TripFlight.longestRise + 1e-9 || fastest > TripFlight.longZoom * 0.97, "\(rise.duration) s")
        // It gets to the last picture still moving away, and glides on.
        let finale = TripFlight.finaleView(stops: stops, home: nil, lens: Self.lens,
                                           band: TripFlight.standingBand(stops: stops.count, lens: Self.lens))
        let wanted = TripFlight.camera(looking: finale.target, height: 0, distance: finale.distance, pitch: finale.pitch, heading: 0)
        let last = flight.camera(at: rise.end)
        #expect(abs(last.distance / wanted.distance - 1) < 1e-3 && abs(last.pitch - wanted.pitch) < 0.1)
        #expect(flight.camera(at: rise.end + 0.5).distance > last.distance)
    }

    @Test("The light runs along the whole line from the first stop to the last; each photo springs up as it gets there",
          arguments: trips.indices)
    func lightReachesEachStop(trip: Int) throws {
        let stops = Self.trips[trip]
        let flight = Self.film(stops)
        let run = try #require(flight.runTime)
        #expect(flight.pops.count == stops.count)
        #expect(abs(flight.pops[0] - run.lowerBound) < 1e-6 && abs(flight.pops[stops.count - 1] - run.upperBound) < 1e-6)
        #expect(zip(flight.pops, flight.pops.dropFirst()).allSatisfy { $0 <= $1 })
        for (index, pop) in flight.pops.enumerated() {
            // Where the light is as the photo springs up: at the stop.
            let head = try #require(flight.frame(at: pop).run).head
            let away = GeoMath.distance(flight.route.legs[head.leg].point(along: head.along), stops[index].coordinate)
            #expect(away < 50, "stop \(index): the light is \(away) m away")
            #expect(flight.frame(at: pop - 0.01).markers[index].lift == 0)
            #expect(flight.frame(at: pop + 0.05).markers[index].lift > 0)
        }
        // On along the line, never back, its bright stretch behind it; strong while it runs, out after the last stop.
        var before = 0.0
        for t in stride(from: run.lowerBound, through: run.upperBound, by: 1.0 / 60) {
            let light = try #require(flight.frame(at: t).run)
            let share = Self.share(light.head, flight)
            #expect(share >= before - 1e-9, "goes back at \(t) s")
            let tail = Self.share(light.tail, flight), middle = Self.share(light.middle, flight)
            #expect(tail <= middle && middle <= share && share - tail <= TripFlight.runTrail + 1e-6)
            before = share
        }
        #expect(abs(Self.share(try #require(flight.frame(at: run.upperBound).run).head, flight) - 1) < 1e-9)
        #expect(flight.frame(at: run.lowerBound).run?.light == 0)
        #expect(flight.frame(at: (run.lowerBound + run.upperBound) / 2).run?.light == 1)
        #expect(flight.frame(at: run.upperBound + TripFlight.runLightOut + 0.01).run == nil)
    }

    @Test("Each photo springs up on its stem: from lying in its place to standing, about 10 % over, settled within 0.6 s")
    func photosSpringUp() throws {
        let flight = Self.film()
        let pop = flight.pops[2]
        var before = 0.0
        var highest = 0.0
        for t in stride(from: pop, through: pop + 1, by: 1.0 / 60) {
            let lift = flight.frame(at: t).markers[2].lift
            #expect(abs(lift - before) < 0.15, "jumps at \(t - pop) s")
            highest = max(highest, lift)
            before = lift
        }
        #expect(highest > 1.05 && highest < 1.12, "springs \(highest)")
        #expect(abs(flight.frame(at: pop + 0.6).markers[2].lift - 1) < 0.03)
        #expect(abs(flight.frame(at: flight.duration).markers[2].lift - 1) < 1e-6)
        // Standing it is bigger than lying (Tuscany: up to 44 points, „Größe nach Anzahl“), its lower edge a stem above
        // its place; lying it is the round photo on its place.
        let standing = flight.standing(2, lift: 1)
        #expect(standing.side == flight.standingSide && standing.side > TripFlight.roundSide && standing.side <= 44)
        #expect(abs(standing.rise - standing.side / 2 - TripFlight.stemHeight) < 1e-9)
        let lying = flight.standing(2, lift: 0)
        #expect(lying.side == TripFlight.roundSide && lying.rise == 0)
        // With many stops the photos stand as big as they lie on the map.
        #expect(Self.film(Self.trips[5]).standingSide == TripFlight.roundSide)
    }

    @Test("The whole trip lies in the upper part of the screen, its standing photos as far below the top as Build 58's places",
          arguments: trips.indices)
    func wholeTripAbove(trip: Int) throws {
        let stops = Self.trips[trip]
        for lens in [Self.lens, Self.small] {
            let flight = Self.film(stops, lens: lens)
            let run = try #require(flight.runTime)
            for t in [run.lowerBound, run.upperBound] {
                for photo in try Self.photos(flight, at: t + 1) {
                    #expect(photo.x - photo.radius >= 0 && photo.x + photo.radius <= lens.width, "beside the screen at \(t) s")
                    #expect(photo.y - photo.radius >= TripFlight.finaleBand.top * lens.height - 1, "too high at \(t) s")
                    #expect(photo.y <= TripFlight.finaleBand.bottom * lens.height, "in the closing titles at \(t) s")
                }
            }
        }
    }

    @Test("Above the closing titles: the lowest place and its shadow stand where their band is still clear, however tall it is",
          arguments: (trips + probes).indices)
    func wholeTripAboveTheTitles(trip: Int) throws {
        let stops = (Self.trips + Self.probes)[trip]
        // The same card on the small iPhone (it is as tall in points), and the largest text on the big one.
        for (lens, titles) in [(Self.lens, Self.oneLine), (Self.lens, Self.twoLines), (Self.lens, 250), (Self.small, Self.oneLine - 177),
                               (Self.small, Self.twoLines - 177)] {
            let flight = Self.film(stops, lens: lens, titles: titles)
            let run = try #require(flight.runTime)
            var lowest = 0.0
            for t in stride(from: run.lowerBound, through: flight.duration, by: 1.0 / 15) {
                let camera = flight.camera(at: t)
                lowest = max(lowest, try flight.stops.map { try #require(lens.project($0.coordinate, camera: camera)).y }.max() ?? 0)
            }
            // Where the titles leave no room the trip keeps `smallestBand` of the screen, reaching into their band.
            let band = TripFlight.standingBand(stops: stops.count, lens: lens)
            let room = (band.top + TripFlight.smallestBand) * lens.height
            let limit = TripFlight.lowestPlace(titles: titles)
            #expect(lowest <= max(limit + 1, room + 15), "\(stops.count) stops on \(lens.width) × \(lens.height), titles at \(titles): \(lowest)")
            // And no lower than needed: the trip keeps its place when it fits.
            let free = Self.film(stops, lens: lens)
            #expect(flight.standingSide <= free.standingSide)
            for photo in try Self.photos(flight, at: flight.duration) {
                #expect(photo.y - photo.radius >= TripFlight.finaleBand.top * lens.height - 1)
                #expect(photo.x - photo.radius >= 0 && photo.x + photo.radius <= lens.width)
            }
        }
    }

    /// Fourteen places 9 km apart are denser than the film demo's trips and Fable's test (25 to 48 km): there photos as
    /// small as on the map cannot all stand clear of each other's places on one length of stem; Fable's test holds
    /// (`photosDoNotCoverEachOther`).
    @Test("No standing photo covers another place: crowded photos lean on their stems, as little as clears them",
          arguments: (trips + probes).indices.filter { $0 != 6 })
    func photosKeepOffOtherPlaces(trip: Int) throws {
        let stops = (Self.trips + Self.probes)[trip]
        let titles = trip == 1 ? Self.twoLines : Self.oneLine
        let flight = Self.film(stops, lens: Self.lens, titles: titles)
        let stood = try #require(flight.pops.last) + 0.6
        var nearest = Double.infinity
        for t in stride(from: stood, through: flight.duration, by: 1.0 / 15) {
            let camera = flight.camera(at: t)
            let places = try flight.stops.map { try #require(Self.lens.project($0.coordinate, camera: camera)) }
            for (index, photo) in try Self.photos(flight, at: t).enumerated() {
                for (other, place) in places.enumerated() where other != index {
                    nearest = min(nearest, hypot(photo.x - place.x, photo.y - place.y) - photo.radius)
                }
            }
        }
        // Each place's middle, its stem's foot, stays clear (its dot is 6 points each way).
        #expect(nearest >= 4, "\(stops.count) stops: a photo \(nearest) points from another place")
        let leans = flight.leans.map { abs($0) * 180 / .pi }
        #expect(leans.allSatisfy { $0 <= 60 + 1e-9 })
        #expect(leans.filter { $0 > TripFlight.steepLean + 1e-9 }.count <= 2, "\(leans)")
        // Places far apart (Copenhagen and Paris, 4 places 100 km apart, Fable's 4 places): every photo straight up.
        if [1, 3, 7].contains(trip) { #expect(leans.allSatisfy { $0 == 0 }, "\(leans)") }
    }
}

extension TripFlightEndingTests {
    @Test("A leaning photo: its middle on the stem's line, its lower edge a stem from its place")
    func leaningPhoto() throws {
        let flight = Self.film(Self.probes[2], titles: Self.oneLine)
        let index = try #require(flight.leans.firstIndex { $0 != 0 })
        let stand = flight.standing(index, lift: 1)
        #expect(abs(stand.lean - flight.leans[index]) < 1e-12 && abs(stand.rise - TripFlight.stemHeight - stand.side / 2) < 1e-9)
        #expect(abs(atan2(stand.x, -stand.y) - stand.lean) < 1e-9)
        let lying = flight.standing(index, lift: 0)
        #expect(lying.x == 0 && lying.y == 0 && lying.side == TripFlight.roundSide)
    }

    @Test("Fable's test: once all stand, no photo covers another by more than a third, with 4, 8 and 14 stops",
          arguments: (trips + probes).indices)
    func photosDoNotCoverEachOther(trip: Int) throws {
        let stops = (Self.trips + Self.probes)[trip]
        for (lens, titles) in [(Self.lens, nil), (Self.lens, Self.oneLine), (Self.small, nil), (Self.small, Self.oneLine - 177)] as [(FilmLens, Double?)] {
            let flight = Self.film(stops, lens: lens, titles: titles)
            let stood = try #require(flight.pops.last) + 0.6
            var worst = 0.0
            for t in stride(from: stood, through: flight.duration, by: 1.0 / 15) {
                let photos = try Self.photos(flight, at: t)
                for (index, a) in photos.enumerated() {
                    for b in photos[(index + 1)...] { worst = max(worst, Self.covered(a, b)) }
                }
            }
            #expect(worst <= 1.0 / 3, "\(stops.count) stops on \(lens.width) × \(lens.height): \(worst) of a photo covered")
        }
    }

    @Test("Every other film keeps Build 58's end, and the calm one its own")
    func othersKeepTheirEnd() throws {
        let titled = TripFlight(stops: Self.tuscany, home: nil, lens: Self.lens, opening: .signature, edition: .journey)
        let calm = TripFlight(stops: Self.tuscany, home: nil, lens: Self.lens, calm: true, ending: .lightRun, edition: .journey)
        for flight in [titled, calm] {
            #expect(flight.ending == .closingTitles && flight.runTime == nil && flight.pops.isEmpty)
            #expect(flight.standingSide == TripFlight.roundSide)
            for (_, frame) in TripFlightTests.frames(flight) {
                #expect(frame.run == nil && frame.endRows == [1, 1, 1] && frame.markers.allSatisfy { $0.lift == 0 })
            }
        }
        // Build 58's times: the closing titles 0.5 s before the camera gets to the last picture, the buttons 1.4 s later.
        let rise = try Self.rise(titled)
        #expect(abs(titled.endCardTime - (rise.end - TripFlight.endCardLead)) < 1e-9)
        #expect(abs(titled.endButtonsTime - titled.endCardTime - TripFlight.endButtonsDelay) < 1e-9)
        #expect(TripFlight(stops: [], home: nil, ending: .lightRun, edition: .journey).ending == .closingTitles)
    }
}
