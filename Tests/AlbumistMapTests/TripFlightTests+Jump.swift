import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Fable's idea 3 „Zeitsprung für lange Etappen“ (FABLE-IDEEN.md, Phase 2, Schritt 4: „0 bis 2 s Abflug entlang der
/// Linie. 2,0 bis 2,6 s legt sich ein weicher, heller Schleier im Ton der Reise über das Bild, darin die Zeile „Zwei Tage
/// später · 900 km“. 2,6 bis 5,5 s gibt er den Anflug frei“), with Fable's own changes (Schritt 7: „nur über etwa 300 km,
/// höchstens zweimal je Film, hell statt dunkel“) and his probe with a far trip, here Copenhagen to Paris.
@Suite("Trip flight: time jump")
struct TripFlightJumpTests {
    /// Fable's probe „mit einer Fernreise“: Copenhagen (Nyhavn) to Paris (the Seine), about 1,030 km.
    static let farTrip = [
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 55.6798, longitude: 12.5914), height: 2),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 48.8566, longitude: 2.3522), height: 35),
    ]

    /// Stops whose legs are `kms` long, east and north-north-east by turns.
    static func trip(_ kms: [Double]) -> [TripFlight.Stop] {
        var here = GeoCoordinate(latitude: 44.0, longitude: 2.0)
        var stops = [TripFlight.Stop(coordinate: here, height: 100)]
        for (index, km) in kms.enumerated() {
            let bearing = (index % 2 == 0 ? 80.0 : 20.0) * .pi / 180
            here = AzimuthalEquidistantProjection(center: here).unproject(x: km * 1_000 * sin(bearing), y: km * 1_000 * cos(bearing))
            stops.append(TripFlight.Stop(coordinate: here, height: 100))
        }
        return stops
    }

    /// Legs of 400, 2,000, 50, 1,000 and 320 km.
    static let mixed = trip([400, 2_000, 50, 1_000, 320])

    /// A jump's departure (it starts as the photo goes back) and approach (it lands at the next stop).
    static func flights(of jump: FilmJump, in flight: TripFlight) throws -> (departure: FilmFlight, approach: FilmFlight) {
        let flights = TripFlightTests.flights(flight)
        let departure = try #require(flights.first { $0.role == .departure && abs($0.start - flight.visits[jump.from].shrink) < 1e-9 })
        let approach = try #require(flights.first { $0.role == .approach && $0.end > jump.reveal && $0.end < jump.reveal + 10 })
        return (departure, approach)
    }

    @Test("Only legs of about 300 km and more jump, at most two a film, the longest; the calm film never")
    func jumpsOnlyTheLongestLongLegs() {
        #expect(TripFlight(stops: TripFlightCruiseTests.tuscany, home: nil, edition: .journey).jumps.isEmpty)
        #expect(TripFlight(stops: Self.trip([300, 300]), home: nil, edition: .journey).jumps.isEmpty)
        #expect(TripFlight(stops: Self.trip([320]), home: nil, edition: .journey).jumps.map(\.from) == [0])
        let mixed = TripFlight(stops: Self.mixed, home: nil, edition: .journey)
        #expect(mixed.jumps.map(\.from) == [1, 3])
        #expect(mixed.jumps.map(\.to) == [2, 4])
        // The other long legs keep Build 58's arc; the short one cruises.
        let roles = TripFlightTests.flights(mixed).map(\.role)
        #expect(roles.filter { $0 == .departure }.count == 2 && roles.filter { $0 == .approach }.count == 2)
        #expect(TripFlightTests.legs(mixed).count == 3)
        #expect(TripFlight(stops: Self.mixed, home: nil, calm: true, edition: .journey).jumps.isEmpty)
        let far = TripFlight(stops: Self.farTrip, home: nil, edition: .journey)
        #expect(far.jumps.count == 1)
        #expect(abs(far.jumps[0].meters / 1_000 - 1_030) < 30, "\(far.jumps[0].meters / 1_000) km")
    }

    @Test("Fable's timing: 2 s departure, the veil until 2.6 s, the landing at 5.5 s")
    func fablesTiming() throws {
        for flight in [TripFlight(stops: Self.farTrip, home: nil, edition: .journey), TripFlight(stops: Self.mixed, home: nil, edition: .journey)] {
            for jump in flight.jumps {
                let (departure, approach) = try Self.flights(of: jump, in: flight)
                #expect(abs(jump.start - departure.start - 2.0) < 1e-9)
                #expect(abs(jump.cut - departure.start - 2.25) < 1e-9)
                #expect(abs(jump.reveal - departure.start - 3.1) < 1e-9)
                #expect(abs(jump.end - departure.start - 3.8) < 1e-9)
                #expect(abs(approach.end - departure.start - 6.0) < 1e-9)
                #expect(abs(flight.visits[jump.to].arrival - approach.end) < 1e-9)
                // The film waits there until the map has drawn the approach (`FilmTimeline`).
                #expect(flight.reveals.contains(jump.reveal))
                // The camera moves until the veil covers all, and from where the map shows again.
                #expect(departure.end >= jump.cut - 1e-9 && approach.start <= jump.reveal + 1e-9)
            }
        }
    }

    @Test("The veil comes and goes softly, covers all while the camera goes to the approach, and carries its line")
    func veilCoversTheCut() {
        let flight = TripFlight(stops: Self.farTrip, home: nil, edition: .journey)
        let jump = flight.jumps[0]
        var previous = 0.0, steepest = 0.0, lineFull = 0.0, lineReadable = 0.0
        for (t, frame) in TripFlightTests.frames(flight) {
            if t <= jump.start || t >= jump.end {
                #expect(frame.veil == 0 && frame.jumpLine == nil, "veil \(frame.veil) at \(t) s")
            }
            if t >= jump.cut, t <= jump.reveal {
                #expect(frame.veil > 0.999 && !frame.mapShows, "veil \(frame.veil) at \(t) s")
                #expect(frame.jumpLine?.jump == 0)
            }
            if t > jump.end + 0.1, t < flight.visits[jump.to].arrival { #expect(frame.mapShows, "map hidden at \(t) s") }
            if let line = frame.jumpLine {
                // Never stronger than its veil: the words never stand on the map alone.
                #expect(line.opacity <= frame.veil + 1e-9, "the line \(line.opacity) on a veil of \(frame.veil) at \(t) s")
                if line.opacity > 0.999 { lineFull += 1.0 / 60 }
                if line.opacity > 0.8 { lineReadable += 1.0 / 60 }
            }
            steepest = max(steepest, abs(frame.veil - previous))
            previous = frame.veil
        }
        // Soft, not a flash: at most a tenth of the way in a frame at 60 frames a second.
        #expect(steepest <= 0.105, "the veil moves \(steepest) in a frame")
        // With 1.1 s of veil cover the line stands over 0.75 s in full and over 0.9 s clearly, gone before the map clears.
        #expect(lineFull >= 0.75 && lineReadable >= 0.9, "the line stands \(lineFull) s in full, \(lineReadable) s clearly")
        #expect(flight.frame(at: jump.reveal + TripFlight.jumpLineOut).jumpLine?.opacity == 0)
        print("JUMP_LINE full=\(lineFull) readable=\(lineReadable)")
    }

    /// Mac proof of 3.12.2026 (run 47019949987): at each of the 11 jumps the film waited the longest, 4 s, under the
    /// veil, the map never saying it had drawn the approach: the correction (`FilmFollow`) moved the camera given to the
    /// map in every frame. The tests' maps gave no readings while the film waited there, so the camera stood (gap
    /// closed here: readings all the way, as on the Mac).
    @Test("Under the veil the map is given one camera: the film waits there only while the map draws, and lands in the middle")
    func veilWaitsOnlyForTheMap() {
        for flight in [TripFlight(stops: Self.farTrip, home: nil, edition: .journey), TripFlight(stops: Self.mixed, home: nil, edition: .journey)] {
            let lens = flight.lens
            for off in [TripFlightTests.Off.steady(-1_000), .growing(-1_200), .swinging(-700), .byDistance(0.27)] {
                let flown = TripFlightTests.playFlying(flight, apple: TripFlightTests.FlyingMap(flight: flight, off: off), seconds: 0.4)
                let label = "\(flight.stops.count) stops, \(off)"
                #expect(flown.playback.isFinished && flown.corrected > 0, "\(label)")
                for jump in flight.jumps {
                    // The camera stands from the cut on, 0.35 s before the map is to show again; the map draws in 0.4 s.
                    let waits = flown.waits.filter { abs($0.at - jump.reveal) < 1e-9 }.map(\.wait)
                    #expect(waits.allSatisfy { $0.mapDrawn && $0.seconds < 0.2 }, "\(label), jump \(jump.leg): \(waits)")
                    let spot = flown.landings[jump.to]
                    let middle = spot.map { abs($0.x - lens.width / 2) < 0.01 * lens.width && abs($0.y - lens.height / 2) < off.landing * lens.height }
                    #expect(middle == true, "\(label): stop \(jump.to) lands at \(String(describing: spot))")
                }
            }
        }
    }

    @Test("The line never runs ahead of the camera on a jump, and is whole as the camera lands")
    func lineFollowsTheCamera() throws {
        for flight in [TripFlight(stops: Self.farTrip, home: nil, edition: .journey), TripFlight(stops: Self.mixed, home: nil, edition: .journey)] {
            for jump in flight.jumps {
                let (departure, approach) = try Self.flights(of: jump, in: flight)
                let line = flight.lines[jump.leg]
                for t in stride(from: departure.start, through: approach.end, by: 1.0 / 60) where t < jump.cut || t > jump.reveal {
                    let tip = line.state(at: t).tip
                    let look = try #require(flight.lookShare(jump.leg, camera: flight.camera(at: t)), "no look at \(t) s")
                    #expect((tip - look) * jump.meters < 25, "leg \(jump.leg): the line \(Int((tip - look) * jump.meters)) m ahead at \(t) s")
                }
                #expect(line.state(at: approach.end).tip > 0.9999)
                #expect(line.state(at: departure.start).tip < 1e-6)
            }
        }
    }

    /// Fable: „Der Sprung spart genau die Höhe, die den Besitzer stört“. Build 58 rose until both ends of the leg
    /// showed; the jump stays as low as a cruise of `jumpCruise` (its top: `cruiseHeight` of the way).
    @Test("The camera leaves and comes low along the line, landing at 2 km")
    func staysLow() throws {
        for flight in [TripFlight(stops: Self.farTrip, home: nil, edition: .journey), TripFlight(stops: Self.mixed, home: nil, edition: .journey)] {
            for jump in flight.jumps {
                let (departure, approach) = try Self.flights(of: jump, in: flight)
                var highest = 0.0
                for t in stride(from: departure.start, through: approach.end, by: 1.0 / 60) where t < jump.cut || t > jump.reveal {
                    highest = max(highest, flight.camera(at: t).distance)
                }
                #expect(highest <= TripFlight.cruiseHeight * TripFlight.jumpCruise * 1.001, "leg \(jump.leg): up to \(Int(highest)) m")
                #expect(abs(flight.camera(at: approach.end).distance - TripFlight.landingDistance) < 150)
                #expect(abs(flight.camera(at: departure.start).distance - TripFlight.landingDistance) < 150)
                for leg in [departure, approach] {
                    let fastest = leg.fastestGround(lens: flight.lens, rate: 60)
                    #expect(fastest <= TripFlightCruiseTests.fastestGround, "leg \(jump.leg): ground \(fastest) screen heights a second")
                }
            }
        }
    }

    /// Fable: „0 bis 2 s Abflug entlang der Linie“ (T4b: „kurz steigen“). In the Mac recording of run 47019949987 the
    /// departure only rose: the line lay under the start's marker until shortly before the veil (blind critique
    /// 3.12.2026, point 5; with that length and the leg's ramp a twentieth of a picture along when the veil came). Now the
    /// light is 0.46 of a picture along then (Linux 3.12.2026).
    @Test("The departure flies along the line before the veil")
    func departsAlongTheLine() throws {
        for flight in [TripFlight(stops: Self.farTrip, home: nil, edition: .journey), TripFlight(stops: Self.mixed, home: nil, edition: .journey)] {
            for jump in flight.jumps {
                let along = flight.lines[jump.leg].state(at: jump.start).tip * jump.meters
                let picture = flight.camera(at: jump.start).distance * FilmLens.extentPerDistance
                #expect(along / picture >= 0.4, "leg \(jump.leg): \(along / picture) pictures along when the veil comes")
            }
        }
    }

    /// Fable: „Das Ziel muss schon unter dem Foto davor vorgeladen sein“.
    @Test("Under the photo before, the hidden map visits the approach and ends on the departure's start")
    func approachLoadedUnderThePhoto() throws {
        for flight in [TripFlight(stops: Self.farTrip, home: nil, edition: .journey), TripFlight(stops: Self.mixed, home: nil, edition: .journey)] {
            for jump in flight.jumps {
                let (departure, approach) = try Self.flights(of: jump, in: flight)
                let window = try #require(flight.preloads.first { abs($0.reveal - departure.start) < 1e-9 })
                let target = flight.stops[jump.to].coordinate
                let near = window.views.filter { GeoMath.distance($0.center, target) < TripFlight.jumpCruise }
                #expect(near.count >= 3, "leg \(jump.leg): \(near.count) views near the next stop")
                #expect(near.contains { abs($0.distance - approach.camera(at: jump.reveal).distance) < 1 })
                let last = try #require(window.views.last)
                #expect(GeoMath.distance(last.center, departure.camera(at: departure.start).center) < 1)
                #expect(window.start < departure.start - 3, "leg \(jump.leg): \(departure.start - window.start) s under the photo")
            }
        }
    }
}
