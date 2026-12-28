import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// The name of a trip through the user's own country (E30-171, BEFUNDE Z611) against the 40 made-up trips of `kampagnen/linux/reisenamen-v1.json`
/// in the research repository, written without the app's code (E30-51). `Fixtures/TripNames/reisenamen-v1.json`, one a line.
@Suite("Trips through the home country, against the research's names")
struct TripNameReferenceTests {
    struct Stop: Decodable, Sendable { var ort: String, fotos: Int }
    struct Case: Decodable, Sendable, CustomTestStringConvertible {
        var id: String, orte: [Stop], de: String, en: String
        var testDescription: String { id }
    }

    static let cases: [Case] = {
        guard let folder = Bundle.module.url(forResource: "Fixtures", withExtension: nil),
              let data = try? Data(contentsOf: folder.appending(path: "TripNames/reisenamen-v1.json")) else { return [] }
        return (try? JSONDecoder().decode([Case].self, from: data)) ?? []
    }()

    /// Ten trips the research names after a landscape („Ostseeküste“) or three towns. The rule Fuchs chose has neither; landscapes come later.
    static let byTheRule: [String: (de: String, en: String)] = [
        "DE05": ("Stralsund & Greifswald", "Stralsund & Greifswald"), "DE10": ("Regensburg & Ulm", "Regensburg & Ulm"),
        "US05": ("Miami & Key West", "Miami & Key West"), "US10": ("Los Angeles & San Diego", "Los Angeles & San Diego"),
        "FR04": ("Nizza & Cannes", "Nice & Cannes"), "FR08": ("Dinan & Rennes", "Dinan & Rennes"), "FR10": ("Brest & Quimper", "Brest & Quimper"),
        "JP04": ("Sapporo & Otaru", "Sapporo & Otaru"), "JP08": ("Naha & Miyakojima", "Naha & Miyakojima"), "JP10": ("Tokio & Kyōto", "Tokyo & Kyoto"),
    ]
    /// The towns as the map says them in the language of the names.
    static let german = ["Kobe": "Kōbe", "Tokyo": "Tokio", "Kyoto": "Kyōto", "Strasbourg": "Straßburg", "Nice": "Nizza", "Washington DC": "Washington"]
    static let english = ["Köln": "Cologne", "München": "Munich", "Washington DC": "Washington"]

    @Test func allTripsAreHere() { #expect(Self.cases.count == 40) }

    /// Fed as photos of that many at each stop, in the order they were visited.
    static func name(_ item: Case, _ towns: [String: String], kind: TripKind = .vacation) -> String? {
        let country = String(item.id.prefix(2))
        let places = item.orte.flatMap { stop in
            Array(repeating: PlaceComponents(isoCountryCode: country, country: country, administrativeArea: "Region \(stop.ort)",
                                             locality: towns[stop.ort] ?? stop.ort), count: stop.fotos)
        }
        return ProposalEngine.primaryPlaceName(places, kind: kind, labels: .init(.german), atHomeByTowns: true, isHome: { $0.level == .country }).0
    }

    @Test(arguments: cases) func theTripIsNamedAfterItsTowns(_ item: Case) {
        // The map says „Washington“, so nothing has to be shortened to „D.C.“.
        let rule = Self.byTheRule[item.id], washington = { (name: String) in name.replacingOccurrences(of: "D.C.", with: "Washington") }
        for kind in [TripKind.vacation, .shortTrip, .roadTrip] {
            #expect(Self.name(item, Self.german, kind: kind) == rule?.de ?? washington(item.de))
            #expect(Self.name(item, Self.english, kind: kind) == rule?.en ?? washington(item.en))
        }
    }

    private func home(_ towns: [(String?, Int)], byTowns: Bool = true, isHome: Bool = true) -> String? {
        let places = towns.flatMap { town, count in
            Array(repeating: PlaceComponents(isoCountryCode: "DE", country: "Deutschland", administrativeArea: "Sachsen", locality: town), count: count)
        }
        return ProposalEngine.primaryPlaceName(places, kind: .vacation, labels: .init(.german), atHomeByTowns: byTowns) { isHome && $0.level == .country }.0
    }

    @Test func theEdgesOfTheRule() {
        // Exactly two thirds: the town alone. One photo less: both.
        #expect(home([("Dresden", 20), ("Pirna", 10)]) == "Dresden")
        #expect(home([("Dresden", 19), ("Pirna", 10)]) == "Dresden & Pirna")
        // 24 characters fit, 25 do not; what people leave out of a name goes first, then the second town.
        #expect(home([("Musterstadt", 5), ("Beispielau", 5)]) == "Musterstadt & Beispielau")
        #expect(home([("Musterstadt", 5), ("Beispielaue", 6)]) == "Beispielaue")
        #expect(home([("Frankfurt am Main", 5), ("Heidelberg", 5)]) == "Frankfurt & Heidelberg")
        #expect(home([("Frankfurt am Main", 5)]) == "Frankfurt am Main")
        // Two towns of one name are said once.
        #expect(home([("Neustadt", 5), ("neustadt", 5)])?.contains("&") == false)
        // Two that are one only when shortened: the main town, not „Neustadt & Neustadt“.
        #expect(home([("Neustadt an der Weinstraße", 6), ("Neustadt am Rübenberge", 5)]) == "Neustadt an der Weinstraße")
    }

    @Test func photosWithoutATownDoNotCount() {
        // Known for half of the photos: those decide. For fewer, the region names the trip as before.
        #expect(home([("Dresden", 8), ("Pirna", 2), (nil, 10)]) == "Dresden")
        #expect(home([("Dresden", 7), ("Pirna", 2), (nil, 10)]) == "Sachsen")
        #expect(home([(nil, 10)]) == "Sachsen")
    }

    @Test func onlyTripsAtHomeAreNamedSo() {
        let tour: [(String?, Int)] = [("Dresden", 10), ("Pirna", 10), ("Görlitz", 10)]
        #expect(home(tour) == "Dresden & Pirna")
        // The same trip of someone who lives abroad, and one spot the user is often at: as before.
        #expect(home(tour, isHome: false) == "Sachsen")
        #expect(home(tour, byTowns: false) == "Sachsen")
    }

    /// The name is all that changed: two trips through one region are of that region, as before, and an album made of both goes on with it.
    /// It lost its suggestion with the old name (found by `RenamedPlacesRunTests.runsHoldWhatWasChosen`).
    @Test func theRegionOfTwoTripsStays() async throws {
        func town(_ name: String, _ region: String = "Hessen") -> PlaceComponents {
            PlaceComponents(isoCountryCode: "DE", country: "Deutschland", administrativeArea: region, locality: name)
        }
        let towns = [(GeoCoordinate(latitude: 51.3127, longitude: 9.4797), town("Kassel")), (GeoCoordinate(latitude: 51.13, longitude: 9.27), town("Fritzlar")),
                     (GeoCoordinate(latitude: 50.8021, longitude: 8.7667), town("Marburg"))]
        let journeys = [("2025-02-14", "2025-02-16"), ("2025-06-13", "2025-06-15")]
        var library = LibraryBuilder()
        library.daily(from: "2025-01-01", to: "2025-07-31", at: Fixture.Places.munichHome, perDay: 1, hour: 18, skipping: journeys)
        for month in ["2025-02-1", "2025-06-1"] {
            for (index, stop) in towns.enumerated() {
                let day = "\(month)\(index + (month == "2025-02-1" ? 4 : 3))"
                library.daily(from: day, to: day, at: stop.0, perDay: 9 - index, hour: 9)
            }
        }
        let geocoder = DecidedPlacesRunTests.NearestTown(towns + [(Fixture.Places.munichHome, town("München", "Bayern"))])
        geocoder.limit.withLock { $0 = nil }
        let s = try DecidedPlacesRunTests.setup(library.assets, geocoder)
        #expect(try await s.pipeline.run().isComplete)
        let snapshot = try await DecidedPlacesRunTests.latest(s), trips = snapshot.proposals.filter { $0.kind == .trip }.map(\.title)
        #expect(trips.count == 2 && trips.allSatisfy { $0.hasPrefix("Kassel & Fritzlar") }, "\(trips)")
        let region = snapshot.withheld.first { $0.isMadeOfTrips(legacyTripFolder: "") }
        #expect(region?.title == "Hessen" && region?.assetIDs.count == 48, "\(snapshot.withheld.map(\.title))")
    }
}
