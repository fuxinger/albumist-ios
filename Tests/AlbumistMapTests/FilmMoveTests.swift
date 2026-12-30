import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// A move in the middle of a trip, and another one since (second and third check of Z469, 23.12.2026, S1): no question goes to Apple about
/// a way that begins or ends at the flat that became the home on the trip, though it is neither the home the trip began from nor today's,
/// whichever of the homes the user entered and whichever Albumist found by itself.
@Suite("Film: the homes of a move during the trip")
struct FilmMoveTests {
    static let hamburg = MapFixture.at(53.5511, 9.9937), berlin = MapFixture.at(52.5200, 13.4050), munich = MapFixture.at(48.1371, 11.5754)

    /// The homes the user entered: Hamburg "bis 15.6.2022", Berlin "bis 1.1.2024", Munich today.
    enum Entered: CaseIterable { case all, onlyTheOldAndToday, onlyTheOld, onlyToday, none }

    static func settings(_ entered: Entered) -> HomeSettings {
        let old = FormerHome(place: HomePlace(center: hamburg, components: nil), until: MapFixture.date("2022-06-15"))
        let flat = FormerHome(place: HomePlace(center: berlin, components: nil), until: MapFixture.date("2024-01-01"))
        let former = switch entered {
        case .all: [old, flat]
        case .onlyTheOldAndToday, .onlyTheOld: [old]
        case .onlyToday, .none: [FormerHome]()
        }
        if entered == .onlyTheOld || entered == .none { return HomeSettings(former: former) }
        return HomeSettings(mode: .confirmed, confirmed: HomePlace(center: munich, components: nil), confirmedFrom: MapFixture.date("2024-01-01"),
                            former: former)
    }

    /// Two days near the flat in Berlin, then Dresden and Prague. The user moved in on the 15th: in the middle of the trip, or
    /// (`leavingLater`) the day it went on from there.
    @Test(arguments: Entered.allCases, [false, true]) func theFlatMovedIntoOnTheTripStaysPrivate(entered: Entered, leavingLater: Bool) throws {
        let settings = Self.settings(entered)
        var home = MapFixture.everyday("hh", from: "2022-01-01", to: "2022-06-09", at: Self.hamburg, country: "DE", everyNthDay: 2)
        home += MapFixture.everyday("b", from: "2022-06-21", to: "2023-12-30", at: Self.berlin, country: "DE", everyNthDay: 3)
        home += MapFixture.everyday("m", from: "2024-01-02", to: "2026-11-20", at: Self.munich, country: "DE", everyNthDay: 3)
        let nearTheFlat = AzimuthalEquidistantProjection(center: Self.berlin).unproject(x: 2_500, y: 1_500)
        func stay(_ town: String, _ place: GeoCoordinate, _ times: [(Int, Int)], country: String = "DE") -> [AssetFacts] {
            times.flatMap { MapFixture.burst("\(town)-\($0)-\($1)", count: 6, at: place, day: "2022-06-\($0)", hour: $1, country: country, town: town) }
        }
        let inBerlin = [(12, 9), (12, 18), (13, 9), (13, 18)], inDresden = [(15, 19), (16, 9)]
        let away = stay("Schwerin", MapFixture.at(53.6355, 11.4012), [(11, 12)])
            + stay("Berlin", nearTheFlat, leavingLater ? inBerlin + [(14, 9), (14, 18)] : inBerlin)
            + stay("Dresden", MapFixture.at(51.0504, 13.7373), leavingLater ? [(15, 13)] + inDresden : [(14, 11), (14, 19)] + inDresden)
            + stay("Prag", MapFixture.at(50.0755, 14.4378), [(17, 13), (17, 19), (18, 9), (18, 18)], country: "CZ")
        // Which photos belong to a trip and which were taken at home is for the trip detection to say, as in the app.
        var facts = home + away
        let analysis = TripDetector().analyse(in: facts.map(\.asset), home: settings)
        let tripOf = Dictionary(analysis.trips.flatMap { trip in trip.albumAssetIDs.map { ($0, trip.id) } }, uniquingKeysWith: { $1 })
        for index in facts.indices {
            facts[index].tripID = tripOf[facts[index].id]
            facts[index].atHome = analysis.atHome.contains(facts[index].id)
        }
        let input = MapInput(facts: facts, trips: analysis.trips, homeSettings: settings,
                             detectedHome: TripDetector().detectedHome(in: facts.map(\.asset)),
                             calendar: MapFixture.calendar, now: MapFixture.date("2026-12-23"))
        let summary = MapSummary.make(input).summary
        var films = 0, beside = 0
        for trip in analysis.trips where trip.start >= MapFixture.date("2022-06-10") && trip.start < MapFixture.date("2022-06-20") {
            guard let shown = summary.trip(trip.id) else { continue }
            let film = try FilmExactPlaceTests.Film(trip.id, of: input)
            func nearest(_ homes: [GeoCoordinate]?) -> Double {
                film.asks(homes: homes).flatMap { [$0.from, $0.to] }.map { GeoMath.distance($0, Self.berlin) }.min() ?? .infinity
            }
            #expect(nearest(summary.homes(of: shown)) > MapHome.maximumRoundingMeters)
            films += 1
            // Only with the homes of its first day and of today it asks, 3 km beside the flat.
            if nearest([Self.hamburg, Self.munich].map(MapHome.rounded)) < MapHome.maximumRoundingMeters { beside += 1 }
        }
        #expect(films > 0)
        #expect(beside == 1 || entered == .onlyToday || entered == .none)
    }

    static let rome: (trip: Trip, facts: [AssetFacts]) = {
        let id = AlbumistID("rome")
        let facts = MapFixture.burst("rome", count: 6, at: Fixture.Places.rome, day: "2023-05-04", hour: 12, country: "IT", town: "Rom", trip: id)
        return (MapFixture.trip(id, facts), facts)
    }()

    /// Every home counts, whenever it held: those entered, and those the photos tell around each trip, also of another one.
    @Test func everyHomeCounts() throws {
        let (hamburg, berlin, munich) = (MapHome.rounded(Self.hamburg), MapHome.rounded(Self.berlin), MapHome.rounded(Self.munich))
        #expect(Set(MapHome.known(for: [], facts: [], settings: Self.settings(.all), detected: nil).all) == [hamburg, berlin, munich])
        #expect(MapHome.known(for: [], facts: [], settings: HomeSettings(), detected: nil).all.isEmpty)
        var facts = MapFixture.everyday("b", from: "2022-06-21", to: "2023-12-30", at: Self.berlin, country: "DE", everyNthDay: 3)
        for index in facts.indices { facts[index].atHome = true }
        let rome = Self.rome
        let known = MapHome.known(for: [rome.trip], facts: facts + rome.facts, settings: Self.settings(.onlyTheOldAndToday), detected: nil)
        #expect(Set(known.all) == [hamburg, berlin, munich])
        #expect(known.atStart[rome.trip.id]?.coordinate == berlin && known.atEnd[rome.trip.id]?.coordinate == berlin)
    }

    /// While no home is sure, the place „Dein Zuhause?“ asks about is kept off the pictures to share like one (A249), until the user answers.
    @Test func thePlaceAskedAboutIsOnNoPictureToShare() throws {
        let rome = Self.rome
        var input = MapInput(facts: rome.facts, trips: [rome.trip], calendar: MapFixture.calendar, now: MapFixture.date("2026-12-23"))
        let nothing = MapSummary.make(input).summary
        let trip = try #require(nothing.trip(rome.trip.id))
        #expect(nothing.everyHome == [] && nothing.homes(of: trip) == nil)
        #expect(MapShare.picture(of: rome.trip.id, in: nothing) != .failure(.nearHome))
        input.likelyHome = DetectedHome(center: Fixture.Places.rome, since: nil, photoDays: 1)
        let asked = MapSummary.make(input).summary
        #expect(asked.home == nil && asked.everyHome == [MapHome.rounded(Fixture.Places.rome)])
        #expect(MapShare.picture(of: rome.trip.id, in: asked) == .failure(.nearHome))
        for answer in [Self.settings(.all), HomeSettings(mode: .none)] {
            input.homeSettings = answer
            #expect(MapSummary.make(input).summary.everyHome?.contains(MapHome.rounded(Fixture.Places.rome)) == false)
        }
    }

    /// Where the home at the end of the trip is not known nothing is asked, nor in map data stored before the homes were all listed.
    @Test func anUnknownHomeAsksNothing() throws {
        let rome = Self.rome
        let made = MapSummary.make(MapInput(facts: rome.facts, trips: [rome.trip], homeSettings: Self.settings(.all), detectedHome: nil,
                                            calendar: MapFixture.calendar, now: MapFixture.date("2026-12-23"))).summary
        var trip = try #require(made.trip(rome.trip.id)), old = made
        #expect(made.homes(of: trip) != nil)
        old.everyHome = nil
        #expect(old.homes(of: trip) == nil)
        trip.homeAtEnd = nil
        #expect(made.homes(of: trip) == nil)
    }
}
