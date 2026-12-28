import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// BEFUNDE Z350 (A201 b, E30-136): photos the user took out of a trip („Aus Vorschlag entfernen“) are none of its photos on the map
/// and in its film either, as on its page since #198. The numbers are the target values worked out by hand before this was built
/// (sortly-review/bau-z350/SOLLWERTE.md, cases 1 to 14; rules R1 to R8 in REGEL.md there). Since 28.12.2026 a country or a town without
/// any photo left goes from the passport too (Fuchs, E30-168; sortly-review/z599/SOLLWERTE.md, cases A to K).
@Suite("Photos taken out of a trip")
struct TakenOutPhotosTests {
    typealias Places = MapFixture.Places
    typealias TakenOut = [AlbumistID: Set<AssetID>]

    /// One library: its trips, and the map, the count and the films made of it.
    struct Library {
        var trips: [(Trip, [AssetFacts])]

        func input(_ takenOut: TakenOut = [:]) -> MapInput {
            MapInput(facts: TravelCountTests.everyday + trips.flatMap(\.1), trips: trips.map(\.0), detectedHome: TravelCountTests.home,
                     calendar: MapFixture.calendar, now: MapFixture.date("2024-12-31"), takenOut: takenOut)
        }

        func seen(_ takenOut: TakenOut = [:]) -> Seen { Seen(input(takenOut)) }

        /// The photos of `trip` whose id starts with one of `prefixes`, as entries for that trip.
        func out(of trip: String, _ prefixes: String...) -> TakenOut {
            let ids = trips.flatMap(\.1).map(\.id).filter { id in prefixes.contains { id.rawValue.hasPrefix($0) } }
            return [AlbumistID(trip): Set(ids)]
        }
    }

    /// What one library shows with some photos taken out.
    struct Seen {
        var map: MapSummary
        var count: TravelCount
        var facts: [AlbumistID: [AssetFacts]]

        init(_ input: MapInput) {
            map = MapSummary.build(input)
            count = TravelCount.make(input.countInput)
            facts = MapSummary.factsByTrip(MapSummary.uniqueFacts(input.facts), takenOut: input.takenOut)
        }

        func trip(_ id: String) -> MapTrip? { map.trip(AlbumistID(id)) }
        func counted(_ id: String) -> TravelCount.CountedTrip? { count.trips.first { $0.id == AlbumistID(id) } }

        func photos(_ id: String) -> TripPhotos? {
            trip(id).map { TripPhotos.collect(geometry: $0.geometry, ownFacts: facts[AlbumistID(id)] ?? []) }
        }

        /// "16 Fotos, 2023-06-10 bis 2023-06-11; Lissabon 16; photoStory; Länder -": the trip on the map and in its film.
        func onTheMap(_ id: String) -> String {
            guard let trip = trip(id) else { return "nicht da" }
            let geometry = trip.geometry
            let places = geometry.places.map { "\($0.name ?? "?") \($0.photoCount)" }.joined(separator: ", ")
            let film = TripFilm(geometry: geometry), countries = FilmFacts(trip: trip, places: film.stations.count).countries
            return "\(geometry.photoCount) Fotos, \(geometry.firstDay) bis \(geometry.lastDay); \(places.isEmpty ? "-" : places); "
                + "\(film.kind); Länder \(countries.map(String.init) ?? "-")"
        }

        /// "16 Fotos, 2 Tage ab 2023-06-10 10:00; PT; Lissabon": the trip in the passport.
        func inThePassport(_ id: String) -> String {
            guard let trip = counted(id) else { return "zählt nicht" }
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = MapFixture.utc
            let start = utc.dateComponents([.year, .month, .day, .hour, .minute], from: trip.start)
            let when = String(format: "%04d-%02d-%02d %02d:%02d", start.year ?? 0, start.month ?? 0, start.day ?? 0, start.hour ?? 0, start.minute ?? 0)
            return "\(trip.photoCount) Fotos, \(trip.days) Tage ab \(when); \(trip.countries.keys.sorted().joined(separator: ", ")); "
                + trip.towns.keys.map(\.name).sorted().joined(separator: ", ")
        }

        /// "country:PT 1, region:europe 1": the pins of countries and regions with their counts.
        var countryPins: [String: Int] {
            Dictionary(uniqueKeysWithValues: map.pins.filter { $0.level == .country }.map { ($0.countryKey ?? "?", $0.count) })
        }

        var traveledKilometers: Double { map.numbers.metersTraveled / 1_000 }
        var onSiteKilometers: Double { map.numbers.metersOnSite / 1_000 }
    }

    // MARK: The trips of the target values

    static func trip(_ id: String, _ photos: [AssetFacts]) -> (Trip, [AssetFacts]) {
        let members = MapFixture.members(photos, of: AlbumistID(id))
        return (MapFixture.trip(AlbumistID(id), members), members)
    }

    static func day(_ trip: String, _ day: String, _ at: GeoCoordinate, _ country: String, _ town: String, count: Int = 8) -> [AssetFacts] {
        MapFixture.burst("\(trip)-\(day)", count: count, at: at, day: day, country: country, town: town)
    }

    static let lisbon = TravelCountTests.lisbon
    static let rome = TravelCountTests.rome
    static let portugal = trip("portugal", day("portugal", "2023-06-10", Places.lisbon, "PT", "Lissabon")
        + day("portugal", "2023-06-11", Places.lisbon, "PT", "Lissabon") + day("portugal", "2023-06-13", Places.porto, "PT", "Porto"))
    static let south = trip("sued", day("sued", "2023-06-10", Places.lisbon, "PT", "Lissabon")
        + day("sued", "2023-06-11", Places.lisbon, "PT", "Lissabon") + day("sued", "2023-06-13", Places.rome, "IT", "Rom"))
    static let porto = trip("porto2", day("porto2", "2024-05-05", Places.porto, "PT", "Porto") + day("porto2", "2024-05-06", Places.porto, "PT", "Porto"))

    static func near(_ value: Double, _ expected: Double, within margin: Double = 15) -> Bool { abs(value - expected) <= margin }

    // MARK: The cases

    /// The three trips with nothing taken out: what the cases below start from.
    @Test func theTripsAsTheyAre() {
        let a = Library(trips: [Self.lisbon]).seen(), b = Library(trips: [Self.portugal]).seen(), c = Library(trips: [Self.south]).seen()
        #expect(a.onTheMap("lisbon") == "16 Fotos, 2023-06-10 bis 2023-06-11; Lissabon 16; photoStory; Länder -")
        #expect(b.onTheMap("portugal") == "24 Fotos, 2023-06-10 bis 2023-06-13; Lissabon 16, Porto 8; film; Länder -")
        #expect(c.onTheMap("sued") == "24 Fotos, 2023-06-10 bis 2023-06-13; Lissabon 16, Rom 8; film; Länder 2")
        #expect(a.countryPins == ["PT": 1] && b.countryPins == ["PT": 1] && c.countryPins == ["PT": 1, "IT": 1])
        #expect(Self.near(a.traveledKilometers, 4_081) && Self.near(b.traveledKilometers, 4_153) && Self.near(c.traveledKilometers, 4_694))
        #expect(c.inThePassport("sued") == "24 Fotos, 4 Tage ab 2023-06-10 10:00; IT, PT; Lissabon, Rom")
    }

    /// Case 1: one photo of sixteen.
    @Test func onePhoto() {
        let library = Library(trips: [Self.lisbon]), seen = library.seen(library.out(of: "lisbon", "lisbon-2023-06-10-3"))
        #expect(seen.onTheMap("lisbon") == "15 Fotos, 2023-06-10 bis 2023-06-11; Lissabon 15; photoStory; Länder -")
        #expect(seen.inThePassport("lisbon") == "15 Fotos, 2 Tage ab 2023-06-10 10:00; PT; Lissabon")
        #expect(seen.map.years.first?.photoCount == 15 && seen.countryPins == ["PT": 1])
        #expect(seen.photos("lisbon")?.all.contains(AssetID("lisbon-2023-06-10-3")) == false)
        #expect(seen.photos("lisbon")?.film.count == 15)
    }

    /// Case 2: all photos of one of its places. The place goes from the map, the film and the passport (E30-168, case G).
    @Test func aWholePlace() {
        let library = Library(trips: [Self.portugal]), seen = library.seen(library.out(of: "portugal", "portugal-2023-06-13"))
        #expect(seen.onTheMap("portugal") == "16 Fotos, 2023-06-10 bis 2023-06-11; Lissabon 16; photoStory; Länder -")
        #expect(seen.inThePassport("portugal") == "16 Fotos, 2 Tage ab 2023-06-10 10:00; PT; Lissabon")
        #expect(Self.near(seen.onSiteKilometers, 0, within: 0.3) && Self.near(seen.traveledKilometers, 4_081))
        #expect(seen.map.numbers.record(.northernmost)?.placeName == "Lissabon")
        #expect(seen.counted("portugal")?.covers.keys.map(\.name) == ["Lissabon"], "a photo taken out for the picture to share")
        #expect(seen.map.numbers.cities == 1 && seen.counted("portugal")?.towns.values.sorted() == [16])
    }

    /// Case 3: all photos of its first day: the trip begins a day later, and so does the visit to the country (case H).
    @Test func theWholeFirstDay() {
        let library = Library(trips: [Self.portugal]), seen = library.seen(library.out(of: "portugal", "portugal-2023-06-10"))
        #expect(seen.onTheMap("portugal") == "16 Fotos, 2023-06-11 bis 2023-06-13; Lissabon 8, Porto 8; film; Länder -")
        #expect(seen.inThePassport("portugal") == "16 Fotos, 3 Tage ab 2023-06-11 10:00; PT; Lissabon, Porto")
        #expect(seen.trip("portugal")?.geometry.destinationName == "Lissabon")
        let country = Passport(count: seen.count).country("PT")
        #expect(country?.firstDay.description == "2023-06-11" && country?.days == 3)
        #expect(seen.count.countries.first?.photoCount == 16)
        #expect(seen.map.years.first?.daysAway == 3)
    }

    /// Case 4: all photos of one of two countries: it is nowhere any more, and the numbers of the others move up (cases A and B).
    @Test func aWholeCountry() {
        let library = Library(trips: [Self.south])
        let noRome = library.seen(library.out(of: "sued", "sued-2023-06-13"))
        #expect(noRome.onTheMap("sued") == "16 Fotos, 2023-06-10 bis 2023-06-11; Lissabon 16; photoStory; Länder -")
        #expect(noRome.inThePassport("sued") == "16 Fotos, 2 Tage ab 2023-06-10 10:00; PT; Lissabon")
        #expect(noRome.countryPins == ["PT": 1] && noRome.map.numbers.countries == 1 && noRome.map.countries.map(\.code) == ["PT"])
        #expect(Self.near(noRome.traveledKilometers, 4_081) && noRome.map.numbers.record(.easternmost)?.placeName == "Lissabon")
        #expect(Passport(count: noRome.count).countries.map(\.code) == ["PT"] && noRome.count.countries.first?.photoCount == 16)

        let noLisbon = library.seen(library.out(of: "sued", "sued-2023-06-10", "sued-2023-06-11"))
        #expect(noLisbon.onTheMap("sued") == "8 Fotos, 2023-06-13 bis 2023-06-13; Rom 8; photoStory; Länder -")
        #expect(noLisbon.inThePassport("sued") == "8 Fotos, 1 Tage ab 2023-06-13 10:00; IT; Rom")
        #expect(noLisbon.countryPins == ["IT": 1] && Self.near(noLisbon.traveledKilometers, 1_583))
        let italy = Passport(count: noLisbon.count).countries
        #expect(italy.map(\.code) == ["IT"] && italy.first?.number == 1 && italy.first?.days == 1)
        #expect(noLisbon.counted("sued")?.mainPlace == "Rom", "the passport names a place the trip has no photo of")

    }

    /// Cases C, D and E: as long as one photo of the country is left, it is in the passport, coloured on the map and in the film's number,
    /// with that photo's day. A pin needs a place of three photos as ever.
    @Test(arguments: [2, 1]) func theLastPhotosOfACountry(left: Int) {
        let library = Library(trips: [Self.south]), before = library.seen()
        let seen = library.seen([AlbumistID("sued"): Set((left..<8).map { AssetID("sued-2023-06-13-\($0)") })])
        #expect(seen.onTheMap("sued") == "\(16 + left) Fotos, 2023-06-10 bis 2023-06-13; Lissabon 16; photoStory; Länder 2")
        #expect(seen.inThePassport("sued") == "\(16 + left) Fotos, 4 Tage ab 2023-06-10 10:00; IT, PT; Lissabon, Rom")
        #expect(seen.countryPins == ["PT": 1] && seen.map.countries.map(\.code) == ["PT", "IT"] && seen.map.numbers.countries == 2)
        let italy = Passport(count: seen.count).country("IT")
        #expect(italy?.number == 2 && italy?.firstDay.description == "2023-06-13" && italy?.days == 1)
        #expect(seen.count.countries.map(\.photoCount) == [16, left] && seen.counted("sued")?.towns.values.sorted() == [left, 16].sorted())
        #expect(before.count.countries.map(\.code) == seen.count.countries.map(\.code))
    }

    /// Case I: three photos made it a visit; of two from the start (case J) none is one.
    @Test func whetherItWasAVisitIsToldByAllPhotos() {
        func library(_ count: Int) -> Library { Library(trips: [Self.trip("tag", Self.day("tag", "2023-06-13", Places.rome, "IT", "Rom", count: count))]) }
        let three = library(3)
        #expect(three.seen(three.out(of: "tag", "tag-2023-06-13-1", "tag-2023-06-13-2")).inThePassport("tag") == "1 Fotos, 1 Tage ab 2023-06-13 10:00; IT; Rom")
        #expect(library(2).seen().inThePassport("tag") == "2 Fotos, 1 Tage ab 2023-06-13 10:00; ; ")
    }

    /// Case 4d: another trip still has photos in the country: its pin stands there and counts that trip alone.
    @Test func aWholeCountryOfOneOfTwoTrips() {
        let library = Library(trips: [Self.south, Self.porto]), whole = library.seen()
        let seen = library.seen(library.out(of: "sued", "sued-2023-06-10", "sued-2023-06-11"))
        #expect(whole.countryPins == ["PT": 2, "IT": 1] && seen.countryPins == ["PT": 1, "IT": 1])
        let pin = seen.map.pins.first { $0.id == "country:PT" }
        #expect(pin.map { GeoMath.distance($0.coordinate, Places.porto) < 5_000 } == true && pin?.years == [2024])
        #expect(seen.onTheMap("porto2") == whole.onTheMap("porto2"))
        let passport = Passport(count: seen.count)
        #expect(passport.overview().tripCount == 2 && passport.overview().photoCount == 24 && passport.overview().townCount == 2)
        #expect(passport.country("PT")?.firstDay.description == "2024-05-05" && passport.country("PT")?.days == 2)
        #expect(passport.countries.map(\.code) == ["IT", "PT"])
    }

    /// Case 5: all photos of a trip: it is on no map, plays no film and does not count (R4).
    @Test func allPhotosOfATrip() {
        let library = Library(trips: [Self.lisbon, Self.rome]), seen = library.seen(library.out(of: "lisbon", "lisbon-"))
        #expect(seen.onTheMap("lisbon") == "nicht da" && seen.inThePassport("lisbon") == "zählt nicht")
        #expect(seen.map.trips.map(\.id) == [AlbumistID("rome")] && seen.map.years.map(\.year) == [2024])
        #expect(seen.count.countryCodes == ["IT"] && seen.count.years == [2024] && seen.count.towns.map(\.name) == ["Rom"])
        #expect(Self.near(seen.traveledKilometers, 1_583))
        let both = Library(trips: [Self.lisbon, Self.porto])
        let other = both.seen(both.out(of: "lisbon", "lisbon-"))
        #expect(other.count.countryCodes == ["PT"] && other.count.towns.map(\.name) == ["Porto"])
        #expect(Passport(count: other.count).country("PT")?.firstDay.description == "2024-05-05")
    }

    /// Case 6: all but one photo: the trip is still there, at that photo.
    @Test func allButOnePhoto() throws {
        let library = Library(trips: [Self.lisbon])
        var out = library.out(of: "lisbon", "lisbon-")
        out[AlbumistID("lisbon")]?.remove(AssetID("lisbon-2023-06-11-4"))
        let seen = library.seen(out)
        #expect(seen.onTheMap("lisbon") == "1 Fotos, 2023-06-11 bis 2023-06-11; -; photoStory; Länder -")
        #expect(seen.inThePassport("lisbon") == "1 Fotos, 1 Tage ab 2023-06-11 10:40; PT; Lissabon")
        #expect(seen.countryPins.isEmpty && seen.map.countries.map(\.code) == ["PT"])
        let left = try #require(Self.lisbon.1.first { $0.id == AssetID("lisbon-2023-06-11-4") }?.asset.location)
        #expect(seen.map.pins.first { $0.level == .trip }.map { GeoMath.distance($0.coordinate, left) < 1 } == true)
        #expect(seen.photos("lisbon")?.all == [AssetID("lisbon-2023-06-11-4")])
    }

    /// Case 7: put back („Rückgängig“), everything is as it was; of two steps only the one taken back.
    @Test func putBack() {
        for library in [Library(trips: [Self.south]), Library(trips: [Self.lisbon, Self.rome])] {
            let before = library.seen(), after = library.seen([AlbumistID("sued"): [], AlbumistID("lisbon"): []])
            #expect(after.map == before.map && after.count == before.count && after.facts == before.facts)
        }
        let library = Library(trips: [Self.lisbon])
        #expect(library.seen(library.out(of: "lisbon", "lisbon-2023-06-10-3", "lisbon-2023-06-11")).onTheMap("lisbon")
            == "7 Fotos, 2023-06-10 bis 2023-06-10; Lissabon 7; photoStory; Länder -")
    }

    /// Case 8: taken out of another suggestion (the country's album, another trip): this trip keeps the photo (R6).
    @Test func anotherSuggestionsPhoto() {
        let library = Library(trips: [Self.lisbon, Self.rome]), before = library.seen()
        let photo = AssetID("lisbon-2023-06-10-3")
        for other in ["land-PT", "rome"] {
            let seen = library.seen([AlbumistID(other): [photo]])
            #expect(seen.map == before.map && seen.count == before.count, "\(other)")
        }
        let both = library.seen([AlbumistID("land-PT"): [photo], AlbumistID("lisbon"): [photo]])
        #expect(both.trip("lisbon")?.geometry.photoCount == 15 && both.trip("rome")?.geometry.photoCount == 16)
    }

}

extension TakenOutPhotosTests {
    /// Case 9: photos without a place and at home belong to a trip too; without any other left it is none (R4).
    @Test func photosTheMapDoesNotDraw() {
        let id = "misch"
        var photos = [MapFixture.photo("\(id)-heim-0", at: MapFixture.date("2023-06-09 18:00"), Places.regensburg, country: "DE", atHome: true),
                      MapFixture.photo("\(id)-heim-1", at: MapFixture.date("2023-06-09 18:30"), Places.regensburg, country: "DE", atHome: true)]
        photos += Self.day(id, "2023-06-10", Places.lisbon, "PT", "Lissabon") + Self.day(id, "2023-06-11", Places.lisbon, "PT", "Lissabon")
        photos.append(MapFixture.photo("\(id)-ohne", at: MapFixture.date("2023-06-12 09:00"), nil))
        let library = Library(trips: [Self.trip(id, photos)])
        func seen(_ prefixes: String...) -> [String] {
            var out: TakenOut = [:]
            for prefix in prefixes { out[AlbumistID(id), default: []].formUnion(library.out(of: id, prefix)[AlbumistID(id)] ?? []) }
            let seen = library.seen(out)
            return [seen.onTheMap(id), seen.inThePassport(id), "\(seen.photos(id)?.film.count ?? -1)"]
        }
        #expect(seen() == ["19 Fotos, 2023-06-09 bis 2023-06-12; Lissabon 16; photoStory; Länder -",
                           "19 Fotos, 4 Tage ab 2023-06-10 10:00; PT; Lissabon", "17"])
        #expect(seen("misch-ohne") == ["18 Fotos, 2023-06-09 bis 2023-06-11; Lissabon 16; photoStory; Länder -",
                                       "18 Fotos, 3 Tage ab 2023-06-10 10:00; PT; Lissabon", "16"])
        #expect(seen("misch-heim") == ["17 Fotos, 2023-06-10 bis 2023-06-12; Lissabon 16; photoStory; Länder -",
                                       "17 Fotos, 3 Tage ab 2023-06-10 10:00; PT; Lissabon", "17"])
        #expect(seen("misch-2023") == ["nicht da", "zählt nicht", "-1"])
    }

    /// Case 10: the favourite on the pin and on the picture to share is taken out: the next best follows, never that one.
    @Test func theCover() throws {
        let first = "lisbon-2023-06-10-2", second = "lisbon-2023-06-11-5"
        var lisbon = Self.lisbon
        for index in lisbon.1.indices where [first, second].contains(lisbon.1[index].id.rawValue) { lisbon.1[index].asset.isFavorite = true }
        let library = Library(trips: [lisbon])
        func covers(_ out: [String]) throws -> [String?] {
            let seen = library.seen([AlbumistID("lisbon"): Set(out.map { AssetID($0) })])
            let geometry = try #require(seen.trip("lisbon")).geometry
            return [geometry.places.first?.coverCandidates.first?.rawValue, seen.map.pins.first { $0.level == .country }?.cover?.rawValue,
                    seen.photos("lisbon")?.film.first?.rawValue, seen.count.favoriteCover?.rawValue]
        }
        #expect(try covers([]) == [first, first, first, second])
        #expect(try covers([first]) == [second, second, second, second])
        #expect(try covers([second]) == [first, first, first, first])
        #expect(try covers([first, second]) == ["lisbon-2023-06-10-0", "lisbon-2023-06-10-0", "lisbon-2023-06-10-0", "lisbon-2023-06-11-7"])
    }

    /// Case 11: the same again right afterwards, and with every photo listed twice in another order.
    @Test func aSecondRun() {
        let library = Library(trips: [Self.south]), out = library.out(of: "sued", "sued-2023-06-13")
        let input = library.input(out), once = MapSummary.build(input)
        #expect(MapSummary.build(input, previous: once) == once)
        var twice = input
        twice.facts = Array((input.facts + input.facts).reversed())
        #expect(MapSummary.build(twice) == once && TravelCount.make(twice.countInput) == TravelCount.make(input.countInput))
    }

    /// Case 12: too few photos left for a place: the trip stays, without a place; the country it has been in stays in the passport as
    /// long as one is left, where a trip of two photos from the start brings none.
    @Test func tooFewForAPlace() {
        func library(_ count: Int) -> Library {
            Library(trips: [Self.trip("tag", Self.day("tag", "2023-06-10", Places.lisbon, "PT", "Lissabon", count: count))])
        }
        let four = library(4), seen = four.seen(four.out(of: "tag", "tag-2023-06-10-2", "tag-2023-06-10-3"))
        #expect(four.seen().onTheMap("tag") == "4 Fotos, 2023-06-10 bis 2023-06-10; Lissabon 4; photoStory; Länder -")
        #expect(seen.onTheMap("tag") == "2 Fotos, 2023-06-10 bis 2023-06-10; -; photoStory; Länder -")
        #expect(seen.inThePassport("tag") == "2 Fotos, 1 Tage ab 2023-06-10 10:00; PT; Lissabon" && seen.countryPins.isEmpty)
        #expect(library(2).seen().inThePassport("tag") == "2 Fotos, 1 Tage ab 2023-06-10 10:00; ; ")
    }

    /// Case 13: a trip over New Year without its first day is one of the new year, and so is its stamp.
    @Test func aTripOverNewYear() {
        let library = Library(trips: [Self.trip("silvester", Self.day("silvester", "2023-12-31", Places.lisbon, "PT", "Lissabon")
            + Self.day("silvester", "2024-01-01", Places.lisbon, "PT", "Lissabon"))])
        let seen = library.seen(library.out(of: "silvester", "silvester-2023-12-31"))
        #expect(library.seen().map.years.first?.year == 2023)
        #expect(seen.onTheMap("silvester") == "8 Fotos, 2024-01-01 bis 2024-01-01; Lissabon 8; photoStory; Länder -")
        #expect(seen.inThePassport("silvester") == "8 Fotos, 1 Tage ab 2024-01-01 10:00; PT; Lissabon")
        #expect(seen.map.years.filter { !$0.tripIDs.isEmpty }.map(\.year) == [2024] && seen.count.years == [2024])
        #expect(Passport(count: seen.count).country("PT")?.firstDay.description == "2024-01-01")
    }

    /// Case 14: only the change of planes is left: whether it was one is told by all photos (R2, L1), so Qatar is no visited country, and
    /// Thailand is none any more.
    @Test func onlyTheChangeOfPlanesIsLeft() {
        let doha = MapFixture.at(25.2731, 51.6081), bangkok = MapFixture.at(13.7563, 100.5018)
        let photos = MapFixture.burst("doh", count: 3, at: doha, day: "2024-02-10", hour: 18, minutes: 30, country: "QA", town: "Doha")
            + MapFixture.burst("bkk-1", count: 8, at: bangkok, day: "2024-02-12", country: "TH", town: "Bangkok")
            + MapFixture.burst("bkk-2", count: 8, at: bangkok, day: "2024-02-18", country: "TH", town: "Bangkok")
        let library = Library(trips: [Self.trip("bangkok", photos)]), seen = library.seen(library.out(of: "bangkok", "bkk-"))
        #expect(seen.onTheMap("bangkok") == "3 Fotos, 2024-02-10 bis 2024-02-10; Doha 3; photoStory; Länder -")
        #expect(seen.inThePassport("bangkok") == "3 Fotos, 1 Tage ab 2024-02-10 18:00; ; ")
        #expect(seen.count.transferCountries == ["QA"] && seen.map.transferCountries == ["QA"] && seen.countryPins.isEmpty)
        #expect(seen.counted("bangkok")?.mainPlace == "Doha" && Self.near(seen.traveledKilometers, 8_618))
    }

    /// The map draws the count it is given; one made before the photos were taken out (until the next refresh) does not bring them
    /// back on the map, and a trip without any left is not on it.
    @Test func aCountMadeBefore() {
        let library = Library(trips: [Self.lisbon, Self.rome]), before = library.seen().count
        var input = library.input(library.out(of: "lisbon", "lisbon-2023-06-10"))
        input.count = before
        #expect(MapSummary.build(input).trip(AlbumistID("lisbon"))?.geometry.photoCount == 8)
        input.takenOut = library.out(of: "lisbon", "lisbon-")
        #expect(MapSummary.build(input).trips.map(\.id) == [AlbumistID("rome")])
    }

    /// Any photos of any trips of a made-up library taken out: map, film and passport agree on the trip's photos and days, no photo
    /// taken out is anywhere on them, a country and a town are there exactly while the trip has a photo of them left, and put back all is as
    /// before.
    @Test(arguments: 1...12) func anyPhotosOfAnyTrips(seed: Int) {
        var random = MapRandom(seed: UInt64(seed))
        let library = Library(trips: [Self.portugal, Self.south, Self.rome, Self.porto])
        var out: TakenOut = [:]
        for (trip, facts) in library.trips {
            let share = random.next() % 5
            let chosen = facts.filter { _ in random.next() % 5 < share }.map(\.id)
            if !chosen.isEmpty { out[trip.id] = Set(chosen) }
        }
        let before = library.seen(), seen = library.seen(out), gone = out.values.reduce(into: Set<AssetID>()) { $0.formUnion($1) }
        for (trip, facts) in library.trips {
            let still = facts.filter { !gone.contains($0.id) }, left = still.map(\.id), id = trip.id.rawValue
            guard !left.isEmpty else {
                #expect(seen.trip(id) == nil && seen.counted(id) == nil)
                continue
            }
            #expect(seen.trip(id)?.geometry.photoCount == left.count && seen.counted(id)?.photoCount == left.count, "\(id)")
            #expect(seen.trip(id)?.geometry.days == seen.counted(id)?.days, "\(id)")
            #expect(Set(seen.photos(id)?.all ?? []) == Set(left), "\(id)")
            func count<Key: Hashable>(_ keys: [Key?]) -> [Key: Int] { keys.compactMap { $0 }.reduce(into: [:]) { $0[$1, default: 0] += 1 } }
            #expect(seen.counted(id)?.countries.mapValues(\.photos) == count(still.map { $0.gpsPlace?.isoCountryCode }), "\(id)")
            let towns = Dictionary(uniqueKeysWithValues: (seen.counted(id)?.towns ?? [:]).map { ($0.key.name, $0.value) })
            #expect(towns == count(still.map { $0.gpsPlace?.locality }), "\(id)")
            #expect(seen.trip(id)?.countries == seen.counted(id)?.countries.keys.sorted(), "\(id): the film's end")
        }
        let shown = seen.map.pins.compactMap(\.cover) + seen.map.trips.flatMap { $0.geometry.places.flatMap(\.coverCandidates) }
            + seen.count.trips.flatMap { $0.covers.values.map(\.id) }
        #expect(gone.isDisjoint(with: shown))
        #expect(library.seen().map == before.map)
    }
}
