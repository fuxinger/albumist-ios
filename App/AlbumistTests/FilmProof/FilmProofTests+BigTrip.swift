import UIKit
import XCTest
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport
@testable import Albumist

/// Film review 4.12.2026, probe 5 (Fuchs 4.12.2026, 20:13: „Eine große Reise mit 30 Orten ausdrücklich erproben“), played
/// as `FilmProofTests` plays every probe: only in the Mac proof (`FilmProofGate`). The trip is test data, not a real trip
/// (`BigTripSample`, the same the Linux tests play in `FilmBigTripTests`): 30 public towns of Tuscany in their order, in
/// three weeks of September 2025; its days, photos, favourites and longest day are made up.
extension FilmProofTests {
    /// The big trip as the combined film (`testGesamtfilm`) on Apple's drawn map: the main places land with a full photo
    /// moment (Siena the high point, Pienza with two photos), the side places pass with a postcard, every other place
    /// lies only on the line, with a small dot; the paper counts all 30 („September 2025 · 21 Tage“, 1.797 Fotos).
    func testGrosseReise() async throws {
        try FilmProofGate.require()
        FilmMap.drawnForProof = true
        defer { FilmMap.drawnForProof = false }
        let places = BigTripSample.places
        let choice = FilmChoice.choose(places.map { place in
            FilmPlace(coordinate: place.coordinate, photos: place.photos, favorites: place.favorites, quality: place.quality,
                      variety: place.variety)
        })
        // The choice the Linux tests check (`FilmBigTripTests.mainAndSidePlaces`): the photos next to this file are for it.
        XCTAssertEqual(choice.stops.map { places[$0].name }, Self.bigTripStops)
        XCTAssertEqual(choice.passing, [2, 4, 6, 8])
        XCTAssertEqual(choice.vias.map(\.count).reduce(0, +), 20)
        let high = try XCTUnwrap(choice.highPoint)
        XCTAssertEqual(places[choice.stops[high]].name, "Siena")
        let photos = Self.bigTripPhotos.map { Self.photo(named: $0) }
        XCTAssertEqual(photos.compactMap { $0 }.count, Self.bigTripStops.count, "The photos next to this file could not be read")
        let pienza = try XCTUnwrap(choice.stops.firstIndex { places[$0].name == "Pienza" })
        let first = try XCTUnwrap(photos[pienza]), second = try XCTUnwrap(Self.photo(named: "pienza"))
        // Made up: the trip's first day was 6 September 2025, so its day 21 the 26th.
        let captions = choice.stops.map { stop in
            FilmPlayer.Caption(place: places[stop].name, detail: "Tag \(places[stop].day) · \(places[stop].day + 5). September")
        }
        let days: [Int?] = choice.stops.map { places[$0].day }
        let facts = FilmFacts(days: BigTripSample.days, places: places.count, photos: BigTripSample.photos,
                              busiestDay: BigTripSample.busiestDay, kilometers: BigTripSample.kilometers)
        let stops = choice.stops.map { TripFlight.Stop(coordinate: places[$0].coordinate, height: places[$0].height) }
        var request = FilmRequest(title: BigTripSample.title, when: BigTripSample.when, facts: facts, stops: stops, home: nil,
                                  captions: captions, given: photos, days: days)
        request.bloom = .tightBeats
        request.pairs = [pienza: PhotoPair(first: Double(first.size.width / first.size.height), second: Double(second.size.width / second.size.height))]
        request.givenSeconds = [pienza: second]
        request.opening = .signature
        request.ending = .lightRun
        request.legLines = true
        request.highlight = high
        request.lineTones = true
        request.lineupPhotos = true
        request.ride = true
        request.passing = choice.passing
        request.combined = true
        request.busiestStop = choice.stops.firstIndex { places[$0].name == BigTripSample.busiestPlace }
        request.vias = choice.vias.map { $0.map { places[$0].coordinate } }
        FilmPlayer.proofSpeed = Self.slowly
        defer { FilmPlayer.proofSpeed = 1 }
        try await play(request, label: "grosse-reise", clock: true)
    }

    /// The big trip's stops (`FilmChoice.choose`), in the trip's order: six main places, and four side places passed with a
    /// postcard (Castellina in Chianti, Asciano, San Quirico d'Orcia, Monticchiello).
    static let bigTripStops = ["Florenz", "San Gimignano", "Castellina in Chianti", "Siena", "Asciano", "Montalcino", "San Quirico d'Orcia",
                               "Pienza", "Monticchiello", "Montepulciano"]
    /// Each stop's photo next to this file (`FOTOS.md`); Pienza's second photo is `pienza`.
    static let bigTripPhotos = ["florenz", "san-gimignano", "castellina", "siena", "asciano", "montalcino", "san-quirico",
                                "san-quirico-zypressen", "monticchiello", "montepulciano"]
}
