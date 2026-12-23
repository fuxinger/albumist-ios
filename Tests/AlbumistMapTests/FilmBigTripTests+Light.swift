import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore
@testable import AlbumistMap

/// The big trip's places between the stops on the light line over the map and on the paper (Fuchs 4.12.2026, 20:13:
/// „weitere Orte nur in der Routenlinie und in der Übersicht“): the line runs through each of them, a small dot shows at
/// each as the line reaches it, and the paper counts all 30 (`FilmBigTripTests` has the trip).
extension FilmBigTripTests {
    /// 12.12.2026: the markers that lay the light line on the map stood by the straight line between each leg's ends (up
    /// to 11 km apart, none at a place), so the line on the screen cut the places' corners by up to 99 points, and their
    /// dots would have stood beside it (`FilmLight.supports(through:samples:)`).
    @Test("The light line over the map runs through every place: a marker at each, close together on the screen where it grows")
    func lightLineThroughEveryPlace() {
        let (choice, flight) = Self.film()
        let lens = flight.lens
        let supports = flight.lightSupports()
        for (index, leg) in flight.route.legs.enumerated() where !leg.vias.isEmpty {
            #expect(leg.viaShares.allSatisfy { supports[index].contains($0) }, "leg \(index): a place without its marker")
            #expect(zip(supports[index], supports[index].dropFirst()).allSatisfy { $0 < $1 })
        }
        // On the screen, wherever a leg through places grows: how far the line through the markers lies from the way, and
        // how far apart two markers are (`FilmLightTests.markersCloseOnTheScreen`: under 18 % of the screen). The line
        // on the ground from town to town at the towns' heights.
        let towns = flight.route.legs.indices.map { index in
            let leg = flight.route.legs[index]
            let places = [choice.stops[index]] + choice.vias[index] + [choice.stops[index + 1]]
            return zip([0] + leg.viaShares + [1], places.map { BigTripSample.places[$0].height }).map { (share: $0, height: $1) }
        }
        var farthest = 0.0, widest = 0.0
        for t in stride(from: flight.start, through: flight.duration, by: 0.1) {
            let frame = flight.frame(at: t)
            guard frame.mapShows else { continue }
            for (index, tip) in frame.lineTips.enumerated() where tip > 0 && !flight.route.legs[index].vias.isEmpty {
                let leg = flight.route.legs[index]
                func spot(_ share: Double) -> (x: Double, y: Double)? {
                    lens.project(leg.point(along: share), height: Self.ground(at: share, towns: towns[index]), camera: frame.camera)
                }
                let shares = supports[index].filter { $0 < tip } + [tip]
                let line = shares.compactMap(spot)
                for point in leg.points.indices {
                    let share = Double(point) / Double(leg.points.count - 1)
                    guard share < tip, let shown = spot(share), shown.x >= 0, shown.x <= lens.width, shown.y >= 0, shown.y <= lens.height
                    else { continue }
                    farthest = max(farthest, Self.distance(shown, toLine: line))
                }
                guard tip < 1 else { continue }
                for (a, b) in zip(line, line.dropFirst()) {
                    guard let shown = FilmLightTests.clipped(a, b, width: lens.width, height: lens.height) else { continue }
                    widest = max(widest, shown / lens.height)
                    #expect(shown / lens.height < 0.18, "leg \(index): markers \(Int(shown / lens.height * 100)) % of the screen apart at \(t) s")
                }
            }
        }
        #expect(farthest < 0.5, "the light line lies \(farthest) points off the way")
        #expect(widest > 0.05)
    }

    @Test("Each place between the stops gets its small dot as the line reaches it, in the trip's order: all 20 at the end")
    func dotsAsTheLineReachesThem() throws {
        let (choice, flight) = Self.film()
        var before = Array(repeating: 0, count: flight.route.legs.count)
        // From the camera's arrival at the first town on: before it, the whole route shows with every dot as the paper
        // goes, and fades as the camera sinks (`TripFlight.openingLine(at:)`).
        let descent = try #require(flight.openingDescent)
        #expect(flight.route.legs.indices.allSatisfy { flight.route.legs[$0].placesReached(flight.frame(at: descent.lowerBound).lineTips[$0])
            .count == choice.vias[$0].count })
        var t = descent.upperBound
        while t <= flight.duration {
            let frame = flight.frame(at: t)
            for (index, leg) in flight.route.legs.enumerated() {
                let reached = leg.placesReached(frame.lineTips[index])
                // The first places of the leg, one after the other, never one gone again.
                #expect(reached == Array(leg.placeShares.prefix(reached.count)) && reached.count >= before[index], "leg \(index) at \(t) s")
                before[index] = reached.count
                // A dot for each place behind the line's end, none ahead of it.
                #expect(leg.placeShares == leg.viaShares && leg.placeShares.dropFirst(reached.count).allSatisfy { $0 > frame.lineTips[index] })
            }
            t += 0.1
        }
        let end = flight.frame(at: flight.duration)
        let all = flight.route.legs.enumerated().map { $1.placesReached(end.lineTips[$0]).count }
        #expect(all == choice.vias.map(\.count) && all.reduce(0, +) == 20)
        #expect(flight.route.legs.allSatisfy { $0.placesReached(0).isEmpty })
    }

    @Test("The paper counts every place as its light reaches it: up to 30, never back, a dot at each place between the stops")
    func paperCountsEveryPlace() throws {
        let (_, flight) = Self.film()
        let route = try #require(flight.paperRoute)
        var last = 0
        var t = flight.start
        while let frame = flight.openingFrame(at: t) {
            #expect(frame.places >= last, "the count goes back at \(t) s")
            #expect(frame.places == frame.reached + route.viasReached(frame.drawn).count)
            last = frame.places
            t += 1.0 / 60
        }
        #expect(last == 30 && route.viasReached(1).count == 20)
        #expect(route.places(0) == 1 && route.viasReached(0).isEmpty)
    }

    /// The app draws a place's dot where the map draws the line through it (`FilmMap.placeDots`): on the screen and up to
    /// a dot beyond its edges, so a dot leaves the screen whole, never where the map gave no point.
    @Test("A place's dot shows on the screen and just beyond its edges, never far off it or without a point")
    func dotShowsOnTheScreen() {
        func shows(_ x: Double, _ y: Double) -> Bool {
            FilmLight.dotShows(FilmLightTrace.Point(share: 0.5, x: x, y: y), width: 400, height: 800)
        }
        #expect(shows(10, 10) && shows(0, 800) && shows(-12, 812) && shows(412, -12))
        #expect(!shows(-12.5, 400) && !shows(412.5, 400) && !shows(200, -12.5) && !shows(200, 812.5))
        #expect(!shows(.nan, 10) && !shows(10, .infinity) && !shows(-.infinity, 10))
    }

    @Test("The probe's trip and the tests' are one: 30 towns in 21 days, 1,797 made-up photos, the days in the trip's order")
    func theSampleTrip() {
        let places = BigTripSample.places
        #expect(places.count == 30 && Set(places.map(\.name)).count == 30)
        #expect(BigTripSample.photos == 1_797 && BigTripSample.days == 21)
        #expect(zip(places, places.dropFirst()).allSatisfy { $0.day <= $1.day } && places.first?.day == 1 && places.last?.day == 21)
        #expect(places.allSatisfy { $0.height >= 0 && $0.height < 700 && $0.coordinate.isPlausible })
        // The way through all 30 towns (in the closing titles): about 410 km.
        #expect(BigTripSample.kilometers > 380 && BigTripSample.kilometers < 440, "\(BigTripSample.kilometers) km")
        #expect(places.contains { $0.name == BigTripSample.busiestPlace })
    }

    /// The ground at `share` of a leg's way: from the height of each town it runs through to the next (`towns`: their
    /// shares of the way and heights, `BigTripSample`), as Apple's map lifts the line onto it.
    static func ground(at share: Double, towns: [(share: Double, height: Double)]) -> Double {
        guard let next = towns.firstIndex(where: { $0.share >= share }), next > 0 else { return towns.first?.height ?? 0 }
        let a = towns[next - 1], b = towns[next]
        return a.height + (b.height - a.height) * (share - a.share) / max(b.share - a.share, 1e-12)
    }

    /// How far `point` lies from the line through `line` (points on the screen).
    static func distance(_ point: (x: Double, y: Double), toLine line: [(x: Double, y: Double)]) -> Double {
        var nearest = Double.infinity
        for (a, b) in zip(line, line.dropFirst()) {
            let dx = b.x - a.x, dy = b.y - a.y, length2 = dx * dx + dy * dy
            let k = length2 > 0 ? min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / length2, 0), 1) : 0
            nearest = min(nearest, hypot(a.x + dx * k - point.x, a.y + dy * k - point.y))
        }
        return nearest
    }
}
