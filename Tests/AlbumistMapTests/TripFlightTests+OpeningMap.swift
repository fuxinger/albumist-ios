import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Beginning A under and after the paper (`TripFlightOpeningTests`): the map, its line and dots, the hidden map's views,
/// the title card elsewhere, the light while the map loads, and the personal line's number.
extension TripFlightOpeningTests {
    @Test("Under the paper the map has the whole route and every dot; they fade as the camera sinks, then each leg grows as before")
    func lineFadesThenGrows() throws {
        let flight = Self.film()
        let descent = try #require(flight.openingDescent)
        for t in [flight.start, Self.at(4.3), descent.lowerBound] {
            let frame = flight.frame(at: t)
            #expect(frame.lineTips.allSatisfy { $0 == 1 } && frame.lineOpacities.allSatisfy { $0 == 1 } && frame.pen == nil)
            #expect(frame.markers.allSatisfy { $0.kind == .dot && $0.opacity == 1 })
        }
        let middle = flight.frame(at: (descent.lowerBound + descent.upperBound) / 2)
        #expect(middle.lineOpacities.allSatisfy { abs($0 - 0.5) < 1e-6 } && middle.markers[0].opacity == 1)
        #expect(middle.markers.dropFirst().allSatisfy { abs($0.opacity - 0.5) < 1e-6 })
        let landed = flight.frame(at: descent.upperBound)
        #expect(landed.lineTips.allSatisfy { $0 == 0 } && landed.markers[0].opacity == 1)
        #expect(landed.markers.dropFirst().allSatisfy { $0.opacity == 0 })
        // From the landing on, every leg grows with its flight exactly as in the film without beginning A (Fable's idea 1).
        for (t, frame) in TripFlightTests.frames(flight) where t >= descent.upperBound {
            for (index, line) in flight.lines.enumerated() {
                let state = line.state(at: t)
                #expect(frame.lineTips[index] == state.tip && frame.lineOpacities[index] == state.opacity, "leg \(index) at \(t) s")
            }
        }
    }

    @Test("The map shows once the paper begins to go, and while it shows the camera never jumps, also in two beats",
          arguments: [PhotoBloom.build58, .twoBeats])
    func mapShowsAfterThePaper(bloom: PhotoBloom) {
        let flight = Self.film(bloom: bloom)
        var previous: FilmCamera?
        for (t, frame) in TripFlightTests.frames(flight) {
            if t <= 0 { #expect(!frame.mapShows, "the map shows under the paper at \(t) s") }
            guard frame.mapShows else { previous = nil; continue }
            if let before = previous {
                let view = frame.camera.distance * FilmLens.extentPerDistance
                #expect(GeoMath.distance(before.center, frame.camera.center) < 0.05 * view, "the picture jumps at \(t) s")
                #expect(abs(FilmCamera.turn(from: before.heading, to: frame.camera.heading)) * 60 <= 8, "turns fast at \(t) s")
            }
            previous = frame.camera
        }
        #expect(flight.frame(at: 0.6).mapShows)
    }

    @Test("Under the paper the hidden map visits the descent's views, last the view over the whole route")
    func hiddenMapVisitsTheDescent() throws {
        let flight = Self.film()
        let window = try #require(flight.preloads.first)
        #expect(window.start == flight.start && window.reveal == 0 && flight.reveals.first == 0)
        #expect(window.views.count >= 3 && window.views.last == flight.camera(at: flight.start))
        #expect(window.views.contains { $0.distance < 20_000 }, "nothing near the first stop")
    }

    @Test("Beginning A starts at the first stop, never at home; with Reduce Motion the film keeps the title card")
    func titleCardStaysElsewhere() {
        let signature = Self.film()
        #expect(signature.home == nil && signature.route.legs.count == Self.tuscany.count - 1)
        let titled = TripFlight(stops: Self.tuscany, home: TripFlightTests.home, edition: .journey)
        #expect(titled.home != nil && titled.opening == .titleCard && titled.paperRoute == nil && titled.drawingWindow == nil)
        #expect(titled.frame(at: titled.start).opening == nil && titled.frame(at: titled.start).cover == 1)
        #expect(abs(titled.start + TripFlight.coverSeconds) < 1e-9 && titled.openingDescent == nil)
        // Fable's calm beginning C is not built: Reduce Motion keeps the title card.
        let calm = TripFlight(stops: Self.tuscany, home: nil, calm: true, opening: .signature, edition: .journey)
        #expect(calm.opening == .titleCard && calm.paperRoute == nil && calm.openingDescent == nil && calm.drawingWindow == nil)
        #expect(calm.frame(at: calm.start).opening == nil && calm.frame(at: calm.start).cover == 1)
        #expect(TripFlight(stops: [], home: nil, opening: .signature, edition: .journey).opening == .titleCard)
    }

    @Test("Still loading, the light draws at half pace (Fable: „Die Linie ist die Ladeanzeige“), never with a jolt")
    func drawsSlowerWhileLoading() throws {
        let flight = Self.film()
        let window = try #require(flight.drawingWindow)
        #expect(abs(window.lowerBound - Self.at(0.3)) < 1e-9 && abs(window.upperBound - Self.at(2.3)) < 1e-9)
        // The map loaded at once: Fable's 2 s.
        var quick = FilmTimeline(flight)
        let fast = FilmTimelineTests.run(&quick, from: 10, seconds: 6)
        #expect(abs(Self.seconds(in: window, fast) - 2) < 0.05)
        // The map still loading: up to twice as long, at half pace, easing in and out of it.
        var slow = FilmTimeline(flight)
        let shown = FilmTimelineTests.run(&slow, from: 10, seconds: 9) { now in now >= 16 }
        #expect(Self.seconds(in: window, shown) > 3.7)
        // Frame by frame the film's step changes by at most what easing over `paceEase` allows (up to the reveal at 0).
        let before = shown.filter { $0.time < -0.5 }
        let steps = zip(before, before.dropFirst()).map { $1.time - $0.time }
        let change = (1.0 / 60) / FilmTimeline.paceEase * (1 - FilmTimeline.slowPace) / 60
        for (a, b) in zip(steps, steps.dropFirst()) where a > 0 && b > 0 {
            #expect(abs(b - a) <= change + 1e-9, "the pace jumps by \(abs(b - a)) in a frame")
        }
        #expect(steps.contains { abs($0 - FilmTimeline.slowPace / 60) < 1e-9 }, "never at half pace")
        // After the drawing the film runs at its own pace again, before the name comes.
        let named = try #require(shown.first { $0.time >= Self.at(2.3 + 0.4) })
        let next = try #require(shown.first { $0.now > named.now + 1e-6 })
        #expect(abs((next.time - named.time) * 60 - 1) < 1e-6)
        // Every other film keeps the screen's pace there.
        var titled = FilmTimeline(TripFlight(stops: Self.tuscany, home: nil, edition: .journey))
        _ = FilmTimelineTests.run(&titled, from: 10, seconds: 2) { _ in false }
        #expect(titled.pace == 1 && titled.slowWindow == nil)
    }

    /// How long the film took on the screen's clock to pass `window`.
    static func seconds(in window: ClosedRange<Double>, _ shown: [(now: Double, time: Double)]) -> Double {
        guard let from = shown.first(where: { $0.time >= window.lowerBound }),
              let to = shown.first(where: { $0.time >= window.upperBound }) else { return 0 }
        return to.now - from.now
    }

    @Test("The personal line's number: the most photos of one day, only on a trip of more than one day with ten that day")
    func busiestDay() {
        func busiest(_ points: [(GeoCoordinate, Int)], extra: [Int: Int] = [:]) -> Int? {
            FilmFacts.busiestDay(of: PlaybackFixture.geometry(points, extraPhotos: extra))
        }
        let three = [(TripFilmTests.florenz, 0), (TripFilmTests.siena, 1), (TripFilmTests.pisa, 2)]
        #expect(busiest(three, extra: [1: 77]) == 87)
        #expect(busiest(three) == 10)
        #expect(busiest([(TripFilmTests.florenz, 0), (TripFilmTests.siena, 0)], extra: [0: 60]) == nil, "one day")
        #expect(busiest([(TripFilmTests.florenz, 0), (TripFilmTests.siena, 1)], extra: [0: -6, 1: -5]) == nil, "4 and 5 photos")
        #expect(FilmFacts(days: 9, places: 6, photos: 312).busiestDay == nil)
        // Today's film keeps main's numbers: no personal line from the trip (E30-42).
        let geometry = PlaybackFixture.geometry(three, extraPhotos: [1: 77])
        let trip = MapTrip(geometry: geometry, title: "Toskana", stats: TripStats(metersOnSite: 0, metersTraveled: 0, metersFromHome: nil),
                           home: nil)
        #expect(FilmFacts(trip: trip, film: TripFilm(geometry: geometry)).busiestDay == nil)
    }
}
