import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport

/// Rules 4, 5, 7 and 8: photos on the way, and what day they were taken.
extension DecidedCasesTests {
    /// Rule 4: photos at sea between two ports stay in the trip's album and count for no country.
    @Test func photosAtSeaStayInTheTripAndCountForNoCountry() async throws {
        var life = Life()
        life.stay(Self.munich, 0...30, perDay: 2)
        let athens = Self.heraklion.timeZone
        let malta = life.stay(Self.valletta, 40...41), out = life.stay(at: Self.ionianSea[0], athens, 42...43)
        let crete = life.stay(Self.heraklion, 44...45), back = life.stay(at: Self.ionianSea[1], athens, 46...46)
        let last = life.stay(Self.valletta, 47...48)
        life.stay(Self.munich, 55...90, perDay: 2)
        let analysis = try Self.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.home(Self.munich))
        let told = try await Self.told(analysis)
        #expect(told.tripAlbums == [Set(malta + out + crete + back + last)], "\(told.text)")
        #expect(told.count.countryCodes == ["MT", "GR"])
        let photos = Dictionary(uniqueKeysWithValues: told.count.countries.map { ($0.code, $0.photoCount) })
        #expect(photos == ["MT": malta.count + last.count, "GR": crete.count], "\(photos)")
        #expect(told.count.towns.map(\.name).sorted() == ["Heraklion", "Valletta"])
    }

    /// Rule 5: a few hours at an airport for work and back count like a change of planes: neither the country nor the town
    /// is visited, and the town gets no album. `times`: also when it happens again and again.
    /// Z361: a change of planes needs photos of the same trip elsewhere (`TripReading.isTransfer`, U5), and the albums of
    /// towns know no airports.
    @Test(arguments: [1, 4])
    func hoursAtAnAirportForWorkAreNoVisit(times: Int) async throws {
        var life = Life()
        var airport: [AssetID] = [], day = 0
        for _ in 0..<times {
            life.stay(Self.munich, day...(day + 19), perDay: 2)
            airport += (0..<6).map { index in
                life.builder.photo(at: Life.moment(day + 20, 11.5 + Double(index) / 2, Self.oslo.timeZone),
                                   GeoCoordinate(latitude: 60.1939, longitude: 11.1004), jitterMeters: 150)
            }
            day += 21
        }
        life.stay(Self.munich, day...(day + 30), perDay: 2)
        let analysis = try Self.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.home(Self.munich))
        let told = try await Self.told(analysis)
        #expect(told.count.countryCodes.isEmpty, "\(told.count.countryCodes)")
        #expect(told.count.towns.isEmpty, "\(told.count.towns)")
        #expect(told.placeAlbums.allSatisfy { Set($0.assetIDs).isDisjoint(with: airport) }, "\(told.text)")
    }

    /// The other side of rule 5: a day in a town is a visit, however near its airport it lies and however far home is
    /// (second check of 22.12.2026, S1: Austria was missing after a day in Salzburg's old town, 3.2 km from the airport). At
    /// the airport itself it is one from more than six hours on. The expected countries were written down before the rule
    /// was narrowed (sortly-review/bau-z313/REGELN.md).
    @Test(arguments: [
        TownDay("Salzburg's old town", 47.7981, 13.0467, hours: 5.5, home: berlin, country: "AT"),
        TownDay("Salzburg's old town", 47.7981, 13.0467, hours: 5.5, home: munich, country: "AT"),
        TownDay("Innsbruck's old town", 47.2687, 11.3933, hours: 5.5, home: berlin, country: "AT"),
        TownDay("Billund's Legoland", 55.7353, 9.1265, hours: 5.5, home: berlin, country: "DK"),
        TownDay("Oslo's airport", 60.1939, 11.1004, hours: 5.5, home: munich, country: nil),
        TownDay("Oslo's airport", 60.1939, 11.1004, hours: 7, home: munich, country: "NO"),
    ])
    func aDayInATownNextToItsAirportIsAVisit(day: TownDay) async throws {
        var life = Life()
        life.stay(day.home, 0...19, perDay: 2)
        for index in 0..<12 {
            life.builder.photo(at: Life.moment(20, 10 + Double(index) * day.hours / 11, Self.munich.timeZone), day.place, jitterMeters: 100)
        }
        life.stay(day.home, 21...50, perDay: 2)
        let analysis = try Self.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.home(day.home))
        let told = try await Self.told(analysis)
        #expect(told.count.countryCodes == Set([day.country].compactMap { $0 }), "\(day.name): \(told.count.countryCodes)")
        #expect(told.tripAlbums.map(\.count) == [12], "\(told.text)")
    }

    struct TownDay: Sendable {
        let name: String, place: GeoCoordinate, hours: Double, home: Town
        /// The country that counts as visited.
        let country: String?

        init(_ name: String, _ latitude: Double, _ longitude: Double, hours: Double, home: Town, country: String?) {
            self.name = name
            place = GeoCoordinate(latitude: latitude, longitude: longitude)
            self.hours = hours
            self.home = home
            self.country = country
        }
    }

    /// Rule 7: the date of scanned photos is changed in Apple Photos and Albumist takes it over. Scans of an old holiday all
    /// have the day of the scan first; with their real days, those with a place belong to its trip, and those without one
    /// are offered with it („Vielleicht passend“, E30-90 point 11).
    @Test func aDateChangedInPhotosIsTakenOver() async throws {
        var life = Life()
        life.stay(Self.munich, 0...30, perDay: 2)
        let holiday = life.stay(Self.granada, 40...45)
        life.stay(Self.munich, 50...90, perDay: 2)
        let scans = life.stay(at: nil, Self.munich.timeZone, 700...700, perDay: 16)
        let placed = life.stay(Self.granada, 700...700)
        let analysis = try Self.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.home(Self.munich))
        let before = try await Self.told(analysis)
        #expect(before.tripAlbums == [Set(holiday)], "\(before.text)")

        // The user sets the days of the holiday in Apple Photos.
        let changed = life.builder.assets.map { asset in
            guard let index = (scans + placed).firstIndex(of: asset.id) else { return asset }
            var copy = asset
            copy.creationDate = Life.moment(41 + index / 5, 10 + Double(index % 5) * 2, Self.granada.timeZone)
            copy.modificationDate = LibraryKindTests.now
            return copy
        }
        await analysis.reader.set(assets: changed)
        let after = try await Self.told(analysis)
        #expect(after.tripAlbums == [Set(holiday + placed)], "\(after.text)")
        #expect(after.snapshot.proposals.first { $0.kind == .trip }?.optionalAssetIDs == Set(scans))
        let shown = Dictionary(uniqueKeysWithValues: try await analysis.pipeline.currentFacts().map { ($0.id, $0.asset.creationDate) })
        #expect(changed.allSatisfy { shown[$0.id] == $0.creationDate })
    }

    /// A stop of a flight over the date line: photos at a town at a moment.
    struct Flight: CustomTestStringConvertible, Sendable {
        let name: String
        let stops: [(town: Town, moment: String)]
        /// All days from the first to the last local date (rule 8).
        let days: Int
        let first: LocalDay
        let last: LocalDay
        var testDescription: String { name }
    }

    /// The cases 1 to 6 of `kampagnen/linux/reisetage-v1.json`, 3 to 6 with the days of rule 8.
    static let flights: [Flight] = [
        Flight(name: "east", stops: [(newYork, "2024-05-01T22:30:00Z"), (london, "2024-05-02T06:00:00Z")], days: 2,
               first: LocalDay(year: 2024, month: 5, day: 1), last: LocalDay(year: 2024, month: 5, day: 2)),
        Flight(name: "west", stops: [(london, "2024-05-01T14:00:00Z"), (losAngeles, "2024-05-02T01:30:00Z")], days: 1,
               first: LocalDay(year: 2024, month: 5, day: 1), last: LocalDay(year: 2024, month: 5, day: 1)),
        Flight(name: "the same date twice", stops: [(tokyo, "2024-01-03T08:00:00Z"), (losAngeles, "2024-01-03T18:00:00Z")], days: 1,
               first: LocalDay(year: 2024, month: 1, day: 3), last: LocalDay(year: 2024, month: 1, day: 3)),
        Flight(name: "a date left out", stops: [(losAngeles, "2024-01-02T07:30:00Z"), (tokyo, "2024-01-02T20:00:00Z")], days: 3,
               first: LocalDay(year: 2024, month: 1, day: 1), last: LocalDay(year: 2024, month: 1, day: 3)),
        Flight(name: "back over the date line", stops: [(apia, "2024-02-29T12:00:00Z"), (pagoPago, "2024-02-29T14:00:00Z")], days: 2,
               first: LocalDay(year: 2024, month: 2, day: 29), last: LocalDay(year: 2024, month: 3, day: 1)),
        Flight(name: "forward over the date line", stops: [(pagoPago, "2024-02-29T10:00:00Z"), (apia, "2024-02-29T14:00:00Z")], days: 3,
               first: LocalDay(year: 2024, month: 2, day: 28), last: LocalDay(year: 2024, month: 3, day: 1)),
    ]

    /// Rule 8: over the date line every day from the first to the last date counts, also backwards.
    @Test(arguments: flights)
    func overTheDateLineEveryDayCounts(_ flight: Flight) async throws {
        var life = Life()
        life.stay(Self.munich, -40...(-10), perDay: 2)
        life.stay(Self.munich, 150...190, perDay: 2)
        var ids: [AssetID] = []
        for stop in flight.stops {
            let moment = try #require(ISO8601DateFormatter().date(from: stop.moment))
            ids += (0..<4).map { life.builder.photo(at: moment.addingTimeInterval(Double($0) * 60), stop.town.place, jitterMeters: 100) }
        }
        let analysis = try Self.analysis(life)
        try await analysis.pipeline.setHomeSettings(Self.home(Self.munich, from: -40))
        let told = try await Self.told(analysis)
        #expect(told.tripAlbums == [Set(ids)], "\(told.text)")
        let trip = try #require(told.count.trips.first)
        #expect(told.count.trips.count == 1 && trip.firstDay == flight.first && trip.lastDay == flight.last && trip.days == flight.days,
                "\(trip.firstDay) to \(trip.lastDay), \(trip.days) days")
    }
}
