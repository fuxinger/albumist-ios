import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The photos over the map at a landing (`FilmStopFanLayout.evaluateStop`), frame by frame (Fuchs 22.12.2026: „Das muss noch
/// geiler werden. Besonders das raus und rein zoomen und die Übergänge“: they faded where they stood).
@Suite("Trip film: the photos over the map come out of their place and go into it")
struct FilmStopFanTests {
    static let screen = (width: 402.0, height: 874.0), anchor = (x: 190.0, y: 540.0), marker = (x: 205.0, y: 528.0)

    static let flight = FilmGroundPicturesTests.film(FilmGroundPicturesTests.trips[0])

    static func visit() throws -> TripFlight.Visit {
        try #require(flight.visits.first { $0.pass == nil && $0.pair == nil })
    }

    static func states(_ visit: TripFlight.Visit, count: Int, marker: (x: Double, y: Double)?) -> [(time: Double, state: FilmStopFanState?)] {
        stride(from: visit.open - 0.1, to: visit.closed + 0.05, by: 1.0 / 60).map { time in
            // As `FilmStopFanLayer` asks: only while the film shows the stop's photo.
            guard let photo = flight.frame(at: time).photo else { return (time, nil) }
            let state = FilmStopFanLayout.evaluateStop(stop: 0, time: time, visit: visit, photoGrowth: photo.growth, availableCount: count, showcase3D: true,
                                                       aspects: [0.75, 1.33, 1, 0.8], anchor: anchor, marker: marker, screen: screen)
            return (time, state)
        }
    }

    @Test("Leaving, no photo stands half transparent over the map: each flies into the place first", arguments: [1, 2, 3, 4])
    func fliesHome(count: Int) throws {
        let visit = try Self.visit()
        for (time, state) in Self.states(visit, count: count, marker: Self.marker) where time > visit.shrink {
            for card in state?.cards ?? [] where card.opacity < 0.95 {
                let apart = hypot(card.rect.midX - Self.marker.x, card.rect.midY - Self.marker.y)
                #expect(card.rect.width < 90 && apart < 45, "photo \(card.index) at \(time) s: \(card.opacity), \(card.rect.width) wide, \(apart) away")
            }
        }
    }

    @Test("The lead photo ends as the place's round photo on the map: its size, its place, a circle, wholly there")
    func becomesTheMarker() throws {
        let visit = try Self.visit()
        for count in 1...4 {
            let last = try #require(Self.states(visit, count: count, marker: Self.marker).last { $0.state != nil }?.state)
            #expect(last.cards.map(\.index) == [0], "\(last.cards.map(\.index)) left")
            let card = try #require(last.cards.first)
            #expect(abs(card.rect.width - 34) < 2 && abs(card.rect.height - 34) < 2 && card.opacity == 1 && abs(card.rotationDegrees) < 0.1)
            #expect(abs(card.cornerRadius - 17) < 1 && abs(card.scale - 1) < 0.002)
            #expect(hypot(card.rect.midX - Self.marker.x, card.rect.midY - Self.marker.y) < 2)
        }
    }

    @Test("Where the map shows no round photo of the place, the lead photo goes softly into its own place")
    func withoutMarker() throws {
        let visit = try Self.visit()
        let last = try #require(Self.states(visit, count: 3, marker: nil).last { $0.state != nil }?.state?.cards.first)
        #expect(last.opacity < 0.1 && hypot(last.rect.midX - Self.anchor.x, last.rect.midY - Self.anchor.y) < 2)
    }

    @Test("Every photo moves without a jump, from the first frame to the last", arguments: [1, 2, 3, 4])
    func withoutJump(count: Int) throws {
        let visit = try Self.visit()
        var before: [Int: FilmStopFanCard] = [:], shown = Set<Int>()
        for (time, state) in Self.states(visit, count: count, marker: Self.marker) {
            let cards = Dictionary(uniqueKeysWithValues: (state?.cards ?? []).map { ($0.index, $0) })
            for (index, card) in cards {
                guard let last = before[index] else {
                    // The lead photo grows out of its place, wholly there from a tenth of its size on.
                    #expect(card.opacity < 0.3 || card.rect.width < 45, "photo \(index) comes at once at \(time) s: \(card.rect.width) wide")
                    continue
                }
                shown.insert(index)
                let moved = hypot(card.rect.midX - last.rect.midX, card.rect.midY - last.rect.midY)
                #expect(moved < 45 && abs(card.rect.width - last.rect.width) < 45, "photo \(index) at \(time) s: \(moved)")
                #expect(abs(card.opacity - last.opacity) < 0.45 && abs(card.cornerRadius - last.cornerRadius) < 2)
            }
            before = cards
        }
        #expect(shown.count == count)
    }

    @Test("Only where the camera lands close in 3D do the photos come out of the lead photo's own place, else out of the place itself")
    func landing() {
        let place = GeoCoordinate(latitude: 43.32, longitude: 11.33), photo = GeoCoordinate(latitude: 43.34, longitude: 11.36)
        #expect(TripFlight.Stop(coordinate: place, leadCoordinate: photo).landing == place)
        #expect(TripFlight.Stop(coordinate: place, leadCoordinate: photo, hasDetailed3D: true).landing == photo)
        #expect(TripFlight.Stop(coordinate: place, hasDetailed3D: true).landing == place)
    }
}
