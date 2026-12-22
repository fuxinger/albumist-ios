import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

@Suite("Travel atlas")
struct TravelAtlasTests {
    func fact(_ n: Int, country: String, city: String?, day: Int, trip: AlbumistID?) -> AssetFacts {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = calendar.date(from: DateComponents(year: 2023, month: 7, day: day, hour: 12))!
        return AssetFacts(
            asset: AssetSnapshot(id: AssetID("a\(n)"), creationDate: date),
            place: PlaceComponents(isoCountryCode: country, country: country, locality: city),
            tripID: trip,
            contentKnown: true
        )
    }

    @Test func countsCountriesCitiesAndTrips() {
        let rome = AlbumistID("trip-rome"), paris = AlbumistID("trip-paris")
        var facts: [AssetFacts] = []
        for i in 0..<5 { facts.append(fact(i, country: "DE", city: "München", day: 1, trip: nil)) }
        for i in 5..<15 { facts.append(fact(i, country: "IT", city: "Rom", day: 3 + (i - 5) % 6, trip: rome)) }
        for i in 15..<19 { facts.append(fact(i, country: "FR", city: "Paris", day: 20, trip: paris)) }
        facts.append(fact(99, country: "AT", city: "Wien", day: 25, trip: nil)) // below minimum
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let atlas = TravelAtlas.compute(facts: facts, calendar: utc)
        #expect(atlas.countryCodes == ["DE", "IT", "FR"])
        #expect(atlas.cityCount == 4)
        #expect(atlas.tripCount == 2)
        #expect(atlas.sinceYear == 2023)
        #expect(atlas.longestTripDays == 6)
        #expect(atlas.favoriteTripCity == "Rom")
        #expect(atlas.countriesByFirstVisit == ["DE", "IT", "FR"])
        #expect(atlas.continents == [.europe])
        #expect(TravelAtlas.flag("it") == "🇮🇹")
        #expect(atlas.trips.map(\.place) == ["Rom", "Paris"])
        #expect(atlas.trips.first?.days == 6)
        #expect(TravelAtlas.flag("X") == "")
    }

    /// The tiles open the map at a trip (A69, Fuchs 30.11.2026): the longest and the first trip
    /// carry the trip itself, so the map finds it.
    @Test func theTilesKnowTheirTrips() {
        let rome = AlbumistID("trip-rome"), paris = AlbumistID("trip-paris"), lisbon = AlbumistID("trip-lisbon")
        var facts: [AssetFacts] = []
        for i in 0..<4 { facts.append(fact(i, country: "FR", city: "Paris", day: 2, trip: paris)) }
        for i in 4..<14 { facts.append(fact(i, country: "IT", city: "Rom", day: 5 + (i - 4) % 6, trip: rome)) }
        // Starts the same day as Paris: the order of equal starts is the same every time.
        for i in 14..<18 { facts.append(fact(i, country: "PT", city: "Lissabon", day: 2, trip: lisbon)) }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let atlas = TravelAtlas.compute(facts: facts, calendar: utc)
        #expect(atlas.longestTrip?.tripID == rome)
        #expect(atlas.firstTrip?.tripID == lisbon)
        #expect(atlas.trips.map(\.tripID) == [lisbon, paris, rome])
        #expect(TravelAtlas.compute(facts: Array(facts.reversed()), calendar: utc).trips.map(\.tripID) == [lisbon, paris, rome])
        #expect(TravelAtlas.compute(facts: [], calendar: utc).firstTrip == nil)
    }

    /// Trips in the home country alone are trips (P4-R4): "Deine Welt" shows them with their towns, never "Die Karte füllt
    /// sich mit deiner ersten Reise" (second check 22.12.2026, M11).
    @Test func tripsInTheHomeCountryAreNoEmptyWorld() throws {
        var atlas = TravelAtlas()
        #expect(atlas.isEmpty)
        (atlas.tripCount, atlas.cityCount) = (2, 2)
        #expect(!atlas.isEmpty && atlas.countryCodes.isEmpty)
        (atlas.tripCount, atlas.countryCodes) = (0, ["IT"])
        #expect(!atlas.isEmpty)
        let tile = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartWorldTile.swift"), keepStrings: true)
        // Since the passport (E30-109) from its count: `withoutATripThereIsNoPassportAndWithoutACountryItWaits`.
        #expect(tile.contains("if passport.isEmpty {") && tile.contains(#"countries == 0 ? [String(localized: "Noch kein Stempel")]"#))
    }

    @Test func coverPrefersFavoritePhotoFromFavoriteCity() {
        let rome = AlbumistID("trip-rome")
        var facts: [AssetFacts] = []
        for i in 0..<6 {
            var f = fact(i, country: "IT", city: "Rom", day: 3, trip: rome)
            f.asset.pixelWidth = 4000; f.asset.pixelHeight = 3000
            facts.append(f)
        }
        var big = fact(10, country: "IT", city: "Rom", day: 4, trip: rome)
        big.asset.subtypes = [.screenshot]; big.asset.pixelWidth = 9000; big.asset.pixelHeight = 9000
        var video = fact(11, country: "IT", city: "Rom", day: 4, trip: rome)
        video.asset.kind = .video; video.asset.pixelWidth = 8000; video.asset.pixelHeight = 8000
        var favorite = fact(12, country: "IT", city: "Rom", day: 5, trip: rome)
        favorite.asset.isFavorite = true; favorite.asset.pixelWidth = 1000; favorite.asset.pixelHeight = 800
        facts += [big, video, favorite]
        #expect(TravelAtlas.compute(facts: facts).favoriteTripCover == AssetID("a12"))
        facts.removeLast()
        let cover = TravelAtlas.compute(facts: facts).favoriteTripCover
        #expect(cover != AssetID("a10") && cover != AssetID("a11") && cover != nil)
    }
    @Test func yearAtlasShowsOnlyThatYearAndNewCountries() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        func at(_ n: Int, _ country: String, _ year: Int) -> AssetFacts {
            var f = fact(n, country: country, city: nil, day: 1, trip: nil)
            f.asset.creationDate = utc.date(from: DateComponents(year: year, month: 5, day: 1, hour: 12))
            return f
        }
        var facts: [AssetFacts] = []
        for i in 0..<3 { facts.append(at(i, "IT", 2023)) }
        for i in 3..<6 { facts.append(at(i, "IT", 2024)) }
        for i in 6..<9 { facts.append(at(i, "ES", 2024)) }
        facts.append(at(9, "PT", 2022)) // below the minimum
        #expect(TravelAtlas.years(facts: facts, calendar: utc) == [2024, 2023])
        let y2024 = TravelAtlas.compute(facts: facts, year: 2024, calendar: utc)
        #expect(y2024.year == 2024)
        #expect(y2024.countryCodes == ["IT", "ES"])
        #expect(y2024.newCountryCodes == ["ES"])
        let all = TravelAtlas.compute(facts: facts, year: nil, calendar: utc)
        #expect(all.year == nil && all.countryCodes == ["IT", "ES"] && all.newCountryCodes.isEmpty)
    }
}
