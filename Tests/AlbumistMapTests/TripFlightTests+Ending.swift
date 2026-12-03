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

    static func film(_ stops: [TripFlight.Stop] = tuscany, lens: FilmLens = lens) -> TripFlight {
        TripFlight(stops: stops, home: nil, lens: lens, opening: .signature, ending: .lightRun)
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
            let (side, rise) = flight.standing(lift: markers[index].lift)
            return Round(x: point.x, y: point.y - rise, radius: side / 2)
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

    @Test("Fable's times: the camera rises 0 to 2.5 s, the light runs 2.5 to 4.5 s, the lines come 4.5 to 6 s, then the buttons")
    func fablesTimes() throws {
        let flight = Self.film()
        #expect(flight.ending == .lightRun)
        let rise = try Self.rise(flight)
        // „0 s“: the camera leaves the last stop as its photo goes back into its place.
        let zero = try #require(flight.visits.last).shrink
        #expect(abs(rise.start - zero) < 1e-9 && abs(rise.duration - 2.5) < 1e-9)
        let run = try #require(flight.runTime)
        #expect(abs(run.lowerBound - (zero + 2.5)) < 1e-9 && abs(run.upperBound - (zero + 4.5)) < 1e-9)
        #expect(abs(flight.endCardTime - (zero + 4.5)) < 1e-9 && abs(flight.endButtonsTime - (zero + 6)) < 1e-9)
        // The lines one after the other: the time with the card, then the name, then the numbers; all there at 6 s.
        let first = flight.frame(at: zero + 4.5)
        #expect(first.endCard == 0 && first.endRows == [1, 0, 0])
        let name = flight.frame(at: zero + 5.3)
        #expect(name.endCard == 1 && name.endRows[1] > 0.5 && name.endRows[2] == 0)
        let all = flight.frame(at: zero + 6)
        #expect(all.endRows == [1, 1, 1] && all.endButtons == 0)
        #expect(flight.frame(at: zero + 6.5).endButtons == 1)
        // Nothing of it before the light: every photo lying in its place. The camera glides on under the titles as before.
        let before = flight.frame(at: run.lowerBound - 0.01)
        #expect(before.run == nil && before.markers.allSatisfy { $0.kind == .photo && $0.lift == 0 })
        #expect(abs(flight.duration - (rise.end + TripFlight.endGlideSeconds)) < 1e-9)
    }

    @Test("The camera rises to the whole trip in one smooth move, at most as fast as beginning A's descent", arguments: trips.indices)
    func risesSmoothly(trip: Int) throws {
        let stops = Self.trips[trip]
        let flight = Self.film(stops)
        let rise = try Self.rise(flight)
        // Tuscany in Fable's 2.5 s; wider trips at the same pace from higher up, at most 3.5 s.
        #expect(trip == 0 ? abs(rise.duration - TripFlight.riseSeconds) < 1e-9 : rise.duration >= TripFlight.riseSeconds - 1e-9)
        #expect(rise.duration <= TripFlight.longestRise + 1e-9)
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
        #expect(fastest <= 4.2, "zooms \(fastest) a second")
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
        let standing = flight.standing(lift: 1)
        #expect(standing.side == flight.standingSide && standing.side > TripFlight.roundSide && standing.side <= 44)
        #expect(abs(standing.rise - standing.side / 2 - TripFlight.stemHeight) < 1e-9)
        #expect(flight.standing(lift: 0) == (TripFlight.roundSide, 0))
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

    @Test("Fable's test: once all stand, no photo covers another by more than a third, with 4, 8 and 14 stops",
          arguments: trips.indices)
    func photosDoNotCoverEachOther(trip: Int) throws {
        let stops = Self.trips[trip]
        for lens in [Self.lens, Self.small] {
            let flight = Self.film(stops, lens: lens)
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
        let titled = TripFlight(stops: Self.tuscany, home: nil, lens: Self.lens, opening: .signature)
        let calm = TripFlight(stops: Self.tuscany, home: nil, lens: Self.lens, calm: true, ending: .lightRun)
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
        #expect(TripFlight(stops: [], home: nil, ending: .lightRun).ending == .closingTitles)
    }
}
