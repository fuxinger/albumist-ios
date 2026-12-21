import CoreGraphics
import simd
import UIKit
import XCTest
import AlbumistCore
import AlbumistMap
@testable import Albumist

@MainActor
final class FilmSprintBAppTests: XCTestCase {
    private static func makeColorImage(size: CGSize, color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            color.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    // MARK: - B5 (Metal EDR Mesh Builder & Local Attribution SDF)

    func testMetalMeshBuilderAndLocalAttributionSDFPreserveCenterBottomRoutes() {
        let edrColor = FilmLightMeshBuilder.linearRGBA(FilmStyle.warmWhiteLine, opacity: 1.0, edrGain: 1.45)
        XCTAssertGreaterThan(edrColor.x, 1.0)
        XCTAssertEqual(edrColor.w, 1.0, accuracy: 1e-5)

        var vertices: [FilmLightVertex] = []
        FilmLightMeshBuilder.appendPolyline(
            [CGPoint(x: 40, y: 120), CGPoint(x: 180, y: 360), CGPoint(x: 260, y: 640)],
            coreColor: edrColor,
            glowColor: FilmLightMeshBuilder.linearRGBA(FilmStyle.warmLine, opacity: 1.0),
            coreHalfWidth: 1.0,
            glowRadius: 9.5,
            haloStrength: 0.30,
            into: &vertices
        )
        // 2 body segments (12 verts) + 2 disjoint round half-caps (12 verts) = 24 vertices.
        XCTAssertEqual(vertices.count, 24)

        // Bottom-left Apple Maps logo box (`8, 780, 110x24`): zero inside box, full `1.0` in center/right bottom!
        let logoHole = CGRect(x: 8, y: 780, width: 110, height: 24)
        let insideLogo = FilmLightMetalPipeline.attributionKeepFactor(at: CGPoint(x: 50, y: 792), holes: [logoHole])
        let centerBottomRoute = FilmLightMetalPipeline.attributionKeepFactor(at: CGPoint(x: 195, y: 805), holes: [logoHole])
        XCTAssertEqual(insideLogo, 0.0, accuracy: 1e-6)
        XCTAssertEqual(centerBottomRoute, 1.0, accuracy: 1e-6)
    }

    // MARK: - B6 (Astronomical Solar Atmosphere & Attribution Clearance)

    func testAtmosphereViewShiftsWithSunAzimuthAndClearsBottomAttribution() {
        let atmosphere = FilmAtmosphereView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        atmosphere.layoutIfNeeded()

        let morningEast = FilmSolarFrame(solar: FilmSolar(elevation: 4.0, azimuth: 88.0),
                                         relativeAzimuth: 88.0, horizonWeight: 0.85)
        atmosphere.update(solar: morningEast, isLightMap: false, constellationDim: 0.0, safeBottom: 34)
        let eastX = atmosphere.lastSunPoint.x
        XCTAssertGreaterThan(eastX, 0.75)
        XCTAssertGreaterThan(atmosphere.lastHorizonAlpha, 0.15)
        XCTAssertLessThanOrEqual(atmosphere.lastBottomStopLocation, 0.96)

        let eveningWest = FilmSolarFrame(solar: FilmSolar(elevation: 2.5, azimuth: 272.0),
                                         relativeAzimuth: -88.0, horizonWeight: 0.85)
        atmosphere.update(solar: eveningWest, isLightMap: false, constellationDim: 0.30, safeBottom: 34)
        XCTAssertLessThan(atmosphere.lastSunPoint.x, 0.25)
        XCTAssertLessThanOrEqual(atmosphere.lastBottomStopLocation, 0.96)
    }

    // MARK: - B7 (Cold-Open Photo Decoupling, Portrait Gallery Prints & Editorial Finale)

    func testColdOpenDecouplingAndPortraitGalleryPrints() async throws {
        let coldImg = Self.makeColorImage(size: CGSize(width: 1_200, height: 1_600), color: .systemIndigo)
        let stop0Img = Self.makeColorImage(size: CGSize(width: 1_600, height: 1_200), color: .systemOrange)
        let stop1Img = Self.makeColorImage(size: CGSize(width: 1_600, height: 1_200), color: .systemTeal)

        let pictures = FilmPictures(
            ids: [[], []],
            pixels: CGSize(width: 1_170, height: 2_532),
            given: [stop0Img, stop1Img],
            givenColdOpen: coldImg
        )
        XCTAssertTrue(pictures.hasDedicatedColdOpen)
        pictures.loadColdOpenIfNeeded()
        pictures.keep([0, 1])

        let deadline = Date().addingTimeInterval(30)  // was 5 s: docs/IMPROVEMENTS.md 21.12.2026
        while (pictures.coldLarge == nil || pictures.large[0] == nil || pictures.gallery[0] == nil) && Date() < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }

        XCTAssertNotNil(pictures.coldLarge)
        XCTAssertNotNil(pictures.large[0])
        XCTAssertFalse(pictures.coldLarge === pictures.large[0])

        let galleryPrint = try XCTUnwrap(pictures.gallery[0])
        XCTAssertEqual(galleryPrint.cgImage?.width, 200)
        XCTAssertEqual(galleryPrint.cgImage?.height, 256)
        XCTAssertLessThanOrEqual(galleryPrint.cgImage?.bitsPerPixel ?? 64, 32)

        // Releasing cold-open after the paper transition frees `coldLarge` while keeping `large[0]` & `gallery[0]`.
        pictures.releaseColdOpen()
        XCTAssertNil(pictures.coldLarge)
        XCTAssertNotNil(pictures.large[0])
        XCTAssertNotNil(pictures.gallery[0])

        // Editorial Finale (`keepsMapInFinale: true`) releases all full-screen `large` textures once visits close.
        XCTAssertEqual(
            FilmPlayer.keptStops(closedTimes: [15.0, 32.0], passing: [], at: 40.0,
                                 edition: .journey, lineupPhotos: true, keepsMapInFinale: true),
            []
        )
    }
}
