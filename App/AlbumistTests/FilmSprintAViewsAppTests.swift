import MapKit
import Observation
import UIKit
import XCTest
import AlbumistCore
import AlbumistMap
@testable import Albumist

@MainActor
final class FilmSprintAViewsAppTests: XCTestCase {
    private static func sampleStops() -> [TripFlight.Stop] {
        [
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.7696, longitude: 11.2558)),
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.4678, longitude: 11.0432)),
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.3188, longitude: 11.3308)),
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0583, longitude: 11.4891)),
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0922, longitude: 11.7812)),
        ]
    }

    // MARK: - A9 (FilmProfile Isolation & Sliding Support Window)

    func testFilmProfileIsolatesTodayFromJourneyMutationsAndReduceMotion() {
        var request = FilmRequest(
            title: "Toskana",
            when: "September 2025",
            facts: FilmFacts(days: 9, places: 5, photos: 180),
            stops: Self.sampleStops(),
            home: nil,
            captions: [],
            given: []
        )
        request.opening = .signature
        request.ending = .lightRun
        request.legLines = true
        request.lineTones = true
        request.combined = true

        XCTAssertEqual(request.profile, .today)
        XCTAssertEqual(request.mapLook, .satellite)

        let todayFlight = request.resolvedProfile(reduceMotion: false).makeFlight(
            stops: request.stops, home: nil, lens: .phone, calm: false, titles: nil,
            postcardLengths: [:], accessibilityText: true
        )
        XCTAssertEqual(todayFlight.edition, .today)
        XCTAssertEqual(todayFlight.opening, .titleCard)
        XCTAssertEqual(todayFlight.ending, .closingTitles)
        XCTAssertFalse(todayFlight.combined)

        request.edition = .journey
        request.mapLook = .drawn
        XCTAssertEqual(request.resolvedProfile(reduceMotion: false).edition, .journey)
        XCTAssertEqual(request.resolvedProfile(reduceMotion: true), .today)
    }

    /// One map view for the whole test run, never freed while tests run. Freeing an MKMapView that was never on screen
    /// crashed the Thread Sanitizer runs of 20.12.2026 and 21.12.2026 in the next test (BUS in CFRelease under
    /// -[VKMapView dealloc], MapKit's own code, right after „Resetting GeoCSS zone allocator … allocations still alive“);
    /// without the sanitizer the same test passes (BEFUNDE Z320).
    private static let lastingMapView = MKMapView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))

    func testSlidingSupportWindowMountsCoarseAnchorsAndSlidesDenseLegs() {
        let stops = Self.sampleStops()
        let flight = TripFlight(
            stops: stops, home: nil, lens: .phone, calm: false, bloom: .tightBeats,
            opening: .signature, ending: .lightRun, legLines: true, lineupPhotos: true,
            ride: true, combined: true, edition: .journey
        )
        let shares = flight.lightSupports()
        let supports = FilmLightSupports(flight: flight, shares: shares)
        let mapView = Self.lastingMapView
        mapView.removeAnnotations(mapView.annotations)

        let totalPossible = supports.annotations.reduce(0) { $0 + $1.count }
        supports.installInitial(on: mapView)
        XCTAssertEqual(supports.denseLegsMounted, Set([0, 1, 2]))
        let initialMounted = mapView.annotations.compactMap { $0 as? FilmSupportAnnotation }.count
        XCTAssertLessThan(initialMounted, totalPossible)

        supports.updateWindow(activeLeg: 3, in: mapView)
        XCTAssertEqual(supports.denseLegsMounted, Set([2, 3]))
        let mountedByLeg = Dictionary(
            grouping: mapView.annotations.compactMap { $0 as? FilmSupportAnnotation },
            by: \.leg
        )
        XCTAssertEqual(mountedByLeg[0]?.count, supports.anchorIndices[0].count)
        XCTAssertEqual(mountedByLeg[1]?.count, supports.anchorIndices[1].count)
        XCTAssertEqual(mountedByLeg[2]?.count, supports.annotations[2].count)
        XCTAssertEqual(mountedByLeg[3]?.count, supports.annotations[3].count)
    }

    // MARK: - H3 (0-Hz Observation Isolation During 60-Hz Photo Scale Updates)

    func testFilmMotionUpdatesDoNotInvalidateCaptionObserverDuringHold() {
        let motion = FilmMotion()
        motion.photo = FilmPhoto(stop: 1, growth: 1, opacity: 1, scale: 1.0, caption: 1.0)
        motion.captionOpacity = 1.0

        let captionInvalidations = InvalidationCount()
        withObservationTracking {
            _ = motion.captionOpacity
        } onChange: {
            captionInvalidations.value += 1
        }

        for tick in 1...120 {
            motion.photo = FilmPhoto(stop: 1, growth: 1, opacity: 1, scale: 1.0 + Double(tick) * 0.0003, caption: 1.0)
        }
        XCTAssertEqual(captionInvalidations.value, 0)

        motion.captionOpacity = 0.85
        XCTAssertEqual(captionInvalidations.value, 1)
    }

    // MARK: - A6 & H6 (CityDayPlayer Immediate Frame 0, Pause, Reduce Motion & Texts)

    func testCityDayPlayerEmitsImmediateZeroRespectsReduceMotionAndFormatsTexts() throws {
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

        var emittedFrames: [Double] = []
        let player = CityDayPlayer(film: film, images: [:], reduceMotion: true) { t in
            emittedFrames.append(t)
        }
        player.start()
        XCTAssertEqual(emittedFrames.first, 0.0)
        XCTAssertTrue(player.activeFilm(reduceMotion: true).calm)

        player.pause()
        XCTAssertFalse(player.isRunning)
        player.resume()
        XCTAssertTrue(player.isRunning)
        player.stop()

        let numbersDe = CityDayTexts.numbers(film, locale: Locale(identifier: "de_DE"))
        XCTAssertTrue(numbersDe.contains("8:00"))
        XCTAssertTrue(numbersDe.contains("20:38"))
    }
}

/// Counts observation changes; the onChange closure is @Sendable, the test reads it after the updates on the main actor.
private final class InvalidationCount: @unchecked Sendable {
    var value = 0
}
