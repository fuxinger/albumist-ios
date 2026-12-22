import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// The album of a town holds every photo of the routine visits there (Fuchs 14.12.2026, E30-50: „ihre Fotos kommen ins
/// Ortsalbum“; BEFUNDE Z330): the 30 cases written before the fix by somebody who does not build the app (E30-51,
/// `Fixtures/CityAlbum`), and cases of our own where the visits differ from each other.
@Suite("The town's album holds the whole visits")
struct CityAlbumCasesTests {
    // MARK: The cases

    struct Place: Decodable, Sendable {
        var id: Int
        var de: String
        var region: String?
        var country: String
        var code: String
        var lat: Double
        var lon: Double
        var tz: String
        var at: GeoCoordinate { GeoCoordinate(latitude: lat, longitude: lon) }
        var components: PlaceComponents { PlaceComponents(isoCountryCode: code, country: country, administrativeArea: region, locality: de) }
    }
    struct PlaceGroup: Decodable { var city: Place; var neighbors: [Place] }
    struct PlaceFile: Decodable { var destinations: [PlaceGroup] }
    /// `[place, local time with its offset, whether the town's name is known]`.
    struct Photo: Decodable, Sendable {
        var place: Int
        var time: Date
        var named: Bool
        init(place: Int, time: Date, named: Bool) { (self.place, self.time, self.named) = (place, time, named) }
        init(from decoder: any Decoder) throws {
            var values = try decoder.unkeyedContainer()
            place = try values.decode(Int.self)
            let text = try values.decode(String.self)
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.dateFormat = "yyyy-MM-dd'T'HH:mmxxx"
            guard let date = format.date(from: text) else {
                throw DecodingError.dataCorruptedError(in: values, debugDescription: "time \(text)")
            }
            time = date
            named = try values.decode(Bool.self)
        }
    }
    struct Visit: Decodable, Sendable { var center: Int?; var photos: [Photo] }
    struct Case: Decodable, Sendable {
        var id: Int
        var visits: [Visit]
        /// "city:<place>" or "trip:<visit>" → its photos, "<visit>.<photo>", both from 1.
        var expected: [String: [String]]
    }

    static func file(_ name: String) throws -> Data {
        let folder = try #require(Bundle.module.resourceURL).appendingPathComponent("Fixtures/CityAlbum", isDirectory: true)
        return try Data(contentsOf: folder.appendingPathComponent(name))
    }

    static func places() throws -> [Int: Place] {
        let groups = try JSONDecoder().decode(PlaceFile.self, from: file("orte-v1.json")).destinations
        return Dictionary(groups.flatMap { [$0.city] + $0.neighbors }.map { ($0.id, $0) }) { first, _ in first }
    }

    // MARK: From a case to suggestions

    struct Outcome {
        var suggestions: Suggestions
        /// Per photo of the case ("2.5") its id.
        var ids: [String: AssetID]
        var trips: [Trip]
        /// Per photo the place of the case it was taken at.
        var places: [AssetID: Int]
        func names(_ photos: Set<AssetID>) -> [String] { ids.filter { photos.contains($0.value) }.keys.sorted() }
    }

    /// The case's photos and everyday life at a home far from all of them, through trip detection and suggestions.
    static func outcome(_ visits: [Visit], places: [Int: Place], configure: (inout OrganizationSettings) -> Void = { _ in }) throws -> Outcome {
        let photos = visits.flatMap(\.photos)
        let used = Set(photos.map(\.place)).compactMap { places[$0] }
        let home = try #require([Fixture.Places.munichHome, Fixture.Places.sydney].first { home in
            used.allSatisfy { GeoMath.distance(home, $0.at) > 330_000 }
        })
        let homePlace = PlaceComponents(isoCountryCode: "XH", country: "Zuhause", administrativeArea: "Zuhause", locality: "Zuhause")
        var facts: [AssetFacts] = []
        // Two photos a day at home, from two months before the first visit to two months after the last, none on a day
        // of a visit or the day beside it.
        let days = photos.map { ($0.time.timeIntervalSince1970 / 86_400).rounded(.down) }
        let away = Set(visits.flatMap { visit -> [Double] in
            let own = visit.photos.map { ($0.time.timeIntervalSince1970 / 86_400).rounded(.down) }
            return Array(stride(from: (own.min() ?? 0) - 1, through: (own.max() ?? 0) + 1, by: 1))
        })
        for day in stride(from: (days.min() ?? 0) - 60, through: (days.max() ?? 0) + 60, by: 1) where !away.contains(day) {
            for hour in [8.0, 18.0] {
                let id = AssetID("home-\(Int(day))-\(Int(hour))")
                let asset = AssetSnapshot(id: id, creationDate: Date(timeIntervalSince1970: (day * 24 + hour) * 3_600), location: home)
                facts.append(AssetFacts(asset: asset, place: homePlace, placeSource: .gpsReverseGeocoded))
            }
        }
        var ids: [String: AssetID] = [:], takenAt: [AssetID: Int] = [:]
        for (j, visit) in visits.enumerated() {
            for (k, photo) in visit.photos.enumerated() {
                let place = try #require(places[photo.place])
                let name = "\(j + 1).\(k + 1)", id = AssetID("visit-\(name)")
                ids[name] = id
                takenAt[id] = photo.place
                let asset = AssetSnapshot(id: id, creationDate: photo.time, location: place.at)
                var fact = photo.named ? AssetFacts(asset: asset, place: place.components, placeSource: .gpsReverseGeocoded) : AssetFacts(asset: asset)
                fact.timeZone = TimeZone(identifier: place.tz)
                facts.append(fact)
            }
        }
        let trips = TripDetector(calendar: Fixture.calendar).detect(in: facts.map(\.asset))
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        configure(&settings)
        let engine = ProposalEngine(settings: settings, calendar: Fixture.calendar)
        return Outcome(suggestions: engine.suggestions(for: AnalysisSnapshot(facts: facts, trips: trips)), ids: ids, trips: trips, places: takenAt)
    }

    /// What is wrong with the open suggestions, by the expected assignment: every photo of the case where it belongs.
    /// The album of a town may also hold the photos taken there of a visit that has its own trip (E30-91, F-30; a town
    /// visited several times has an album): only more than that is wrong.
    static func problems(_ outcome: Outcome, expected: [String: [String]], places: [Int: Place]) -> [String] {
        var problems: [String] = []
        let ids = outcome.ids
        func assets(_ names: [String]) -> Set<AssetID> { Set(names.compactMap { ids[$0] }) }
        let all = Set(ids.values)
        let ofTrips = expected.filter { $0.key.hasPrefix("trip:") }.reduce(into: Set<AssetID>()) { $0.formUnion(assets($1.value)) }
        let open = outcome.suggestions.open.filter { !$0.assetIDs.isDisjoint(with: all) }
        var trips = open.filter { $0.kind == .trip }, albums = open.filter { $0.kind != .trip }
        for (key, names) in expected.sorted(by: { $0.key < $1.key }) {
            let wanted = assets(names)
            if key.hasPrefix("trip:") {
                if let i = trips.firstIndex(where: { $0.assetIDs == wanted }) { trips.remove(at: i) } else {
                    problems.append("no trip with exactly the photos of \(key)")
                }
            } else {
                let town = Int(key.dropFirst("city:".count)), title = town.flatMap { places[$0]?.de } ?? "?"
                let named = albums.filter { $0.title == title }
                albums.removeAll { $0.title == title }
                guard let album = named.first, named.count == 1 else {
                    problems.append("\(named.count) albums „\(title)“")
                    continue
                }
                let missing = wanted.subtracting(album.assetIDs)
                let more = album.assetIDs.subtracting(wanted).subtracting(ofTrips.filter { outcome.places[$0] == town })
                if !missing.isEmpty { problems.append("„\(title)“ misses \(outcome.names(missing))") }
                if !more.isEmpty { problems.append("„\(title)“ also holds \(outcome.names(more))") }
            }
        }
        problems += trips.map { "a trip „\($0.title)“ with \(outcome.names($0.assetIDs))" }
        problems += albums.filter { !$0.assetIDs.isSubset(of: ofTrips) }.map { "an album „\($0.title)“ with \(outcome.names($0.assetIDs))" }
        return problems
    }

    /// Which album stands for the visits: the town's own album takes their album over once the town has photos enough
    /// for one (`PlaceSettings.cityMinPhotos`); otherwise, and without towns as albums, it is the album of the visits.
    enum Albums: String, CaseIterable, Sendable {
        case asTheAppStarts, everyTownHasItsAlbum, noTownHasItsAlbum
        func configure(_ settings: inout OrganizationSettings) {
            switch self {
            case .asTheAppStarts: break
            case .everyTownHasItsAlbum: settings.places.cityMinPhotos = 10
            case .noTownHasItsAlbum: settings.places.includesCities = false
            }
        }
    }

    @Test(arguments: Albums.allCases)
    func theCasesWrittenBeforeTheFix(albums: Albums) throws {
        let places = try Self.places()
        let cases = try JSONDecoder().decode([Case].self, from: Self.file("stadtalbum-v1.json"))
        #expect(cases.count == 30 && cases.reduce(0) { $0 + $1.visits.reduce(0) { $0 + $1.photos.count } } == 679)
        for one in cases {
            let outcome = try Self.outcome(one.visits, places: places, configure: albums.configure)
            #expect(outcome.trips.count == one.visits.count, "case \(one.id): \(outcome.trips.count) trips found")
            let problems = Self.problems(outcome, expected: one.expected, places: places)
            #expect(problems.isEmpty, "case \(one.id): \(problems.joined(separator: "; "))")
        }
    }

    // MARK: The next town with an album of its own

    /// Three visits to London with 6 photos there and 4 in the next town each, which has photos enough for an album too:
    /// London's holds the whole visits (E30-50), the other town's its own photos, as beside the album of a trip.
    @Test(arguments: ["Islington", "Barking"])
    func theNextTownKeepsItsAlbum(name: String) throws {
        let places = try Self.places()
        let london = try #require(places.values.first { $0.de == "London" }).id, next = try #require(places.values.first { $0.de == name }).id
        let visits = ["2024-01-06", "2024-03-09", "2024-05-11"].map { day in
            Visit(center: london, photos: (0..<10).map { k in
                let time = Fixture.date(day).addingTimeInterval(Double(k / 5) * 86_400 + Double(9 + k % 5 * 2) * 3_600)
                return Photo(place: [3, 4, 8, 9].contains(k) ? next : london, time: time, named: true)
            })
        }
        let outcome = try Self.outcome(visits, places: places, configure: Albums.everyTownHasItsAlbum.configure)
        let albums = Dictionary(outcome.suggestions.open.map { ($0.title, $0.assetIDs) }) { $0.union($1) }
        #expect(outcome.suggestions.open.count == 2 && albums["London"] == Set(outcome.ids.values), "\(albums.mapValues(\.count))")
        #expect(albums[name] == Set(outcome.places.filter { $0.value == next }.keys))
    }

    // MARK: Visits that differ from each other

    /// Three weekends in Kairo, 10 photos each, `nearby` of the second weekend's in Schubra al-Chaima, 6.9 km away and so
    /// another place (E30-50: 5 km). With up to half there the weekend is one to Kairo, and all of it is in Kairo's album.
    /// With more it was spent in the other town: two weekends in Kairo are no habit, and each of the three is a trip.
    /// However it falls, each weekend is whole in one suggestion.
    @Test(arguments: 0...10)
    func oneVisitMostlyInTheNextTown(nearby: Int) throws {
        let places = try Self.places()
        let cairo = 360_630, shubra = try #require(places.values.first { $0.de.hasPrefix("Shubr") }).id
        let visits = ["2024-01-06", "2024-03-09", "2024-05-11"].enumerated().map { index, day in
            Visit(center: cairo, photos: (0..<10).map { k in
                // Five photos on each of the two days, the ones nearby spread over both.
                let time = Fixture.date(day).addingTimeInterval(Double(k / 5) * 86_400 + Double(8 + k % 5 * 2) * 3_600)
                let isNearby = index == 1 && (k % 5) * 2 + k / 5 < nearby
                return Photo(place: isNearby ? shubra : cairo, time: time, named: true)
            })
        }
        let outcome = try Self.outcome(visits, places: places)
        let weekends = (1...3).map { j in Set((1...10).compactMap { outcome.ids["\(j).\($0)"] }) }
        for (j, weekend) in weekends.enumerated() {
            #expect(outcome.suggestions.open.contains { $0.assetIDs.isSuperset(of: weekend) }, "\(nearby) nearby: weekend \(j + 1) is in no one album")
        }
        let trips = outcome.suggestions.open.filter { $0.kind == .trip }
        #expect(trips.count == (nearby <= 5 ? 0 : 3), "\(nearby) nearby: \(trips.map(\.title))")
    }
}
