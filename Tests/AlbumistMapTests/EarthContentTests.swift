import Foundation
import Testing
@testable import AlbumistCore
import AlbumistWorldMap
@testable import AlbumistMap

/// What the globe of „Deine Welt“ shows and says (E30-111), made from the same library as the map's tests.
struct EarthContentTests {
    typealias World = MapSummaryTests.World
    static let world = World()
    static let count = TravelCount.make(TravelCountInput(facts: world.facts, trips: world.trips,
                                                         detectedHome: DetectedHome(center: World.home, since: nil, photoDays: 400), now: World.now))
    static let content = EarthContent(count: count, summary: MapSummaryTests.summary)
    static let shapes = AtlasShapes.make(from: try! WorldMapResource.load()) // swiftlint:disable:this force_try

    @Test func theSameTripsAndCountriesAsThePassport() throws {
        let content = Self.content, passport = Passport(count: Self.count)
        #expect(content.trips.map(\.id) == Self.count.trips.reversed().map(\.id) && content.tripCount(year: nil) == passport.overview().tripCount)
        #expect(content.years == passport.years && content.sinceYear == 2023)
        #expect(content.story.visits.map(\.code) == passport.countries.map(\.code) && content.story.visits.map(\.number) == [1, 2])
        #expect(content.story.visits.map(\.year) == [2023, 2024])
        // Each colour starts in its country, at a place of the trip (Reykjavík and Lissabon stand on the coast).
        for visit in content.story.visits {
            #expect(content.tapped(visit.place, in: Self.shapes, slack: 0.3) == .known(code: visit.code, trips: 1, isHome: false))
        }
    }

    @Test func homeHasItsColourWithTheTripsAndInAYearOnlyWithATripThere() {
        let content = Self.content
        #expect(content.countries(year: nil) == ["IS", "PT"] && content.coloured(year: nil) == ["DE", "IS", "PT"])
        #expect(content.coloured(year: 2023) == ["IS"] && content.trips(year: 2023).map(\.id) == [World.iceland])
        // 2024: Portugal, and Passau in the home country.
        #expect(content.countries(year: 2024) == ["PT"] && content.coloured(year: 2024) == ["DE", "PT"])
        #expect(content.tripCount(year: 2024) == content.trips(year: 2024).count)
        #expect(EarthContent().isEmpty && EarthContent().coloured(year: nil).isEmpty)
        var before = EarthContent()
        before.homeCountry = "DE"
        #expect(before.coloured(year: nil).isEmpty)
    }

    @Test func aTapSaysWhatIsThere() {
        let content = Self.content, home = content.trips.filter { $0.mainCountry == "DE" }.count
        func tapped(_ latitude: Double, _ longitude: Double, slack: Double = 1) -> EarthContent.Land? {
            content.tapped(GeoCoordinate(latitude: latitude, longitude: longitude), in: Self.shapes, slack: slack)
        }
        #expect(tapped(64.9, -18.5) == .known(code: "IS", trips: 1, isHome: false))
        #expect(tapped(51, 10) == .known(code: "DE", trips: home, isHome: true))
        #expect(tapped(47, 2) == .unknown(code: "FR"))
        // Beside the coast the own country; the sea farther out is nothing.
        #expect(tapped(62.9, -19) == .known(code: "IS", trips: 1, isHome: false) && tapped(55, -30) == nil)
    }

    /// Fuchs 18.11.2026: a disputed area is nobody's country.
    @Test(arguments: [(45.2, 34.3), (24.2, -13.8), (23.7, 121), (35.25, 33.5)])
    func aDisputedAreaIsNobodysCountry(latitude: Double, longitude: Double) {
        var content = Self.content
        content.homeCountry = "RU"
        guard case .disputed(let id)? = content.tapped(GeoCoordinate(latitude: latitude, longitude: longitude), in: Self.shapes, slack: 2) else {
            Issue.record("no disputed area at \(latitude), \(longitude)")
            return
        }
        #expect(!id.isEmpty && content.land(id) == .disputed(id: id))
    }

    @Test func aChangeOfPlanesIsNoVisit() {
        var content = Self.content
        content.transfers = ["QA"]
        #expect(content.land("QA") == .transfer(code: "QA", counted: false) && !content.coloured(year: nil).contains("QA"))
        content.countedTransfers = ["AE"]
        #expect(content.land("AE") == .transfer(code: "AE", counted: true) && content.land("FR") == .unknown(code: "FR"))
    }
}

struct EarthPinsTests {
    static let frame = EarthFrameTests.screens[0]

    static func trip(_ name: String, _ latitude: Double, _ longitude: Double) -> EarthContent.Trip {
        EarthContent.Trip(id: AlbumistID(name), title: name, place: GeoCoordinate(latitude: latitude, longitude: longitude), year: 2024, countries: [])
    }

    static let trips = [trip("Rom", 41.9, 12.5), trip("Rom 2", 41.95, 12.4), trip("Wien", 48.2, 16.4), trip("Kyoto", 35, 135.8)]
    static let home = GeoCoordinate(latitude: 51, longitude: 10)

    static func pins(current: String = "Rom", radius: Double? = nil) -> EarthPins {
        let aim = frame.trip(at: trips[0].place)
        return EarthPins(trips: trips, current: AlbumistID(current), home: home, view: frame.view(of: aim.middle, radius: radius ?? aim.radius), frame: frame,
                         sizes: .large)
    }

    @Test func onePhotoStandsForTripsAtOnePlaceAndNoneCoversAnother() throws {
        let pins = Self.pins()
        let rome = try #require(pins.pins.first)
        #expect(rome.id == AlbumistID("Rom") && rome.isCurrent && rome.side == 56 && rome.trips.count == 2 && rome.opacity == 1)
        // The one in the middle is larger, whichever it is.
        #expect(Self.pins(current: "Rom 2").pins.first?.trips == [AlbumistID("Rom 2"), AlbumistID("Rom")])
        #expect(!pins.pins.contains { $0.id == AlbumistID("Kyoto") })
        for a in pins.pins {
            for b in pins.pins where a.id != b.id { #expect(hypot(a.x - b.x, a.y - a.lift - b.y + b.lift) >= (a.side + b.side) / 2) }
        }
        #expect(pins.home != nil)
    }

    @Test func theWholeEarthShowsItsColoursOnly() {
        let pins = Self.pins(radius: Self.frame.photos - 1)
        #expect(pins.pins.isEmpty && pins.home == nil && pins.pin(atX: 200, y: 300) == nil)
    }

    @Test func aFingerFindsTheNearestPhotoWithinReach() throws {
        let pins = Self.pins(), rome = try #require(pins.pins.first)
        #expect(pins.pin(atX: rome.x + 20, y: rome.y - rome.lift)?.id == rome.id)
        #expect(pins.pin(atX: rome.x, y: rome.y + 60) == nil)
    }
}
