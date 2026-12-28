import Foundation
import Synchronization
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// Z508: a new user with many trips read only the name of the region for days, at home too: a run in the app asks for at most 40
/// towns, the trips' first. The gap no test had seen: whether the home has its town after the first run when the lookups are few.
@Suite("Z508: the towns come sooner")
struct TownsSoonerTests {
    typealias Setup = AnalysisReliabilityTests.Setup
    static let home = Fixture.Places.romeEast

    /// Trips of four days in two places each, more places than two runs in the app may ask for.
    static func trip(_ n: Int, _ part: Int) -> GeoCoordinate {
        GeoCoordinate(latitude: 49.5 + Double(n % 10) * 0.2, longitude: 8.0 + Double(n / 10) * 0.6 + Double(part) * 0.12)
    }

    /// A year and a half at home and 35 trips.
    static func library() -> [AssetSnapshot] {
        var lib = LibraryBuilder()
        let start = Fixture.date("2024-01-01 12:00")
        for n in 0..<35 {
            let day = start.addingTimeInterval(Double(n * 16) * 86_400)
            for d in stride(from: 0, to: 11, by: 2) { _ = lib.photo(at: day.addingTimeInterval(Double(d) * 86_400), home) }
            for d in 11..<15 {
                for hour in 0..<3 {
                    _ = lib.photo(at: day.addingTimeInterval(Double(d) * 86_400 + Double(hour) * 3_600), trip(n, d < 13 ? 0 : 1))
                }
            }
        }
        return lib.assets
    }

    /// Two towns, far enough from every border.
    static func geocoder() -> FakeGeocoder { FakeGeocoder(answers: Array(FakeGeocoder.defaultAnswers.prefix(2))) }

    func setup(geocoder: any ReverseGeocoding = geocoder(), assets: [AssetSnapshot] = library()) async throws -> Setup {
        let s = try AnalysisReliabilityTests().setup(photos: 0, geocoder: geocoder, foregroundOnlineBudget: 60, batchSize: 50)
        await s.reader.set(assets: assets)
        return s
    }

    /// What "Dein Zuhause" and the question about it call the home.
    func homeName(_ s: Setup) async throws -> String? {
        let center = try #require(try await s.pipeline.detectedHome()).center
        #expect(GeoMath.distance(center, Self.home) < 5_000)
        return HomeName.components(near: center, facts: try await s.pipeline.factsForOverview().facts)?.locality
    }

    @Test func theHomeHasItsTownAfterTheFirstRun() async throws {
        let s = try await setup()
        let report = try await s.pipeline.run()
        #expect(report.isComplete)
        // The case is the one of the finding: more places on trips than a run may ask for.
        #expect(report.onlineRequests == RequestThrottle.apple.maxRequests && report.placesPendingOnline > 0)
        #expect(try await homeName(s) == "Rom")
    }

    /// The home of today first, then the former ones, the latest first; without a home the trips as before.
    @Test func everyHomeTheUserHasIsAskedForFirst() async throws {
        func firstCells(_ home: HomeSettings, _ count: Int) async throws -> [GeoCell] {
            let geocoder = CountingGeocoder(), s = try await setup(geocoder: geocoder)
            try await s.pipeline.setHomeSettings(home)
            _ = try await s.pipeline.run()
            return Array(geocoder.cells(sizeMeters: 5_000).prefix(count))
        }
        let detected = GeoCell(Self.home, sizeMeters: 5_000)
        // Two places of trips with few photos: by their priority alone they came somewhere among the 70 others.
        let (now, before, first) = (Self.trip(31, 1), Self.trip(17, 0), Self.trip(24, 1))
        let move = Fixture.date("2024-06-01 00:00"), earlier = Fixture.date("2023-06-01 00:00")
        func former(_ c: GeoCoordinate, _ until: Date) -> FormerHome { FormerHome(place: HomePlace(center: c, components: nil), until: until) }
        let chosen = HomeSettings(mode: .confirmed, confirmed: HomePlace(center: now, components: nil), confirmedFrom: move,
                                  former: [former(first, earlier), former(before, move)])
        let cells = try await firstCells(chosen, 3)
        for (n, place) in [now, before, first].enumerated() {
            #expect(GeoMath.distance(cells[n].center, place) < RecurringPlaceAnswers.matchRadiusMeters, "\(n)")
        }
        #expect(try await firstCells(HomeSettings(mode: .none), 1) != [detected])
        #expect(try await firstCells(HomeSettings(), 1) == [detected])
    }

    /// The night iOS ends after 20 lookups: no photo waits for its town while another only got a finer one.
    @Test func aNightEndedEarlyNamesPhotosWithoutATownFirst() async throws {
        let control = AnalysisRunControl()
        let geocoder = CountingGeocoder()
        let s = try await setup(geocoder: geocoder)
        _ = try await s.pipeline.run()
        let before = try await s.store.places()
        geocoder.stop(after: 20) { control.pause() }
        _ = try await s.pipeline.run(mode: .refinement, control: control)
        let after = try await s.store.places()
        let named = after.filter { $0.value.precisionMeters != nil && before[$0.key]?.precisionMeters == nil }
        let onlyFiner = after.filter { $0.value.precisionMeters == 1_000 && before[$0.key]?.precisionMeters == 5_000 }
        #expect(!named.isEmpty)
        #expect(after.contains { $0.value.precisionMeters == nil }, "the night ended before it had asked for all")
        #expect(onlyFiner.isEmpty, "\(onlyFiner.count) photos got a finer town before others had any")
    }

    struct Limit {
        var left: Int
        let then: @Sendable () -> Void
    }

    /// Answers like `FakeGeocoder` and says when it has answered often enough.
    final class CountingGeocoder: ReverseGeocoding, @unchecked Sendable {
        private let answers = TownsSoonerTests.geocoder()
        private let limit = Locked<Limit?>(nil)

        /// The raster cells asked for, in this order.
        func cells(sizeMeters: Double) -> [GeoCell] { answers.calls.map { GeoCell($0, sizeMeters: sizeMeters) } }

        func stop(after calls: Int, then: @escaping @Sendable () -> Void) { limit.withLock { $0 = Limit(left: calls, then: then) } }

        func reverseGeocode(_ coordinate: GeoCoordinate, in language: TitleLanguage) async throws -> PlaceComponents? {
            let ended: (@Sendable () -> Void)? = limit.withLock { limit in
                guard let now = limit else { return nil }
                limit = now.left > 1 ? Limit(left: now.left - 1, then: now.then) : nil
                return now.left == 1 ? now.then : nil
            }
            ended?()
            return try await answers.reverseGeocode(coordinate, in: language)
        }
    }
}
