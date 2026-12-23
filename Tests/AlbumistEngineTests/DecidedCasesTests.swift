import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistMap
import AlbumistStore
import AlbumistTestSupport

/// Fuchs' rules for eight cases no rule answered before (22.12.2026, E30-106 „Alles 1.0“, `docs/DECISIONS.md`): one whole
/// analysis per life, with the user's answers where the rule names one. The lives follow the reference lives of the
/// research repo (`kampagnen/linux/lebenslaeufe/SOLL.md`, written there without looking at the app), at real places so
/// that countries and time zones count too. What is expected comes from the rules only, never from what the app does.
@Suite("Decided cases: camper, months away, sea, airport, date line (E30-106)")
struct DecidedCasesTests {
    typealias Town = TripTown
    typealias Analysis = LibraryPropertyTests.Analysis

    // MARK: Places

    static let munich = Town(id: 1, name: "München", region: "München", country: "Deutschland", code: "DE", latitude: 48.13743,
                              longitude: 11.57549, zone: "Europe/Berlin")
    static let granada = Town(id: 2, name: "Granada", region: "Granada", country: "Spanien", code: "ES", latitude: 37.18817,
                              longitude: -3.60667, zone: "Europe/Madrid")
    static let segovia = Town(id: 3, name: "Segovia", region: "Segovia", country: "Spanien", code: "ES", latitude: 40.94808,
                              longitude: -4.11839, zone: "Europe/Madrid")
    static let bordeaux = Town(id: 4, name: "Bordeaux", region: "Bordeaux", country: "Frankreich", code: "FR", latitude: 44.84044,
                              longitude: -0.5805, zone: "Europe/Paris")
    static let lyon = Town(id: 5, name: "Lyon", region: "Lyon", country: "Frankreich", code: "FR", latitude: 45.74906,
                              longitude: 4.84789, zone: "Europe/Paris")
    static let strasbourg = Town(id: 6, name: "Straßburg", region: "Straßburg", country: "Frankreich", code: "FR", latitude: 48.58342,
                              longitude: 7.74296, zone: "Europe/Paris")
    static let valletta = Town(id: 7, name: "Valletta", region: "Valletta", country: "Malta", code: "MT", latitude: 35.89968,
                              longitude: 14.5148, zone: "Europe/Malta")
    static let heraklion = Town(id: 8, name: "Heraklion", region: "Heraklion", country: "Griechenland", code: "GR", latitude: 35.32787,
                              longitude: 25.14341, zone: "Europe/Athens")
    static let tokyo = Town(id: 9, name: "Tokio", region: "Tokio", country: "Japan", code: "JP", latitude: 35.6895,
                              longitude: 139.69171, zone: "Asia/Tokyo")
    static let losAngeles = Town(id: 10, name: "Los Angeles", region: "Los Angeles", country: "USA", code: "US", latitude: 34.05223,
                              longitude: -118.24368, zone: "America/Los_Angeles")
    static let apia = Town(id: 11, name: "Apia", region: "Apia", country: "Samoa", code: "WS", latitude: -13.83333,
                              longitude: -171.76666, zone: "Pacific/Apia")
    static let pagoPago = Town(id: 12, name: "Pago Pago", region: "Pago Pago", country: "Amerikanisch-Samoa", code: "AS", latitude: -14.27806,
                              longitude: -170.7025, zone: "Pacific/Pago_Pago")
    static let london = Town(id: 13, name: "London", region: "London", country: "Vereinigtes Königreich", code: "GB", latitude: 51.50853,
                              longitude: -0.12574, zone: "Europe/London")
    static let newYork = Town(id: 14, name: "New York", region: "New York", country: "USA", code: "US", latitude: 40.71427,
                              longitude: -74.00597, zone: "America/New_York")
    static let oslo = Town(id: 15, name: "Gardermoen", region: "Gardermoen", country: "Norwegen", code: "NO", latitude: 60.19755,
                              longitude: 11.10042, zone: "Europe/Oslo")
    static let berlin = Town(id: 16, name: "Berlin", region: "Berlin", country: "Deutschland", code: "DE", latitude: 52.52437,
                              longitude: 13.41053, zone: "Europe/Berlin")
    static let salzburg = Town(id: 17, name: "Salzburg", region: "Salzburg", country: "Österreich", code: "AT", latitude: 47.7981,
                               longitude: 13.0467, zone: "Europe/Vienna")
    static let taipei = Town(id: 18, name: "Taipeh", region: "Taipeh", country: "Taiwan", code: "TW", latitude: 25.0478,
                             longitude: 121.5319, zone: "Asia/Taipei")
    static let fukuoka = Town(id: 19, name: "Fukuoka", region: "Fukuoka", country: "Japan", code: "JP", latitude: 33.59,
                              longitude: 130.4017, zone: "Asia/Tokyo")
    static let towns = [munich, berlin, AnsweredCasesTests.augsburg, salzburg, granada, segovia, bordeaux, lyon, strasbourg, valletta,
                        heraklion, tokyo, losAngeles, apia, pagoPago, london, newYork, oslo, taipei, fukuoka]
    /// Open sea between Malta and Crete, more than 150 km from both.
    static let ionianSea = [GeoCoordinate(latitude: 36.0, longitude: 18.0), GeoCoordinate(latitude: 35.6, longitude: 20.5)]

    /// Names a place as the iPhone's search does: the nearest of these towns within 40 km, else the map's country, else nothing.
    struct Geocoder: ReverseGeocoding {
        func reverseGeocode(_ coordinate: GeoCoordinate, in language: TitleLanguage) async throws -> PlaceComponents? {
            let near = towns.map { (town: $0, distance: GeoMath.distance($0.place, coordinate)) }.filter { $0.distance <= 40_000 }
                .sorted { $0.distance < $1.distance }
            return LibraryKindTests.TownGeocoder.answer(near, map: DecisionLifecycleTests.map.lookup(coordinate))
        }
    }

    // MARK: A life

    /// The photos of a life, day by day from 1 January 2024 on, on the clock of each place.
    struct Life {
        var builder = LibraryBuilder()

        static func moment(_ day: Int, _ hour: Double, _ zone: TimeZone) -> Date {
            let noon = Fixture.date("2024-01-01").addingTimeInterval((Double(day) * 24 + 12) * 3_600)
            return noon.addingTimeInterval((hour - 12) * 3_600 - Double(zone.secondsFromGMT(for: noon)))
        }

        /// `perDay` photos (two or more) on every `every`th of these days, from 9 in the morning to 9 in the evening: the
        /// evenings show where home is (`ProposalEngine.homePlaces`).
        @discardableResult
        mutating func stay(_ town: Town, _ days: ClosedRange<Int>, perDay: Int = 4, every: Int = 1) -> [AssetID] {
            stay(at: town.place, town.timeZone, days, perDay: perDay, every: every)
        }

        @discardableResult
        mutating func stay(at place: GeoCoordinate?, _ zone: TimeZone, _ days: ClosedRange<Int>, perDay: Int = 4, every: Int = 1) -> [AssetID] {
            stride(from: days.lowerBound, through: days.upperBound, by: every).flatMap { day in
                (0..<perDay).map { builder.photo(at: Self.moment(day, 9 + Double($0) * 12 / Double(perDay - 1), zone), place, jitterMeters: 400) }
            }
        }
    }

    /// What the app says about a life.
    struct Told {
        let analysis: Analysis
        let snapshot: ProposalSnapshot
        let count: TravelCount
        let questions: [RecurringPlaceCandidate]
        let trips: [Trip]

        var tripAlbums: [Set<AssetID>] { snapshot.proposals.filter { $0.kind == .trip }.map { Set($0.assetIDs) } }
        /// The albums of a place, a town or a place the user is often at.
        var placeAlbums: [AlbumProposal] { snapshot.proposals.filter { $0.kind != .trip && !$0.assetIDs.isEmpty } }
        /// Its suggestions, for the text of a failure.
        var text: String { snapshot.proposals.map { "\($0.kind) „\($0.title)“ \($0.assetIDs.count)" }.sorted().joined(separator: ", ") }
    }

    static func analysis(_ life: Life, geocoder: any ReverseGeocoding = Geocoder()) throws -> Analysis {
        try Analysis(reader: InMemoryLibraryReader(assets: life.builder.assets), store: AlbumistStore(url: nil),
                     conditions: FakeConditions(pauseAfterChecks: nil), time: ManualTime(),
                     clock: LibraryPropertyTests.Clock(LibraryKindTests.now), calendar: Fixture.calendar, geocoder: geocoder)
    }

    /// Runs the analysis (once more after every change) and reads what the screens show.
    static func told(_ analysis: Analysis) async throws -> Told {
        #expect(try await analysis.pipeline.run().isComplete)
        let snapshot = try #require(try await analysis.pipeline.latestProposals())
        let derived = try await analysis.pipeline.derivedLibrary(snapshot: snapshot, settings: Analysis.settings, managed: [], scope: .all, ownAlbums: [])
        return Told(analysis: analysis, snapshot: snapshot, count: derived.travelCount,
                    questions: try await analysis.pipeline.recurringPlaceReport()?.candidates ?? [], trips: derived.trips)
    }

    static func home(_ town: Town, from: Int = 0) -> HomeSettings {
        HomeSettings(mode: .confirmed, confirmed: place(town), confirmedFrom: Life.moment(from, 0, town.timeZone))
    }

    static func place(_ town: Town) -> HomePlace {
        HomePlace(id: AlbumistID("home-\(town.id)"), center: town.place, components: town.components)
    }

    /// „Ja, hier bin ich öfter“ or „Nein, das sind Reisen“, once, about the place.
    static func answer(_ oftenHere: Bool, _ town: Town) -> RecurringPlaceAnswers {
        RecurringPlaceAnswers().answering(oftenHere, at: town.place, name: town.name, date: LibraryKindTests.now)
    }

    /// A second home, as "Ort hinzufügen" in "Dein Zuhause" adds it.
    static func secondHome(_ town: Town) -> RecurringPlaceAnswers {
        RecurringPlaceAnswers().addingPersonalPlace(at: town.place, name: town.name, kind: .secondHome, label: nil, date: LibraryKindTests.now)
    }
}
