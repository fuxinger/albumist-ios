import Foundation
@testable import AlbumistCore
@testable import AlbumistMap

/// Winding roads for the tests, as Apple's map would give them: points on the road, close together where it bends. Invented, as
/// Apple's own belong to Apple; each the same for the same seed.
enum InventedRoad {
    /// A road from beside `from` to beside `to`. `winding`: how far each stretch swings out to its side, as a share of its length.
    static func between(_ from: GeoCoordinate, _ to: GeoCoordinate, seed: UInt64, winding: Double = 0.16, beside: Double = 120) -> [GeoCoordinate] {
        var random = Dice(seed)
        let plane = AzimuthalEquidistantProjection(center: from), end = plane.project(to), length = hypot(end.x, end.y)
        func off(_ place: (x: Double, y: Double)) -> (x: Double, y: Double) {
            let turn = random.next(in: 0...(2 * .pi))
            return (place.x + beside * cos(turn), place.y + beside * sin(turn))
        }
        var road = [off((0, 0)), off((end.x, end.y))]
        // Halved until the pieces are short, every middle moved to its side: great bends, small ones on them, hairpins now and then.
        while road.count < 4_000, length / Double(road.count - 1) > 60 {
            var finer = [road[0]]
            for (a, b) in zip(road, road.dropFirst()) {
                let swing = random.next(in: -winding...winding), dx = b.x - a.x, dy = b.y - a.y
                finer.append((x: (a.x + b.x) / 2 - dy * swing, y: (a.y + b.y) / 2 + dx * swing))
                finer.append(b)
            }
            road = finer
        }
        return road.map { plane.unproject(x: $0.x, y: $0.y) }
    }

    /// A road for each leg of a trip over `places`; none where they lie `longest` metres apart or more.
    static func all(_ places: [GeoCoordinate], seed: UInt64, winding: Double = 0.16, longest: Double = 300_000) -> [[GeoCoordinate]] {
        zip(places, places.dropFirst()).enumerated().map { index, ends in
            GeoMath.distance(ends.0, ends.1) < longest ? between(ends.0, ends.1, seed: seed &+ UInt64(index) &* 7_919, winding: winding) : []
        }
    }

    private struct Dice {
        private var state: UInt64

        init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 &+ 1 }

        mutating func next(in range: ClosedRange<Double>) -> Double {
            state = state &+ 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return range.lowerBound + (range.upperBound - range.lowerBound) * Double((mixed ^ (mixed >> 31)) >> 11) / Double(1 << 53)
        }
    }
}

/// The trip of the Mac proof's recording (`FilmProofTests`), along roads.
enum RoadTrip {
    static let stops: [TripFlight.Stop] = {
        func place(_ latitude: Double, _ longitude: Double) -> GeoCoordinate { GeoCoordinate(latitude: latitude, longitude: longitude) }
        var stops = [
            TripFlight.Stop(coordinate: place(43.0925, 11.7808), height: 605), TripFlight.Stop(coordinate: place(43.0642, 11.6108), height: 410),
            TripFlight.Stop(coordinate: place(43.0580, 11.4890), height: 564), TripFlight.Stop(coordinate: place(43.3183, 11.3314), height: 322),
            TripFlight.Stop(coordinate: place(43.4677, 11.0432), height: 324), TripFlight.Stop(coordinate: place(43.7687, 11.2531), height: 50),
        ]
        stops[3].leadCoordinate = place(43.3177, 11.3289)
        stops[5].leadCoordinate = place(43.7680, 11.2531)
        stops[5].hasDetailed3D = true
        return stops
    }()

    static func film(roads: [[GeoCoordinate]]) -> TripFlight {
        TripFlight(stops: stops, home: nil, lens: AppleMap.pro, calm: false, bloom: .tightBeats, pairs: [1: PhotoPair(first: 1.5, second: 1.5)],
                   opening: .signature, ending: .lightRun, legLines: true, highlight: 3, lineupPhotos: true, ride: true,
                   passing: [2, 4], combined: true, beginning: .photoAndRide, roads: roads, edition: .journey)
    }

    static func film(seed: UInt64, winding: Double = 0.16) -> TripFlight {
        film(roads: InventedRoad.all(stops.map(\.focusCoordinate), seed: seed, winding: winding))
    }
}
