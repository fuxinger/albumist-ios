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

    static func town(_ id: Int, _ name: String, _ country: String, _ code: String, _ latitude: Double, _ longitude: Double,
                     _ zone: String) -> Town {
        Town(id: id, name: name, region: name, country: country, code: code, latitude: latitude, longitude: longitude, zone: zone)
    }

    static let munich = town(1, "München", "Deutschland", "DE", 48.13743, 11.57549, "Europe/Berlin")
    static let granada = town(2, "Granada", "Spanien", "ES", 37.18817, -3.60667, "Europe/Madrid")
    static let segovia = town(3, "Segovia", "Spanien", "ES", 40.94808, -4.11839, "Europe/Madrid")
    static let bordeaux = town(4, "Bordeaux", "Frankreich", "FR", 44.84044, -0.5805, "Europe/Paris")
    static let lyon = town(5, "Lyon", "Frankreich", "FR", 45.74906, 4.84789, "Europe/Paris")
    static let strasbourg = town(6, "Straßburg", "Frankreich", "FR", 48.58342, 7.74296, "Europe/Paris")
    static let valletta = town(7, "Valletta", "Malta", "MT", 35.89968, 14.5148, "Europe/Malta")
    static let heraklion = town(8, "Heraklion", "Griechenland", "GR", 35.32787, 25.14341, "Europe/Athens")
    static let tokyo = town(9, "Tokio", "Japan", "JP", 35.6895, 139.69171, "Asia/Tokyo")
    static let losAngeles = town(10, "Los Angeles", "USA", "US", 34.05223, -118.24368, "America/Los_Angeles")
    static let apia = town(11, "Apia", "Samoa", "WS", -13.83333, -171.76666, "Pacific/Apia")
    static let pagoPago = town(12, "Pago Pago", "Amerikanisch-Samoa", "AS", -14.27806, -170.7025, "Pacific/Pago_Pago")
    static let london = town(13, "London", "Vereinigtes Königreich", "GB", 51.50853, -0.12574, "Europe/London")
    static let newYork = town(14, "New York", "USA", "US", 40.71427, -74.00597, "America/New_York")
    static let oslo = town(15, "Gardermoen", "Norwegen", "NO", 60.19755, 11.10042, "Europe/Oslo")
    static let towns = [munich, granada, segovia, bordeaux, lyon, strasbourg, valletta, heraklion, tokyo, losAngeles, apia, pagoPago,
                        london, newYork, oslo]
    /// Open sea between Malta and Crete, more than 150 km from both.
    static let ionianSea = [GeoCoordinate(latitude: 36.0, longitude: 18.0), GeoCoordinate(latitude: 35.6, longitude: 20.5)]

    /// Names a place as the iPhone's search does: the nearest of these towns within 40 km, else the map's country, else nothing.
    struct Geocoder: ReverseGeocoding {
        func reverseGeocode(_ coordinate: GeoCoordinate) async throws -> PlaceComponents? {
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

        /// `perDay` photos on every `every`th of these days, from 9 in the morning on.
        @discardableResult
        mutating func stay(_ town: Town, _ days: ClosedRange<Int>, perDay: Int = 4, every: Int = 1) -> [AssetID] {
            stay(at: town.place, town.timeZone, days, perDay: perDay, every: every)
        }

        @discardableResult
        mutating func stay(at place: GeoCoordinate?, _ zone: TimeZone, _ days: ClosedRange<Int>, perDay: Int = 4, every: Int = 1) -> [AssetID] {
            stride(from: days.lowerBound, through: days.upperBound, by: every).flatMap { day in
                (0..<perDay).map { builder.photo(at: Self.moment(day, 9 + Double($0) * 10 / Double(perDay), zone), place, jitterMeters: 400) }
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

    static func analysis(_ life: Life) throws -> Analysis {
        try Analysis(reader: InMemoryLibraryReader(assets: life.builder.assets), store: AlbumistStore(url: nil),
                     conditions: FakeConditions(pauseAfterChecks: nil), time: ManualTime(),
                     clock: LibraryPropertyTests.Clock(LibraryKindTests.now), calendar: Fixture.calendar, geocoder: Geocoder())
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
