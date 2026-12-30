import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// „Warst du hier?“ (Fuchs 28.12.2026, E30-173, E30-174): a country with a photo of it that does not count is asked about, never left out in
/// silence; a yes counts it on every screen, a no takes the question away, and neither makes a trip.
@Suite("Countries the passport asks about")
struct OpenCountryTests {
    static let copenhagen = MapFixture.at(55.6761, 12.5683), malmo = MapFixture.at(55.6050, 13.0038), doha = MapFixture.at(25.2731, 51.6081)
    static let bangkok = MapFixture.at(13.7563, 100.5018), atSea = MapFixture.at(43.5, 7.6)

    /// A week in Copenhagen with `extra` photos on the trip, and `loose` ones on none, from the home in Regensburg.
    static func count(_ extra: [AssetFacts] = [], loose: [AssetFacts] = [], home: [AssetFacts] = TravelCountEdgeTests.everyday,
                      _ change: (inout TravelCountInput) -> Void = { _ in }) -> TravelCount {
        let id = AlbumistID("trip")
        let week = MapFixture.burst("cph", count: 12, at: copenhagen, day: "2024-06-03", minutes: 600, country: "DK", town: "Kopenhagen")
        let members = MapFixture.members(week + extra, of: id)
        var input = TravelCountInput(facts: home + members + loose, trips: [MapFixture.trip(id, members)], detectedHome: TravelCountEdgeTests.home,
                                     deviceTimeZone: MapFixture.calendar.timeZone, now: MapFixture.date("2024-12-31"))
        change(&input)
        return TravelCount.make(input)
    }

    static let twoInMalmo = MapFixture.burst("mma", count: 2, at: malmo, day: "2024-06-05", hour: 12, country: "SE", town: "Malmö")

    /// Two photos on a trip are asked about, a yes counts them everywhere, a no takes the question away, and the last photo the country.
    @Test func twoPhotosOnATrip() throws {
        let before = Self.count(Self.twoInMalmo)
        #expect(before.countryCodes == ["DK"] && before.transferCountries.isEmpty)
        let open = try #require(before.openCountries.first)
        #expect(before.openCountries.count == 1 && open.code == "SE" && open.reason == .few && open.first.photos == 2)
        #expect(open.tripIDs == [AlbumistID("trip")] && open.firstDay == LocalDay(year: 2024, month: 6, day: 5))
        #expect(Passport(count: before).trips(askedIn: "SE").map(\.id) == [AlbumistID("trip")] && Passport(count: before).trips(askedIn: "DK").isEmpty)
        #expect(Passport(count: before).asked == before.openCountries)

        let yes = Self.count(Self.twoInMalmo) { $0.countedTransfers = ["SE"] }
        #expect(yes.countryCodes == ["DK", "SE"] && yes.openCountries.isEmpty && yes.trips.count == 1)
        let page = try #require(Passport(count: yes).country("SE"))
        #expect(page.number == 2 && page.days == 1 && !page.isStopover && page.isTapped && page.hasAnswer && page.tripIDs == [AlbumistID("trip")])
        #expect(Passport(count: yes).country("DK")?.isTapped == false && Passport(count: yes).trips(askedIn: "SE").map(\.id) == [AlbumistID("trip")])
        #expect(TravelAtlas(count: yes).countryCodes.contains("SE") && yes.stateCount == 2 && yes.countries(ofTrip: AlbumistID("trip")) == ["DK", "SE"])

        let no = Self.count(Self.twoInMalmo) { $0.declinedCountries = ["SE"] }
        #expect(no.countryCodes == ["DK"] && no.openCountries.map(\.isDeclined) == [true])
        #expect(Passport(count: no).asked.isEmpty && Passport(count: no).declined.map(\.code) == ["SE"])

        // With the last photo taken out the question goes, and so does the counted country (E30-168).
        for tapped in [Set<String>(), ["SE"]] {
            let gone = Self.count(Self.twoInMalmo) { ($0.takenOut, $0.countedTransfers) = ([AlbumistID("trip"): Set(Self.twoInMalmo.map(\.id))], tapped) }
            #expect(gone.countryCodes == ["DK"] && gone.openCountries.isEmpty)
        }
    }

    /// A photo on no trip: asked about, and a yes counts it with its day, without a trip.
    @Test func aPhotoOnNoTrip() throws {
        let loose = MapFixture.burst("sbg", count: 1, at: MapFixture.at(47.8095, 13.0550), day: "2023-08-12", country: "AT", town: "Salzburg")
        let before = Self.count(loose: loose)
        #expect(before.openCountries.map(\.code) == ["AT"] && before.openCountries[0].tripIDs.isEmpty && before.countryCodes == ["DK"])
        let yes = Self.count(loose: loose) { $0.countedTransfers = ["AT"] }, passport = Passport(count: yes), day = LocalDay(year: 2023, month: 8, day: 12)
        let page = try #require(passport.country("AT"))
        #expect(yes.trips == before.trips && page.number == 1 && page.days == 1 && page.tripIDs.isEmpty && page.firstDay == day && page.isTapped)
        #expect(before.openCountries[0].firstDay == day)
        #expect(yes.only(year: 2023).countryCodes == ["AT"] && yes.only(year: 2024).countryCodes == ["DK"])
        #expect(TravelAtlas(count: yes, year: 2023).newCountryCodes == ["AT"] && TravelAtlas(count: yes, year: 2024).newCountryCodes == ["DK"])
    }

    /// Two photos on a trip and an older one on none: a yes is to all three, so the stamp keeps the month the pale one had.
    @Test func aYesIsToAllItsPhotos() throws {
        let older = MapFixture.burst("old", count: 1, at: Self.malmo, day: "2022-03-04", country: "SE", town: "Malmö")
        let march = LocalDay(year: 2022, month: 3, day: 4)
        let before = Self.count(Self.twoInMalmo, loose: older), yes = Self.count(Self.twoInMalmo, loose: older) { $0.countedTransfers = ["SE"] }
        #expect(before.openCountries.map(\.firstDay) == [march] && before.openCountries.first?.first.photos == 3)
        let page = try #require(Passport(count: yes).country("SE")), country = try #require(yes.countries.first { $0.code == "SE" })
        #expect(page.firstDay == march && page.days == 2 && country.photoCount == 3 && country.firstVisit.year == 2022 && yes.countryCodes == ["SE", "DK"])
    }

    /// The yes came first, the trip there later: the stamp keeps its month, every year shows its own photos, and the yes can be taken back
    /// (BEFUNDE Z790, Z793). Without a yes a photo on no trip changes nothing beside a trip.
    @Test func aYesStaysBesideALaterTrip() throws {
        let march = MapFixture.burst("cph-22", count: 1, at: Self.copenhagen, day: "2022-03-04", country: "DK", town: "Kopenhagen")
        let august = MapFixture.burst("cph-23", count: 2, at: Self.copenhagen, day: "2023-08-20", country: "DK", town: "Kopenhagen")
        let plain = Self.count(), silent = Self.count(loose: march + august), yes = Self.count(loose: march + august) { $0.countedTransfers = ["DK"] }
        #expect(Passport(count: silent).countries == Passport(count: plain).countries && !plain.countsByAnswer("DK") && silent.openCountries.isEmpty)
        let page = try #require(Passport(count: yes).country("DK")), before = try #require(Passport(count: plain).country("DK"))
        #expect(page.firstDay == LocalDay(year: 2022, month: 3, day: 4) && page.days == before.days + 2 && page.tripIDs == before.tripIDs)
        #expect(page.hasAnswer && !page.isTapped && !before.hasAnswer && yes.countries.first?.photoCount == 15)
        for (year, photos) in [2022: 1, 2023: 2, 2024: 12] {
            #expect(yes.only(year: year).countries.map(\.photoCount) == [photos], "\(year)")
        }
        #expect(TravelAtlas(count: yes, year: 2022).newCountryCodes == ["DK"] && TravelAtlas(count: yes, year: 2024).newCountryCodes.isEmpty)
        #expect(Passport(count: yes).trips(askedIn: "DK").isEmpty && yes.trips == plain.trips)
        // The stamp of March 2022 is not on the card of the trip of 2024, which had one of its own.
        #expect(Passport(count: plain).countriesByFirstTrip.mapValues(\.code) == [AlbumistID("trip"): "DK"])
        #expect(page.firstTrip == nil && Passport(count: yes).countriesByFirstTrip.isEmpty)
    }

    /// The yes is to photos from after the trip: the trip stays the one that brought the country.
    @Test func aYesToLaterPhotosLeavesTheStampOnTheTrip() throws {
        let later = MapFixture.burst("cph-25", count: 1, at: Self.copenhagen, day: "2024-09-04", country: "DK", town: "Kopenhagen")
        let yes = Self.count(loose: later) { $0.countedTransfers = ["DK"] }, page = try #require(Passport(count: yes).country("DK"))
        #expect(page.hasAnswer && page.firstTrip == AlbumistID("trip") && page.firstDay == LocalDay(year: 2024, month: 6, day: 3))
    }

    /// The globe says what the passport says: it asks, the user said no, or the country counts; and the numbers of a year are the same.
    @Test func theGlobeSaysTheSame() {
        let loose = MapFixture.burst("sbg", count: 1, at: MapFixture.at(47.8095, 13.0550), day: "2024-08-12", country: "AT", town: "Salzburg")
        func globe(_ change: (inout TravelCountInput) -> Void = { _ in }) -> EarthContent {
            EarthContent(count: Self.count(Self.twoInMalmo, loose: loose, change), summary: MapSummary.build(MapInput(facts: [], trips: [])))
        }
        #expect(globe().land("SE") == .asked(code: "SE", isDeclined: false) && globe().land("AT") == .asked(code: "AT", isDeclined: false))
        #expect(globe { $0.declinedCountries = ["SE"] }.land("SE") == .asked(code: "SE", isDeclined: true))
        #expect(globe().land("FR") == .unknown(code: "FR"))
        let yes = globe { $0.countedTransfers = ["SE", "AT"] }
        #expect(yes.land("SE") == .known(code: "SE", trips: 1, isHome: false) && yes.land("AT") == .known(code: "AT", trips: 0, isHome: false))
        #expect(yes.countries(year: nil) == ["DK", "SE", "AT"] && yes.countries(year: 2024) == ["DK", "SE", "AT"] && yes.tripCount(year: 2024) == 1)
    }

    /// A country the user counted himself is no news to celebrate.
    @Test func aYesCelebratesNothing() {
        let yes = Passport(count: Self.count(Self.twoInMalmo) { $0.countedTransfers = ["SE"] })
        let next = PassportMoment.next(yes, stamped: ["DK"], celebrated: true, today: LocalDay(year: 2024, month: 6, day: 20))
        #expect(next.moment == nil && next.stamped == ["DK"])
    }

    /// Hours at an airport: hatched as before, and asked about too.
    @Test func aChangeOfPlanesIsAskedAbout() {
        let id = AlbumistID("trip")
        var photos = MapFixture.burst("doh", count: 4, at: Self.doha, day: "2024-02-10", hour: 18, minutes: 10, country: "QA", town: "Doha")
        photos += MapFixture.burst("bkk", count: 12, at: Self.bangkok, day: "2024-02-12", minutes: 600, country: "TH", town: "Bangkok")
        let count = TravelCountEdgeTests.count(photos)
        #expect(count.transferCountries == ["QA"] && count.openCountries.map(\.code) == ["QA"])
        #expect(count.openCountries.first?.reason == .planes && count.openCountries.first?.tripIDs == [id])
        #expect(TravelCountEdgeTests.count(photos, tapped: ["QA"]).openCountries.isEmpty)
    }

    /// Only from the ship: no visit however many (E30-106 rule 4), but asked about.
    @Test func onlyFromTheWater() throws {
        let ship = MapFixture.burst("sea", count: 6, at: Self.atSea, day: "2024-06-06", hour: 12)
        let offshore = Dictionary(uniqueKeysWithValues: ship.map { ($0.id, "MC") })
        let before = Self.count(ship) { $0.offshore = offshore }
        #expect(before.countryCodes == ["DK"] && before.openCountries.map(\.code) == ["MC"] && before.openCountries.first?.reason == .water)
        #expect(before.trips.first?.mainCountry == "DK")
        #expect(Self.count(ship) { ($0.offshore, $0.countedTransfers) = (offshore, ["MC"]) }.countryCodes == ["DK", "MC"])
        // One photo ashore is few, two and the ship's are too: they are no three ashore.
        let ashore = MapFixture.burst("mc", count: 2, at: MapFixture.at(43.7384, 7.4246), day: "2024-06-06", hour: 15, country: "MC", town: "Monaco")
        let both = Self.count(ship + ashore) { $0.offshore = offshore }
        #expect(both.openCountries.first?.reason == .few && both.openCountries.first?.first.photos == 8)
        // On no trip the same.
        let loose = Self.count(loose: ship) { $0.offshore = offshore }
        #expect(loose.openCountries.first?.reason == .water)
    }

    /// Never asked about: the home country, a former one, a screenshot, a photo in flight, a disputed area.
    @Test func whatIsNeverAskedAbout() {
        var shot = MapFixture.burst("shot", count: 1, at: Self.malmo, day: "2024-06-05", hour: 13, country: "SE")
        shot[0].asset.subtypes = [.screenshot]
        let flown = MapFixture.burst("up", count: 2, at: Self.malmo, day: "2024-06-05", hour: 13, country: "SE")
        let atHome = MapFixture.burst("ber", count: 2, at: MapFixture.at(52.52, 13.405), day: "2024-08-01", country: "DE", town: "Berlin")
        #expect(Self.count(shot, loose: atHome).openCountries.isEmpty)
        #expect(Self.count(flown) { $0.altitudes = Dictionary(uniqueKeysWithValues: flown.map { ($0.id, 10_000.0) }) }.openCountries.isEmpty)
        let vienna = MapFixture.burst("vie", count: 2, at: MapFixture.at(48.2082, 16.3738), day: "2024-08-02", country: "AT", town: "Wien")
        let austria = PlaceComponents(isoCountryCode: "AT", country: "Österreich")
        let former = HomePlace(id: AlbumistID("old"), center: MapFixture.at(48.2082, 16.3738), components: austria)
        let lived = Self.count(loose: vienna) { $0.homeSettings.former = [FormerHome(place: former, from: nil, until: MapFixture.date("2020-01-01"))] }
        #expect(Self.count(loose: vienna).openCountries.map(\.code) == ["AT"] && lived.openCountries.isEmpty)
    }

    /// The pale stamps come after the others, eight to a page.
    @Test func thePagesHaveRoomForThem() {
        let codes = ["SE", "NO", "FI", "PL", "CZ", "AT", "CH", "FR"]
        let few = codes.enumerated().flatMap { index, code in
            MapFixture.burst(code, count: 1, at: Self.malmo, day: "2024-06-0\(index + 1)", country: code)
        }
        let passport = Passport(count: Self.count(loose: few))
        #expect(passport.countries.count == 1 && passport.asked.map(\.code) == codes)
        #expect(passport.pages.filter { if case .stamps = $0 { true } else { false } }.count == 2)
        #expect(passport.asked(on: 0).map(\.code) == Array(codes.prefix(7)) && passport.asked(on: 1).map(\.code) == ["FR"] && passport.asked(on: 2).isEmpty)
    }
}
