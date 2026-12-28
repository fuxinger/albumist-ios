import Foundation
import Testing
@testable import AlbumistCore
import AlbumistWorldMap
@testable import AlbumistMap
import AlbumistTestSupport

/// What the globe of „Deine Welt“ shows and says (E30-111), made from the same library as the map's tests.
struct EarthContentTests {
    typealias World = MapSummaryTests.World
    static let world = World()
    static let count = TravelCount.make(TravelCountInput(facts: world.facts, trips: world.trips,
                                                         detectedHome: DetectedHome(center: World.home, since: nil, photoDays: 400), now: World.now))
    static let content = EarthContent(count: count, summary: MapSummaryTests.summary)
    /// Made once for all tests; without the map every one of them is red, not a crash.
    private static let loaded = Result { AtlasShapes.make(from: try WorldMapResource.load()) }
    let shapes: [AtlasShape]

    init() throws { shapes = try Self.loaded.get() }

    @Test func theSameTripsAndCountriesAsThePassport() throws {
        let content = Self.content, passport = Passport(count: Self.count)
        #expect(content.trips.map(\.id) == Self.count.trips.reversed().map(\.id) && content.tripCount(year: nil) == passport.overview().tripCount)
        #expect(content.years == passport.years && content.sinceYear == 2023)
        #expect(content.story.visits.map(\.code) == passport.countries.map(\.code) && content.story.visits.map(\.number) == [1, 2])
        #expect(content.story.visits.map(\.year) == [2023, 2024])
        // Each colour starts in its country, at a place of the trip (Reykjavík and Lissabon stand on the coast).
        for visit in content.story.visits {
            #expect(content.tapped(visit.place, in: shapes, slack: 0.3) == .known(code: visit.code, trips: 1, isHome: false))
        }
    }

    /// The places are those of the map, by their place in it, one of them the trip's own.
    @Test func aTripKnowsItsPlacesOnTheMap() throws {
        for trip in Self.content.trips {
            let geometry = try #require(MapSummaryTests.summary.trips.first { $0.id == trip.id }).geometry
            #expect(trip.places.isEmpty == geometry.places.isEmpty && trip.places.filter(\.isMain).count == (trip.places.isEmpty ? 0 : 1))
            for place in trip.places {
                #expect(place.coordinate == geometry.places[place.index].coordinate && place.cover == geometry.places[place.index].coverCandidates.first)
                #expect(!place.isMain || place.coordinate == trip.place)
            }
            let counts = trip.places.map { geometry.places[$0.index].photoCount }
            #expect(counts == counts.sorted(by: >))
        }
        #expect(Self.content.trips.contains { $0.places.count > 1 })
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
            content.tapped(GeoCoordinate(latitude: latitude, longitude: longitude), in: shapes, slack: slack)
        }
        #expect(tapped(64.9, -18.5) == .known(code: "IS", trips: 1, isHome: false))
        #expect(tapped(51, 10) == .known(code: "DE", trips: home, isHome: true))
        #expect(tapped(47, 2) == .unknown(code: "FR"))
        // Beside the coast the own country; the sea farther out is nothing.
        #expect(tapped(62.9, -19) == .known(code: "IS", trips: 1, isHome: false) && tapped(55, -30) == nil)
    }

    /// Fuchs 18.11.2026: a disputed area is nobody's country.
    @Test(arguments: [(45.2, 34.3), (24.2, -13.8), (23.7, 121), (35.25, 33.5)])
    func aDisputedAreaIsNobodysCountry(latitude: Double, longitude: Double) throws {
        var content = Self.content
        content.homeCountry = "RU"
        guard case .disputed(let key)? = content.tapped(GeoCoordinate(latitude: latitude, longitude: longitude), in: shapes, slack: 2) else {
            Issue.record("no disputed area at \(latitude), \(longitude)")
            return
        }
        #expect(content.land(key) == .disputed(key: key))
        // Its neutral name in both languages, never the technical "crimea" (second check, M2).
        let area = try #require(DisputedAreas.area(countryKey: key), "\(key) has no name")
        #expect(!area.nameDE.isEmpty && !area.nameEN.isEmpty && area.nameEN != area.id)
    }

    /// Whatever area of the map a finger finds has its name.
    @Test func everyDisputedAreaOfTheMapHasItsName() {
        let areas = Set(shapes.compactMap(\.disputedArea))
        #expect(areas == Set(DisputedAreas.all.map(\.id)))
        for area in areas { #expect(DisputedAreas.area(countryKey: "disputed-" + area) != nil, "\(area)") }
    }

    @Test func aChangeOfPlanesIsNoVisit() {
        var content = Self.content
        content.transfers = ["QA"]
        #expect(content.land("QA") == .transfer(code: "QA", counted: false) && !content.coloured(year: nil).contains("QA"))
        content.countedTransfers = ["AE"]
        #expect(content.land("AE") == .transfer(code: "AE", counted: true) && content.land("FR") == .unknown(code: "FR"))
    }

    // MARK: What the count does not say, the earth does not say either (second check of the globe, 22.12.2026)

    private static func made(_ id: AlbumistID, _ facts: [AssetFacts]) -> (content: EarthContent, passport: Passport) {
        let munich = GeoCoordinate(latitude: 48.137, longitude: 11.575)
        let home = HomePlace(center: munich, components: PlaceComponents(isoCountryCode: "DE", country: "DE", locality: "München",
                                                                         timeZoneIdentifier: "Europe/Berlin"))
        let input = MapInput(facts: facts, trips: [MapFixture.trip(id, facts)],
                             homeSettings: HomeSettings().choosing(home, from: nil, date: Fixture.date("2020-01-01")), calendar: MapFixture.calendar,
                             now: Fixture.date("2026-12-22"))
        let count = TravelCount.make(input.countInput)
        return (EarthContent(count: count, summary: MapSummary.build(input)), Passport(count: count))
    }

    /// „Ein paar Stunden an einem Flughafen und zurück“ (E30-106 rule 5): Norway has no colour and its words say so.
    @Test func aTripThatOnlyChangedPlanesSaysNoVisit() throws {
        let airport = Airports.all[try #require(Airports.airport(at: GeoCoordinate(latitude: 60.1939, longitude: 11.1004)))]
        let start = Fixture.date("2025-03-10 08:00"), id = AlbumistID("oslo")
        let (content, passport) = Self.made(id, (0..<6).map {
            MapFixture.photo("p\($0)", at: start.addingTimeInterval(1_800 * Double($0)), AirportStayLimitsTests.north(of: airport, meters: 300),
                             country: "NO", town: "Gardermoen", timeZone: "Europe/Oslo", trip: id)
        })
        #expect(passport.countries.isEmpty && content.tripCount(year: nil) == 1 && content.trips.count == 1)
        #expect(content.land("NO") == .transfer(code: "NO", counted: false) && !content.coloured(year: nil).contains("NO"))
    }

    /// Two photos are no visit (three are): Denmark has no colour, though the trip's card stands there, and the passport asks (E30-173).
    @Test func twoPhotosOfACountryAreNoVisit() {
        let id = AlbumistID("aarhus")
        let (content, passport) = Self.made(id, MapFixture.members(
            MapFixture.burst("dk", count: 2, at: GeoCoordinate(latitude: 56.15, longitude: 10.2), day: "2024-06-01", country: "DK", town: "Aarhus",
                             timeZone: "Europe/Copenhagen"), of: id))
        #expect(passport.countries.isEmpty && content.trips.count == 1)
        #expect(content.land("DK") == .asked(code: "DK", isDeclined: false) && content.coloured(year: nil) == ["DE"])
    }

    /// The new count on the places of before said Portugal's name without its colour or its trip (S1): both come from one moment.
    @Test func countAndPlacesOfOneMomentAgree() {
        let world = Self.world, home = DetectedHome(center: World.home, since: nil, photoDays: 400)
        func input(without trip: AlbumistID?) -> MapInput {
            MapInput(facts: world.facts.filter { trip == nil || $0.tripID != trip }, trips: world.trips.filter { $0.id != trip }, detectedHome: home,
                     calendar: MapFixture.calendar, now: World.now)
        }
        for input in [input(without: nil), input(without: World.portugal)] {
            let count = TravelCount.make(input.countInput), content = EarthContent(count: count, summary: MapSummary.build(input))
            #expect(content.story.visits.map(\.code) == count.countries.map(\.code) && content.trips.count == count.trips.count)
            #expect(content.trips.count == content.tripCount(year: nil))
        }
        let mixed = EarthContent(count: Self.count, summary: MapSummary.build(input(without: World.portugal)))
        #expect(mixed.trips.count < mixed.tripCount(year: nil), "the mixture this test is about")
    }

    /// A trip without a place on the map counts in the title and has no card; a year of such trips alone is not offered (K2, K10).
    @Test func aTripWithoutAPlaceCountsAndItsYearAloneIsNotOffered() {
        var summary = MapSummaryTests.summary
        summary.trips.removeAll { $0.id == World.iceland }
        let content = EarthContent(count: Self.count, summary: summary)
        #expect(content.tripCount(year: nil) == Self.count.trips.count && content.trips.count == Self.count.trips.count - 1)
        #expect(content.tripCount(year: 2023) == 1 && content.trips(year: 2023).isEmpty && content.years == [2024])
        #expect(content.countries(year: 2023) == ["IS"] && content.land("IS") == .known(code: "IS", trips: 1, isHome: false))
        summary.trips = []
        let empty = EarthContent(count: Self.count, summary: summary)
        #expect(empty.isEmpty && empty.tripCount(year: nil) == Self.count.trips.count && empty.years.isEmpty && empty.coloured(year: nil) == ["IS", "PT"])
    }

    /// Each colour starts where most photos of the country are, not at the first stop there (K10).
    @Test func aColourStartsWhereMostPhotosAre() throws {
        let portugal = try #require(MapSummaryTests.summary.trips.first { $0.id == World.portugal }).geometry
        let places = portugal.places.filter { $0.countryKey == "PT" }
        try #require(places.count == 2)
        let most = try #require(places.max { $0.photoCount < $1.photoCount })
        #expect(EarthContent.place(in: "PT", on: portugal) == most.coordinate && Self.content.story.visits.last?.place == most.coordinate)
        #expect(EarthContent.place(in: "XX", on: portugal) == portugal.destination)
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
        #expect(rome.trip == AlbumistID("Rom") && rome.isCurrent && rome.side == 56 && rome.trips.count == 2 && rome.opacity == 1)
        // The one in the middle is larger, whichever it is.
        #expect(Self.pins(current: "Rom 2").pins.first?.trips == [AlbumistID("Rom 2"), AlbumistID("Rom")])
        #expect(!pins.pins.contains { $0.trip == AlbumistID("Kyoto") })
        for a in pins.pins {
            for b in pins.pins where a.id != b.id { #expect(hypot(a.x - b.x, a.y - a.lift - b.y + b.lift) >= (a.side + b.side) / 2) }
        }
        #expect(pins.home != nil)
    }

    /// A trip through Italy as the map has it: from far one photo, near one for each place, and a tap knows which place it means.
    static let italy: EarthContent.Trip = {
        var italy = trip("Italien", 41.9, 12.5)
        let places = [(1, 41.9, 12.5, "rom"), (0, 43.77, 11.25, "florenz"), (2, 43.32, 11.33, "siena"), (3, 41.902, 12.503, "rom 2")]
        italy.places = places.map {
            .init(index: $0.0, coordinate: .init(latitude: $0.1, longitude: $0.2), cover: AssetID($0.3), isMain: $0.0 == 1)
        }
        return italy
    }()

    static func near(_ place: GeoCoordinate, radius: Double, trips: [EarthContent.Trip] = [italy], current: String = "Italien") -> EarthPins {
        EarthPins(trips: trips, current: AlbumistID(current), home: place, view: frame.view(of: place, radius: radius), frame: frame, sizes: .large)
    }

    @Test func nearEachPlaceOfATripHasItsPhoto() throws {
        let far = Self.near(Self.italy.place, radius: Self.frame.places * 0.99)
        #expect(far.pins.map(\.id) == [.init(trip: Self.italy.id)] && far.pins[0].place == nil && far.pins[0].cover == nil && far.pins[0].apart == nil)
        #expect(far.pins[0].count == 1)
        // The trip's own photo stays where it was when the others come.
        let rome = Self.near(Self.italy.place, radius: Self.frame.places * 1.01)
        #expect(rome.pins.first?.id == far.pins[0].id && rome.pins.first?.place == 1 && rome.pins.first?.isCurrent == true)
        // Its number says that more lies under it: a tap goes nearer, on one without a number it unfolds the card (critique 24.12.2026, M4).
        #expect(rome.pins.first?.trips == [Self.italy.id] && rome.pins.first?.count == 2 && rome.pins.first?.cover == AssetID("rom"))
        let tuscany = Self.near(.init(latitude: 43.55, longitude: 11.3), radius: Self.frame.places * 2)
        #expect(tuscany.pins.map(\.place) == [0, 2] && tuscany.pins.map(\.cover) == [AssetID("florenz"), AssetID("siena")])
        #expect(tuscany.pins.allSatisfy { !$0.isCurrent && $0.side == EarthPins.Sizes.large.other && $0.trips == [Self.italy.id] })
        // Two places close together stand apart at the size the photo says, and not much before.
        let together = try #require(rome.pins.first?.apart)
        #expect(Self.near(Self.italy.place, radius: together * 1.2).pins.count == 2 && Self.near(Self.italy.place, radius: together * 0.8).pins.count == 1)
        // Home is only roughly known: it never stands in a street.
        #expect(Self.near(.init(latitude: 51, longitude: 10), radius: Self.frame.near).home != nil && tuscany.home == nil)
    }

    /// The tapped place has the large photo while its card is unfolded (critique 24.12.2026, S1), and stands for those it would cover.
    @Test func theChosenPlaceIsTheLargeOne() throws {
        let place = GeoCoordinate(latitude: 43.55, longitude: 11.3)
        func pins(_ chosen: Int?, radius: Double = Self.frame.places * 2) -> EarthPins {
            EarthPins(trips: Self.trips + [Self.italy], current: Self.italy.id, chosen: chosen, home: nil, view: Self.frame.view(of: place, radius: radius),
                      frame: Self.frame, sizes: .large)
        }
        for chosen in [0, 2] {
            let seen = pins(chosen).pins
            #expect(seen.first?.place == chosen && seen.filter(\.isCurrent).map(\.place) == [chosen] && seen.first?.side == 56, "\(chosen)")
        }
        #expect(!pins(nil).pins.contains(where: \.isCurrent) && !pins(9).pins.contains(where: \.isCurrent), "a place that is not there")
        #expect(pins(2, radius: Self.frame.places * 0.9).pins.allSatisfy { !$0.isCurrent || $0.place == nil }, "from far the trip stands for its places")
    }

    /// On the map a photo moves out of the picture with its ground, on the globe it goes where the title and the buttons begin.
    @Test func onTheMapAPhotoSlidesOut() {
        let frame = Self.frame, place = GeoCoordinate(latitude: 43, longitude: 11), alone = [Self.trip("Hier", 43, 11)]
        func isThere(_ radius: Double, x: Double, y: Double) -> (Bool, shown: Bool) {
            var view = frame.view(of: place, radius: radius)
            view.centre = .init(x: x, y: y)
            let pin = EarthPins(trips: alone, current: alone[0].id, home: nil, view: view, frame: frame, sizes: .large).pins.first
            return (pin != nil, pin.map(frame.shows) ?? false)
        }
        for radius in [frame.near, frame.town] {
            #expect(isThere(radius, x: 200, y: 400) == (true, true))
            #expect(isThere(radius, x: 5, y: 400) == (radius == frame.town, false) && isThere(radius, x: 390, y: 400).shown == false)
            #expect(isThere(radius, x: 200, y: 180) == (radius == frame.town, false) && isThere(radius, x: 200, y: 640) == (radius == frame.town, false))
            #expect(isThere(radius, x: -40, y: 400) == (false, false) && isThere(radius, x: 200, y: 950) == (false, false))
        }
    }

    /// The card of the trip under the fingers stays: a chosen trip stands a little below the middle, and a zoom over Rome showed Florence's
    /// (critique 24.12.2026, M1). Of two trips to one town it is the chosen one's at every size.
    @Test(arguments: EarthFrameTests.screens)
    func aZoomLeavesTheCardItsTrip(_ frame: EarthFrame) {
        let rome = Self.trip("Rom", 41.9, 12.48), florence = Self.trip("Florenz", 43.77, 11.25), again = Self.trip("Rom 2", 41.9027, 12.48)
        for (current, trips) in [(rome, [florence, rome]), (florence, [rome, florence]), (rome, [again, rome]), (again, [rome, again])] {
            for zoom in [0.8, 1, 1.1, 1.6, 3, 40, 900, 5_000] {
                let from = frame.trip(at: current.place), foot = EarthView.Point(x: frame.width / 2, y: frame.middleY + 26)
                // As two fingers on its photo do it: the place stays under them.
                var aim = from
                aim.radius *= zoom
                for _ in 0..<8 {
                    let (point, _) = frame.view(of: aim.middle, radius: aim.radius).point(of: current.place)
                    aim.middle = EarthView(middle: aim.middle, radius: aim.radius).turned(byX: foot.x - point.x, y: foot.y - point.y).middle
                }
                // Its place where a chosen one stands, and right in the middle.
                for aim in [aim, .init(middle: current.place, radius: aim.radius)] {
                    #expect(frame.nearest(trips, current: current.id, at: aim) == current.id, "\(current.title) \(zoom)")
                }
            }
        }
        // Pulled over to the other, its card comes, once both have a photo of their own.
        #expect(frame.nearest([rome, florence], current: rome.id, at: frame.trip(at: florence.place, radius: frame.landed)) == florence.id)
        #expect(frame.nearest([rome, florence], current: nil, at: frame.trip(at: florence.place)) == florence.id)
        // Behind the earth there is none, and nothing changes.
        #expect(frame.nearest([rome], current: nil, at: .init(middle: .init(latitude: -41.9, longitude: -167.5), radius: frame.near)) == nil)
    }

    /// Near, a photo stands where it was taken; one taken elsewhere on the trip leaves the street to the place's own.
    @Test func aPhotoStandsWhereItWasTaken() throws {
        let taken = [AssetID("rom"): (41.91, 12.49), AssetID("florenz"): (43.78, 11.26), AssetID("siena"): (45, 9), AssetID("schön"): (41.89, 12.51),
                      AssetID("fern"): (43.77, 11.25)].mapValues { GeoCoordinate(latitude: $0.0, longitude: $0.1) }
        var content = EarthContent()
        content.trips = [Self.italy]
        func places(_ cover: String?) throws -> [Int: EarthContent.Place] {
            let covers = cover.map { [Self.italy.id: AssetID($0)] } ?? [:]
            let trip = try #require(content.standing(covers) { taken[$0] }.trips.first)
            #expect(trip.place == Self.italy.place)
            return Dictionary(uniqueKeysWithValues: trip.places.map { ($0.index, $0) })
        }
        let pretty = try places("schön"), far = try places("fern"), none = try places(nil)
        #expect(pretty[1]?.cover == AssetID("schön") && pretty[1]?.coordinate == taken["schön"])
        #expect(far[1]?.cover == AssetID("rom") && far[1]?.coordinate == taken["rom"] && none == far)
        #expect(far[0]?.coordinate == taken["florenz"] && far[2]?.coordinate == Self.italy.places[2].coordinate, "Siena's was taken somewhere else")
        // Known as a document since the map was made (Z653): on no pin, and the place stays.
        let trip = try #require(content.standing([:], mayShow: { $0 != AssetID("rom") && $0 != AssetID("siena") }, at: { taken[$0] }).trips.first)
        let left = Dictionary(uniqueKeysWithValues: trip.places.map { ($0.index, $0) })
        #expect(left[1]?.cover == nil && left[2]?.cover == nil && left[0]?.cover == AssetID("florenz"))
        #expect(left[1]?.coordinate == Self.italy.places.first { $0.index == 1 }?.coordinate)
    }

    /// Two trips to the same place never stand apart: nothing to go nearer for.
    @Test func tripsToTheSamePlaceStayOnePhoto() throws {
        let again = Self.trip("Rom", 41.9, 12.5)
        let both = Self.near(again.place, radius: Self.frame.street, trips: [again, Self.italy], current: "Rom")
        let one = try #require(both.pins.first), apart = try #require(one.apart)
        #expect(both.pins.count == 1 && one.trips == [again.id, Self.italy.id] && apart > Self.frame.street * 100)
    }

    /// The place opposite lies in the middle of the picture too, behind the earth: no photo and no house shine through.
    @Test func whatIsBehindTheEarthIsNotShown() {
        let there = Self.trip("Drüben", -41.9, -167.5), over = Self.frame.trip(at: Self.trips[0].place).middle
        let view = Self.frame.view(of: over, radius: Self.frame.photos + 40)
        let pins = EarthPins(trips: [there], current: there.id, home: there.place, view: view, frame: Self.frame, sizes: .large)
        #expect(pins.pins.isEmpty && pins.home == nil)
        #expect(!EarthPins(trips: [Self.trips[0]], current: nil, home: nil, view: view, frame: Self.frame, sizes: .large).pins.isEmpty)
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
