import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// What the one count says beside its numbers: the favourite town and its picture for sharing, where a trip mostly went,
/// and the trips the user set aside.
extension TravelCountTests {
    /// The town with the most photos over all trips; of two as many the first by country and name.
    @Test func theFavouriteTownHasTheMostPhotosOfAllTrips() {
        let again = Self.trip("rome-again", ["2024-11-02"], at: Places.rome, "IT", "Rom")
        #expect(TravelCount.make(Self.input([Self.lisbon, Self.porto, Self.rome, again])).favoriteTown == "Rom", "24 photos, the others 16")
        #expect(TravelCount.make(Self.input([Self.lisbon, Self.rome])).favoriteTown == "Rom", "16 each: Italy comes before Portugal")
        #expect(TravelCount.make(Self.input([Self.porto, Self.lisbon])).favoriteTown == "Lissabon", "16 each: by name")
        #expect(TravelCount.make(Self.input([])).favoriteTown == nil)
    }

    /// Photos of a day in Rome, each `pixels` square, for the picture that leaves the iPhone when shared.
    static func inRome(_ id: String, minute: Int, pixels: Int, _ change: (inout AssetFacts) -> Void = { _ in }) -> AssetFacts {
        let date = MapFixture.date("2024-09-20 10:00").addingTimeInterval(TimeInterval(minute * 60))
        var fact = MapFixture.members([MapFixture.photo(id, at: date, Places.rome, country: "IT", town: "Rom")], of: AlbumistID("rome"))[0]
        fact.asset.pixelWidth = pixels
        fact.asset.pixelHeight = pixels
        fact.contentKnown = true
        change(&fact)
        return fact
    }

    static func cover(_ photos: [AssetFacts]) -> AssetID? {
        TravelCount.make(input([(MapFixture.trip(AlbumistID("rome"), photos), photos)])).favoriteCover
    }

    /// A favourite before a larger photo, else the largest; never a screenshot or a video.
    @Test func theCoverIsTheFavouriteThenTheLargestPhoto() {
        let photos = [Self.inRome("small", minute: 0, pixels: 1_000), Self.inRome("large", minute: 1, pixels: 4_000),
                      Self.inRome("middle", minute: 2, pixels: 2_000),
                      Self.inRome("screen", minute: 3, pixels: 9_000) { $0.asset.subtypes = [.screenshot] },
                      Self.inRome("film", minute: 4, pixels: 8_000) { $0.asset.kind = .video }]
        #expect(Self.cover(photos) == "large")
        let favourite = Self.inRome("favourite", minute: 5, pixels: 900) { $0.asset.isFavorite = true }
        #expect(Self.cover(photos + [favourite]) == "favourite" && Self.cover([favourite] + photos.reversed()) == "favourite")
    }

    /// The shared picture is never a card, a ticket or another document, though they are the largest; with nothing else
    /// there is none.
    @Test func theCoverIsNeverADocument() {
        let card = Self.inRome("card", minute: 3, pixels: 8_000) {
            $0.recognizedText = TextMinimizer.storable("Visa 4111 1111 1111 1111")
            $0.looksLikeDocument = true
        }
        let ticket = Self.inRome("ticket", minute: 4, pixels: 6_000) {
            $0.looksLikeDocument = true
            $0.document = DocumentInfo(type: .ticket, typeReliability: .likely, keywords: [], sensitivity: .normal)
        }
        let paper = Self.inRome("paper", minute: 5, pixels: 7_000) { $0.looksLikeDocument = true }
        let photos = [Self.inRome("r1", minute: 0, pixels: 3_000), Self.inRome("r2", minute: 1, pixels: 4_000)]
        #expect(Self.cover(photos + [card, ticket, paper]) == "r2")
        #expect(Self.cover([card, ticket, paper]) == nil)
    }

    /// Nor a photo the image analysis has not looked at yet: it could be the card.
    @Test func theCoverIsAnAnalysedPhoto() {
        let unseen = (0..<3).map { Self.inRome("unseen-\($0)", minute: 5 + $0, pixels: 8_000) { $0.contentKnown = false } }
        #expect(Self.cover([Self.inRome("seen", minute: 0, pixels: 1_000)] + unseen) == "seen")
        #expect(Self.cover(unseen) == nil)
    }

    /// A trip to Taiwan and one to Rome: the atlas names the first after the area, without a country's code (decision Fuchs
    /// 18.11.2026), counts its town, and offers its year though no country was visited in it.
    @Test func aTripToADisputedAreaIsNamedAfterIt() throws {
        let taipei = MapFixture.at(25.0330, 121.5654), id = AlbumistID("taipei")
        let area = PlaceComponents(locality: "Taipeh").inDisputedArea(try #require(DisputedAreas.area(id: "taiwan")), language: .german)
        let members = MapFixture.members(["2022-03-03", "2022-03-08"].flatMap { day in
            MapFixture.burst("tw-\(day)", count: 8, at: taipei, day: day).map { fact in
                var fact = fact
                (fact.place, fact.placeSource) = (area, .gpsReverseGeocoded)
                return fact
            }
        }, of: id)
        let count = TravelCount.make(Self.input([(MapFixture.trip(id, members), members), Self.rome]))
        let trip = try #require(count.trips.first)
        #expect(trip.id == id && trip.mainCountry == "disputed-taiwan" && trip.areaName == "Taiwan" && trip.mainPlace == "Taipeh")
        #expect(count.countryCodes == ["IT"] && count.years == [2024, 2022] && Set(count.towns.map(\.name)) == ["Taipeh", "Rom"])
        let atlas = TravelAtlas(count: count)
        let longest = try #require(atlas.longestTrip)
        #expect(longest.areaName == "Taiwan" && longest.countryCode.isEmpty && longest.place == "Taipeh" && longest.days == 6)
        #expect(atlas.trips.last?.areaName == nil && atlas.trips.last?.countryCode == "IT")
        let year = TravelAtlas(count: count, year: 2022)
        #expect(year.tripCount == 1 && year.cityCount == 1 && year.countryCodes.isEmpty && year.sinceYear == 2022)
    }

    /// The longest trip knows its country (Fuchs 15.11.): of a trip through two, the one with more of its photos.
    @Test func aTripThroughTwoCountriesIsNamedAfterTheOneWithMorePhotos() throws {
        let sydney = MapFixture.at(-33.8688, 151.2093), singapore = MapFixture.at(1.2838, 103.8591), id = AlbumistID("australia")
        var photos = MapFixture.burst("sin", count: 6, at: singapore, day: "2024-02-03", country: "SG", town: "Singapur")
        for day in ["2024-02-08", "2024-02-12"] { photos += MapFixture.burst("syd-\(day)", count: 5, at: sydney, day: day, country: "AU", town: "Sydney") }
        let members = MapFixture.members(photos, of: id)
        let count = TravelCount.make(Self.input([Self.lisbon, (MapFixture.trip(id, members), members)]))
        let longest = try #require(TravelAtlas(count: count).longestTrip)
        #expect(longest.tripID == id && longest.countryCode == "AU" && longest.place == "Sydney" && longest.days == 10)
        #expect(count.countries(ofTrip: id) == ["AU", "SG"])
    }

    /// A trip the user set aside („Nicht jetzt“) counts on (T1-F1); one Albumist no longer suggests, or suggests as a place,
    /// does not.
    @Test func aTripSetAsideStillCounts() {
        func suggestion(_ id: String, _ kind: ProposalKind = .trip) -> AlbumProposal {
            AlbumProposal(id: AlbumistID(id), kind: kind, title: id, assetIDs: [])
        }
        let counted = MapInput.countedTrips(shown: [suggestion("lisbon"), suggestion("porto", .placeCollection(.locality))], dismissed: [suggestion("rome")])
        let count = TravelCount.make(Self.input([Self.lisbon, Self.porto, Self.rome], counted: counted))
        #expect(count.trips.map(\.id.rawValue) == ["lisbon", "rome"] && count.countryCodes == ["PT", "IT"])
    }
}
