import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// One of the cases, in the words of the file.
struct CopiesCase: Decodable, Sendable, CustomTestStringConvertible {
    struct Photo: Decodable, Sendable {
        var id: String, reise: String, ort: String, land: String, zeit: String, breite: Double, laenge: Double, px: [Int], art: String
        var herausgenommen: Bool
    }
    struct Country: Decodable, Sendable { var ersterTag: String, fotos: Int, reisen: [String] }
    struct Wanted: Decodable, Sendable { var laender: [String: Country], staedte: [String: [String: Int]], gefragt: [String: Int] }
    var id: String, fall: String, heimatland: String, ja: [String], nein: [String], fotos: [Photo], soll: Wanted
    var testDescription: String { "\(id) \(fall)" }
}

/// Which countries and towns count, and which are asked about, when the same picture was loaded more than once (Z778) and when a yes to
/// „Warst du hier?“ meets a trip there (Z790): the 30 made-up cases of `kampagnen/linux/kopien` in the research repository, made from Fuchs'
/// rules alone before the code was changed (E30-51). `Fixtures/Research/kopien-v1.json` holds them as they stand there, one case a line.
@Suite("Copies of a photo and a yes in the count, against the research's values")
struct CopiesReferenceTests {
    static let cases: [CopiesCase] = {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/Research/kopien-v1.json")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return (try? decoder.decode([CopiesCase].self, from: Data(contentsOf: file))) ?? []
    }()

    @Test func allCasesAreHere() { #expect(Self.cases.count == 30) }

    @Test(arguments: cases) func countsAsTheRulesSay(_ item: CopiesCase) throws {
        let count = TravelCount.make(try Self.input(item)), passport = Passport(count: count)
        #expect(Set(count.countryCodes) == Set(item.soll.laender.keys), "\(item.id): countries")
        for (code, wanted) in item.soll.laender {
            guard let country = count.countries.first(where: { $0.code == code }), let page = passport.country(code) else { continue }
            #expect(page.firstDay.description == wanted.ersterTag && country.photoCount == wanted.fotos, "\(item.id) \(code)")
            #expect(country.tripIDs.map(\.rawValue).sorted() == wanted.reisen, "\(item.id) \(code): trips")
        }
        for trip in count.trips {
            let towns = Dictionary(uniqueKeysWithValues: trip.towns.map { ($0.key.name, $0.value) })
            #expect(towns == item.soll.staedte[trip.id.rawValue] ?? [:], "\(item.id): towns of \(trip.id.rawValue)")
        }
        #expect(Dictionary(uniqueKeysWithValues: passport.asked.map { ($0.code, $0.first.photos) }) == item.soll.gefragt, "\(item.id): asked")
    }

    private static func input(_ item: CopiesCase) throws -> TravelCountInput {
        let facts = try item.fotos.map { photo in
            let date = try Date(photo.zeit, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
            let offset = photo.zeit.suffix(6), parts = offset.dropFirst().split(separator: ":").compactMap { Int($0) }
            let zone = try #require(TimeZone(secondsFromGMT: (offset.hasPrefix("-") ? -1 : 1) * (parts[0] * 3_600 + parts[1] * 60)))
            let asset = AssetSnapshot(id: AssetID(photo.id), kind: photo.art == "video" ? .video : .image, creationDate: date,
                                      location: GeoCoordinate(latitude: photo.breite, longitude: photo.laenge),
                                      pixelWidth: photo.px[0], pixelHeight: photo.px[1])
            var fact = AssetFacts(asset: asset, place: PlaceComponents(isoCountryCode: photo.land, country: photo.land, locality: photo.ort),
                                  placeSource: .gpsReverseGeocoded, tripID: photo.reise.isEmpty ? nil : AlbumistID(photo.reise), contentKnown: true)
            fact.timeZone = zone
            return fact
        }
        let names = Set(item.fotos.map(\.reise)).subtracting([""]).sorted()
        let trips = names.map { name in MapFixture.trip(AlbumistID(name), facts.filter { $0.tripID?.rawValue == name }) }
        let takenOut = Dictionary(uniqueKeysWithValues: names.map { name in
            (AlbumistID(name), Set(item.fotos.filter { $0.reise == name && $0.herausgenommen }.map { AssetID($0.id) }))
        })
        let home = HomePlace(id: AlbumistID("home"), center: GeoCoordinate(latitude: 48.137, longitude: 11.575),
                             components: PlaceComponents(isoCountryCode: item.heimatland, country: item.heimatland, locality: "München"))
        return TravelCountInput(facts: facts, trips: trips, countedTrips: Set(names.map { AlbumistID($0) }),
                                homeSettings: HomeSettings(mode: .confirmed, confirmed: home), countedTransfers: Set(item.ja), takenOut: takenOut,
                                deviceTimeZone: TimeZone(identifier: "Europe/Berlin") ?? .gmt, now: TravelReferenceBridgeTests.now,
                                declinedCountries: Set(item.nein))
    }
}
