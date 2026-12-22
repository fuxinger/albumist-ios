import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// E30-106 rule 5 at its limits, 1.5 km and six hours: the suggestions (`TravelCount.airportStays`: no album of the town) and
/// the count (`TripReading.isTransfer`: the country is not visited) draw the same line. From the second check of 22.12.2026
/// (round 2, K3): no test lay between 5.5 and 7 hours or between 25 m and 2 km, so a limit moved by accident stayed green.
@Suite("A few hours at an airport: the limits")
struct AirportStayLimitsTests {
    struct Stay: Sendable, CustomTestStringConvertible {
        /// How far from the airport's reference point its six photos are, and the last one alone.
        var meters = 300.0, lastMeters: Double?
        var seconds = 9_000.0
        /// Only the airport: no visit and no album of the town.
        let onlyAirport: Bool

        var testDescription: String { "\(meters) m, the last \(lastMeters ?? meters) m, \(seconds) s" }
    }

    @Test(arguments: [
        Stay(onlyAirport: true), Stay(meters: 1_499.9, onlyAirport: true), Stay(meters: 1_500.5, onlyAirport: false),
        Stay(lastMeters: 1_501, onlyAirport: false), Stay(seconds: 21_599, onlyAirport: true),
        Stay(seconds: 21_600, onlyAirport: true), Stay(seconds: 21_601, onlyAirport: false),
    ])
    func suggestionsAndCountDrawTheSameLine(stay: Stay) throws {
        let airport = try Self.airport(near: Self.oslo)
        let photos = (0..<6).map { photo in
            Photo(place: Self.north(of: airport, meters: photo == 5 ? stay.lastMeters ?? stay.meters : stay.meters),
                  hours: 12 + stay.seconds * Double(photo) / 5 / 3_600, country: "NO", town: "Gardermoen")
        }
        let judged = Judged(photos, home: Self.munich)
        #expect(judged.atAirports == (stay.onlyAirport ? Set(photos.indices) : nil))
        #expect(judged.count.countryCodes == (stay.onlyAirport ? [] : ["NO"]))
    }

    // MARK: A photo of the same trip somewhere else (BEFUNDE Z388, Z389)

    /// A day of twelve photos in Salzburg's old town, 3.2 km from its airport and flown to from Berlin, and photos of the
    /// same trip somewhere else: do they show that the trip went there, and Salzburg was a change of planes on the way?
    struct Elsewhere: Sendable, CustomTestStringConvertible {
        let name: String
        let photos: [Photo]
        /// Austria is visited; else hatched.
        let austria: Bool
        var testDescription: String { name }
    }

    /// Zürich's airport, `meters` north of its middle, `hours` between two photos there.
    static func zurich(meters: Double = 300, hours: Double = 1) -> [Photo] {
        let airport = Airports.all[Airports.airport(at: GeoCoordinate(latitude: 47.4582, longitude: 8.5555)) ?? 0]
        return [0, hours].map { Photo(place: north(of: airport, meters: meters), hours: 6 - hours + $0, country: "CH", town: "Kloten") }
    }

    static let elsewhere = [
        Elsewhere(name: "nowhere", photos: [], austria: true),
        Elsewhere(name: "Hamburg's middle, in the home country", photos: [Photo(place: hamburg, hours: 2, country: "DE", town: "Hamburg")], austria: true),
        Elsewhere(name: "an hour at Zürich's airport", photos: zurich(), austria: true),
        Elsewhere(name: "Zürich's airport, 3999 m from its middle", photos: zurich(meters: 3_999), austria: true),
        Elsewhere(name: "4001 m from the middle of Zürich's airport", photos: zurich(meters: 4_001), austria: false),
        Elsewhere(name: "Zürich's airport for just under a day", photos: zurich(hours: 23.99), austria: true),
        Elsewhere(name: "Zürich's airport for a day", photos: zurich(hours: 24), austria: false),
        Elsewhere(name: "a place without a country", photos: [Photo(place: hamburg, hours: 2, country: nil, town: nil)], austria: false),
    ]

    @Test(arguments: elsewhere)
    func onlyAStayAwayFromAirportsIsSomewhereElse(way: Elsewhere) {
        let day = (0..<12).map { Photo(place: Self.salzburg, hours: 12 + Double($0) / 2, country: "AT", town: "Salzburg") }
        let judged = Judged(way.photos + day, home: Self.berlin)
        #expect(judged.count.countryCodes.contains("AT") == way.austria, "\(judged.count.countryCodes)")
        #expect(judged.count.transferCountries.contains("AT") == !way.austria, "\(judged.count.transferCountries)")
        #expect(judged.atAirports == nil)
    }

    /// The same around a few hours at Oslo's airport, for the suggestions: the photos that make no album of a place are those
    /// there, and not the one at the airport in the home country.
    @Test func theAirportOneFlewFromKeepsItsPlace() throws {
        let oslo = try Self.airport(near: Self.oslo), frankfurt = try Self.airport(near: GeoCoordinate(latitude: 50.0379, longitude: 8.5622))
        let hours = (0..<6).map { Photo(place: oslo, hours: 12 + Double($0) / 2, country: "NO", town: "Gardermoen") }
        let atTheAirport = Judged([Photo(place: frankfurt, hours: 8, country: "DE", town: "Frankfurt")] + hours, home: Self.munich)
        #expect(atTheAirport.atAirports == Set(1...6))
        #expect(atTheAirport.count.countryCodes.isEmpty && atTheAirport.count.transferCountries == ["NO"])
        #expect(atTheAirport.isMostOfTheTrip == true)
        // In a town at home the trip was somewhere, if in no country that counts: the hours at the airport are the same.
        let inTown = Judged([Photo(place: Self.hamburg, hours: 2, country: "DE", town: "Hamburg")] + hours, home: Self.munich)
        #expect(inTown.atAirports == Set(1...6))
        #expect(inTown.isMostOfTheTrip == true)
        #expect(inTown.count.countryCodes.isEmpty && inTown.count.transferCountries == ["NO"])
        // With more photos in a town at home it is a visit there, also in one next to its airport.
        for place in [Self.hamburg, Self.north(of: frankfurt, meters: 3_000)] {
            let visit = Judged((0..<7).map { Photo(place: place, hours: 1 + Double($0) / 2, country: "DE", town: "Hamburg") } + hours, home: Self.munich)
            #expect(visit.atAirports == Set(7...12))
            #expect(visit.isMostOfTheTrip == false)
        }
        #expect(atTheAirport.count.towns.isEmpty)
        // A country the user counts all the same is a visit for both.
        let tapped = Judged(hours, home: Self.munich, counted: ["NO"])
        #expect(tapped.atAirports == nil && tapped.count.countryCodes == ["NO"])
    }

    /// A few hours at an airport within the home country, or a day there: what makes no album is no town visited either.
    @Test(arguments: [(hours: 2.5, visited: false), (hours: 7, visited: true)])
    func anAirportInTheHomeCountry(hours: Double, visited: Bool) throws {
        let frankfurt = try Self.airport(near: GeoCoordinate(latitude: 50.0379, longitude: 8.5622))
        let photos = (0..<6).map { Photo(place: frankfurt, hours: 12 + hours * Double($0) / 5, country: "DE", town: "Frankfurt") }
        let judged = Judged(photos, home: Self.munich)
        #expect(judged.atAirports == (visited ? nil : Set(0...5)))
        #expect(judged.count.towns.map(\.name) == (visited ? ["Frankfurt"] : []))
        #expect(judged.count.countryCodes.isEmpty && judged.count.transferCountries.isEmpty)
    }

    /// The same few hours with a photo out of the window: over another country or the sea it takes the trip nowhere.
    @Test(arguments: ["DE", "FR", nil] as [String?])
    func anAirportInTheHomeCountryWithAPhotoOutOfTheWindow(over country: String?) throws {
        let frankfurt = try Self.airport(near: GeoCoordinate(latitude: 50.0379, longitude: 8.5622))
        let window = Photo(place: GeoCoordinate(latitude: 48.9, longitude: 7.9), hours: 11, country: country, town: nil, altitude: 11_000)
        let hours = (0..<6).map { Photo(place: frankfurt, hours: 11.5 + Double($0) / 2, country: "DE", town: "Frankfurt") }
        let judged = Judged([window] + hours, home: Self.munich)
        #expect(judged.atAirports == Set(0...6))
        #expect(judged.count.towns.isEmpty && judged.count.countryCodes.isEmpty, "\(judged.count.towns) \(judged.count.countryCodes)")
    }

    // MARK: One trip

    static let munich = GeoCoordinate(latitude: 48.137, longitude: 11.575), berlin = GeoCoordinate(latitude: 52.52, longitude: 13.405)
    static let hamburg = GeoCoordinate(latitude: 53.5503, longitude: 9.9925), salzburg = GeoCoordinate(latitude: 47.7981, longitude: 13.0467)
    static let oslo = GeoCoordinate(latitude: 60.1939, longitude: 11.1004)

    static func airport(near place: GeoCoordinate) throws -> GeoCoordinate { Airports.all[try #require(Airports.airport(at: place))] }

    /// A photo of the trip, `hours` after midnight.
    struct Photo: Sendable {
        let place: GeoCoordinate, hours: Double, country: String?, town: String?
        var altitude: Double?
    }

    /// What the count and the suggestions make of a trip of these photos, by a user who lives at `home` in Germany.
    struct Judged {
        let count: TravelCount
        /// The numbers of the photos that make no album of a place, nil when the trip was more than hours at airports.
        let atAirports: Set<Int>?
        /// Whether those and the ones at airports at home are at least half of that trip.
        let isMostOfTheTrip: Bool?

        init(_ photos: [Photo], home: GeoCoordinate, counted: Set<String> = []) {
            let start = Fixture.date("2025-03-10 00:00"), id = AlbumistID("t1")
            let facts = photos.enumerated().map { number, photo in
                MapFixture.photo("p\(number)", at: start.addingTimeInterval(photo.hours * 3_600), photo.place, country: photo.country,
                                 town: photo.town, timeZone: "Europe/Berlin", trip: id)
            }
            let place = HomePlace(center: home, components: PlaceComponents(isoCountryCode: "DE", country: "DE", timeZoneIdentifier: "Europe/Berlin"))
            let input = TravelCountInput(facts: facts, trips: [MapFixture.trip(id, facts)],
                                         homeSettings: HomeSettings().choosing(place, from: nil, date: start), countedTransfers: counted,
                                         altitudes: Dictionary(uniqueKeysWithValues: zip(facts, photos).compactMap { fact, photo in
                                             photo.altitude.map { (fact.id, $0) }
                                         }),
                                         deviceTimeZone: MapFixture.utc, now: Fixture.date("2026-12-22"))
            count = TravelCount.make(input)
            let stay = TravelCount.airportStays(input)[id]
            atAirports = stay.map { stay in Set(facts.indices.filter { stay.photos.contains(facts[$0].id) }) }
            isMostOfTheTrip = stay?.isMostOfTheTrip
        }
    }

    /// The point this far north of `place`, measured with `GeoMath.distance` itself.
    static func north(of place: GeoCoordinate, meters: Double) -> GeoCoordinate {
        var low = 0.0, high = 1.0
        for _ in 0..<60 {
            let middle = (low + high) / 2
            let point = GeoCoordinate(latitude: place.latitude + middle, longitude: place.longitude)
            if GeoMath.distance(place, point) < meters { low = middle } else { high = middle }
        }
        return GeoCoordinate(latitude: place.latitude + high, longitude: place.longitude)
    }
}
