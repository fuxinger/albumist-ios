import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Fable's idea 1 „Lichtlinie über der Karte“ (FABLE-IDEEN.md, Phase 2, Schritt 4): what of it can be
/// worked out without Apple's map. How the line looks on it, and that it never jerks or goes missing, only a recording
/// on the Mac shows (Fable's test: width over 300 frames, no frame without the line).
@Suite("Film light line")
struct FilmLightTests {
    @Test("Markers along a leg: from stop to stop, as close as the camera is low, at most an eighteenth of the way apart")
    func supportsAlongALeg() {
        // A camera 2 km over both ends and 32 km over the middle of a 40 km leg, as in Tuscany.
        let samples = stride(from: 0.0, through: 1, by: 0.01).map { (look: $0, distance: 2_000 + 30_000 * sin($0 * .pi)) }
        let shares = FilmLight.supports(length: 40_000, samples: samples)
        #expect(shares.first == 0 && shares.last == 1)
        #expect(zip(shares, shares.dropFirst()).allSatisfy { $0 < $1 })
        let steps = zip(shares, shares.dropFirst()).map { ($1 - $0) * 40_000 }
        #expect(abs(steps[0] - 140) < 1e-6 && steps.last.map { $0 > 40 && $0 < 200 } == true, "\(steps)")
        #expect(steps.allSatisfy { $0 <= 40_000 * FilmLight.widest * 1.34 + 1e-6 }, "\(Int(steps.max() ?? 0)) m")
        #expect(FilmLight.supports(length: 60, samples: samples) == [0, 1] && FilmLight.supports(length: 40_000, samples: []) == [0, 1])
        for km in [0.0, 30, 300, 3_000] {
            let flight = km == 0 ? TripFlight(stops: TripFlightCruiseTests.tuscany, home: nil, edition: .journey) : TripFlightTests.film(km, edition: .journey)
            let counts = flight.lightSupports().map(\.count)
            print("LIGHT_SUPPORTS km=\(km) counts=\(counts)")
            // Tuscany 41 to 61 a leg, 3,000 km about 145 (the map only makes views of the markers in its picture).
            #expect(counts.allSatisfy { $0 >= 10 && $0 <= 160 }, "\(km) km: \(counts)")
            let calm = TripFlight(stops: flight.stops, home: flight.home, calm: true, edition: .journey)
            #expect(calm.lightSupports().allSatisfy { $0.count <= 20 })
        }
    }

    /// Fable: „Die Linie ... ist in jedem Bild gleich breit und nie verdeckt“. Between two markers the line is straight on
    /// the screen; the ground under it only the markers tell. So wherever the line grows, the markers on the screen lie
    /// close together, and at each landing several of them lead into the stop.
    @Test("Wherever the line grows, its markers on the screen lie close together", arguments: [0, 30, 300, 3_000])
    func markersCloseOnTheScreen(km: Double) {
        let flight = km == 0 ? TripFlight(stops: TripFlightCruiseTests.tuscany, home: nil, edition: .journey) : TripFlightTests.film(km, edition: .journey)
        let lens = flight.lens
        let supports = flight.lightSupports()
        // The ground under the line, from the height of the stop it leaves to that of the one it reaches (home: 0).
        let heights = [flight.home.map { _ in 0.0 }].compactMap { $0 } + flight.stops.map(\.height) + (flight.home == nil ? [] : [0])
        func height(_ leg: Int, _ share: Double) -> Double { heights[leg] + (heights[leg + 1] - heights[leg]) * share }
        var widest = 0.0
        for (t, frame) in TripFlightTests.frames(flight) where frame.mapShows {
            for (index, tip) in frame.lineTips.enumerated() where tip > 0 && tip < 1 {
                let leg = flight.route.legs[index]
                let shares = supports[index].filter { $0 < tip } + [tip]
                let spots = shares.map { lens.project(leg.point(along: $0), height: height(index, $0), camera: frame.camera) }
                for (a, b) in zip(spots, spots.dropFirst()) {
                    guard let a, let b, let shown = Self.clipped(a, b, width: lens.width, height: lens.height) else { continue }
                    let gap = shown / lens.height
                    widest = max(widest, gap)
                    #expect(gap < 0.18, "\(km) km, leg \(index): markers \(Int(gap * 100)) % of the screen apart at \(t) s")
                }
            }
        }
        print("LIGHT_MARKERS km=\(km) widest=\(widest)")
        // At each landing, the last stretch on the screen runs through three markers at least (four over the legs flown
        // low, three where the camera comes down from far above, as over 3,000 km).
        for (index, leg) in flight.route.legs.enumerated() where flight.visits.indices.contains(index + (flight.home == nil ? 1 : 0)) {
            let visit = flight.visits[index + (flight.home == nil ? 1 : 0)]
            let camera = flight.camera(at: visit.arrival)
            let shown = supports[index].filter { lens.shows(leg.point(along: $0), height: height(index, $0), camera: camera, margin: 0) }
            #expect(shown.count >= (km < 1_000 ? 4 : 3), "\(km) km, leg \(index): \(shown.count) markers on the screen at the landing")
        }
    }

    /// The length of the line from `a` to `b` on a screen of `width` × `height` (Liang and Barsky), nil when none of it.
    static func clipped(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double), width: Double, height: Double) -> Double? {
        var low = 0.0, high = 1.0
        let dx = b.x - a.x, dy = b.y - a.y
        for (p, q) in [(-dx, a.x), (dx, width - a.x), (-dy, a.y), (dy, height - a.y)] {
            if p == 0 {
                if q < 0 { return nil }
            } else {
                let r = q / p
                if p < 0 { low = max(low, r) } else { high = min(high, r) }
            }
        }
        return high > low ? (high - low) * hypot(dx, dy) : nil
    }

    @Test("Lifts between measured markers are drawn out along the way, beyond them held")
    func liftsBetweenMarkers() {
        let a = FilmLight.Lift(x: 2, y: -10), b = FilmLight.Lift(x: 6, y: 30)
        let shares = [0, 0.1, 0.2, 0.4, 0.5, 1]
        let lifts = FilmLight.lifted([nil, a, nil, nil, b, nil], shares: shares)
        #expect(lifts[0] == a && lifts[1] == a && lifts[4] == b && lifts[5] == b)
        #expect(abs(lifts[2].x - 3) < 1e-9 && abs(lifts[2].y - 0) < 1e-9)
        #expect(abs(lifts[3].x - 5) < 1e-9 && abs(lifts[3].y - 20) < 1e-9)
        #expect(FilmLight.lifted([nil, nil], shares: [0, 1]) == [.none, .none])
        // Between the markers' shares, as on the line between them.
        let at = FilmLight.lift(at: 0.3, lifts: lifts, shares: shares)
        #expect(abs(at.x - 4) < 1e-9 && abs(at.y - 10) < 1e-9)
        #expect(FilmLight.lift(at: -1, lifts: lifts, shares: shares) == a && FilmLight.lift(at: 2, lifts: lifts, shares: shares) == b)
    }

    @Test("Each leg leads from stop to stop, from home first and back home last when the film starts there")
    func legsBetweenStops() {
        let tuscany = TripFlight(stops: TripFlightCruiseTests.tuscany, home: nil, edition: .journey)
        #expect(tuscany.route.legs.indices.map { tuscany.legStops($0).from } == [0, 1, 2, 3, 4])
        #expect(tuscany.route.legs.indices.map { tuscany.legStops($0).to } == [1, 2, 3, 4, 5])
        let withHome = TripFlightTests.film(30, edition: .journey)
        #expect(withHome.route.legs.indices.map { withHome.legStops($0).from } == [nil, 0, 1, 2])
        #expect(withHome.route.legs.indices.map { withHome.legStops($0).to } == [0, 1, 2, nil])
    }

    @Test("The line on the screen breaks where a point is missing and leaves out steps far off it")
    func runsOnTheScreen() {
        typealias Dot = FilmLightTrace.Point
        let points: [Dot?] = [Dot(share: 0, x: 10, y: 10), Dot(share: 0.1, x: 20, y: 20), nil, Dot(share: 0.3, x: 30, y: 30),
                            Dot(share: 0.4, x: 40, y: 40), Dot(share: 0.5, x: 2_000, y: 40), Dot(share: 0.6, x: 2_600, y: 40)]
        let runs = FilmLightTrace.runs(points, width: 400, height: 800)
        #expect(runs.count == 2)
        #expect(runs[0].points.map(\.share) == [0, 0.1])
        // The step out to 2,000 stays (it leaves the screen), the one from there to 2,600 does not.
        #expect(runs[1].points.map(\.share) == [0.3, 0.4, 0.5])
        #expect(FilmLightTrace.runs([Dot(share: 0, x: .nan, y: 0), Dot(share: 1, x: 1, y: 1)], width: 400, height: 800).isEmpty)
        // A misread point far off (the Mac proof of 3.12.2026: a lift of 200 million points) breaks the line instead of
        // streaking across the picture, also between two points on the screen.
        let misread: [Dot?] = [Dot(share: 0, x: 10, y: 10), Dot(share: 0.1, x: 20, y: 20), Dot(share: 0.2, x: 2e8, y: -3e8),
                             Dot(share: 0.3, x: 30, y: 30), Dot(share: 0.4, x: 40, y: 40), Dot(share: 0.5, x: 3_000, y: 50)]
        #expect(FilmLightTrace.runs(misread, width: 400, height: 800).map { $0.points.map(\.share) } == [[0, 0.1], [0.3, 0.4]])
    }

    @Test("The line trimmed at a stop's marker")
    func trimsAtMarkers() throws {
        typealias Dot = FilmLightTrace.Point
        let trace = FilmLightTrace([Dot(share: 0, x: 0, y: 0), Dot(share: 0.5, x: 100, y: 0), Dot(share: 1, x: 100, y: 100)])
        let trimmed = try #require(trace.trimmed(start: 17, end: 7))
        #expect(trimmed.points.first == Dot(share: 0.085, x: 17, y: 0))
        let last = try #require(trimmed.points.last)
        #expect(abs(last.y - 93) < 1e-9 && last.x == 100 && abs(last.share - 0.965) < 1e-9)
        #expect(trace.trimmed(start: 150, end: 60) == nil)
    }

    @Test("A ring of light opens at each landing and is gone after 0.9 s")
    func ringAtEachLanding() throws {
        #expect(FilmLight.ring(age: -0.01) == nil && FilmLight.ring(age: FilmLight.ringSeconds) == nil)
        let start = try #require(FilmLight.ring(age: 0)), late = try #require(FilmLight.ring(age: 0.8))
        #expect(start.radius == FilmLight.ringFrom && start.opacity == 1)
        #expect(late.radius > 36 && late.opacity < 0.02)
        let flight = TripFlight(stops: TripFlightCruiseTests.tuscany, home: nil, edition: .journey)
        // At the first stop too, as the camera lands there (Fable's script, Fassung 1).
        #expect(flight.lightRings.map(\.stop) == [0, 1, 2, 3, 4, 5])
        #expect(flight.lightRings.map(\.time) == flight.visits.map(\.arrival))
        // There the line has just reached the stop.
        for ring in flight.lightRings where ring.stop > 0 {
            #expect(flight.lineTip(ring.stop - 1, at: ring.time) == 1 && flight.lineTip(ring.stop - 1, at: ring.time - 0.1) < 1)
        }
        #expect(TripFlightTests.film(30, edition: .journey).lightRings.map(\.stop) == [0, 1, 2])
        #expect(TripFlight(stops: TripFlightCruiseTests.tuscany, home: nil, calm: true, edition: .journey).lightRings.isEmpty)
    }

    @Test("The line's end by leg and time is the frame's")
    func lineTipIsTheFrames() {
        let flight = TripFlight(stops: TripFlightCruiseTests.tuscany, home: nil, edition: .journey)
        for (t, frame) in TripFlightTests.frames(flight) {
            for (index, tip) in frame.lineTips.enumerated() {
                #expect(flight.lineTip(index, at: t) == tip)
            }
        }
        #expect(flight.lineTip(99, at: 10) == 0)
    }
}
