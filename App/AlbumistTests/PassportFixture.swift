import Foundation
import UIKit
import AlbumistCore
import AlbumistMap
import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport
@testable import Albumist

/// A made-up travel life for the passport's screens: nine countries on ten trips from Munich, one with a change of planes in Doha,
/// and a week at home. Public towns only, no one's photos (the repository is public).
@MainActor
enum PassportFixture {
    struct Stay: Sendable {
        var trip: String
        var day: String
        var days: Int
        var code: String
        var town: String
        var latitude: Double
        var longitude: Double
        var photosADay = 6
        var hour = 10
    }

    nonisolated static let stays = [
        Stay(trip: "wien", day: "2011-05-20", days: 3, code: "AT", town: "Wien", latitude: 48.2082, longitude: 16.3738),
        Stay(trip: "rom", day: "2013-10-04", days: 4, code: "IT", town: "Rom", latitude: 41.8986, longitude: 12.4769),
        Stay(trip: "paris", day: "2015-04-10", days: 3, code: "FR", town: "Paris", latitude: 48.8566, longitude: 2.3522),
        Stay(trip: "newyork", day: "2017-09-12", days: 6, code: "US", town: "New York", latitude: 40.7306, longitude: -73.9866, hour: 16),
        Stay(trip: "newyork", day: "2017-09-18", days: 3, code: "US", town: "Boston", latitude: 42.3555, longitude: -71.0605, hour: 16),
        Stay(trip: "kopenhagen", day: "2018-07-06", days: 3, code: "DK", town: "Kopenhagen", latitude: 55.6761, longitude: 12.5683),
        Stay(trip: "florenz", day: "2019-05-17", days: 5, code: "IT", town: "Florenz", latitude: 43.7696, longitude: 11.2558),
        Stay(trip: "florenz", day: "2019-05-22", days: 2, code: "IT", town: "Siena", latitude: 43.3188, longitude: 11.3308),
        Stay(trip: "kyoto", day: "2023-11-05", days: 5, code: "JP", town: "Tokio", latitude: 35.6812, longitude: 139.7671, hour: 3),
        Stay(trip: "kyoto", day: "2023-11-10", days: 5, code: "JP", town: "Kyoto", latitude: 35.0116, longitude: 135.7681, hour: 3),
        Stay(trip: "lissabon", day: "2024-03-08", days: 4, code: "PT", town: "Lissabon", latitude: 38.7139, longitude: -9.1394),
        Stay(trip: "lissabon", day: "2024-03-12", days: 2, code: "PT", town: "Porto", latitude: 41.1496, longitude: -8.6109),
        Stay(trip: "bangkok", day: "2024-11-15", days: 1, code: "QA", town: "Doha", latitude: 25.2731, longitude: 51.6081, photosADay: 3, hour: 18),
        Stay(trip: "bangkok", day: "2024-11-17", days: 8, code: "TH", town: "Bangkok", latitude: 13.7563, longitude: 100.5018, hour: 5),
        Stay(trip: "bodensee", day: "2025-08-02", days: 5, code: "DE", town: "Lindau", latitude: 47.5459, longitude: 9.6829),
        Stay(trip: "island", day: "2026-06-12", days: 4, code: "IS", town: "Reykjavík", latitude: 64.1466, longitude: -21.9426),
        Stay(trip: "island", day: "2026-06-16", days: 4, code: "IS", town: "Vík", latitude: 63.4186, longitude: -19.0060),
    ]

    /// Trips that stand on the start page of `ScreenFixture` too, by their place there: their cards get the small stamp.
    private static let cards = ["rom": 0, "lissabon": 1, "kopenhagen": 2]

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static func date(_ day: String, hour: Int) -> Date {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: hour))!
    }

    /// A trip as the store keeps it: `Trip` has no initialiser outside its package, the detection makes them.
    private struct StoredTrip: Encodable {
        var id: AlbumistID
        var start: Date
        var end: Date
        var geotaggedAssetIDs: [AssetID]
        var inferredAssetIDs: [AssetID] = []
        var centroid: GeoCoordinate
        var maxDistanceFromHomeMeters = 0.0
        var distinctStops = 1
        var kind = TripKind.vacation
    }

    private static func stored(_ trip: StoredTrip) -> Trip {
        do {
            return try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(trip))
        } catch {
            fatalError("A made-up trip does not decode: \(error)")
        }
    }

    private struct Key: Hashable {
        var names: Set<String>?
        var countedTransfers: Set<String>
    }
    private struct Made {
        var count: TravelCount
        var facts: [AssetFacts]
        var trips: [Trip]
        var home: DetectedHome
    }
    private static var made: [Key: Made] = [:]

    /// The count of these trips, or of those named; made once for a run (it reads every photo of ten trips).
    static func count(only names: Set<String>? = nil, countedTransfers: Set<String> = []) -> TravelCount {
        make(only: names, countedTransfers: countedTransfers).count
    }

    /// What the globe shows of the same trips (E30-111): the places are the map's, made as the app makes them.
    static func earth(only names: Set<String>? = nil) -> EarthContent {
        let made = make(only: names, countedTransfers: [])
        let input = MapInput(facts: made.facts, trips: made.trips, detectedHome: made.home, now: date("2026-12-20", hour: 12), count: made.count)
        return EarthContent(count: made.count, summary: MapSummary.make(input).summary)
    }

    private static func make(only names: Set<String>?, countedTransfers: Set<String>) -> Made {
        let key = Key(names: names, countedTransfers: countedTransfers)
        if let made = made[key] { return made }
        let shown = stays.filter { names?.contains($0.trip) ?? true }
        var facts: [AssetFacts] = [], trips: [Trip] = []
        for name in Set(shown.map(\.trip)).sorted() {
            let photos = pictures(of: name), dates = photos.compactMap(\.asset.creationDate)
            trips.append(stored(StoredTrip(id: id(name), start: dates.min()!, end: dates.max()!, geotaggedAssetIDs: photos.map(\.id),
                                           centroid: photos[0].asset.location!)))
            facts += photos
        }
        let munich = GeoCoordinate(latitude: 48.1371, longitude: 11.5754)
        // Everyday photos at home, one a month: they say which country home is in.
        for month in 0..<190 {
            let taken = date("2011-01-03", hour: 12).addingTimeInterval(Double(month) * 2_635_200)
            let asset = AssetSnapshot(id: AssetID("passport-home-\(month)"), creationDate: taken, location: munich)
            facts.append(AssetFacts(asset: asset, place: PlaceComponents(isoCountryCode: "DE", locality: "München"),
                                    placeSource: .gpsReverseGeocoded, atHome: true))
        }
        let home = DetectedHome(center: munich, since: nil, photoDays: 190)
        let count = TravelCount.make(TravelCountInput(facts: facts, trips: trips, detectedHome: home, countedTransfers: countedTransfers,
                                                      deviceTimeZone: calendar.timeZone, now: date("2026-12-20", hour: 12)))
        let all = Made(count: count, facts: facts, trips: trips, home: home)
        made[key] = all
        return all
    }

    private static func id(_ name: String) -> AlbumistID { AlbumistID(cards[name].map { "screen-fixture-trip-\($0)" } ?? "passport-\(name)") }

    /// The photos of a trip, `photosADay` a quarter of an hour apart on each day of a stay.
    private static func pictures(of name: String) -> [AssetFacts] {
        stays.enumerated().filter { $0.element.trip == name }.flatMap { part, stay in
            (0..<stay.days * stay.photosADay).map { photo in
                let later = Double(photo / stay.photosADay) * 86_400 + Double(photo % stay.photosADay) * 900
                let taken = date(stay.day, hour: stay.hour).addingTimeInterval(later)
                let place = GeoCoordinate(latitude: stay.latitude + Double(photo) * 0.0002, longitude: stay.longitude)
                let asset = AssetSnapshot(id: AssetID("passport-\(name)-\(part)-\(photo)"), creationDate: taken, location: place,
                                          pixelWidth: 4_032, pixelHeight: 3_024)
                return AssetFacts(asset: asset, place: PlaceComponents(isoCountryCode: stay.code, locality: stay.town),
                                  placeSource: .gpsReverseGeocoded, tripID: id(name), contentKnown: true)
            }
        }
    }

    /// The app with these trips counted, Italy's photos in its library (the country's page and a place of it show them), and a drawn
    /// landscape as the photo of the two countries whose pages are drawn.
    static func model(_ count: TravelCount) -> AppModel {
        let model = ScreenFixture.model()
        model.setFactsForTesting(model.facts + pictures(of: "rom") + pictures(of: "florenz"))
        model.setTravelCountForTesting(count)
        for country in Passport(count: count).countries where ["IT", "IS"].contains(country.code) {
            guard let cover = country.cover, PassportPictures.kept(cover, dark: true) == nil else { continue }
            PassportPictures.keepForTesting(AtlasRenderingTests.sampleCover(), for: cover)
        }
        return model
    }

    /// The same with the trips' places, so the app makes its map of them as it does after an analysis: the globe and its cards, the films.
    /// On a database of its own in `folder`.
    static func modelWithMap(in folder: URL) throws -> AppModel {
        let made = make(only: nil, countedTransfers: []), app = model(made.count), known = Set(app.facts.map(\.id))
        app.setFactsForTesting(app.facts + made.facts.filter { !known.contains($0.id) })
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = try AlbumistStore(url: folder.appendingPathComponent("albumist.sqlite"))
        app.attachForTesting(store: store, pipeline: AnalysisPipeline(
            store: store, reader: InMemoryLibraryReader(assets: []), analyzer: FakeContentAnalyzer(), geocoder: nil, map: nil,
            conditions: FakeConditions(), settings: app.settings))
        app.setTripsForTesting(made.trips)
        return app
    }

    /// Only these trips, each suggested with exactly its own photos and named as Albumist names it, on a database of its own in `folder`:
    /// what a trip is called and counted can be compared from view to view (`TripFiguresAppTests`).
    static func modelOfTrips(in folder: URL) throws -> AppModel {
        let app = try modelWithMap(in: folder), made = make(only: nil, countedTransfers: [])
        app.setFactsForTesting(made.facts)
        app.snapshot = ProposalSnapshot(generatedAt: .now, scope: .all, proposals: made.trips.map { trip in
            AlbumProposal(id: trip.id, kind: .trip, title: "\(trip.id.rawValue.capitalized), Mai \(calendar.component(.year, from: trip.start))",
                          folderPath: ["Reisen"], assetIDs: Set(trip.geotaggedAssetIDs), reliability: .certain)
        }, matches: [:])
        return app
    }
}
