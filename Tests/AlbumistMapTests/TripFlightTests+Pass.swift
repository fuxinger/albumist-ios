import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Film review 4.12.2026, probe „Streiflicht“ (side places in a flyby): „Ort 3 (Montalcino) und Ort 5 (San Gimignano)
/// bekommen keine Landung, sondern im Vorbeiflug eine Postkarte (2,2 s, 58 % der Breite) neben der Lichtlinie mit „Ort ·
/// Tag“ darunter. Regel: ab 5 Orten die Orte mit den wenigsten Fotos, nie ein Favorit, nie Start oder Ende, höchstens
/// jeder zweite; VoiceOver sagt den Ort an. Gemessen erwartet: rund 7 bis 9 s kürzer je Nebenort.“ The camera limits of
/// every film stay (ground at most 0.5 screen heights a second, zoom at most 2.2, turns at most 8° a second).
@Suite("Trip flight: side places in a flyby")
struct TripFlightPassTests {
    static let tuscany = TripFlightCruiseTests.tuscany
    /// The probe's numbers of photos per place (test data, 312 in all as on the film's title): Siena the most, the high
    /// point; Montalcino and San Gimignano the fewest.
    static let photos = [58, 61, 24, 87, 31, 51]
    static let pair = PhotoPair(first: 1.5, second: 1.5)

    /// The Reisemagazin as recorded (two beats, two photos at San Quirico, beginning B, the light run, the lines, Siena
    /// the high point, the first photo whole), with the side places of `passing`.
    static func magazine(passing: Set<Int> = []) -> TripFlight {
        TripFlight(stops: tuscany, home: nil, bloom: .twoBeats, pairs: [1: pair], opening: .midst, ending: .lightRun, legLines: true,
                   highlight: 3, lineupPhotos: true, wholeFirst: 0, passing: passing, edition: .journey)
    }

    @Test("The rule: from five places the ones with the fewest photos, never first, last, a favourite or two in a row")
    func rule() {
        // The probe: San Quirico has two photos and Siena is the high point, so they land in any case.
        #expect(TripFlight.sidePlaces(photos: Self.photos, keep: [1, 3]) == [2, 4])
        #expect(TripFlight.sidePlaces(photos: Self.photos) == [2, 4])
        // Four places: none.
        #expect(TripFlight.sidePlaces(photos: [10, 2, 3, 10]).isEmpty)
        // Never the first or the last, however few photos they have.
        #expect(TripFlight.sidePlaces(photos: [1, 50, 50, 50, 1]) == [1])
        // A favourite lands; the next fewest takes its place.
        #expect(TripFlight.sidePlaces(photos: Self.photos, favorites: [2]) == [4, 1])
        // Never two in a row: 2 and 3 have the fewest, 3 waits for a place not next to 2.
        #expect(TripFlight.sidePlaces(photos: [40, 30, 5, 6, 30, 40, 40, 20, 40]) == [2, 7, 4])
        // At most a third of the places.
        #expect(TripFlight.sidePlaces(photos: [9, 1, 9, 1, 9, 1, 9]).count == 2)
    }

    @Test("A side place gets no landing: its photo never fills the screen, its postcard shows 2.2 s as the line reaches it")
    func noLanding() throws {
        let flight = Self.magazine(passing: [2, 4])
        #expect(flight.passing == [2, 4])
        for stop in [2, 4] {
            let visit = flight.visits[stop]
            let card = try #require(visit.pass)
            #expect(abs(card.upperBound - card.lowerBound - 2.2) < 1e-9)
            #expect(abs(card.lowerBound - (visit.arrival - TripFlight.passLead)) < 1e-9)
            #expect(visit.open == card.upperBound && visit.closed == card.upperBound)
            // The line has reached the place when the postcard stands.
            let full = card.lowerBound + TripFlight.passIn
            let leg = stop
            #expect(flight.frame(at: visit.arrival).lineTips[leg - 1] == 1)
            let tip = flight.frame(at: full).lineTips[leg - 1]
            #expect(tip > 0.97, "stop \(stop): line at \(tip)")
            let shown = try #require(flight.frame(at: full).postcard)
            #expect(shown.stop == stop && abs(shown.growth - 1) < 1e-9)
            #expect(flight.frame(at: card.lowerBound - 0.01).postcard == nil && flight.frame(at: card.upperBound + 0.01).postcard == nil)
            // The words under it come after it and go before it shrinks.
            #expect(flight.frame(at: card.lowerBound + 0.2).postcard?.caption == 0)
            #expect(flight.frame(at: card.lowerBound + 1.0).postcard?.caption == 1)
            #expect(flight.frame(at: card.upperBound - TripFlight.passOut).postcard?.caption == 0)
            // No reveal to wait for: the map never hides there.
            #expect(!flight.reveals.contains { card.contains($0) })
            // Its dot shows under the postcard, its round photo once the postcard has gone back into it.
            #expect(flight.frame(at: full).markers[stop].kind == .dot)
            #expect(flight.frame(at: card.upperBound + 0.01).markers[stop].kind == .photo)
        }
        for (t, frame) in TripFlightTests.frames(flight) {
            if let photo = frame.photo { #expect(photo.stop != 2 && photo.stop != 4, "the photo of side place \(photo.stop) at \(t) s") }
            #expect(frame.mapDim == 0 || frame.photo != nil, "the map dark without a photo at \(t) s")
        }
        // Without side places nothing changes.
        let plain = Self.magazine()
        #expect(plain.passing.isEmpty && plain.visits.allSatisfy { $0.pass == nil })
    }

    /// Second check of #120 (4.12.2026): the words under a postcard stood 1.0 s, „Castellina in Chianti · Tag 18“ 30
    /// characters a second, where 17 is the limit. Long words stand longer, the camera waiting over the place as long;
    /// short words as before.
    @Test("The words under a postcard stand a second for every 17 characters, from showing fully; the camera waits for them")
    func wordsStandLongEnough() throws {
        let plain = Self.magazine(passing: [2, 4])
        func film(_ lengths: [Int: Int]) -> TripFlight {
            TripFlight(stops: Self.tuscany, home: nil, bloom: .twoBeats, pairs: [1: Self.pair], opening: .midst, ending: .lightRun,
                       legLines: true, highlight: 3, lineupPhotos: true, wholeFirst: 0, passing: [2, 4], postcardLengths: lengths,
                       edition: .journey)
        }
        // „Castellina in Chianti“ and „Tag 18“ (27 characters), „Asciano“ and „Tag 9“ (12).
        let lengths = [2: 27, 4: 12]
        let flight = film(lengths)
        #expect(flight.passing == [2, 4])
        let step = 1.0 / 240
        var held = 0.0
        for (stop, letters) in lengths.sorted(by: { $0.key < $1.key }) {
            let visit = flight.visits[stop]
            let card = try #require(visit.pass)
            let fully = stride(from: card.lowerBound, through: card.upperBound, by: step).filter { flight.frame(at: $0).postcard?.caption == 1 }
            let needed = Double(letters) / TripFlight.postcardReading
            #expect(Double(fully.count) * step >= needed - 2 * step, "stop \(stop): \(Double(fully.count) * step) s for \(letters) characters")
            // v6: the words count two characters more for the dot between place and day.
            #expect(abs(card.upperBound - card.lowerBound - max(TripFlight.passSeconds, 1.2 + Double(letters + 2) / TripFlight.postcardReading)) < 1e-9)
            // The camera waits over the place as long as the words need more, then flies on as with short words: the
            // postcard goes as far along that flight as before.
            let hold = TripFlight.passHold(letters: letters)
            let over = flight.camera(at: visit.arrival)
            for share in [0.25, 0.5, 1.0] {
                let waiting = flight.camera(at: visit.arrival + hold * share)
                #expect(GeoMath.distance(waiting.center, over.center) < 1 && abs(waiting.distance - over.distance) < 1, "stop \(stop)")
            }
            let onward = try #require(TripFlightTests.legs(flight).first { abs($0.start - visit.arrival - hold) < 1e-9 }, "stop \(stop)")
            #expect(abs(card.upperBound - onward.start - (TripFlight.passSeconds - TripFlight.passLead)) < 1e-9)
            held += hold
        }
        #expect(TripFlight.passHold(letters: 27) > 0.35 && TripFlight.passHold(letters: 15) < 1e-9 && TripFlight.passHold(letters: 12) < 1e-9)
        #expect(TripFlight.passHold(letters: 16) > 0)
        // The rest of the film as before, only that much later; short words change nothing.
        #expect(abs(flight.endButtonsTime - plain.endButtonsTime - held) < 1e-6, "\(flight.endButtonsTime - plain.endButtonsTime) s later")
        let short = film([2: 15, 4: 12])
        #expect(short.visits.map(\.closed) == plain.visits.map(\.closed) && short.endButtonsTime == plain.endButtonsTime)
        // Never a jump in the picture while it waits.
        var previous: FilmCamera?
        for t in stride(from: flight.visits[2].arrival - 1, through: flight.visits[2].arrival + TripFlight.passHold(letters: 27) + 1, by: 1.0 / 60) {
            let camera = flight.camera(at: t)
            if let before = previous {
                #expect(GeoMath.distance(before.center, camera.center) < 0.05 * camera.distance * FilmLens.extentPerDistance, "at \(t) s")
            }
            previous = camera
        }
    }

    @Test("Each side place makes the film about 7 to 9 s shorter")
    func shorter() {
        let plain = Self.magazine(), passed = Self.magazine(passing: [2, 4])
        let saved = plain.endButtonsTime - passed.endButtonsTime
        #expect(saved >= 14 && saved <= 19, "saved \(saved) s")
        let one = Self.magazine(passing: [2])
        let first = plain.endButtonsTime - one.endButtonsTime
        #expect(first >= 7 && first <= 9.5, "Montalcino saved \(first) s")
    }

    @Test("Passing, the camera stays up, never stops, turns evenly and keeps every limit while the map shows")
    func calmPass() throws {
        let flight = Self.magazine(passing: [2, 4])
        let landing = TripFlight.landingDistance
        for stop in [2, 4] {
            let over = flight.camera(at: flight.visits[stop].arrival)
            #expect(over.distance >= TripFlight.passLowest * landing, "stop \(stop): \(Int(over.distance)) m over it")
            #expect(GeoMath.distance(over.center, Self.tuscany[stop].coordinate) < 50)
        }
        var previous: FilmCamera?
        var fastestZoom = 0.0, fastestTurn = 0.0
        // Up to the rise to the whole trip at the end (Fable's idea 9 rises in 2.5 s, as fast without side places).
        let rise = try #require(TripFlightTests.flights(flight).first { $0.role == .rise })
        for (t, frame) in TripFlightTests.frames(flight) where t < rise.start {
            let camera = frame.camera
            guard frame.mapShows else { previous = nil; continue }
            if let before = previous {
                let view = camera.distance * FilmLens.extentPerDistance
                #expect(GeoMath.distance(before.center, camera.center) < 0.05 * view, "the picture jumps at \(t) s")
                fastestZoom = max(fastestZoom, abs(log(camera.distance / before.distance)) * 60)
                fastestTurn = max(fastestTurn, abs(FilmCamera.turn(from: before.heading, to: camera.heading)) * 60)
            }
            #expect(camera.pitch <= FilmLens.maximumPitch(at: camera.distance) - 1, "tilt over the cap at \(t) s")
            previous = camera
        }
        #expect(fastestTurn <= 8, "turns \(fastestTurn)° a second")
        #expect(fastestZoom <= 2.2, "zooms \(fastestZoom) a second")
        for leg in TripFlightTests.legs(flight) {
            let fastest = leg.fastestGround(lens: flight.lens, rate: 60)
            #expect(fastest <= TripFlightCruiseTests.fastestGround, "leg at \(leg.start) s: ground \(fastest) screen heights a second")
        }
    }

    @Test("Never a side place next to another, with two photos, at the high point, the first, the last or by a time jump")
    func whereNot() {
        // Two photos at Montalcino, the high point at San Gimignano: both land.
        let kept = TripFlight(stops: Self.tuscany, home: nil, bloom: .twoBeats, pairs: [2: Self.pair], highlight: 4, passing: [2, 4], edition: .journey)
        #expect(kept.passing.isEmpty)
        // Two in a row: the first passes, the second lands.
        #expect(TripFlight(stops: Self.tuscany, home: nil, passing: [2, 3], edition: .journey).passing == [2])
        #expect(TripFlight(stops: Self.tuscany, home: nil, passing: [0, 5], edition: .journey).passing.isEmpty)
        // A leg long enough to jump: its places land.
        let far = TripFlightTests.stops(400, count: 5)
        #expect(TripFlight(stops: far, home: nil, passing: [1, 2, 3], edition: .journey).passing.isEmpty)
        // The calm version flies nowhere.
        #expect(TripFlight(stops: Self.tuscany, home: nil, calm: true, passing: [2, 4], edition: .journey).passing.isEmpty)
    }

    @Test("The postcard stands above its place, mostly on the side away from the line, inside the screen")
    func postcardPlace() {
        let width = 402.0, height = 874.0
        let left = FilmPostcard.place(origin: (x: 201, y: 437), left: true, screen: (width, height), words: 34, top: 110)
        #expect(abs(left.width - 0.58 * width) < 1e-9 && abs(left.width / left.height - 1.5) < 1e-9)
        #expect(left.x >= 16 && left.x + left.width <= 201 + 0.25 * left.width + 1e-9)
        #expect(abs(left.y + left.height + 34 + 16 - 437) < 1e-9)
        let right = FilmPostcard.place(origin: (x: 201, y: 437), left: false, screen: (width, height), words: 34, top: 110)
        #expect(right.x >= 201 - 0.25 * right.width - 1e-9 && right.x + right.width <= width - 16 + 1e-9)
        // High on the screen: below its place.
        let low = FilmPostcard.place(origin: (x: 201, y: 200), left: true, screen: (width, height), words: 34, top: 110)
        #expect(abs(low.y - 216) < 1e-9)
        // Near a side, inside it.
        let edge = FilmPostcard.place(origin: (x: 30, y: 437), left: true, screen: (width, height), words: 34, top: 110)
        #expect(abs(edge.x - 16) < 1e-9)
    }
}
