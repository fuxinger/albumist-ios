import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Fable's version 2 „Reisemagazin“ after its blind critique (4.12.2026, findings 1 and 4): at every departure the photo
/// of the place left behind ran through the line at the bottom („Tag 2 · 14 km“), and in the finale three photos ran
/// over each other on their way into the row, because the row stood in the trip's order and the Tuscany trip's first
/// places lie from east to west. Fable's own test for the finale holds here too: no photo hides another by more than a
/// third.
@Suite("Trip flight: the magazine's line and row keep clear")
struct TripFlightMagazineClearTests {
    static let lens = TripFlightEndingTests.lens
    static let trips = [TripFlightCruiseTests.tuscany] + TripFlightEndingTests.probes

    static func film(_ stops: [TripFlight.Stop]) -> TripFlight {
        TripFlight(stops: stops, home: nil, lens: lens, bloom: .twoBeats, opening: .midst, ending: .lightRun,
                   titles: TripFlightEndingTests.oneLine, legLines: true, highlight: min(3, stops.count - 1), lineupPhotos: true, edition: .journey)
    }

    @Test("No photo lying on the map runs through the line in a flight; in Tuscany each flight keeps its line", arguments: trips.indices)
    func noPhotoRunsThroughTheLine(trip: Int) throws {
        let flight = Self.film(Self.trips[trip])
        let top = Self.lens.height - TripFlight.legLineBand.upperBound, bottom = Self.lens.height - TripFlight.legLineBand.lowerBound
        let radius = TripFlight.roundSide / 2
        var shown = Set<Int>()
        for t in stride(from: flight.start, through: flight.duration, by: 1.0 / 30) {
            guard let line = flight.frame(at: t).legLine, line.opacity > 0 else { continue }
            shown.insert(line.from)
            let camera = flight.camera(at: t)
            for index in 0...line.from {
                guard let point = flight.lens.project(flight.stops[index].coordinate, camera: camera) else { continue }
                let inside = point.y + radius > top && point.y - radius < bottom && point.x + radius > 0 && point.x - radius < Self.lens.width
                #expect(!inside, "trip \(trip): the photo of stop \(index) in the line from stop \(line.from) at \(t)")
            }
        }
        guard trip == 0 else { return }
        // Tuscany: every flight has its line, readable (at least 2 s), and it comes soon after the photo of the place left
        // behind has gone out of the picture (about 2 s after the photo is back in its place).
        #expect(shown == Set(flight.visits.indices.dropLast()))
        for from in flight.visits.indices.dropLast() {
            let start = try #require(flight.legLineStarts[from], "flight from stop \(from)")
            let end = flight.visits[from + 1].arrival - TripFlight.legLineLead
            #expect(end - start >= TripFlight.legLineShortest && start - flight.visits[from].closed < 3, "flight from stop \(from)")
        }
    }

    @Test("On their way into the row no photo hides much of another (Fable: at most a third)", arguments: trips.indices)
    func thePhotosDoNotCross(trip: Int) throws {
        let flight = Self.film(Self.trips[trip])
        let start = try #require(flight.lineupStart)
        var from: [Int: TripFlightEndingTests.Round] = [:]
        var worst = 0.0
        for t in stride(from: start, through: flight.duration, by: 1.0 / 60) {
            let frame = flight.frame(at: t)
            let standing = try TripFlightEndingTests.photos(flight, at: t)
            let photos = flight.stops.indices.map { index -> TripFlightEndingTests.Round in
                let share = frame.lineup[index]
                guard share > 0 else { return standing[index] }
                // As the app moves it (`FilmLineup`): from where its stem held it when it left, into its place in the row.
                let left = from[index] ?? standing[index]
                from[index] = left
                let slot = flight.lineupSlot(index)
                return .init(x: left.x + (slot.x - left.x) * share, y: left.y + (slot.y - left.y) * share,
                             radius: left.radius + (slot.side / 2 - left.radius) * share)
            }
            for (index, a) in photos.enumerated() {
                for b in photos[(index + 1)...] { worst = max(worst, TripFlightEndingTests.covered(a, b)) }
            }
        }
        #expect(worst <= 0.15, "trip \(trip): a photo hides \(worst) of another")
    }

    @Test("The row stands in the photos' order on the map: from the left, in two rows the higher ones above")
    func theRowFollowsTheMap() throws {
        for (trip, stops) in Self.trips.enumerated() {
            let flight = Self.film(stops)
            let start = try #require(flight.lineupStart)
            let standing = try TripFlightEndingTests.photos(flight, at: start)
            let slots = stops.indices.map { flight.lineupSlot($0) }
            for a in stops.indices {
                for b in stops.indices where a != b && slots[a].y == slots[b].y && slots[a].x < slots[b].x {
                    #expect(standing[a].x <= standing[b].x, "trip \(trip): stops \(a) and \(b)")
                }
                for b in stops.indices where slots[a].y < slots[b].y {
                    #expect(standing[a].y <= standing[b].y, "trip \(trip): stops \(a) and \(b)")
                }
            }
        }
        // Tuscany from Montepulciano west and north to Florence: the first place stands farthest right.
        let tuscany = Self.film(TripFlightCruiseTests.tuscany)
        #expect(tuscany.lineupPlaces.first == TripFlightCruiseTests.tuscany.count - 1)
        // Without the row, the trip's order.
        #expect(TripFlight(stops: TripFlightCruiseTests.tuscany, home: nil, edition: .journey).lineupPlaces == Array(TripFlightCruiseTests.tuscany.indices))
    }
}
