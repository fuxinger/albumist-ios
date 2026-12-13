import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Fuchs 4.12.2026, 12:43–12:44: „Die Zeichnung auf dem Papier könnte etwas langsamer und spektakulärer sein. Die Kamera
/// sollte in die erste Station eintauchen und den Lichtblitzen entlang zur ersten Station reisen. Dann kann es losgehen.“
/// – „Quasi auf dem Lichtblitz hin zur ersten Station.“ Beginning A with the ride: the light draws slower, stop by stop,
/// each stop flaring as it comes; as the paper goes, the trip's name flashes into a light, and the camera rides it down
/// to the first stop.
@Suite("Trip flight: riding the light to the first stop")
struct TripFlightRideTests {
    static let trips = TripFlightOpeningTests.trips

    static func film(_ stops: [TripFlight.Stop] = TripFlightOpeningTests.tuscany, ride: Bool = true) -> TripFlight {
        TripFlight(stops: stops, home: TripFlightTests.home, opening: .signature, ride: ride, edition: .journey)
    }

    /// The film's time `seconds` after the paper's first frame.
    static func at(_ seconds: Double) -> Double { seconds - TripFlight.PaperTimes.ride.seconds }

    @Test("The paper's times: the light draws 0.3 to 3.8 s, the name from 3.8 s, the personal line from 4.6 s; it goes in 0.9 s")
    func paperTimes() throws {
        let flight = Self.film()
        let count = TripFlightOpeningTests.tuscany.count
        #expect(flight.ride && abs(flight.start - Self.at(0)) < 1e-9)
        let early = try #require(flight.openingFrame(at: Self.at(0.29)))
        #expect(early.drawn == 0 && early.light == 0 && early.name == 0)
        let drawn = try #require(flight.openingFrame(at: Self.at(3.8)))
        #expect(drawn.drawn == 1 && drawn.reached == count && drawn.name == 0 && drawn.light == 1)
        let named = try #require(flight.openingFrame(at: Self.at(3.8 + TripFlight.wordsFade)))
        #expect(named.name == 1 && named.personal == 0 && named.light == 0)
        let personal = try #require(flight.openingFrame(at: Self.at(4.6 + TripFlight.wordsFade)))
        #expect(personal.personal == 1 && personal.paper == 1)
        // The paper goes in 0.9 s from the film's 0; the camera sets off as it has gone.
        let going = try #require(flight.openingFrame(at: 0.45))
        #expect(abs(going.paper - 0.5) < 1e-9 && going.drawn == 1)
        #expect(flight.openingFrame(at: 0.9) == nil)
        let descent = try #require(flight.openingDescent)
        #expect(abs(descent.lowerBound - 0.9) < 1e-9)
        #expect(flight.visits[0].arrival == descent.upperBound)
        // The camera stands still over the route until then.
        let overview = flight.camera(at: flight.start)
        for t in stride(from: flight.start, through: descent.lowerBound, by: 1.0 / 60) {
            #expect(flight.camera(at: t) == overview, "the camera moves at \(t) s")
        }
        let window = try #require(flight.drawingWindow)
        #expect(abs(window.lowerBound - Self.at(0.3)) < 1e-9 && abs(window.upperBound - Self.at(3.8)) < 1e-9)
    }

    @Test("Without the ride, beginning A is exactly Fable's; the ride needs beginning A", arguments: trips.indices)
    func fablesWithoutTheRide(trip: Int) {
        let stops = Self.trips[trip]
        let plain = TripFlight(stops: stops, home: TripFlightTests.home, opening: .signature, edition: .journey)
        let off = Self.film(stops, ride: false)
        #expect(!plain.ride && !off.ride && plain.start == off.start && plain.duration == off.duration)
        #expect(plain.start == -TripFlight.paperSeconds && plain.openingDescent == off.openingDescent)
        for (t, frame) in TripFlightTests.frames(plain) {
            let other = off.frame(at: t)
            #expect(frame.camera == other.camera && frame.lineTips == other.lineTips && frame.lineOpacities == other.lineOpacities,
                    "differs at \(t) s")
            #expect(frame.opening?.drawn == other.opening?.drawn && frame.opening?.paper == other.opening?.paper
                    && frame.opening?.name == other.opening?.name && frame.opening?.light == other.opening?.light, "paper at \(t) s")
            #expect(frame.ride == nil && (frame.opening?.flares ?? []).isEmpty, "rides at \(t) s")
        }
        for opening in [FilmOpening.titleCard, .midst] {
            #expect(!TripFlight(stops: stops, home: nil, opening: opening, ride: true, edition: .journey).ride)
        }
        #expect(!TripFlight(stops: stops, home: nil, calm: true, opening: .signature, ride: true, edition: .journey).ride)
    }

    @Test("The light draws stop by stop: it slows into each stop, reaches it at its own time and never goes back",
          arguments: trips.indices)
    func drawsStopByStop(trip: Int) throws {
        let flight = Self.film(Self.trips[trip])
        let route = try #require(flight.paperRoute)
        let times = route.stopTimes
        #expect(times.count == route.stops.count && times.first == 0 && times.last == 1)
        #expect(zip(times, times.dropFirst()).allSatisfy { $0 < $1 })
        for (index, time) in times.enumerated() {
            let share = route.lengths[route.stops[index]] / route.total
            #expect(abs(route.paced(time) - share) < 1e-9, "stop \(index)")
            #expect(route.reached(route.paced(time)) == index + 1, "stop \(index) counts \(route.reached(route.paced(time)))")
            // It comes to rest at the stop (a beat for its flare) and sets off again.
            if index > 0 { #expect(route.paced(time) - route.paced(time - 0.002) < 0.0005, "rushes into stop \(index)") }
        }
        var last = 0.0
        for k in 0...1_000 {
            let drawn = route.paced(Double(k) / 1_000)
            #expect(drawn >= last - 1e-12, "goes back at \(k)")
            last = drawn
        }
        #expect(route.paced(-1) == 0 && route.paced(2) == 1)
    }

    @Test("Each stop flares as the light reaches it: none before, then counting the seconds since", arguments: trips.indices)
    func stopsFlare(trip: Int) throws {
        let flight = Self.film(Self.trips[trip])
        let route = try #require(flight.paperRoute)
        let times = TripFlight.PaperTimes.ride
        for (index, share) in route.stopTimes.enumerated() {
            let reaching = Self.at(times.drawFrom + share * (times.drawUntil - times.drawFrom))
            let frame = try #require(flight.openingFrame(at: reaching))
            #expect(frame.flares.count == route.stops.count && abs(frame.flares[index]) < 1e-9, "stop \(index)")
            #expect(frame.reached == index + 1, "stop \(index) counts \(frame.reached)")
            #expect(frame.flares.dropFirst(index + 1).allSatisfy { $0 < 0 } && frame.flares.prefix(index).allSatisfy { $0 > 0 })
        }
    }

    @Test("As the paper goes, the trip's name flashes into a light where it stands, and the camera sets off on it",
          arguments: trips.indices)
    func nameFlashes(trip: Int) throws {
        let flight = Self.film(Self.trips[trip])
        let lens = flight.lens
        let descent = try #require(flight.openingDescent)
        #expect(flight.rideLight(at: TripFlight.rideFlash - 0.01) == nil)
        let flash = try #require(flight.rideLight(at: TripFlight.rideFlash + TripFlight.rideFlashIn))
        #expect(flash.light == 1 && flash.trail.isEmpty && flash.size > TripFlight.rideSize * 1.5)
        #expect(flash.burst.map { abs($0 - TripFlight.rideFlashIn / TripFlight.rideBurst) < 1e-9 } == true)
        // The paper shows it too while it goes, so it shines over the paper.
        #expect(flight.openingFrame(at: TripFlight.rideFlash + TripFlight.rideFlashIn)?.flash == flash)
        #expect(flight.openingFrame(at: TripFlight.rideFlash - 0.01)?.flash == nil)
        // Where the name stands: in the screen's middle at two thirds of its height.
        let shown = try #require(lens.project(flash.origin.coordinate, height: flash.origin.height, camera: flight.camera(at: flight.start)))
        #expect(abs(shown.x - lens.width / 2) < 1 && abs(shown.y - lens.height * TripFlight.rideOriginShare) < 1)
        // It stands there until the camera sets off, settling to its size.
        let waiting = try #require(flight.rideLight(at: descent.lowerBound))
        #expect(waiting.head == flash.origin && waiting.trail.isEmpty && abs(waiting.size - TripFlight.rideSize) < 1e-9)
        // Its ring opens for 0.7 s.
        #expect(flight.rideLight(at: TripFlight.rideFlash + TripFlight.rideBurst)?.burst == nil)
    }

    @Test("The camera rides on the light: it stays near the middle a little ahead, never jumps, and lands on the first stop",
          arguments: trips.indices)
    func ridesToTheFirstStop(trip: Int) throws {
        let stops = Self.trips[trip]
        let flight = Self.film(stops)
        let lens = flight.lens
        let descent = try #require(flight.openingDescent)
        var before: (x: Double, y: Double)?
        var farthest = 0.0, fastest = 0.0
        for t in stride(from: descent.lowerBound, through: descent.upperBound, by: 1.0 / 60) {
            let light = try #require(flight.rideLight(at: t))
            let camera = flight.camera(at: t)
            let head = try #require(lens.project(light.head.coordinate, height: light.head.height, camera: camera), "off the map at \(t) s")
            #expect(head.x > 0 && head.x < lens.width && head.y > 0 && head.y < lens.height, "off the screen at \(t) s")
            if t >= descent.lowerBound + TripFlight.rideCatch {
                farthest = max(farthest, hypot(head.x - lens.width / 2, head.y - lens.height / 2))
            }
            if let before { fastest = max(fastest, hypot(head.x - before.x, head.y - before.y)) }
            before = head
            // Its trail lies behind it on the ground it came over: in front of the camera, stretching off the screen as the
            // camera comes down fast, never wildly.
            for point in light.trail {
                let shown = try #require(lens.project(point.coordinate, height: point.height, camera: camera), "trail behind at \(t) s")
                #expect(abs(shown.y) < 10 * lens.height && abs(shown.x) < 10 * lens.width, "trail far off at \(t) s")
            }
        }
        // Measured 4.12.2026: Tuscany 53 pt, the far trip 90 pt, Paris 32 pt; the far trip's light moves 9.6 pt a frame.
        #expect(farthest < lens.width * 0.3, "the light runs off \(farthest) pt from the middle")
        #expect(fastest < 40, "the light jumps \(fastest) pt in a frame")
        let landed = try #require(flight.rideLight(at: descent.upperBound))
        #expect(landed.head == FilmRideLight.Spot(coordinate: stops[0].coordinate, height: stops[0].height) && landed.light == 1)
        // It flares up once more at the stop and goes out as the stop's ring opens.
        let impact = try #require(flight.rideLight(at: descent.upperBound + TripFlight.rideImpact / 2))
        #expect(abs(impact.light - 0.5) < 1e-9 && impact.size > TripFlight.rideSize && impact.head == landed.head)
        #expect(flight.rideLight(at: descent.upperBound + TripFlight.rideImpact) == nil)
        #expect(flight.frame(at: descent.upperBound + 1).ride == nil)
    }

    @Test("Riding, the camera keeps the calm limits: never back up, no jump, turning at most 8° a second", arguments: trips.indices)
    func calmWhileRiding(trip: Int) throws {
        let stops = Self.trips[trip]
        let flight = Self.film(stops)
        let descent = try #require(flight.openingDescent)
        let seconds = descent.upperBound - descent.lowerBound
        #expect(seconds >= TripFlight.rideSeconds - 1e-9 && seconds <= TripFlight.approachSeconds + 1e-9)
        var before = flight.camera(at: descent.lowerBound)
        for t in stride(from: descent.lowerBound + 1.0 / 60, through: descent.upperBound, by: 1.0 / 60) {
            let camera = flight.camera(at: t)
            #expect(camera.distance <= before.distance + 1e-6 && camera.pitch >= before.pitch - 1e-6, "back up at \(t) s")
            let view = camera.distance * FilmLens.extentPerDistance
            #expect(GeoMath.distance(before.center, camera.center) < 0.05 * view, "the picture jumps at \(t) s")
            #expect(abs(FilmCamera.turn(from: before.heading, to: camera.heading)) * 60 <= 8, "turns fast at \(t) s")
            before = camera
        }
        let landed = flight.camera(at: descent.upperBound)
        #expect(abs(landed.distance - TripFlight.landingDistance) < 1 && abs(landed.pitch - TripFlight.landingPitch) < 0.5)
        // From the landing on, the film goes on as without the ride, only later by as much.
        let plain = Self.film(stops, ride: false)
        let later = descent.upperBound - (plain.openingDescent?.upperBound ?? 0)
        for (ridden, flown) in zip(flight.visits, plain.visits) {
            #expect(abs(ridden.arrival - flown.arrival - later) < 1e-6 && abs(ridden.closed - flown.closed - later) < 1e-6)
        }
        #expect(abs(flight.duration - plain.duration - later) < 1e-6)
    }
}
