import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport

/// Rule 5 with a photo of the same trip somewhere else: at the airport one flew from, at another on the way, or out of the
/// window. What counts was written down before the change (22.12.2026, sortly-review/bau-z388/AUFTRAG.md; BEFUNDE Z388, Z389).
extension DecidedCasesTests {
    static let munichAirport = GeoCoordinate(latitude: 48.3538, longitude: 11.7861)
    static let frankfurtAirport = GeoCoordinate(latitude: 50.0379, longitude: 8.5622)
    static let zurichAirport = GeoCoordinate(latitude: 47.4582, longitude: 8.5555)
    static let osloAirport = GeoCoordinate(latitude: 60.1939, longitude: 11.1004)
    static let legoland = GeoCoordinate(latitude: 55.7353, longitude: 9.1265)

    /// A day somewhere next to an airport, and photos at another airport on the way.
    struct FlownDay: Sendable, CustomTestStringConvertible {
        let name: String, home: Town, place: GeoCoordinate
        var photos = 12, hours = 5.5
        /// The other airport, how many photos were taken there, and the hour of the first (the day begins at 10).
        let airport: GeoCoordinate, photosThere: Int, hour: Double
        /// What counts as visited, and the countries hatched on the map.
        let countries: Set<String>, towns: Set<String>
        var hatched: [String] = []

        var testDescription: String { name }
    }

    static let flownDays = [
        FlownDay(name: "Legoland, a photo at the airport one flew from", home: AnsweredCasesTests.augsburg, place: legoland,
                 airport: munichAirport, photosThere: 1, hour: 6.5, countries: ["DK"], towns: []),
        FlownDay(name: "Legoland, three photos there after the flight home", home: AnsweredCasesTests.augsburg, place: legoland,
                 airport: munichAirport, photosThere: 3, hour: 19.5, countries: ["DK"], towns: ["München"]),
        FlownDay(name: "Salzburg's old town, changed planes in the home country", home: berlin, place: salzburg.place,
                 airport: frankfurtAirport, photosThere: 3, hour: 6.5, countries: ["AT"], towns: ["Salzburg"]),
        FlownDay(name: "Salzburg's old town, changed planes abroad", home: berlin, place: salzburg.place,
                 airport: zurichAirport, photosThere: 3, hour: 6.5, countries: ["AT"], towns: ["Salzburg"], hatched: ["CH"]),
        FlownDay(name: "Oslo's airport for seven hours", home: AnsweredCasesTests.augsburg, place: osloAirport, photos: 6, hours: 7,
                 airport: munichAirport, photosThere: 1, hour: 6, countries: ["NO"], towns: ["Gardermoen"]),
        FlownDay(name: "Oslo's airport for a few hours", home: AnsweredCasesTests.augsburg, place: osloAirport, photos: 6, hours: 2.5,
                 airport: munichAirport, photosThere: 1, hour: 6, countries: [], towns: [], hatched: ["NO"]),
    ]

    /// Z388: a day in a town next to its airport is a visit also when the trip has a photo at another airport: the trip was
    /// nowhere else for all that. Austria and Denmark were missing.
    @Test(arguments: flownDays)
    func aDayNextToAnAirportIsAVisitWithPhotosAtAnother(day: FlownDay) async throws {
        var life = Life()
        life.stay(day.home, 0...19, perDay: 2)
        for index in 0..<day.photosThere {
            _ = life.builder.photo(at: Life.moment(20, day.hour + Double(index) / 6, Self.munich.timeZone), day.airport, jitterMeters: 100)
        }
        for index in 0..<day.photos {
            _ = life.builder.photo(at: Life.moment(20, 10 + Double(index) * day.hours / Double(day.photos - 1), Self.munich.timeZone), day.place,
                               jitterMeters: 100)
        }
        life.stay(day.home, 21...50, perDay: 2)
        let analysis = try Self.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.home(day.home))
        let told = try await Self.told(analysis)
        #expect(told.count.countryCodes == day.countries, "\(told.count.countryCodes)")
        #expect(Set(told.count.towns.map(\.name)) == day.towns, "\(told.count.towns)")
        #expect(told.count.transferCountries == day.hatched, "\(told.count.transferCountries)")
    }

    /// The other side of Z388: on a trip that went somewhere else a change of planes stays one, up to 4 km from the airport.
    @Test func aChangeOfPlanesOnTheWayStaysOne() async throws {
        var life = Life()
        life.stay(Self.berlin, 0...19, perDay: 2)
        // Doha's airport, and 3.5 km south of its middle.
        for (index, latitude) in [25.2731, 25.2731, 25.2416].enumerated() {
            _ = life.builder.photo(at: Life.moment(20, 18 + Double(index) / 2, Self.munich.timeZone), GeoCoordinate(latitude: latitude, longitude: 51.6081),
                               jitterMeters: 50)
        }
        life.stay(at: GeoCoordinate(latitude: 13.7563, longitude: 100.5018), TimeZone(identifier: "Asia/Bangkok")!, 22...27)
        life.stay(Self.berlin, 30...50, perDay: 2)
        let analysis = try Self.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.home(Self.berlin))
        let told = try await Self.told(analysis)
        #expect(told.count.countryCodes == ["TH"], "\(told.count.countryCodes)")
        #expect(told.count.transferCountries == ["QA"], "\(told.count.transferCountries)")
    }

    /// The photo each visit of `hoursAtAnAirportWithAPhotoOnTheWay` has besides those at the airport.
    enum OnTheWay: Sendable { case outOfTheWindow, atTheAirportNearHome }

    /// Z389: hours at an airport and back give no album of the town there, however often, also when each visit has a photo
    /// out of the window or at the airport one flew from; the count says the same. From the third visit on there was one, in
    /// place of the trips.
    @Test(arguments: [1, 3, 4], [OnTheWay.outOfTheWindow, .atTheAirportNearHome])
    func hoursAtAnAirportWithAPhotoOnTheWay(times: Int, photo: OnTheWay) async throws {
        let home = photo == .outOfTheWindow ? Self.munich : AnsweredCasesTests.augsburg
        var life = Life()
        var airport: Set<AssetID> = [], day = 0
        for _ in 0..<times {
            life.stay(home, day...(day + 19), perDay: 2)
            switch photo {
            case .outOfTheWindow:
                // 300 km and half an hour before the first photo at the airport.
                _ = life.builder.photo(at: Life.moment(day + 20, 11, Self.oslo.timeZone), GeoCoordinate(latitude: 57.5, longitude: 11.1), jitterMeters: 0)
            case .atTheAirportNearHome:
                _ = life.builder.photo(at: Life.moment(day + 20, 8, Self.oslo.timeZone), Self.munichAirport, jitterMeters: 50)
            }
            airport.formUnion((0..<6).map { index in
                life.builder.photo(at: Life.moment(day + 20, 11.5 + Double(index) / 2, Self.oslo.timeZone), Self.osloAirport, jitterMeters: 150)
            })
            day += 21
        }
        life.stay(home, day...(day + 30), perDay: 2)
        let analysis = try Self.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.home(home))
        let told = try await Self.told(analysis)
        #expect(told.placeAlbums.allSatisfy { airport.isDisjoint(with: $0.assetIDs) }, "\(told.text)")
        #expect(told.tripAlbums.count == times, "\(told.text)")
        #expect(told.count.countryCodes.isEmpty && told.count.towns.isEmpty, "\(told.count.countryCodes) \(told.count.towns)")
        #expect(told.count.transferCountries == ["NO"], "\(told.count.transferCountries)")
    }
}
