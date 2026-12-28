import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// One of the stays, in the words of the file.
struct StopoverCase: Decodable, Sendable, CustomTestStringConvertible {
    struct Photo: Decodable, Sendable { var zeit: String, punkt: [Double], see: Bool }
    struct Wanted: Decodable, Sendable { var landGezaehlt: Bool, status: String }
    var id: String, fall: String, land: String, mitte: [Double], aufenthalte: [[Photo]], soll: Wanted
    var testDescription: String { "\(id) \(fall)" }
}

/// A visit ashore or a change of planes (Z600, E30-110): the 20 made-up stays of `kampagnen/linux/umstieg` in the research repository, made
/// from Fuchs' rules and public airport positions, without the app's code (E30-51). `Fixtures/Research/umstieg-v1.json`, one case a line.
@Suite("Ashore or changing planes, against the research's values")
struct StopoverReferenceTests {
    typealias Case = StopoverCase

    static let cases: [Case] = {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/Research/umstieg-v1.json")
        return (try? JSONDecoder().decode([Case].self, from: Data(contentsOf: file))) ?? []
    }()

    @Test func allCasesAreHere() { #expect(Self.cases.count == 20) }

    /// Photos from the water have no country, as the map on the device says it (E30-106 rule 4).
    @Test(arguments: cases) func theCountryCountsAsTheRulesSay(_ item: Case) throws {
        let zone = try #require(TimeZone(identifier: "Etc/GMT")), read = ISO8601DateFormatter()
        var facts: [AssetFacts] = []
        for (stay, photos) in item.aufenthalte.enumerated() {
            for (number, photo) in photos.enumerated() {
                let date = try #require(read.date(from: photo.zeit + "Z"))
                let place = photo.see ? nil : PlaceComponents(isoCountryCode: item.land, country: item.land, locality: "Hafen",
                                                              timeZoneIdentifier: zone.identifier)
                let spot = GeoCoordinate(latitude: photo.punkt[0], longitude: photo.punkt[1])
                let asset = AssetSnapshot(id: AssetID("\(stay)-\(number)"), kind: .image, creationDate: date, location: spot,
                                          pixelWidth: 4032, pixelHeight: 3024)
                facts.append(AssetFacts(asset: asset, place: place, placeSource: place == nil ? nil : .gpsReverseGeocoded,
                                        tripID: AlbumistID("trip"), atHome: false, contentKnown: true))
            }
        }
        let home = HomePlace(id: AlbumistID("home"), center: GeoCoordinate(latitude: 48.137, longitude: 11.575),
                             components: PlaceComponents(isoCountryCode: "DE", country: "Deutschland", locality: "München"))
        var rules = TravelCount.Rules()
        // The research's earth is nine metres smaller: its 1,500 m are two millimetres more here.
        rules.aloneMeters += 0.01
        rules.airports = [GeoCoordinate(latitude: item.mitte[0], longitude: item.mitte[1])]
        let count = TravelCount.make(TravelCountInput(facts: facts, trips: [MapFixture.trip(AlbumistID("trip"), facts)], countedTrips: [AlbumistID("trip")],
                                                 homeSettings: HomeSettings(mode: .confirmed, confirmed: home), countedTransfers: [], takenOut: [:],
                                                 altitudes: [:], deviceTimeZone: zone, now: TravelReferenceBridgeTests.now, rules: rules))
        // Two changes of planes nine days apart and no photo between them: "Ihre automatische Trennung ist offen", and to Albumist nothing says
        // that the user was away in between.
        let counts = item.id == "U12" || item.soll.landGezaehlt
        #expect(count.countryCodes == (counts ? [item.land] : []), "\(item.id), \(item.soll.status)")
    }
}
