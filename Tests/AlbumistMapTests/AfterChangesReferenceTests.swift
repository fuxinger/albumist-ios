import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// One of the cases, in the words of the file.
struct AfterChangesCase: Decodable, Sendable, CustomTestStringConvertible {
    struct Photo: Decodable, Sendable {
        var id: String, reise: String, ort: String?, land: String?, umstieg: Bool, tag: String
    }
    struct TripState: Decodable, Sendable { var fotos: Int, ids: [String], tage: Int, orte: [String], laender: [String] }
    struct Page: Decodable, Sendable { var fotos: Int, von: String, bis: String, tageMitFoto: Int, tageMitLuecke: Int }
    struct State: Decodable, Sendable { var reisen: [String: TripState], reisepass: [String: Page] }
    var id: String, fall: String, heimatland: String, fotos: [Photo], aktionen: [[String]], soll: [State]
    var testDescription: String { "\(id) \(fall)" }
}

/// What counts after photos were taken out of a trip or put back, and after "Reise aufteilen" and "Zusammenlegen" (Z598, Z599, E30-168): the 24
/// made-up cases with 33 states of `kampagnen/linux/zaehlung` in the research repository, made from Fuchs' rules alone, without the app's code
/// (E30-51). `Fixtures/Research/zaehlung-v1.json` holds them as they stand there, one case a line.
@Suite("What counts after a change, against the research's values")
struct AfterChangesReferenceTests {
    typealias Case = AfterChangesCase

    static let cases: [Case] = {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/Research/zaehlung-v1.json")
        return (try? JSONDecoder().decode([Case].self, from: Data(contentsOf: file))) ?? []
    }()

    @Test func allCasesAreHere() {
        #expect(Self.cases.count == 24 && Self.cases.reduce(0) { $0 + $1.soll.count } == 33)
    }

    @Test(arguments: cases) func everyStateCountsAsTheRulesSay(_ item: Case) throws {
        var owner = Dictionary(uniqueKeysWithValues: item.fotos.map { ($0.id, $0.reise) })
        var out: Set<String> = []
        for (step, action) in item.aktionen.enumerated() {
            Self.apply(action, &owner, &out)
            let count = TravelCount.make(try Self.input(item, owner: owner, out: out)), book = Passport(count: count)
            var found: [String: String] = [:], wanted: [String: String] = [:]
            for trip in count.trips {
                found[trip.id.rawValue] = "\(trip.days) Tage, \(trip.countries.keys.sorted()), \(Set(trip.towns.keys.map(\.name)).sorted())"
            }
            for (id, trip) in item.soll[step].reisen where trip.fotos > 0 {
                wanted[id] = "\(trip.tage) Tage, \(trip.laender), \((trip.orte + Self.townsLikeCountries(trip, of: id, item, owner)).sorted())"
            }
            for country in book.countries { found[country.code] = "\(country.days) Tage" }
            for (code, page) in item.soll[step].reisepass { wanted[code] = "\(page.tageMitLuecke) Tage" }
            for key in Set(found.keys).union(wanted.keys).sorted() {
                #expect(found[key] == wanted[key], "\(item.id) step \(step + 1) \(action): \(key)")
            }
        }
    }

    private static func apply(_ action: [String], _ owner: inout [String: String], _ out: inout Set<String>) {
        let args = Array(action.dropFirst())
        switch action[0] {
        case "entfernen": out.formUnion(args)
        case "zurueck": out.subtract(args)
        case "teilen": for (id, trip) in owner where trip == args[0] && id >= args[2] { owner[id] = args[1] }
        case "vereinen": for (id, trip) in owner where trip == args[1] { owner[id] = args[0] }
        default: Issue.record("\(action)")
        }
    }

    /// The research leaves open whether a town once visited stays with one or two of its photos left. In Albumist it does, as its country does
    /// (E30-168): the towns with three photos in the trip, those taken out among them.
    private static func townsLikeCountries(_ trip: Case.TripState, of id: String, _ item: Case, _ owner: [String: String]) -> [String] {
        let all = Dictionary(grouping: item.fotos.filter { owner[$0.id] == id && !$0.umstieg && $0.land != nil }) { $0.ort ?? "" }
        return all.filter { town, photos in
            photos.count >= 3 && !trip.orte.contains(town) && photos.contains { trip.ids.contains($0.id) }
        }.map(\.key)
    }

    private static func input(_ item: Case, owner: [String: String], out: Set<String>) throws -> TravelCountInput {
        let spots = ["Paris": (48.857, 2.352), "Lyon": (45.764, 4.836), "Rom": (41.903, 12.496), "Venedig": (45.441, 12.316), "Zürich": (47.458, 8.555),
                     "Berlin": (52.520, 13.405), "Honolulu": (21.307, -157.858), "Tokio": (35.676, 139.650)]
        let zones = ["Honolulu": "Pacific/Honolulu", "Tokio": "Asia/Tokyo"]
        var clock: [String: Int] = [:]
        let facts = try item.fotos.map { photo in
            // One photo every ten minutes from ten in the morning, there.
            let zone = try #require(TimeZone(identifier: zones[photo.ort ?? ""] ?? "Europe/Paris"))
            let day = photo.tag.split(separator: "-").compactMap { Int($0) }, number = clock[photo.tag, default: 0]
            clock[photo.tag] = number + 1
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let date = try #require(calendar.date(from: DateComponents(year: day[0], month: day[1], day: day[2], hour: 10, minute: number * 10)))
            let spot = photo.ort.flatMap { spots[$0] }.map { GeoCoordinate(latitude: $0.0, longitude: $0.1) }
            let place = photo.land.map { PlaceComponents(isoCountryCode: $0, country: $0, locality: photo.ort, timeZoneIdentifier: zone.identifier) }
            let asset = AssetSnapshot(id: AssetID(photo.id), kind: .image, creationDate: date, location: place == nil ? nil : spot,
                                      pixelWidth: 4032, pixelHeight: 3024)
            var fact = AssetFacts(asset: asset, place: place, placeSource: place == nil ? nil : .gpsReverseGeocoded,
                                  tripID: owner[photo.id].map { AlbumistID($0) }, atHome: false, contentKnown: true)
            if place == nil { fact.timeZone = zone }
            return fact
        }
        let names = Set(owner.values).sorted()
        let trips = names.map { name in MapFixture.trip(AlbumistID(name), facts.filter { owner[$0.id.rawValue] == name }) }
        let takenOut = Dictionary(uniqueKeysWithValues: names.map { name in
            (AlbumistID(name), Set(out.filter { owner[$0] == name }.map { AssetID($0) }))
        })
        var rules = TravelCount.Rules()
        rules.airports = item.fotos.contains(where: \.umstieg) ? [GeoCoordinate(latitude: 47.458, longitude: 8.555)] : []
        let home = HomePlace(id: AlbumistID("home"), center: GeoCoordinate(latitude: 48.137, longitude: 11.575),
                             components: PlaceComponents(isoCountryCode: item.heimatland, country: "Deutschland", locality: "München"))
        return TravelCountInput(facts: facts, trips: trips, countedTrips: Set(names.map { AlbumistID($0) }),
                                homeSettings: HomeSettings(mode: .confirmed, confirmed: home), countedTransfers: [], takenOut: takenOut, altitudes: [:],
                                deviceTimeZone: TimeZone(identifier: "Europe/Berlin") ?? .gmt, now: TravelReferenceBridgeTests.now, rules: rules)
    }
}
