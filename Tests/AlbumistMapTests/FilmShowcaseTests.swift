import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Landings that take their time (`FilmShowcase`): the high point and the places Apple has in 3D (Fuchs 22.12.2026, a recording to
/// look at: „zwei Orte tiefer und schräger anfliegen“).
@Suite("Trip film: a landing that takes its time goes down to the photo's place, says where it is, then shows its photo")
struct FilmShowcaseTests {
    /// Tuscany with its high point at Siena, some places in 3D.
    static func film(close: Set<Int>, highlight: Int? = 3) -> TripFlight {
        let stops = FilmGroundPicturesTests.trips[0].enumerated().map { index, stop in
            TripFlight.Stop(coordinate: stop.coordinate, height: stop.height,
                            leadCoordinate: GeoCoordinate(latitude: stop.coordinate.latitude + 0.004, longitude: stop.coordinate.longitude - 0.003),
                            hasDetailed3D: close.contains(index))
        }
        return TripFlight(stops: stops, home: nil, bloom: .tightBeats, opening: .signature, ending: .lightRun, legLines: true, highlight: highlight,
                          lineupPhotos: true, ride: true, passing: [2, 4], combined: true, edition: .journey)
    }

    static func shown(_ flight: TripFlight, _ stop: Int, _ time: Double) -> FilmCamera {
        time < flight.visits[stop].dark ? flight.camera(at: time) : flight.openCamera(after: stop, at: time) ?? flight.camera(at: time)
    }

    @Test("It lands right where the photo was taken, goes on down without a stop, tilts far and circles, and leaves without a jerk",
          arguments: [Set([3, 5]), [0, 1], [5]])
    func goesDown(close: Set<Int>) throws {
        let flight = Self.film(close: close)
        for stop in close {
            let visit = flight.visits[stop], lead = flight.stops[stop].focusCoordinate
            #expect(visit.show == .close && flight.landing(at: stop) == lead)
            let landed = flight.camera(at: visit.arrival), low = Self.shown(flight, stop, visit.fanStart)
            #expect(GeoMath.distance(landed.center, lead) < 5 && GeoMath.distance(low.center, lead) < 5)
            #expect(abs(low.distance - 780) < 1 && abs(low.pitch - 65) < 0.01)
            #expect(abs(FilmCamera.turn(from: landed.heading, to: low.heading)) > 20, "it hardly goes round")
            var before = Self.shown(flight, stop, visit.arrival - 0.5), rates: (zoom: Double, tilt: Double, turn: Double)?
            for time in stride(from: visit.arrival - 0.5 + 1.0 / 60, through: visit.shrink + 0.5, by: 1.0 / 60) {
                let now = Self.shown(flight, stop, time)
                let zoom = log(now.distance / before.distance) * 60, tilt = (now.pitch - before.pitch) * 60
                let turn = FilmCamera.turn(from: before.heading, to: now.heading) * 60
                #expect(now.pitch <= FilmLens.maximumPitch(at: now.distance) - 1, "\(now.pitch)° at \(now.distance) m")
                if time > visit.arrival + 0.05, time < visit.shrink - 0.05 {
                    let fastest = time < visit.fanStart ? 16.0 : 33
                    #expect(abs(zoom) < 0.5 && abs(tilt) < 16 && abs(turn) < fastest, "\(zoom), \(tilt)°, \(turn)° a second at \(time - visit.arrival) s")
                }
                if let rates {
                    #expect(abs(zoom - rates.zoom) < 0.08 && abs(tilt - rates.tilt) < 3 && abs(turn - rates.turn) < 3,
                            "a jerk \(time - visit.arrival) s after the landing: \(rates) → \(zoom), \(tilt), \(turn)")
                }
                rates = (zoom, tilt, turn)
                before = now
            }
        }
    }

    @Test("At the high point without houses in 3D it stays where it is and turns a little; every other landing is as before")
    func high() throws {
        let flight = Self.film(close: []), visit = flight.visits[3], landed = flight.camera(at: visit.arrival)
        #expect(visit.show == .high && flight.landing(at: 3) == flight.stops[3].focusCoordinate && GeoMath.distance(landed.center, flight.landing(at: 3)) < 5)
        let late = Self.shown(flight, 3, visit.fanStart)
        #expect(late.distance > 1_200 && late.pitch > landed.pitch + 5 && late.pitch < 56)
        for stop in [0, 1, 5] {
            #expect(flight.visits[stop].show == nil && flight.landing(at: stop) == flight.stops[stop].coordinate)
            #expect(flight.visits[stop].fanStart == flight.visits[stop].open + FilmStopFanLayout.stageOneSeconds)
            #expect(flight.visits[stop].largeName(at: flight.visits[stop].open, stays: true) == 0)
            #expect(flight.visits[stop].captionBesideName(at: flight.visits[stop].open) == 1)
        }
    }

    @Test("The large name comes as the small one goes, stands until the others join the photo, and then the line below says it")
    func names() throws {
        let flight = Self.film(close: [3, 5])
        for stop in [3, 5] {
            let visit = flight.visits[stop]
            #expect(visit.open - visit.arrival > 3 && visit.fanStart > visit.standing + 2 && visit.shrink > visit.fanStart + 3)
            for time in stride(from: visit.arrival - 1, through: visit.shrink, by: 1.0 / 60) {
                let small = flight.approach(at: time)?.opacity ?? 0, large = visit.largeName(at: time, stays: true), line = visit.captionBesideName(at: time)
                #expect(small + large < 1.05 && large * line < 0.3, "at \(time - visit.arrival): \(small), \(large), \(line)")
                #expect(visit.largeName(at: time, stays: false) <= large)
            }
            #expect(visit.largeName(at: visit.arrival + 1.2, stays: false) == 1 && visit.largeName(at: visit.fanStart - 0.3, stays: true) == 1)
            #expect(visit.largeName(at: visit.open + 0.4, stays: false) == 0 && visit.captionBesideName(at: visit.fanStart + 0.7) == 1)
        }
    }

    @Test("Only in the new film: today's, the calm one and one without its opening take no time")
    func onlyThere() {
        let stops = Self.film(close: [3, 5]).stops
        for flight in [TripFlight(stops: stops, home: nil, highlight: 3), TripFlight(stops: stops, home: nil, highlight: 3, edition: .journey),
                       TripFlight(stops: stops, home: nil, calm: true, opening: .signature, highlight: 3, ride: true, combined: true, edition: .journey)] {
            #expect(flight.visits.allSatisfy { $0.show == nil && $0.departs == nil })
        }
    }

    @Test("The photo by itself stands larger there, below the name, and grows out of its place without a jump")
    func fan() throws {
        let flight = Self.film(close: [3]), visit = flight.visits[3], screen = (width: 402.0, height: 874.0), room = FilmDepthStage.room(screen)
        for stage in [nil, PhotoPair.Rect(x: 42, y: 205, width: 318, height: 385)] {
            var last: FilmStopFanCard?
            for time in stride(from: visit.open, through: visit.shrink, by: 1.0 / 60) {
                let state = FilmStopFanLayout.evaluateStop(stop: 3, time: time, visit: visit, availableCount: 3, showcase3D: true,
                                                           aspects: [0.75, 1.3, 1], anchor: (201, 470), stage: stage, screen: screen)
                guard let state, let lead = state.cards.first else { continue }
                if time > visit.standing + 0.05, time < visit.fanStart - 0.05 {
                    #expect(state.cards.count == 1 && state.lead.grown > 0.99 && state.lead.spread == 0)
                    #expect(lead.rect.y >= room.y - 0.5 && (stage == nil ? lead.rect.maxY <= room.maxY + 0.5 : lead.rect == stage), "\(lead.rect)")
                }
                if let last { #expect(abs(lead.rect.midX - last.rect.midX) + abs(lead.rect.width - last.rect.width) < 45) }
                last = lead
            }
            #expect(last?.index == 0)
        }
    }
}
