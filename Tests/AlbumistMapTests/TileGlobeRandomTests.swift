import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

/// The tile's globe (`TileGlobe`) for homes and trips anywhere on the earth, the same in every run: what must hold for each of them.
@Suite("The tile's globe anywhere")
struct TileGlobeRandomTests {
    /// SplitMix64, as `SeededRandom` of AlbumistCoreTests.
    private struct SeededRandom {
        var state: UInt64

        mutating func next(_ low: Double, _ high: Double) -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return low + (high - low) * Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }

        /// Anywhere people travel to, the Antarctic coast included.
        mutating func place() -> GeoCoordinate { GeoCoordinate(latitude: next(-78, 82), longitude: next(-180, 180)) }
    }

    @Test(arguments: [1, 2, 3, 4] as [UInt64])
    func theTripIsAlwaysSeen(_ seed: UInt64) throws {
        var random = SeededRandom(state: seed)
        for _ in 0..<1_500 {
            let home = random.next(0, 1) < 0.1 ? nil : random.place(), trips = (0..<Int(random.next(1, 5))).map { _ in random.place() }
            let globe = TileGlobe(home: home, trips: trips), said = "\(String(describing: home)) \(trips)"
            #expect(globe.middle.isPlausible && abs(globe.middle.latitude) <= 90, "\(said)")
            for wide in [false, true] {
                let view = globe.view(wide: wide), drawing = globe.drawing(wide: wide), size = TileTable.Picture(globe: true, wide: wide).size
                let foot = try #require(drawing.foot), head = try #require(drawing.head)
                // The place in front, well away from the edge, and its photo whole on the picture.
                #expect(view.point(of: trips[0]).front > 0.33, "\(said): \(globe.middle)")
                #expect((15...size.width - 15).contains(head.x) && (15...size.height - 15).contains(head.y), "\(said): \(head)")
                #expect(abs(foot.distance(to: head) - 25.5) < 1e-6)
                // The way runs without a jump from home, or from the edge, to the trip.
                #expect(!drawing.way.isEmpty == globe.hasWay, "\(said)")
                if let last = drawing.way.last { #expect(last.distance(to: foot) < 1e-6, "\(said)") }
                #expect(zip(drawing.way, drawing.way.dropFirst()).allSatisfy { $0.distance(to: $1) < 6 }, "\(said)")
                if let degrees = globe.degrees, degrees >= 14, degrees <= 104 { #expect(drawing.home != nil, "\(said)") }
                #expect(drawing.earlier.allSatisfy { $0.distance(to: view.centre) < view.radius && $0.distance(to: head) > 14 }, "\(said)")
            }
            #expect(try JSONDecoder().decode(TileGlobe.self, from: JSONEncoder().encode(globe)).trip == trips[0])
        }
    }
}
