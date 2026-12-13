import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Fuchs 2.12.2026, 16:09, after the fifth recording: "Die kammera könnte etwas schräger sein oder so variieren das es
/// gut aussieht. Zum Beispiel bei einem stop etwas schräg Richtung Wegstrecke blicken." Every landing looked straight
/// along the way the camera came; no test asked where the camera looks as it comes down (`TripFlight.landingTurn`).
extension TripFlightTests {
    /// Each flight down to a stop with the stop it lands at, in order (the first flight lands at the first stop; a time
    /// jump's approach, not its departure).
    static func landings(_ flight: TripFlight) -> [(flight: FilmFlight, stop: Int)] {
        flights(flight).filter { $0.role != .rise && $0.role != .departure }.enumerated().map { ($0.element, $0.offset) }
    }

    /// The compass direction the trip goes on in from stop `index`: to the next stop, or north up to the whole trip.
    static func onward(_ flight: TripFlight, from index: Int) -> Double {
        index + 1 < flight.stops.count ? FlightPath.bearing(from: flight.stops[index].coordinate, to: flight.stops[index + 1].coordinate) : 0
    }

    @Test("Coming down to each stop the camera turns off the way, towards where the trip goes on, at most 7.5° a second",
          arguments: lengths)
    func turnsTowardsTheWayOn(km: Double) throws {
        for flight in [Self.film(km), TripFlight(stops: Self.stops(km, count: 5), home: nil)] {
            var before: Double?
            for (arriving, stop) in Self.landings(flight) {
                let approach = arriving.role == .first && flight.home == nil
                guard arriving.heading == nil || approach else {
                    // Beyond Apple's globe border the camera looks north all the way: no turn.
                    #expect(arriving.turn == nil, "\(km) km: a flight looking north turns to stop \(stop)")
                    before = nil
                    continue
                }
                let turn = try #require(arriving.turn, "\(km) km: no turn down to stop \(stop)")
                #expect(abs(turn.degrees) >= TripFlight.smallestTurn && abs(turn.degrees) <= TripFlight.landingTurnDegrees)
                #expect(turn.fastest + arriving.fastestBaseTurn <= TripFlight.fastestTurn + 1e-9)
                let towards = FilmCamera.turn(from: arriving.baseHeading(at: arriving.end), to: Self.onward(flight, from: stop))
                let side = abs(towards) >= TripFlight.straightOn ? towards : -(before ?? -1)
                #expect(turn.degrees * side > 0, "\(km) km: stop \(stop) turns \(turn.degrees)°, the trip goes on \(towards)° off")
                // At the landing it is still turning, and goes on turning the same way while the photo grows, until the
                // map is dark under it.
                let visit = flight.visits[stop]
                let base = arriving.baseHeading(at: arriving.end)
                let landed = flight.frame(at: visit.arrival).camera.heading
                #expect(abs(FilmCamera.turn(from: base, to: landed)) > 0.4 * abs(turn.degrees))
                let last = visit.dark - 1.0 / 60
                let drifting = flight.frame(at: last).camera.heading
                #expect(abs(FilmCamera.turn(from: base, to: drifting) - turn.angle(at: last)) < 0.01, "\(km) km: stop \(stop)")
                #expect(abs(turn.angle(at: last)) > abs(FilmCamera.turn(from: base, to: landed)))
                before = turn.degrees
            }
        }
    }

    @Test("Where the trip goes on straight, the camera turns to the other side than at the stop before")
    func turnsByTurnsWhenStraight() throws {
        var here = Self.dolomites
        var stops: [TripFlight.Stop] = []
        for _ in 0..<5 {
            stops.append(TripFlight.Stop(coordinate: here, height: 600))
            here = AzimuthalEquidistantProjection(center: here).unproject(x: 30_000, y: 0)
        }
        let flight = TripFlight(stops: stops, home: nil)
        let turns = try Self.landings(flight).map { try #require($0.flight.turn).degrees }
        #expect(turns.count == 5)
        // The first four look on along the way (east): by turns; the last turns to where the film rises, north.
        for (one, next) in zip(turns.prefix(4), turns.prefix(4).dropFirst()) { #expect(one * next < 0, "\(turns)") }
        #expect(turns[4] < 0, "the last stop turns left towards north: \(turns)")
    }

    @Test("Through the landing and into the photo the camera keeps turning smoothly, never stopping at once", arguments: lengths)
    func turnsOnThroughTheLanding(km: Double) {
        let flight = Self.film(km)
        for (arriving, stop) in Self.landings(flight) where arriving.turn != nil {
            let arrival = flight.visits[stop].arrival
            func rate(at t: Double) -> Double {
                FilmCamera.turn(from: flight.frame(at: t - 1.0 / 120).camera.heading, to: flight.frame(at: t + 1.0 / 120).camera.heading) * 60
            }
            let landing = rate(at: arrival)
            #expect(abs(landing) > 1, "\(km) km: stops turning at stop \(stop) (\(landing)° a second)")
            for step in 1...30 {
                let t = arrival - 0.25 + Double(step) / 60
                #expect(abs(rate(at: t) - rate(at: t - 1.0 / 60)) < 0.5, "\(km) km: the turn changes at once at \(t) s")
            }
        }
    }
}
