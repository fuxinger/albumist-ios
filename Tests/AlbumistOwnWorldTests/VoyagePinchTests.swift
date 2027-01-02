import Foundation
import Testing
@testable import AlbumistVoyage

/// Two fingers on the photo (A299): it stays as large as they are apart, and let go it lands on the earth or comes back.
@Suite("Two fingers on the photo")
struct VoyagePinchTests {
    private let pinch = VoyagePinch(height: 874)

    @Test func thePhotoIsAsLargeAsTheFingersAreApart() {
        for scale in stride(from: 0.02, through: 1, by: 0.02) {
            #expect(abs(VoyageSink.scale(pinch.way(at: scale) / 874) - scale) < 1e-6, "\(scale)")
        }
        // Further apart than at first it stays where it is; fingers that touch each other bring it all the way down.
        #expect(pinch.way(at: 1) == 0 && pinch.way(at: 1.4) == 0 && abs(pinch.way(at: 0) - 874) < 1e-6)
        let ways = stride(from: 1.0, through: 0, by: -0.01).map(pinch.way)
        #expect(zip(ways, ways.dropFirst()).allSatisfy { $0 < $1 })
    }

    /// One finger had pulled the page up a little when the second one came.
    @Test func itGoesOnFromWhereThePageIs() {
        for from in [0.0, 40, 200, 500] {
            let pinch = VoyagePinch(height: 874, from: from)
            #expect(abs(pinch.way(at: 1) - from) < 1e-6 && pinch.way(at: 0.9) > from)
            #expect(from == 0 || pinch.way(at: 1.1) < from)
        }
        #expect(VoyagePinch(height: 0).way(at: 0.5) == 0 && VoyagePinch(height: 874, from: 874).way(at: 2) == 874)
    }

    @Test func aSmallPinchComesBackAndAQuickOneIsEnough() {
        func lands(_ scale: Double, _ speed: Double) -> Double { pinch.lets(go: scale, speed: speed).to }
        #expect(lands(0.95, 0) == 0 && lands(0.87, 0) == 0 && lands(0.7, 0) == 874 && lands(0.4, 0) == 874)
        #expect(lands(0.92, -1.5) == 874 && lands(0.7, 1.5) == 0)
        #expect(lands(0.6, .nan) == 874 && lands(0.6, -.infinity) == 874)
    }

    @Test(arguments: [(0.9, 0.0), (0.9, -3), (0.6, -0.5), (0.6, -6), (0.6, 2), (0.3, 0), (0.05, -2)])
    func itRunsOutSoftlyAndNeverPastItsEnd(_ scale: Double, _ speed: Double) {
        let out = pinch.lets(go: scale, speed: speed), ways = stride(from: 0.0, through: 2, by: 1.0 / 120).map(out.way)
        #expect(abs(ways[0] - pinch.way(at: scale)) < 1e-9 && out.isOver(after: 1.6) && abs(ways[ways.count - 1] - out.to) < 0.4)
        let low = min(out.from, out.to) - 1e-6, high = max(out.from, out.to) + 1e-6
        // Only where the fingers were still on their way the other way it goes on with them for a moment.
        let turns = (out.to - out.from) * out.speed < 0
        #expect(ways.allSatisfy { ($0 > low && $0 < high) || (turns && $0 > -1 && $0 < 875) }, "\(ways.min() ?? 0) to \(ways.max() ?? 0)")
        // No jump, and it begins as quick as they were, as long as that is not too quick.
        let steps = zip(ways, ways.dropFirst()).map { abs($1 - $0) }
        #expect((steps.max() ?? 999) < 874.0 * 8 / 120 + 1)
    }
}
