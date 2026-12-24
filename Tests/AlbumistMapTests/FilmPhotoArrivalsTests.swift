import Foundation
import Testing
@testable import AlbumistMap

/// A stop's card never opens empty (Z569, Fuchs 24.12.2026: „Es waren auch noch graue Flächen drin“).
@Suite struct FilmPhotoArrivalsTests {
    /// `#expect` takes no mutating call.
    private final class Film {
        var arrivals = FilmPhotoArrivals()
        var measured: FilmPhotoArrivals.Measured { arrivals.measured }
        func came(_ stop: Int, at now: Double) { arrivals.came(stop, at: now) }
        func isWorkedOut(_ stop: Int, at now: Double) -> Bool { arrivals.isWorkedOut(stop, at: now) }
        func opens(_ stop: Int, at now: Double) -> FilmPhotoArrivals.Shown { arrivals.opens(stop, at: now) }
        func keep(_ stops: Set<Int>) { arrivals.keep(stops) }
    }

    @Test func workedOutInTimeItShowsAsPlanned() {
        let arrivals = Film()
        arrivals.came(3, at: 10)
        #expect(arrivals.isWorkedOut(3, at: 11))
        #expect(arrivals.opens(3, at: 14.5) == .workedOut)
        #expect(arrivals.measured.line == "map film photo cards: 1, as the photo came 0, without one 0; the others ready 3.5 s before their card at the latest")
    }

    /// Recording 51585861495: Photos had given the photo of Siena long before, it stood in the line behind others.
    @Test func stillInTheLineItShowsAsItCameAndStaysSo() {
        let arrivals = Film()
        arrivals.came(3, at: 10)
        #expect(arrivals.opens(3, at: 60) == .asItCame)
        #expect(!arrivals.isWorkedOut(3, at: 75), "a photo changed in the middle of its card")
        #expect(arrivals.opens(3, at: 76) == .asItCame)
        #expect(arrivals.measured.cards == 1 && arrivals.measured.asItCame == 1 && arrivals.measured.nothing == 0)
    }

    @Test func withoutAnyPhotoThereIsNoCard() {
        let arrivals = Film()
        #expect(arrivals.opens(0, at: 5) == .nothing)
        arrivals.came(0, at: 6)
        #expect(!arrivals.isWorkedOut(0, at: 7), "a card appeared in the middle of the map")
        #expect(arrivals.opens(0, at: 8) == .nothing)
        #expect(arrivals.measured.line == "map film photo cards: 1, as the photo came 0, without one 1; the others ready - s before their card at the latest")
    }

    /// The film goes on (`FilmPictures.keep`): what was let go is asked for again, and only the closest one counts for the report.
    @Test func lettingGoForgetsThePicturesNotTheDecision() {
        let arrivals = Film()
        for stop in 0..<3 {
            arrivals.came(stop, at: 1)
            #expect(arrivals.isWorkedOut(stop, at: 2))
        }
        #expect(arrivals.opens(0, at: 2.4) == .workedOut)
        arrivals.keep([1])
        #expect(arrivals.opens(1, at: 9) == .workedOut)
        #expect(arrivals.opens(2, at: 9) == .nothing)
        #expect(arrivals.opens(0, at: 9) == .workedOut)
        #expect(arrivals.measured.latest.map { abs($0 - 0.4) < 1e-9 } == true)
        #expect(arrivals.measured.cards == 3)
    }

    /// One at a time, a card's own photo first, each kind in its order; nothing is lost or served twice.
    @Test func aCardsPhotoGoesFirst() {
        var line = FilmWorkLine<String>()
        for (name, first) in [("fan 1", false), ("fan 2", false), ("Siena", true), ("more 1", false), ("Pisa", true)] { line.wait(name, first: first) }
        let served = (0..<6).map { _ in line.next() }
        #expect(served == ["Siena", "Pisa", "fan 1", "fan 2", "more 1", nil])
        line.wait("fan 3", first: false)
        let last = [line.next(), line.next()]
        #expect(last == ["fan 3", nil])
    }

    @Test func aReportFromBeforeStillReads() throws {
        var measured = FilmMeasurement(stops: 4, calm: false, length: 60)
        let old = try JSONDecoder().decode(FilmMeasurement.self, from: JSONEncoder().encode(measured))
        #expect(!old.lines.contains { $0.contains("photo cards") })
        var arrivals = FilmPhotoArrivals()
        _ = arrivals.opens(0, at: 1)
        measured.cards = arrivals.measured
        let kept = try JSONDecoder().decode(FilmMeasurement.self, from: JSONEncoder().encode(measured))
        #expect(kept.cards == arrivals.measured && kept.lines.contains(arrivals.measured.line))
    }
}
