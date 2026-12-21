import CoreGraphics
import UIKit
import XCTest
import AlbumistCore
import AlbumistMap
@testable import Albumist

@MainActor
final class FilmSprintCAppTests: XCTestCase {
    private static func makeGradientImage(size: CGSize, top: UIColor, bottom: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let colors = [top.cgColor, bottom.cgColor] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                ctx.cgContext.drawLinearGradient(
                    grad,
                    start: .zero,
                    end: CGPoint(x: 0, y: size.height),
                    options: []
                )
            }
        }
    }

    // MARK: - C4 (Panoramic Editorial-Print Switch, 32-bpp Cap & 2.5D Depth Map Generation)

    func testPanoramicEditorialPrintSwitchAndDepthMapGeneration() async throws {
        let screenPixels = CGSize(width: 1_170, height: 2_532)

        let panorama = Self.makeGradientImage(size: CGSize(width: 2_400, height: 1_200), top: .systemCyan, bottom: .systemOrange)
        let panoCut = await FilmPictureCut.make(panorama, screen: screenPixels, tone: true, wantsDepth: true)
        XCTAssertEqual(panoCut.presentation, .editorialPrint)
        let whole = try XCTUnwrap(panoCut.whole)
        XCTAssertLessThanOrEqual(whole.cgImage?.width ?? Int.max, Int(FilmPictures.longestPrintPixels))
        XCTAssertLessThanOrEqual(whole.cgImage?.bitsPerPixel ?? 64, 32)
        let depthWhole = try XCTUnwrap(panoCut.depthWhole)
        XCTAssertEqual(depthWhole.width, FilmDepthSynthesizer.defaultWidth)
        XCTAssertEqual(depthWhole.height, FilmDepthSynthesizer.defaultHeight)
        XCTAssertEqual(depthWhole.bytes.count, FilmDepthSynthesizer.defaultWidth * FilmDepthSynthesizer.defaultHeight)

        let portrait = Self.makeGradientImage(size: CGSize(width: 1_200, height: 1_600), top: .systemIndigo, bottom: .systemTeal)
        let portCut = await FilmPictureCut.make(portrait, screen: screenPixels, tone: false, wantsDepth: true)
        XCTAssertEqual(portCut.presentation, .fullBleed)
        XCTAssertNotNil(portCut.depthLarge)
    }

    // MARK: - C5 (IEEE-754 Half-Float Decoding & Sliding Depth Eviction)

    func testHalfFloatDecodingAndDepthWindowEviction() async throws {
        XCTAssertEqual(FilmDepthExtractor.halfToFloat(0x0000), 0.0, accuracy: 1e-7)
        XCTAssertEqual(FilmDepthExtractor.halfToFloat(0x3C00), 1.0, accuracy: 1e-6)
        XCTAssertEqual(FilmDepthExtractor.halfToFloat(0xBC00), -1.0, accuracy: 1e-6)
        XCTAssertEqual(FilmDepthExtractor.halfToFloat(0x3800), 0.5, accuracy: 1e-6)

        let img0 = Self.makeGradientImage(size: CGSize(width: 2_000, height: 1_000), top: .systemBlue, bottom: .systemYellow)
        let img1 = Self.makeGradientImage(size: CGSize(width: 1_200, height: 1_600), top: .systemPurple, bottom: .systemPink)
        let pictures = FilmPictures(
            ids: [[], []],
            pixels: CGSize(width: 1_170, height: 2_532),
            given: [img0, img1],
            enablesDepth: true
        )
        pictures.keep([0, 1])

        let deadline = Date().addingTimeInterval(30)  // was 5 s: docs/IMPROVEMENTS.md 21.12.2026
        while (pictures.depthLarge[0] == nil || pictures.depthLarge[1] == nil) && Date() < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }

        XCTAssertEqual(pictures.presentation[0], .editorialPrint)
        XCTAssertNotNil(pictures.depthWhole[0])
        XCTAssertNotNil(pictures.depthLarge[1])

        pictures.keep([1])
        XCTAssertNil(pictures.depthLarge[0])
        XCTAssertNil(pictures.depthWhole[0])
        XCTAssertNil(pictures.presentation[0])
        XCTAssertNotNil(pictures.depthLarge[1])

        pictures.releaseFinished()
        XCTAssertTrue(pictures.depthLarge.isEmpty)
        XCTAssertTrue(pictures.depthWhole.isEmpty)
        XCTAssertTrue(pictures.presentation.isEmpty)
    }

    // MARK: - C6 (Stadtfilm „Lichtbogen eines Tages“: Depth Precomputation, Dot Glow & Verified Clock)

    func testCityDayLightArcPlayerDepthAndClockFormatting() async throws {
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 3_600))
        let base = Date(timeIntervalSince1970: 1_558_162_800)
        let photos = [
            CityDayFilm.Photo(taken: base, zone: zone,
                              location: GeoCoordinate(latitude: 38.711, longitude: -9.136), rank: 0),
            CityDayFilm.Photo(taken: base.addingTimeInterval(14_400), zone: zone,
                              location: GeoCoordinate(latitude: 38.714, longitude: -9.140), rank: 1),
            CityDayFilm.Photo(taken: base.addingTimeInterval(45_480), zone: zone,
                              location: GeoCoordinate(latitude: 38.716, longitude: -9.131), rank: 2),
        ]
        let film = try XCTUnwrap(CityDayFilm(photos: photos, calm: false))
        let img = Self.makeGradientImage(size: CGSize(width: 900, height: 1_200), top: .systemOrange, bottom: .black)

        let player = CityDayPlayer(film: film, images: [0: img, 1: img, 2: img], reduceMotion: false)
        player.start()
        let deadline = Date().addingTimeInterval(30)  // was 5 s: docs/IMPROVEMENTS.md 21.12.2026
        while (player.soft[0] == nil || player.depth[0] == nil) && Date() < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertNotNil(player.soft[0])
        XCTAssertNotNil(player.depth[0])
        player.stop()
        XCTAssertTrue(player.depth.isEmpty)

        let deLocale = Locale(identifier: "de_DE")
        let openingClock = try XCTUnwrap(film.frame(at: 1.0).light.activeClock)
        XCTAssertEqual(CityDayTexts.clock(openingClock, locale: deLocale), "8:00 Uhr")
        XCTAssertEqual(CityDayTexts.word(.morning, locale: deLocale), "morgens")

        let dot = CityDayDot(annotation: nil, reuseIdentifier: CityDayDot.identifier)
        dot.setGlow(0.25)
        XCTAssertEqual(dot.currentGlow, 0.25, accuracy: 1e-6)
    }

    // MARK: - D1 (Highlight 3-Beat Montage Preload/Eviction & Optical Aperture Bloom Uniforms)

    func testHighlightMontagePreloadsThreeBeatsEvictsCleanlyAndRacksOpticalFocus() async throws {
        let lead = Self.makeGradientImage(size: CGSize(width: 1_200, height: 1_600), top: .systemOrange, bottom: .brown)
        let detail = Self.makeGradientImage(size: CGSize(width: 1_200, height: 1_600), top: .systemYellow, bottom: .red)
        let climax = Self.makeGradientImage(size: CGSize(width: 1_200, height: 1_600), top: .systemIndigo, bottom: .black)
        let nextImg = Self.makeGradientImage(size: CGSize(width: 1_200, height: 1_600), top: .systemTeal, bottom: .blue)

        let pictures = FilmPictures(
            ids: [[], []],
            pixels: CGSize(width: 1_170, height: 2_532),
            given: [lead, nextImg],
            enablesDepth: true,
            highlightStop: 0,
            givenMontage: [0: [detail, climax]]
        )
        pictures.keep([0, 1])

        let deadline = Date().addingTimeInterval(30)  // was 5 s: docs/IMPROVEMENTS.md 21.12.2026
        while (pictures.montageCount(for: 0) < 3 || pictures.large[1] == nil) && Date() < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }

        XCTAssertEqual(pictures.montageCount(for: 0), 3)
        XCTAssertFalse(pictures.montageBeat(0, for: 0).image === pictures.montageBeat(1, for: 0).image)
        XCTAssertFalse(pictures.montageBeat(1, for: 0).image === pictures.montageBeat(2, for: 0).image)
        XCTAssertNotNil(pictures.montageBeat(2, for: 0).depth)

        pictures.keep([1])
        XCTAssertEqual(pictures.montageCount(for: 0), 0)

        let openingOptics = FilmDepthPhotoUIView.opticalParams(for: 0.15)
        let settledOptics = FilmDepthPhotoUIView.opticalParams(for: 1.0)
        XCTAssertGreaterThan(openingOptics.y, 0.004)
        XCTAssertGreaterThan(openingOptics.z, 0.08)
        XCTAssertEqual(settledOptics.y, 0.0, accuracy: 1e-6)
        XCTAssertEqual(settledOptics.z, 0.0, accuracy: 1e-6)
    }
}
