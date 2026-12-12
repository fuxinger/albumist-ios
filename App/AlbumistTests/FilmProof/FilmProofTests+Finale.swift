import SwiftUI
import UIKit
import Vision
import XCTest
import AlbumistCore
import AlbumistMap
@testable import Albumist

/// Fable's idea 9 and the magazine's photo row at the end, with 4, 8 and 14 places (`FilmProofTests`): only in the Mac
/// proof (`FilmProofGate`).
extension FilmProofTests {
    /// Fable's test for idea 9 („Aufnahmen mit 4, 8 und 14 Stationen: Kein Foto verdeckt ein anderes zu mehr als einem
    /// Drittel“; risk „Größe nach Anzahl, alles in höchstens 2 s“): trips through Tuscany and Umbria with 4, 8 and 14
    /// public places, no mountains. Only the end counts: places without a photo of their own show one of the ten next
    /// to this file again.
    func testFinaleFourStops() async throws {
        try FilmProofGate.require()
        try await playFinaleProbe(["Florenz", "San Gimignano", "Siena", "Montepulciano"])
    }

    func testFinaleEightStops() async throws {
        try FilmProofGate.require()
        try await playFinaleProbe(Array(Self.roundTrip.prefix(8)))
    }

    func testFinaleFourteenStops() async throws {
        try FilmProofGate.require()
        try await playFinaleProbe(Self.roundTrip)
    }

    /// The magazine's photo row at its end (`lineupPhotos`) with 4, 8 and 14 places on its drawn map, held to the same
    /// test as idea 9: no photo hides another, all in at most 2 s; from 8 places on the row has two rows.
    func testLineupFourStops() async throws {
        try FilmProofGate.require()
        try await playFinaleProbe(["Florenz", "San Gimignano", "Siena", "Montepulciano"], lineup: true)
    }

    func testLineupEightStops() async throws {
        try FilmProofGate.require()
        try await playFinaleProbe(Array(Self.roundTrip.prefix(8)), lineup: true)
    }

    func testLineupFourteenStops() async throws {
        try FilmProofGate.require()
        try await playFinaleProbe(Self.roundTrip, lineup: true)
    }

    /// The app makes one station of places closer than its station radius (`TripFilm.stationRadius`, 25 km on a trip this
    /// wide): the 14 lie 25 to 48 km apart (483 km in all), the first 8 26 to 47 km (260 km), the 4 29 to 44 km (110 km).
    static let roundTrip = ["Florenz", "Pistoia", "Lucca", "Livorno", "Volterra", "Siena", "Montepulciano", "Cortona", "Perugia",
                            "Todi", "Orvieto", "Viterbo", "Pitigliano", "Grosseto"]
    /// Each probe place and the photo it shows.
    static let probePlaces: [String: (stop: TripFlight.Stop, photo: String)] = [
        "Florenz": (stop(43.7687, 11.2531, 50), "florenz"),
        "Pistoia": (stop(43.9335, 10.9170, 67), "florenz-ponte-vecchio"),
        "Lucca": (stop(43.8429, 10.5027, 19), "san-quirico-zypressen"),
        "Livorno": (stop(43.5485, 10.3106, 3), "siena-dom"),
        "Volterra": (stop(43.4020, 10.8607, 531), "montalcino-strasse"),
        "Siena": (stop(43.3183, 11.3314, 322), "siena"),
        "Montepulciano": (stop(43.0925, 11.7808, 605), "montepulciano"),
        "Cortona": (stop(43.2757, 11.9881, 494), "san-gimignano"),
        "Perugia": (stop(43.1107, 12.3908, 493), "montalcino"),
        "Todi": (stop(42.7810, 12.4067, 410), "san-quirico"),
        "Orvieto": (stop(42.7185, 12.1107, 325), "siena-dom"),
        "Viterbo": (stop(42.4207, 12.1077, 326), "florenz-ponte-vecchio"),
        "Pitigliano": (stop(42.6355, 11.6705, 313), "montalcino-strasse"),
        "Grosseto": (stop(42.7635, 11.1124, 10), "san-quirico-zypressen"),
        "San Gimignano": (stop(43.4677, 11.0432, 324), "san-gimignano"),
    ]

    private func playFinaleProbe(_ names: [String], lineup: Bool = false) async throws {
        let places = try names.map { name in try XCTUnwrap(Self.probePlaces[name], name) }
        let photos = places.map { Self.photo(named: $0.photo) }
        XCTAssertEqual(photos.compactMap { $0 }.count, places.count, "The photos next to this file could not be read")
        let captions = names.indices.map { FilmPlayer.Caption(place: names[$0], detail: "Tag \($0 + 1) · \($0 + 6). Oktober") }
        var request = FilmRequest(title: names.count > 8 ? "Mittelitalien" : "Toskana", when: "Oktober 2025",
                                  facts: FilmFacts(days: places.count + 1, places: places.count, photos: 35 * places.count, busiestDay: 64),
                                  stops: places.map(\.stop), home: nil, captions: captions, given: photos)
        request.opening = .signature
        request.ending = .lightRun
        request.lineupPhotos = lineup
        FilmMap.drawnForProof = lineup
        FilmPlayer.proofSpeed = Self.slowly
        defer {
            FilmPlayer.proofSpeed = 1
            FilmMap.drawnForProof = false
        }
        try await play(request, label: "\(lineup ? "reihe" : "probe")-\(places.count)-orte", clock: true)
    }
}
