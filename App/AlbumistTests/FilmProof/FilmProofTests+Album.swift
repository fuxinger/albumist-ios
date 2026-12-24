import Foundation
import UIKit
import XCTest
import AlbumistCore
import AlbumistMap
@testable import Albumist

/// The album around the film (A185) with the sample photos: the trip and three others, as the drafts Fuchs accepted on 23.12.2026.
extension FilmProofTests {
    static let albumTrip = AlbumistID("Toskana")
    static let albumOthers = ["Lissabon": ["lissabon-tram", "lissabon-gasse", "lissabon-bica", "lissabon-balkon", "lissabon-abend"],
                              "Paris": ["paris"], "Kopenhagen": ["kopenhagen"]]
    static let albumPhotos = ["montalcino", "montalcino-strasse", "florenz-ponte-vecchio", "siena-dom", "montepulciano", "san-quirico", "san-gimignano",
                              "florenz"]
    /// Each stop's photo, in the trip's order.
    static let albumStops = ["montepulciano", "san-quirico", "montalcino", "siena-dom", "san-gimignano", "florenz"].map { AssetID($0) }

    /// What the analysis sees in the sample photos, as far as the album asks for it: the sunset its end flies into, as in the draft.
    static let albumLabels: [String: Set<String>] = ["florenz": ["sunset_sunrise"]]

    /// The sample photos that move, by their videos (`FilmBoxFilms`).
    static var albumFilms: [AssetID: URL] = [:]

    /// What only someone who looks at the recording saw in run 51295351566: the country rose without its colours, and the film's last picture
    /// lay black in the album.
    static func check(_ line: String) {
        if line.hasPrefix("FILM_BOOK last") { XCTAssertEqual(line.contains("black=0"), true, line) }
        guard line.hasPrefix("FILM_REPORT map film album: long") else { return }
        XCTAssertEqual(line.contains("in paper"), false, line)
        XCTAssertEqual(line.contains("at the end shown"), true, line)
    }

    static func album(of title: String = "Toskana", photos names: [String] = albumPhotos, stops ids: [AssetID] = albumStops,
                      place: GeoCoordinate = stops[0].coordinate) -> TravelBookRequest {
        var photos: [AssetID: UIImage] = [:]
        for name in names + albumOthers.values.flatMap(\.self) { photos[AssetID(name)] = photo(named: name) }
        func trip(_ title: String, _ year: Int, _ month: Int, _ names: [String]) -> TravelBookTrip {
            let start = Calendar.current.date(from: DateComponents(year: year, month: month, day: 3)) ?? .now
            let looks = names.enumerated().map { index, name in
                let size = photos[AssetID(name)]?.size ?? CGSize(width: 3, height: 2)
                return (AssetID(name), PhotoPair.Look(taken: start.addingTimeInterval(Double(index) * 9_000), keywords: albumLabels[name] ?? [],
                                                      aspect: Double(size.width / size.height), beauty: 0.5, moves: albumFilms[AssetID(name)] != nil))
            }
            return TravelBookTrip(id: AlbumistID(title), title: title, start: start, end: start.addingTimeInterval(800_000),
                                  photos: names.map { AssetID($0) }, looks: Dictionary(uniqueKeysWithValues: looks))
        }
        return TravelBookRequest(trip: trip(title, 2025, 9, names),
                                 others: [trip("Lissabon", 2023, 5, albumOthers["Lissabon"] ?? []), trip("Paris", 2023, 10, albumOthers["Paris"] ?? []),
                                          trip("Kopenhagen", 2024, 6, albumOthers["Kopenhagen"] ?? [])],
                                 when: "September 2025 · 9 Tage", place: place,
                                 given: .init(photos: photos, stops: ids, films: albumFilms))
    }
}
