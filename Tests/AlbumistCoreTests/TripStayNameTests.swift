import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A trip abroad is named after the places the user really was at (Fuchs 30.12.2026, E30-223, BEFUNDE Z795). The places are made up or
/// large cities; the names expected were written down with the order (A269), before the rule was built.
@Suite("Trips abroad are named after where one stayed (E30-223)")
struct TripStayNameTests {
    /// Photos of one place on one day after another.
    struct Stop: Sendable {
        var town: PlaceComponents, spot: GeoCoordinate, days: ClosedRange<Int>, perDay: Int
    }

    static func town(_ code: String, _ country: String, _ region: String?, _ name: String?, water: String? = nil) -> PlaceComponents {
        PlaceComponents(isoCountryCode: code, country: country, administrativeArea: region, locality: name, inlandWater: water)
    }

    static func spot(_ latitude: Double, _ longitude: Double) -> GeoCoordinate { GeoCoordinate(latitude: latitude, longitude: longitude) }
    /// So many kilometres north of Rom.
    static func north(_ kilometers: Double) -> GeoCoordinate { spot(41.9 + kilometers / 111.195, 12.48) }

    static let rom = town("IT", "Italien", "Musterregion", "Rom"), vatikan = town("VA", "Vatikan", nil, "Vatikanstadt")
    static let strand = town("IT", "Italien", "Abruzzen", "Musterstrand"), strandSpot = spot(42.8, 13.95)

    static func at(_ town: PlaceComponents, _ spot: GeoCoordinate, _ days: ClosedRange<Int>, _ perDay: Int) -> Stop {
        Stop(town: town, spot: spot, days: days, perDay: perDay)
    }

    /// The name by the rule for trips abroad alone (nil: as before), and the one the trip gets.
    static func names(_ stops: [Stop], kind: TripKind = .vacation, home: String = "de", language: TitleLanguage = .german,
                      without: Bool = false) -> (rule: String?, trip: String?) {
        // In the order of time: by day, on one day in the order of the stops.
        let photos = stops.enumerated().flatMap { index, stop in
            stop.days.flatMap { day in Array(repeating: (day: day, index: index, stop: stop), count: stop.perDay) }
        }.enumerated().sorted { ($0.element.day, $0.element.index, $0.offset) < ($1.element.day, $1.element.index, $1.offset) }.map(\.element)
        let places = photos.map(\.stop.town), coordinates = photos.map { without ? nil : $0.stop.spot }
        let isHome = { (key: PlaceKey) in key.path == home }
        let rule = ProposalEngine.stayedAt(places, coordinates: coordinates, days: photos.map(\.day), kind: kind, isHome: isHome)
        return (rule, rule ?? ProposalEngine.primaryPlaceName(places, coordinates: coordinates, kind: kind, labels: Labels(language), atHomeByTowns: true,
                                                              isHome: isHome).0)
    }

    static func name(_ stops: [Stop], kind: TripKind = .vacation) -> String? { names(stops, kind: kind).trip }

    // MARK: One place

    /// Many photos at the Vatikan: named after the region before.
    @Test func aCityStateInTheTownIsTheTown() {
        let trip = [Self.at(Self.rom, Self.north(0), 1...5, 11), Self.at(Self.vatikan, Self.spot(41.902, 12.453), 2...4, 15)]
        #expect(Self.name(trip) == "Rom")
        // On five days of the trip and with nearly as many photos: no second place.
        #expect(Self.name([Self.at(Self.rom, Self.north(0), 1...5, 11), Self.at(Self.vatikan, Self.spot(41.902, 12.453), 1...5, 10)]) == "Rom")
    }

    @Test func aSuburbAcrossTheBorderIsTheTown() {
        let genf = Self.town("CH", "Schweiz", "Genf", "Genf"), vorort = Self.town("FR", "Frankreich", "Auvergne-Rhône-Alpes", "Mustervorort")
        #expect(Self.name([Self.at(genf, Self.spot(46.204, 6.143), 1...4, 10), Self.at(vorort, Self.spot(46.19, 6.24), 1...4, 8)]) == "Genf")
    }

    @Test func fifteenKilometresCountForTheTown() {
        let vorort = Self.town("IT", "Italien", "Umbrien", "Musterort")
        // 55 % in the town itself: only with its surroundings it holds the 60 %.
        func trip(_ kilometers: Double) -> String? {
            Self.names([Self.at(Self.rom, Self.north(0), 1...4, 11), Self.at(vorort, Self.north(kilometers), 5...5, 36)]).rule
        }
        #expect(trip(14.9) == "Rom")
        #expect(trip(15.2) == nil)
    }

    @Test func aDayOutIsNoPlaceOfItsOwn() {
        let suburb = Self.town("IT", "Italien", "Musterregion", "Beispielau"), neapel = Self.town("IT", "Italien", "Kampanien", "Neapel")
        #expect(Self.name([Self.at(Self.rom, Self.north(0), 1...4, 15), Self.at(suburb, Self.north(28), 3...3, 30)]) == "Rom")
        // Far away, with a fifth of the photos: still Rom. With more it is named as before.
        let far = Self.spot(40.85, 14.27)
        #expect(Self.names([Self.at(Self.rom, Self.north(0), 1...4, 20), Self.at(neapel, far, 3...3, 20)]).rule == "Rom")
        let more = Self.names([Self.at(Self.rom, Self.north(0), 1...4, 20), Self.at(neapel, far, 3...3, 21)])
        #expect(more.rule == nil && more.trip == "Italien")
    }

    // MARK: Two places

    /// A week in Rom and three days at the sea with a few photos: „a small second place is fine“.
    @Test func aTownAndTheSeaAreBothTheName() {
        #expect(Self.name([Self.at(Self.rom, Self.north(0), 1...7, 20), Self.at(Self.strand, Self.strandSpot, 8...10, 4)]) == "Rom & Musterstrand")
        // In the order they were visited, not by the number of photos.
        #expect(Self.name([Self.at(Self.strand, Self.strandSpot, 1...3, 4), Self.at(Self.rom, Self.north(0), 4...9, 20)]) == "Musterstrand & Rom")
        // There and back again.
        #expect(Self.name([Self.at(Self.rom, Self.north(0), 1...2, 5), Self.at(Self.strand, Self.strandSpot, 3...7, 9),
                           Self.at(Self.rom, Self.north(0), 8...8, 5)]) == "Rom & Musterstrand")
        // The Vatikan counts for Rom here too.
        #expect(Self.name([Self.at(Self.rom, Self.north(0), 1...4, 6), Self.at(Self.vatikan, Self.spot(41.902, 12.453), 2...3, 11),
                           Self.at(Self.strand, Self.strandSpot, 5...8, 6)]) == "Rom & Musterstrand")
    }

    @Test func twoDaysAndEightTenthsOfThePhotos() {
        let siena = Self.town("IT", "Italien", "Toskana", "Siena")
        func trip(sea: ClosedRange<Int>, siena count: Int) -> String? {
            Self.names([Self.at(Self.rom, Self.north(0), 1...4, 10), Self.at(siena, Self.spot(43.32, 11.33), 5...5, count),
                        Self.at(Self.strand, Self.strandSpot, sea, 40 / sea.count)]).rule
        }
        #expect(trip(sea: 6...7, siena: 20) == "Rom & Musterstrand")
        #expect(trip(sea: 6...7, siena: 21) == nil, "79 % at the two")
        #expect(trip(sea: 6...6, siena: 20) == nil, "one day at the sea")
    }

    @Test func twoPlacesInOneRegionAreTheRegion() {
        let cagliari = Self.town("IT", "Italien", "Sardinien", "Cagliari"), alghero = Self.town("IT", "Italien", "Sardinien", "Alghero")
        let trip = [Self.at(cagliari, Self.spot(39.22, 9.12), 1...4, 10), Self.at(alghero, Self.spot(40.56, 8.32), 5...8, 10)]
        #expect(Self.name(trip) == "Sardinien")
        // Of two regions, but the photos do not say which: as before too.
        let unknown = Self.town("IT", "Italien", nil, "Alghero")
        #expect(Self.names([trip[0], Self.at(unknown, Self.spot(40.56, 8.32), 5...8, 10)]).rule == nil)
    }

    @Test func threePlacesAreNamedAsBefore() {
        let florenz = Self.town("IT", "Italien", "Toskana", "Florenz")
        let trip = Self.names([Self.at(Self.rom, Self.north(0), 1...3, 10), Self.at(florenz, Self.spot(43.77, 11.26), 4...5, 10),
                               Self.at(Self.strand, Self.strandSpot, 6...8, 10)])
        #expect(trip.rule == nil && trip.trip == "Italien")
        // The third with two photos on two days: it was a stay too.
        #expect(Self.names([Self.at(Self.rom, Self.north(0), 1...3, 10), Self.at(florenz, Self.spot(43.77, 11.26), 4...5, 1),
                            Self.at(Self.strand, Self.strandSpot, 6...8, 10)]).rule == nil)
    }

    @Test func aNewTownEveryDayIsNamedAsBefore() {
        let tour = (1...8).map { day in Self.at(Self.town("IT", "Italien", "Region \(day)", "Ort \(day)"), Self.north(Double(day) * 60), day...day, 10) }
        let trip = Self.names(tour)
        #expect(trip.rule == nil && trip.trip == "Italien")
        // A road trip, even one of two places.
        let two = [Self.at(Self.rom, Self.north(0), 1...4, 10), Self.at(Self.strand, Self.strandSpot, 5...8, 10)]
        #expect(Self.names(two, kind: .roadTrip).rule == nil && Self.name(two, kind: .roadTrip) == "Italien-Roadtrip")
    }

    @Test func aNameIsAtMostTwentyFourCharacters() {
        func two(_ first: String, _ second: String, _ photos: Int) -> String? {
            Self.name([Self.at(Self.town("AT", "Österreich", "Salzburg", first), Self.spot(47.35, 13.2), 1...3, 10),
                       Self.at(Self.town("AT", "Österreich", "Wien", second), Self.spot(48.2, 16.37), 4...6, photos)])
        }
        #expect(two("Musterstadt", "Beispielau", 5) == "Musterstadt & Beispielau")
        #expect(two("Musterstadt", "Beispielaue", 5) == "Musterstadt")
        #expect(two("Musterstadt", "Beispielaue", 15) == "Beispielaue")
        // Said short, as at home (E30-171).
        #expect(two("Musterhofen im Pongau", "Wien", 5) == "Musterhofen & Wien")
    }

    /// Counted on real libraries before it was built in (30.12.2026): in these cases the name of before said more.
    @Test func whereTheNameOfBeforeSaidMore() {
        // An island of 25 km: everything lies near every town, and none has a third of the photos.
        let towns = (["Nord", "Ost", "Mitte", "West"] as [String]).map { Self.town("MT", "Malta", $0, "Ort \($0)") }
        let island = [Self.at(towns[0], Self.spot(35.90, 14.51), 1...4, 5), Self.at(towns[1], Self.spot(35.89, 14.44), 1...4, 4),
                      Self.at(towns[2], Self.spot(35.85, 14.45), 1...4, 4), Self.at(towns[3], Self.spot(35.92, 14.41), 1...4, 4)]
        #expect(Self.names(island).rule == nil && Self.name(island) == "Malta")
        #expect(Self.names([Self.at(towns[0], Self.spot(35.90, 14.51), 1...4, 6)] + island.dropFirst()).rule == "Ort Nord", "a third")
        // A few photos on two days on the way: no second place.
        func trip(_ perDay: Int) -> String? {
            Self.name([Self.at(Self.rom, Self.north(0), 1...8, perDay), Self.at(Self.strand, Self.strandSpot, 9...10, 1)])
        }
        #expect(trip(9) == "Rom")
        #expect(trip(8) == "Rom & Musterstrand", "3 %")
        // Two countries with names too long for one title: both, as before, never one of the two alone.
        let two = [Self.at(Self.town("FR", "Frankreich", "Musterregion", "Beispielstadt-sur-Mer"), Self.spot(48.9, 2.27), 1...4, 5),
                   Self.at(Self.town("SE", "Schweden", "Stockholm", "Stockholm"), Self.spot(59.33, 18.07), 5...7, 5)]
        #expect(Self.names(two).rule == nil && Self.name(two) == "Beispielstadt-sur-Mer & Stockholm")
    }

    /// Found by the check (30.12.2026): one photo at the airport on the way out and one on the way back made it a second place.
    @Test func aStopOnTheWayThereAndBackIsNoPlace() {
        let airport = Self.town("IT", "Italien", "Musterland", "Musterflughafen"), atHome = Self.town("DE", "Deutschland", "Bayern", "Musterhausen")
        func trip(_ stop: PlaceComponents, _ spot: GeoCoordinate, _ photos: Int, rom perDay: Int) -> String? {
            Self.name([Self.at(stop, spot, 1...1, photos), Self.at(Self.rom, Self.north(0), 1...4, perDay), Self.at(stop, spot, 4...4, photos)])
        }
        for perDay in [6, 10, 15] {
            #expect(trip(airport, Self.north(18), 1, rom: perDay) == "Rom")
            #expect(trip(atHome, Self.spot(48.35, 11.79), 1, rom: perDay) == "Rom")
        }
        #expect(trip(airport, Self.north(18), 2, rom: 30) == "Rom")
        // Where one looked around on both days it is a place: a tenth of the photos.
        #expect(trip(airport, Self.north(18), 2, rom: 9) == "Musterflughafen & Rom")
        // Nor does it make a third place out of two.
        #expect(Self.name([Self.at(airport, Self.north(18), 1...1, 1), Self.at(Self.rom, Self.north(0), 1...4, 10),
                           Self.at(Self.strand, Self.strandSpot, 5...8, 10), Self.at(airport, Self.north(18), 8...8, 1)]) == "Rom & Musterstrand")
        let few = Self.town("IT", "Italien", "Umbrien", "Drittort")
        #expect(Self.name([Self.at(Self.rom, Self.north(0), 1...5, 20), Self.at(few, Self.north(60), 5...6, 1),
                           Self.at(Self.strand, Self.strandSpot, 6...9, 20)]) == "Rom & Musterstrand")
    }

    /// Found by the check: the place with 60 % was only looked for at the town with most photos of its own.
    @Test func theTownWithItsSurroundingsCountsAsAWhole() {
        let village = Self.town("IT", "Italien", "Umbrien", "Musterdorf")
        #expect(Self.name([Self.at(Self.rom, Self.north(0), 1...2, 17), Self.at(Self.vatikan, Self.spot(41.902, 12.453), 1...2, 14),
                           Self.at(village, Self.north(28), 3...3, 36)]) == "Rom")
    }

    /// Found by the check: one day with many photos in the city state or a park named the whole trip.
    @Test func aDayOutNextDoorDoesNotNameTheTown() {
        let park = Self.town("IT", "Italien", "Musterregion", "Musterpark"), vatikan = Self.spot(41.902, 12.453)
        #expect(Self.name([Self.at(Self.rom, Self.north(0), 1...3, 12), Self.at(Self.vatikan, vatikan, 2...2, 40)]) == "Rom")
        #expect(Self.name([Self.at(Self.rom, Self.north(0), 1...5, 12), Self.at(Self.vatikan, vatikan, 2...2, 61)]) == "Rom")
        #expect(Self.name([Self.at(Self.rom, Self.north(0), 1...4, 10), Self.at(park, Self.north(12), 3...3, 41)]) == "Rom")
        #expect(Self.name([Self.at(Self.rom, Self.north(0), 1...4, 10), Self.at(Self.vatikan, vatikan, 2...2, 45),
                           Self.at(Self.strand, Self.strandSpot, 5...7, 10)]) == "Rom & Musterstrand")
        // On nearly as many days the one with most photos names it: a hotel in a suburb does not.
        #expect(Self.name([Self.at(Self.rom, Self.north(0), 1...4, 20), Self.at(park, Self.north(12), 1...5, 10)]) == "Rom")
    }

    /// One evening past midnight is no second day.
    @Test func anEveningPastMidnightIsOneDay() {
        let evening = Fixture.date("2026-05-04 23:30"), late = Fixture.date("2026-05-05 03:30"), morning = Fixture.date("2026-05-05 04:30")
        #expect(ProposalEngine.stayDay(evening) == ProposalEngine.stayDay(late) && ProposalEngine.stayDay(late) + 1 == ProposalEngine.stayDay(morning))
    }

    /// Twenty thousand photos in four hundred towns: found by the check, it took longer the more towns there were.
    @Test func aHugeTripIsNamedInTime() {
        let towns = (0..<400).map { Self.town("IT", "Italien", "Region \($0 % 20)", "Ort \($0)") }
        let spots = (0..<400).map { Self.spot(30 + Double($0 % 50) * 0.5, -10 + Double($0 / 50) * 0.7) }
        let photos = Array(0..<20_000), start = ContinuousClock.now
        #expect(ProposalEngine.stayedAt(photos.map { towns[$0 / 50] }, coordinates: photos.map { spots[$0 / 50] }, days: photos.map { $0 / 500 },
                                        kind: .vacation, isHome: { _ in false }) == nil)
        print("trip of 20,000 photos in 400 towns named in \(ContinuousClock.now - start)")
    }

    @Test func twoPlacesOfOneNameAreSaidOnce() {
        let canada = Self.town("CA", "Kanada", "British Columbia", "Victoria"), seychelles = Self.town("SC", "Seychellen", nil, "Victoria")
        #expect(Self.name([Self.at(canada, Self.spot(48.43, -123.37), 1...3, 10), Self.at(seychelles, Self.spot(-4.62, 55.45), 5...8, 10)]) == "Victoria")
    }

    /// Two countries are two regions, also where one has none (a city state, a small island, a disputed area).
    @Test func twoCountriesAreTwoPlaces() {
        let singapur = Self.town("SG", "Singapur", nil, "Singapur"), ubud = Self.town("ID", "Indonesien", "Bali", "Ubud")
        #expect(Self.name([Self.at(singapur, Self.spot(1.29, 103.85), 1...2, 5), Self.at(ubud, Self.spot(-8.51, 115.26), 3...9, 10)]) == "Singapur & Ubud")
        let disputed = PlaceComponents(country: "Musterland", locality: "Musterhafen", disputedArea: "7")
        #expect(Self.name([Self.at(disputed, Self.spot(35.2, 33.4), 1...3, 5), Self.at(Self.rom, Self.north(0), 4...9, 10)]) == "Musterhafen & Rom")
    }

    // MARK: What stays

    @Test func atHomeOnALakeAndWithoutTowns() {
        let dresden = Self.town("DE", "Deutschland", "Sachsen", "Dresden"), ulm = Self.town("DE", "Deutschland", "Baden-Württemberg", "Ulm")
        let home = [Self.at(dresden, Self.spot(51.05, 13.74), 1...3, 10), Self.at(ulm, Self.spot(48.4, 9.99), 4...6, 10)]
        #expect(Self.names(home).rule == nil && Self.name(home) == "Dresden & Ulm")
        // The same trip of someone who lives in Italy is one abroad.
        #expect(Self.names(home, home: "it").rule == "Dresden & Ulm")
        let lake = Self.town("IT", "Italien", "Venetien", "Musterdorf", water: "Gardasee")
        let onTheLake = [Self.at(lake, Self.spot(45.76, 10.81), 1...4, 8), Self.at(Self.rom, Self.north(0), 5...6, 8)]
        #expect(Self.names(onTheLake).rule == nil && Self.name(onTheLake) == "Gardasee")
        #expect(Self.names([]).rule == nil)
    }

    /// Before the night the towns of many photos are not known: the name comes with them, and nothing is guessed from a few.
    @Test func aFewTownNamesSayNothingYet() {
        let open = Self.town("IT", "Italien", "Musterregion", nil)
        func trip(known: Int) -> [Stop] { [Self.at(Self.vatikan, Self.spot(41.902, 12.453), 1...1, known), Self.at(open, Self.north(0), 1...5, 4)] }
        #expect(Self.names(trip(known: 5)).rule == nil)
        #expect(Self.names([Self.at(Self.rom, Self.north(0), 1...1, 20), Self.at(open, Self.north(2), 1...5, 4)]).rule == "Rom")
    }

    /// Without coordinates only the towns' own photos count for them.
    @Test func withoutCoordinatesTheNamesDecide() {
        let trip = [Self.at(Self.rom, Self.north(0), 1...5, 11), Self.at(Self.vatikan, Self.spot(41.902, 12.453), 3...3, 45)]
        #expect(Self.names(trip).rule == "Rom")
        #expect(Self.names(trip, without: true).rule == nil)
        let few = [Self.at(Self.rom, Self.north(0), 1...5, 8), Self.at(Self.vatikan, Self.spot(41.902, 12.453), 3...3, 10)]
        #expect(Self.names(few, without: true).rule == "Rom")
    }

    /// However many towns: a trip of 5,000 photos in 500 towns is named at once.
    @Test func aTripOfManyTownsIsNamedQuickly() {
        let tour = (0..<500).map { index in
            Self.at(Self.town("IT", "Italien", "Region \(index % 20)", "Ort \(index)"), Self.spot(36 + Double(index % 25) * 0.4, 7 + Double(index / 25) * 0.5),
                    (index / 10 + 1)...(index / 10 + 1), 10)
        }
        let clock = ContinuousClock(), start = clock.now
        #expect(Self.names(tour).rule == nil)
        #expect(clock.now - start < .seconds(5))
    }
}

/// The same through the suggestions: only the name of a trip changes.
extension ProposalCurationRuleTests {
    static let vatikanSpot = GeoCoordinate(latitude: 41.9022, longitude: 12.4533)
    var romeAndTheSea: [(GeoCoordinate, PlaceComponents)] {
        places + [(Self.vatikanSpot, place("VA", "Vatikan", nil, "Vatikanstadt")), (TripStayNameTests.strandSpot, TripStayNameTests.strand)]
    }

    /// Two trips to Rom in one month, one with the Vatikan and one with the sea.
    @Test func aTripsNameFollowsItsPlacesAndNothingElse() throws {
        var lib = everydayLibrary(away: [("2025-05-02", "2025-05-06"), ("2025-05-20", "2025-05-26")])
        for (from, to) in [("2025-05-02", "2025-05-06"), ("2025-05-20", "2025-05-22")] {
            _ = trip(&lib, Fixture.Places.rome, from: from, to: to, perDay: 6)
            _ = trip(&lib, Self.vatikanSpot, from: from, to: to, perDay: 5)
        }
        _ = trip(&lib, TripStayNameTests.strandSpot, from: "2025-05-23", to: "2025-05-26", perDay: 6)
        let analysis = analysis(lib, places: romeAndTheSea)
        let trips = germanEngine().proposals(for: analysis).filter { $0.kind == .trip }
        #expect(trips.map(\.title).sorted() == ["Rom & Musterstrand, Mai 2025", "Rom, Mai 2025"])
        #expect(trips.allSatisfy { $0.folderPath == ["Reisen", "Italien"] })
        // The place the trip is of stays what it was: with it the album of repeated trips and what was said of the town.
        #expect(trips.first { $0.title == "Rom, Mai 2025" }?.placeKeys.first?.level != .locality)
        #expect(germanEngine().proposals(for: analysis).map(\.title) == germanEngine().proposals(for: analysis).map(\.title))
        let english = germanEngine { $0.titleLanguage = .english }.proposals(for: analysis).filter { $0.kind == .trip }.map(\.title)
        #expect(english.sorted() == ["Rom & Musterstrand, May 2025", "Rom, May 2025"])
    }

    /// Twice the same name in one month: both name their days.
    @Test func twoTripsOfOneNameNameTheirDays() {
        let away = [("2025-05-02", "2025-05-06"), ("2025-05-20", "2025-05-24")]
        var lib = everydayLibrary(away: away)
        for (from, to) in away {
            _ = trip(&lib, Fixture.Places.rome, from: from, to: to, perDay: 6)
            _ = trip(&lib, Self.vatikanSpot, from: from, to: to, perDay: 5)
        }
        let titles = Set(germanEngine().proposals(for: analysis(lib, places: romeAndTheSea)).filter { $0.kind == .trip }.map(\.title))
        #expect(titles == ["Rom, 2.–6. Mai 2025", "Rom, 20.–24. Mai 2025"])
    }
}
