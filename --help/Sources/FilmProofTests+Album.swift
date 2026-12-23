#sourceLocation(file: "/home/user/albumist-ios/App/AlbumistTests/FilmProof/FilmProofTests+Album.swift", line: 1)
import Foundation
import UIKit
import Foundation
import AlbumistCore
import AlbumistMap
import Foundation

/// The album around the film (A185) with the sample photos: the trip and three others, as the drafts Fuchs accepted on 23.12.2026.
extension FilmProofTests {
    static let albumTrip = AlbumistID("Toskana")
    static let albumOthers = ["Lissabon": ["lissabon-tram", "lissabon-gasse", "lissabon-bica", "lissabon-balkon", "lissabon-abend"],
                              "Paris": ["paris"], "Kopenhagen": ["kopenhagen"]]
    static let albumPhotos = ["montalcino", "montalcino-strasse", "florenz-ponte-vecchio", "siena-dom", "montepulciano", "san-quirico", "san-gimignano",
                              "florenz"]
    /// Each stop's photo, in the trip's order.
    static let albumStops = ["montepulciano", "san-quirico", "montalcino", "siena-dom", "san-gimignano", "florenz"].map { AssetID($0) }

    /// The sample photos that move, by their videos (`FilmBoxFilms`).
    static var albumFilms: [AssetID: URL] = [:]

    static func album() -> TravelBookRequest {
        var photos: [AssetID: UIImage] = [:]
        for name in albumPhotos + albumOthers.values.flatMap(\.self) { photos[AssetID(name)] = photo(named: name) }
        func trip(_ title: String, _ year: Int, _ month: Int, _ names: [String]) -> TravelBookTrip {
            let start = Calendar.current.date(from: DateComponents(year: year, month: month, day: 3)) ?? .now
            let looks = names.enumerated().map { index, name in
                let size = photos[AssetID(name)]?.size ?? CGSize(width: 3, height: 2)
                return (AssetID(name), PhotoPair.Look(taken: start.addingTimeInterval(Double(index) * 9_000), keywords: [],
                                                      aspect: Double(size.width / size.height), beauty: 0.5, moves: albumFilms[AssetID(name)] != nil))
            }
            return TravelBookTrip(id: AlbumistID(title), title: title, start: start, end: start.addingTimeInterval(800_000),
                                  photos: names.map { AssetID($0) }, looks: Dictionary(uniqueKeysWithValues: looks))
        }
        return TravelBookRequest(trip: trip("Toskana", 2025, 9, albumPhotos),
                                 others: [trip("Lissabon", 2023, 5, albumOthers["Lissabon"] ?? []), trip("Paris", 2023, 10, albumOthers["Paris"] ?? []),
                                          trip("Kopenhagen", 2024, 6, albumOthers["Kopenhagen"] ?? [])],
                                 when: "September 2025 · 9 Tage", place: stops.first?.coordinate,
                                 given: .init(photos: photos, stops: albumStops, films: albumFilms))
    }
}
