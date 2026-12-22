import CoreGraphics
import UIKit
import XCTest
import AlbumistCore
import AlbumistMap
@testable import Albumist

@MainActor
final class FilmSprintACoreAppTests: XCTestCase {
    private static func makeTestImage(size: CGSize, color: UIColor, extendedRange: Bool = false) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        format.preferredRange = extendedRange ? .extended : .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    // MARK: - H1 (32-bpp .standard Renderer & Print Pixel Cap)

    func testStandardRendererClampsExtendedRangeInputTo32BitsPerPixel() async {
        let extendedInput = Self.makeTestImage(
            size: CGSize(width: 2_000, height: 1_500),
            color: UIColor(displayP3Red: 0.12, green: 0.48, blue: 0.92, alpha: 1),
            extendedRange: true
        )
        let cut = await FilmPictureCut.make(
            extendedInput,
            screen: CGSize(width: 1_290, height: 2_796),
            whole: FilmPictures.longestPrintPixels,
            tone: true
        )

        XCTAssertEqual(cut.large.cgImage?.bitsPerComponent, 8)
        XCTAssertLessThanOrEqual(cut.large.cgImage?.bitsPerPixel ?? 64, 32)
        XCTAssertEqual(cut.whole?.cgImage?.bitsPerComponent, 8)
        XCTAssertLessThanOrEqual(cut.whole?.cgImage?.bitsPerPixel ?? 64, 32)
        XCTAssertLessThanOrEqual(cut.whole?.cgImage?.width ?? Int.max, Int(FilmPictures.longestPrintPixels))
        XCTAssertNotNil(cut.hue)
    }

    // MARK: - A2 & H5 (cutWindow Eviction, Token Safety & Release on Finish)

    func testFilmPicturesEvictsCutWindowCapsWholePixelsAndReleasesOnFinish() async throws {
        let img0 = Self.makeTestImage(size: CGSize(width: 2_400, height: 1_600), color: .systemOrange)
        let img1 = Self.makeTestImage(size: CGSize(width: 2_400, height: 1_600), color: .systemBlue)
        let img2 = Self.makeTestImage(size: CGSize(width: 2_400, height: 1_600), color: .systemTeal)

        let pictures = FilmPictures(
            ids: Array(repeating: [], count: 3),
            pixels: CGSize(width: 1_290, height: 2_796),
            given: [img0, img1, img2],
            wholeFirst: 0,
            passing: [1],
            readsTones: true
        )

        XCTAssertLessThanOrEqual(pictures.wholePixels, FilmPictures.longestPrintPixels)

        // Rapidly cancel and re-request stop 0 to exercise generation-token protection against stale task completion.
        pictures.keep([0, 1])
        pictures.keep([1])
        pictures.keep([0, 1])

        let deadline = Date().addingTimeInterval(30)  // was 5 s: docs/IMPROVEMENTS.md 21.12.2026
        while (pictures.large[0] == nil || pictures.large[1] == nil) && Date() < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }

        XCTAssertNotNil(pictures.large[0])
        XCTAssertNotNil(pictures.whole[0])
        XCTAssertNotNil(pictures.cutWindow[0])
        XCTAssertNotNil(pictures.round[0])
        XCTAssertNotNil(pictures.large[1])
        XCTAssertNotNil(pictures.whole[1])

        // Moving the active window forward must evict `cutWindow[0]` alongside `large[0]` and `whole[0]`.
        pictures.keep([1, 2])
        XCTAssertNil(pictures.large[0])
        XCTAssertNil(pictures.whole[0])
        XCTAssertNil(pictures.cutWindow[0])
        XCTAssertNotNil(pictures.round[0])

        while pictures.large[2] == nil && Date() < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertNotNil(pictures.large[2])

        // Finishing the film keeps `round` thumbnails and only the final stop's `large` backdrop photo.
        pictures.releaseFinished(keepingLarge: 2)
        XCTAssertNil(pictures.large[1])
        XCTAssertNotNil(pictures.large[2])
        XCTAssertTrue(pictures.soft.isEmpty)
        XCTAssertTrue(pictures.whole.isEmpty)
        XCTAssertTrue(pictures.cutWindow.isEmpty)
        XCTAssertNotNil(pictures.round[0])
        XCTAssertNotNil(pictures.round[1])

        pictures.stopAll()
        XCTAssertTrue(pictures.large.isEmpty)
    }

    // MARK: - A3 (Preloading Next Landing Across Postcard)

    func testKeptStopsIncludesNextLandingAcrossPassedSidePlaceInJourneyOnly() {
        let closedTimes = [15.1, 34.8, 44.5, 60.1, 81.2]
        let passing: Set<Int> = [2]

        // At stop 0 (stop 1 is already a landing): only [0, 1], as before the film update of 21.12.2026, whose first
        // version kept up to five stops ahead (memory, second check O1).
        XCTAssertEqual(
            FilmPlayer.keptStops(closedTimes: closedTimes, passing: passing, at: 10.0, edition: .journey, lineupPhotos: true),
            [0, 1]
        )

        // At stop 1 (San Gimignano), stop 2 is a postcard and stop 3 (Siena) is the next landing: it must load.
        XCTAssertEqual(
            FilmPlayer.keptStops(closedTimes: closedTimes, passing: passing, at: 28.0, edition: .journey, lineupPhotos: true),
            [1, 2, 3]
        )

        // The last two stations and a trip of one station: the buffer ends at the last stop instead of trapping on a
        // range whose lower bound passes its upper one (second check of the film update 21.12.2026, B1).
        XCTAssertEqual(
            FilmPlayer.keptStops(closedTimes: closedTimes, passing: passing, at: 50.0, edition: .journey, lineupPhotos: true),
            [3, 4]
        )
        XCTAssertEqual(
            FilmPlayer.keptStops(closedTimes: closedTimes, passing: passing, at: 70.0, edition: .journey, lineupPhotos: true),
            [4]
        )
        XCTAssertEqual(
            FilmPlayer.keptStops(closedTimes: [10.0], passing: [], at: 5.0, edition: .journey, lineupPhotos: true),
            [0]
        )

        // `.today` keeps strict [next, next + 1] parity and empties after the last stop closes.
        XCTAssertEqual(
            FilmPlayer.keptStops(closedTimes: closedTimes, passing: passing, at: 28.0, edition: .today, lineupPhotos: false),
            [1, 2]
        )
        XCTAssertEqual(
            FilmPlayer.keptStops(closedTimes: closedTimes, passing: [], at: 90.0, edition: .today, lineupPhotos: false),
            []
        )

        // `.journey` with `lineupPhotos` retains the last stop's photo at the end for `FilmFinalPhotoLayer`.
        XCTAssertEqual(
            FilmPlayer.keptStops(closedTimes: closedTimes, passing: passing, at: 90.0, edition: .journey, lineupPhotos: true),
            [4]
        )
    }

    // MARK: - H4 & A1 (Deterministic Cold-Open Film-Clock Fade & Stem Fade)

    func testColdOpenOpacityWaitsForWarmUpAndRampsOnFilmClock() {
        // Photo already decoded during map warm-up (`isWarm == false`): stays dark (`0`) without latching `since`.
        let warming = FilmPlayer.coldOpenOpacity(
            time: -6.9, since: nil, isWarm: false, hasPhoto: true, opensOnPhoto: true, hasColdOpen: true
        )
        XCTAssertEqual(warming.opacity, 0)
        XCTAssertNil(warming.since)

        // First warm frame (`time == -6.9`): latches `since = -6.9` at `opacity = 0`.
        let start = FilmPlayer.coldOpenOpacity(
            time: -6.9, since: warming.since, isWarm: true, hasPhoto: true, opensOnPhoto: true, hasColdOpen: true
        )
        XCTAssertEqual(start.opacity, 0, accuracy: 1e-6)
        XCTAssertEqual(start.since, -6.9)

        // Halfway through `arrives` (`0.15 s` film time): smoothstep reaches `0.5`.
        let mid = FilmPlayer.coldOpenOpacity(
            time: -6.9 + FilmColdOpenLayer.arrives * 0.5,
            since: start.since,
            isWarm: true,
            hasPhoto: true,
            opensOnPhoto: true,
            hasColdOpen: true
        )
        XCTAssertEqual(mid.opacity, 0.5, accuracy: 1e-4)

        // After `arrives` (`0.30 s` film time): fully opaque (`1.0`).
        let full = FilmPlayer.coldOpenOpacity(
            time: -6.9 + FilmColdOpenLayer.arrives,
            since: mid.since,
            isWarm: true,
            hasPhoto: true,
            opensOnPhoto: true,
            hasColdOpen: true
        )
        XCTAssertEqual(full.opacity, 1.0, accuracy: 1e-6)

        // Lineup stem fade (`A1`): continuous from `1 -> 0` over `0 ... 0.45`.
        XCTAssertEqual(TripFlight.fadeLook(0).stem, 1.0, accuracy: 1e-6)
        XCTAssertEqual(TripFlight.fadeLook(0.225).stem, 0.5, accuracy: 1e-4)
        XCTAssertEqual(TripFlight.fadeLook(0.45).stem, 0.0, accuracy: 1e-6)
    }
}
