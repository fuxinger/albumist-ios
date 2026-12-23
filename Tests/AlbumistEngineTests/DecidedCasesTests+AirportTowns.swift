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
    static let taipeiAirport = GeoCoordinate(latitude: 25.0697, longitude: 121.5525)
    static let taoyuanAirport = GeoCoordinate(latitude: 25.0777, longitude: 121.2328)
    /// Fukuoka's main station, 2.9 km from its airport.
    static let fukuokaStation = GeoCoordinate(latitude: 33.5898, longitude: 130.4207)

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
        // A disputed area has no country that counts, and is a place like a country (second check, round 2, N1).
        FlownDay(name: "Taipeh, next to the airport one landed at", home: tokyo, place: taipei.place,
                 airport: taipeiAirport, photosThere: 1, hour: 9.5, countries: [], towns: ["Taipeh"]),
        FlownDay(name: "Fukuoka, a photo at the airport one flew from in Taiwan", home: taipei, place: fukuokaStation,
                 airport: taoyuanAirport, photosThere: 1, hour: 5, countries: ["JP"], towns: ["Fukuoka"]),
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
        #expect(told.trips.count == 1, "\(told.trips.count)")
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
    enum OnTheWay: Sendable { case outOfTheWindow, atTheAirportNearHome, mostlyThere, inTheNextTown }

    /// Z389: hours at an airport and back give no album of the town there, however often, also when each visit has a photo
    /// out of the window, at the airport one flew from or in the next town on the way there; the count says the same. From the
    /// third visit on there was one, in place of the trips.
    @Test(arguments: [1, 3, 4], [OnTheWay.outOfTheWindow, .atTheAirportNearHome, .mostlyThere, .inTheNextTown])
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
            case .mostlyThere:
                for index in 0..<10 {
                    _ = life.builder.photo(at: Life.moment(day + 20, 7 + Double(index) / 10, Self.oslo.timeZone), Self.munichAirport, jitterMeters: 50)
                }
            case .inTheNextTown:
                _ = life.builder.photo(at: Life.moment(day + 20, 7, Self.oslo.timeZone), Self.munich.place, jitterMeters: 50)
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
        #expect(told.count.countryCodes.isEmpty, "\(told.count.countryCodes)")
        // Photos at the airport one flew from count for their town.
        #expect(told.count.towns.map(\.name) == (photo == .mostlyThere ? ["München"] : []), "\(told.count.towns)")
        #expect(told.count.transferCountries == ["NO"], "\(told.count.transferCountries)")
    }

    /// Rule 5 within a large home country, with a photo out of the window over the sea: that is no stay abroad. From the
    /// fourth visit on there was an album of the town.
    @Test func hoursAtAnAirportAtHomeAfterAFlightOverTheSea() async throws {
        var life = Life()
        var airport: Set<AssetID> = [], day = 0
        for _ in 0..<4 {
            life.stay(Self.newYork, day...(day + 19), perDay: 2)
            // 290 km and half an hour before the first photo at the airport.
            _ = life.builder.photo(at: Life.moment(day + 20, 11, Self.losAngeles.timeZone), GeoCoordinate(latitude: 31.5, longitude: -117.3), jitterMeters: 0)
            airport.formUnion((0..<6).map { index in
                life.builder.photo(at: Life.moment(day + 20, 11.5 + Double(index) / 2, Self.losAngeles.timeZone),
                                   GeoCoordinate(latitude: 33.9425, longitude: -118.4081), jitterMeters: 150)
            })
            day += 21
        }
        life.stay(Self.newYork, day...(day + 30), perDay: 2)
        let analysis = try Self.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.home(Self.newYork))
        let told = try await Self.told(analysis)
        #expect(told.placeAlbums.allSatisfy { airport.isDisjoint(with: $0.assetIDs) }, "\(told.text)")
        #expect(told.tripAlbums.count == 4, "\(told.text)")
        #expect(told.count.towns.isEmpty, "\(told.count.towns)")
    }

    struct Visits: Sendable, CustomTestStringConvertible {
        let visits: Int, days: Int, perDay: Int, atTheAirport: Int
        var testDescription: String { "\(visits) times \(days) days, \(perDay) photos a day, \(atTheAirport) at the airport" }
    }

    /// Visits in the home country with a change of planes abroad: the hours at that airport take nothing from the visits. As
    /// without them, three weekends make the album of the town, and two weeks are two trips, no album beside them (E30-116).
    @Test(arguments: [Visits(visits: 3, days: 2, perDay: 8, atTheAirport: 3), Visits(visits: 3, days: 2, perDay: 3, atTheAirport: 5),
                      Visits(visits: 2, days: 7, perDay: 8, atTheAirport: 3)])
    func visitsAtHomeKeepTheirAlbumWithAChangeOfPlanesAbroad(visits: Visits) async throws {
        func told(changingPlanes: Bool) async throws -> (told: Told, airport: Set<AssetID>) {
            var life = Life()
            var airport: Set<AssetID> = [], day = 0
            for _ in 0..<visits.visits {
                life.stay(Self.munich, day...(day + 19), perDay: 2)
                if changingPlanes {
                    airport.formUnion((0..<visits.atTheAirport).map { index in
                        life.builder.photo(at: Life.moment(day + 20, 5 + Double(index) / 4, Self.berlin.timeZone), Self.zurichAirport, jitterMeters: 100)
                    })
                }
                life.stay(Self.berlin, (day + 20)...(day + 19 + visits.days), perDay: visits.perDay)
                day += 20 + visits.days
            }
            life.stay(Self.munich, day...(day + 30), perDay: 2)
            let analysis = try Self.analysis(life)
            try await analysis.pipeline.setHomeSettings(Self.home(Self.munich))
            return (try await Self.told(analysis), airport)
        }
        let direct = try await told(changingPlanes: false).told, (changing, airport) = try await told(changingPlanes: true)
        func titles(_ told: Told) -> [String] {
            told.snapshot.proposals.filter { $0.kind != .frequentPlace }.map(\.title).sorted()
        }
        #expect(titles(direct).contains("Berlin") == (visits.visits == 3), "\(direct.text)")
        #expect(titles(direct).filter { $0.hasPrefix("Berlin,") }.count == (visits.visits == 3 ? 0 : 2), "\(direct.text)")
        #expect(titles(changing) == titles(direct), "\(changing.text)")
        #expect(changing.count.countryCodes.isEmpty, "\(changing.count.countryCodes)")
        // The weekends are no trips of their own then: their album holds every photo of them (E30-50).
        #expect(changing.snapshot.proposals.contains { airport.isSubset(of: $0.assetIDs) } == (visits.visits == 3), "\(changing.text)")
    }

    /// A weekend in a town, and three times a few hours at an airport abroad with a photo on the way through that town: those
    /// are no visits there, so the weekend stays a trip.
    @Test func aPhotoOnTheWayToAnAirportMakesNoVisit() async throws {
        var life = Life()
        life.stay(Self.munich, 0...19, perDay: 2)
        let weekend = Set(life.stay(Self.berlin, 20...21, perDay: 8))
        var day = 22
        for _ in 0..<3 {
            life.stay(Self.munich, day...(day + 19), perDay: 2)
            _ = life.builder.photo(at: Life.moment(day + 20, 7, Self.oslo.timeZone), Self.berlin.place, jitterMeters: 50)
            for index in 0..<6 {
                _ = life.builder.photo(at: Life.moment(day + 20, 11.5 + Double(index) / 2, Self.oslo.timeZone), Self.osloAirport, jitterMeters: 150)
            }
            day += 21
        }
        life.stay(Self.munich, day...(day + 30), perDay: 2)
        let analysis = try Self.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.home(Self.munich))
        let told = try await Self.told(analysis)
        #expect(told.tripAlbums.count == 4, "\(told.text)")
        #expect(told.tripAlbums.contains { weekend.isSubset(of: $0) }, "\(told.text)")
    }

    /// Two trips each with a day in the next town and a few hours at an airport abroad, most photos there: named after the
    /// airport's town, they make no album of it together.
    @Test func twoTripsNamedAfterAnAirportMakeNoAlbumOfItsTown() async throws {
        var life = Life()
        var airport: Set<AssetID> = [], day = 0
        for _ in 0..<2 {
            life.stay(AnsweredCasesTests.augsburg, day...(day + 19), perDay: 2)
            for index in 0..<10 {
                _ = life.builder.photo(at: Life.moment(day + 20, 14 + Double(index), Self.munich.timeZone), Self.munich.place, jitterMeters: 400)
            }
            airport.formUnion((0..<48).map { index in
                life.builder.photo(at: Life.moment(day + 21, 6 + Double(index) / 12, Self.oslo.timeZone), Self.osloAirport, jitterMeters: 150)
            })
            day += 22
        }
        life.stay(AnsweredCasesTests.augsburg, day...(day + 30), perDay: 2)
        let analysis = try Self.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.home(AnsweredCasesTests.augsburg))
        let told = try await Self.told(analysis)
        #expect(told.tripAlbums.count == 2, "\(told.text)")
        #expect(told.tripAlbums.allSatisfy { !airport.isDisjoint(with: $0) }, "\(told.text)")
        #expect(told.placeAlbums.allSatisfy { airport.isDisjoint(with: $0.assetIDs) }, "\(told.text)")
        #expect(told.count.transferCountries == ["NO"], "\(told.count.transferCountries)")
    }
}
