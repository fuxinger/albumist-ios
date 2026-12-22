import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// Photos where the place search has no country or another one than the map: at sea, in a harbour, in an area nobody agrees
/// on, on an island with a country code of its own.
///
/// The thirty points and what is expected of them are `Fixtures/SeaPlaces/sea-v1.json` (research
/// `kampagnen/linux/meer-v1.json`, version 2). Checked here is what Fuchs decided: photos at sea count for no country
/// (E30-106 point 4), disputed areas have no country (P1-11), an answer that never came is asked for again. When a photo at
/// sea without a country is done and no longer asked about is still a proposal there (Z313) and not checked.
@Suite("Photos at sea and overseas (E30-106, P1-11, E30-92)")
struct SeaAndOverseasTests {
    typealias Cases = DecidedCasesTests

    private struct File: Decodable {
        let punkte: [SeaPoint]
    }

    static let points: [SeaPoint] = {
        guard let folder = Bundle.module.resourceURL,
              let data = try? Data(contentsOf: folder.appendingPathComponent("Fixtures/SeaPlaces/sea-v1.json")) else { return [] }
        return (try? JSONDecoder().decode(File.self, from: data))?.punkte ?? []
    }()

    /// Answers the same everywhere but near Munich: this place, nothing, or an error.
    struct Search: ReverseGeocoding {
        var place: PlaceComponents?
        var fails = false

        func reverseGeocode(_ coordinate: GeoCoordinate) async throws -> PlaceComponents? {
            if GeoMath.distance(coordinate, Cases.munich.place) < 40_000 { return Cases.munich.components }
            if fails { throw CocoaError(.fileReadUnknown) }
            return place
        }
    }

    /// Two months in Munich and in between eight photos there, after the first analysis and the night: the places of the
    /// eight photos, and how many places are still open.
    static func away(at place: GeoCoordinate, _ search: Search) async throws -> (places: [PlaceComponents?], open: Int) {
        var life = Cases.Life()
        life.stay(Cases.munich, 0...20, perDay: 2)
        let ids = Set((0..<8).map { index in
            life.builder.photo(at: Cases.Life.moment(25 + index / 4, 10 + Double(index % 4), Fixture.utc), place, jitterMeters: 0)
        })
        life.stay(Cases.munich, 30...50, perDay: 2)
        let analysis = try Cases.analysis(life, geocoder: search)
        try await analysis.pipeline.setHomeSettings(Cases.home(Cases.munich))
        _ = try await analysis.pipeline.run()
        let night = try await analysis.pipeline.run(mode: .refinement)
        let facts = try await analysis.pipeline.currentFacts().filter { ids.contains($0.id) }
        #expect(facts.count == ids.count)
        return (facts.map(\.place), night.placesPendingOnline)
    }

    @Test func thePointsAreThere() {
        #expect(Self.points.map(\.id) == Array(1...30))
    }

    /// The search answers without a country: open sea stays without one, a disputed area too, and where the app's map is
    /// certain, its country holds (a harbour, a pier, a lake, Antarctica).
    @Test(arguments: points)
    func withoutACountryFromTheSearchTheMapDecides(point: SeaPoint) async throws {
        let codes = Set(try await Self.away(at: point.place, Search()).places.map { $0?.isoCountryCode })
        switch point.soll.ohneLand {
        case "ohne", "unsicher": #expect(codes == [nil], "\(codes)")
        case "mit": #expect(codes == [point.appKarte.land], "\(codes)")
        default: break // Still open: near the coast or between two countries the map says nothing certain.
        }
    }

    /// The search fails: the place stays open and is asked for again, wherever it is, and no country is made up at sea.
    @Test(arguments: points)
    func aFailedSearchIsAskedAgain(point: SeaPoint) async throws {
        #expect(point.soll.ausfall == "wiederholen")
        let result = try await Self.away(at: point.place, Search(fails: true))
        #expect(result.open > 0)
        if point.soll.ohneLand == "ohne" || point.soll.ohneLand == "unsicher" { #expect(result.places.allSatisfy { $0?.isoCountryCode == nil }) }
    }

    /// Islands with a country code of their own are countries of their own (E30-92), as the place search names them, with
    /// their town.
    static let overseas = ["GP;Pointe-à-Pitre;16.2411;-61.5331", "MQ;Fort-de-France;14.6089;-61.0733", "RE;Saint-Denis;-20.8823;55.4504",
                           "YT;Mamoudzou;-12.7794;45.2272", "GF;Cayenne;4.9333;-52.3333", "BQ;Kralendijk;12.15;-68.2667",
                           "SJ;Longyearbyen;78.2186;15.6401", "CC;West Island;-12.1568;96.8225",
                           "CX;Flying Fish Cove;-10.4217;105.6791", "TK;Atafu;-8.5421;-172.5159"]

    /// Those the app's map takes for a certain part of the mother country, so the answer is not believed (Z349).
    static let countedToTheMotherCountry: Set<String> = ["GP", "MQ", "RE", "YT", "GF", "BQ", "SJ", "CC"]

    @Test(arguments: overseas)
    func anIslandWithACodeOfItsOwnIsACountryOfItsOwn(island: String) async throws {
        let parts = island.split(separator: ";").map(String.init), code = parts[0], town = parts[1]
        let place = GeoCoordinate(latitude: try #require(Double(parts[2])), longitude: try #require(Double(parts[3])))
        let answer = PlaceComponents(isoCountryCode: code, country: code, administrativeArea: town, locality: town)
        let result = try await Self.away(at: place, Search(place: answer))
        func check() {
            #expect(Set(result.places.map { $0?.isoCountryCode }) == [code] && Set(result.places.map { $0?.locality }) == [town],
                    "\(code): \(Set(result.places.map { "\($0?.isoCountryCode ?? "no country"), \($0?.locality ?? "no town")" })), \(result.open) open")
        }
        if Self.countedToTheMotherCountry.contains(code) {
            withKnownIssue("Z349: the map counts \(code) to the mother country", check)
        } else {
            check()
        }
    }
}

/// One point of `Fixtures/SeaPlaces/sea-v1.json`.
struct SeaPoint: Decodable, Sendable, CustomTestStringConvertible {
    /// What becomes of a photo there: the search answers with a country, without one, not at all.
    let soll: SeaExpectation
    /// What the app's map says there.
    let appKarte: SeaMap
    let id: Int
    let ort: String
    let lat: Double
    let lon: Double
    var testDescription: String { "\(id) \(ort)" }
    var place: GeoCoordinate { GeoCoordinate(latitude: lat, longitude: lon) }
}

struct SeaExpectation: Decodable, Sendable {
    let mitLand: String
    let ohneLand: String
    let ausfall: String
}

struct SeaMap: Decodable, Sendable {
    let land: String?
    let sicher: Bool
    let umstritten: Bool
}
