import XCTest
import AlbumistCore
@testable import AlbumistMap

final class CinemaTimelineTests: XCTestCase {

    func testTuscanyProjectionMatchesRealDistancesAndBounds() {
        let timeline = CinemaTimeline.tuscanyPoC()
        let p0 = timeline.stopPoints[0] // Montepulciano
        let p1 = timeline.stopPoints[1] // San Quirico d'Orcia
        let p2 = timeline.stopPoints[2] // Montalcino

        // Alle 3 Stationen liegen mit > 15 km Horizontpuffer im 61,44-km-Raster
        for point in timeline.stopPoints {
            XCTAssertTrue(timeline.frame.contains(point, marginMeters: 15_000))
        }

        // Geografische Distanzen (Montepulciano -> San Quirico ~14,19 km, San Quirico -> Montalcino ~9,94 km)
        XCTAssertEqual(p0.horizontalDistance(to: p1), 14_190, accuracy: 120)
        XCTAssertEqual(p1.horizontalDistance(to: p2), 9_940, accuracy: 120)

        // ECEF->ENU Meridiankonvergenz-Prüfung: Nordost-Ecke muss leicht nach Westen ziehen ggü. naiver Linearisierung
        let corner = timeline.frame.project(GeoCoordinate(latitude: 43.35, longitude: 11.98), altitudeMeters: 0)
        XCTAssertTrue(corner.isFinite)
        XCTAssertGreaterThan(corner.east, 29_000)
        XCTAssertLessThan(corner.east, 31_000)
    }

    func testAll1440FramesAreFiniteSafeAndContinuous() {
        let timeline = CinemaTimeline.tuscanyPoC()
        let fps = 60
        let totalFrames = Int(timeline.duration) * fps
        XCTAssertEqual(totalFrames, 1440)

        var previous: CinemaFrame?
        for idx in 0..<totalFrames {
            let t = Double(idx) / Double(fps)
            let current = timeline.frame(at: t)

            XCTAssertTrue(current.isFinite, "Nicht-finiter Wert bei Frame \(idx) (t=\(t))")
            XCTAssertGreaterThanOrEqual(
                current.camera.groundClearanceMeters,
                CinemaTimeline.minGroundClearanceMeters - 1e-6,
                "Bodenfreiheit unterschritten bei t=\(t)"
            )
            XCTAssertTrue((0.0...1.0).contains(current.postFX.fadeToBlack))
            if let portal = current.portal {
                XCTAssertTrue((0.0...1.0).contains(portal.alpha), "Portal-Alpha außerhalb [0,1] bei t=\(t)")
                XCTAssertTrue((0.0...1.0).contains(portal.wipeProgress))
            }

            if let prev = previous {
                let step = prev.camera.position.distance(to: current.camera.position)
                XCTAssertLessThan(step, 80.0, "Unstetiger Kamerasprung (\(step) m) bei t=\(t)")
            }
            previous = current
        }
    }

    func testDeterministicEvaluationAndSeamlessBreathCut() {
        let timeline = CinemaTimeline.tuscanyPoC()

        for sample in [0.0, 4.35, 7.5, 10.3, 15.15, 19.9, 22.0, 24.0] {
            XCTAssertEqual(timeline.frame(at: sample), timeline.frame(at: sample))
        }

        let start = timeline.frame(at: 0.0)
        XCTAssertEqual(start.phase, .coldOpen)
        XCTAssertEqual(start.portal?.stopIndex, 0)
        XCTAssertEqual(start.portal?.alpha ?? 0, 1.0, accuracy: 1e-6)

        let transit = timeline.frame(at: 7.5)
        XCTAssertEqual(transit.phase, .transit)
        XCTAssertNil(transit.portal)

        // Breath-Cut bei Sek. 15,0..15,35: nahtlose Übergabe von Dolly & Pan ohne Sprung
        let beforeCut = timeline.frame(at: 14.999)
        let inCut = timeline.frame(at: 15.01)
        XCTAssertEqual(inCut.phase, .landingSecondary)
        XCTAssertEqual(inCut.portal?.transition, .breathCut)
        XCTAssertEqual(inCut.portal?.outgoingSlot, .primary)
        XCTAssertEqual(inCut.portal?.outgoingDolly ?? 0, beforeCut.portal?.dolly ?? -1, accuracy: 0.01)
        XCTAssertEqual(inCut.portal?.outgoingPan ?? 0, beforeCut.portal?.pan ?? -1, accuracy: 0.01)

        let glimpse = timeline.frame(at: 22.0)
        XCTAssertEqual(glimpse.phase, .glimpse)
        XCTAssertEqual(glimpse.portal?.stopIndex, 2)
        XCTAssertEqual(glimpse.portal?.transition, .glimpsePass)

        XCTAssertEqual(timeline.frame(at: 24.0).postFX.fadeToBlack, 1.0, accuracy: 1e-6)
    }

    func testCoarseElevationGridBlocksLowFlightCollision() {
        let ridge = Array(repeating: Array(repeating: 1_100.0, count: 8), count: 8)
        let sampler = CinemaElevationSampler(gridSize: 8, extentMeters: 61_440.0, rowsNorthToSouth: ridge)
        let timeline = CinemaTimeline.tuscanyPoC(elevation: sampler)

        let mid = timeline.frame(at: 7.5)
        XCTAssertGreaterThanOrEqual(mid.camera.position.up, 1_100.0 + CinemaTimeline.minGroundClearanceMeters - 1e-6)
    }
}
