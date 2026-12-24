import UIKit
import XCTest
import AlbumistCore
import AlbumistMap
@testable import Albumist

/// A weekend whose places lie near one another, between the album's covers (Z559; Fuchs 24.12.2026: „Kurze Reisen sehen auf der Übersicht
/// am Anfang komisch aus weil die Punkte fest aufeinander liegen“), played as `FilmProofTests` plays every probe: only in the Mac proof.
/// Test data, not a real trip: four public places in and above Florence within seven kilometres, the first two one kilometre apart.
extension FilmProofTests {
    static let shortTrip = AlbumistID("Florenz")
    static let shortStops = [
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.7680, longitude: 11.2531), height: 50),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.7629, longitude: 11.2650), height: 104),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.8065, longitude: 11.2940), height: 295),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.7853, longitude: 11.3240), height: 178),
    ]
    /// The two in the hills stand for places of the same country (`FOTOS.md`).
    static let shortPhotos = ["florenz-ponte-vecchio", "florenz", "castellina", "monticchiello"]

    func testKurzeReise() async throws {
        try FilmProofGate.require()
        let photos = Self.shortPhotos.map { Self.photo(named: $0) }
        XCTAssertEqual(photos.compactMap { $0 }.count, Self.shortStops.count, "The photos next to this file could not be read")
        let captions = zip(["Florenz", "Piazzale Michelangelo", "Fiesole", "Settignano"], [12, 12, 13, 14]).map { place, day in
            FilmPlayer.Caption(place: place, detail: "Tag \(day - 11) · \(day). September")
        }
        var request = FilmRequest(title: "Florenz", when: Self.when, facts: FilmFacts(days: 3, places: 4, photos: 96, busiestDay: 41, kilometers: 11),
                                  stops: Self.shortStops, home: nil, captions: captions, given: photos, days: [1, 1, 2, 3])
        request.bloom = .tightBeats
        request.opening = .signature
        request.ending = .lightRun
        request.legLines = true
        request.highlight = 0
        request.lineTones = true
        request.lineupPhotos = true
        request.ride = true
        request.combined = true
        request.busiestStop = 0
        request.beginning = .photoAndRide
        request.homes = []
        request.book = TravelBookSource(given: Self.album(of: "Florenz", photos: Self.shortPhotos, stops: Self.shortPhotos.map { AssetID($0) },
                                                          place: Self.shortStops[0].coordinate))
        TravelBookSeen.forget()
        request.tripID = Self.shortTrip
        try await loaded(larger: 1) { [request] in try await self.play(request, label: "kurze-reise", clock: true) }
    }
}
