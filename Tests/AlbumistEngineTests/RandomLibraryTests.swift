import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistWorldMap
import AlbumistTestSupport

/// Final stress test: many different, randomly built photo libraries (different homes,
/// sparse or busy everyday photos, 0 to 12 trips, some back to back, photos without place, screenshots,
/// existing albums) go through the whole cycle. Rules that must hold for every library:
/// suggestions only contain real photos, trips never share photos, every real trip is found,
/// a second analysis gives the same result, applying never touches a photo, every applied
/// suggestion ends up complete in its album, and undo restores the user's albums.
@Suite("Random libraries (final stress test)")
struct RandomLibraryTests {
    static let homes: [GeoCoordinate] = [
        Fixture.Places.munichHome,
        GeoCoordinate(latitude: 53.5511, longitude: 9.9937),   // Hamburg
        GeoCoordinate(latitude: 48.2082, longitude: 16.3738),  // Vienna
        GeoCoordinate(latitude: 47.3769, longitude: 8.5417),   // Zurich
        GeoCoordinate(latitude: 52.5200, longitude: 13.4050),  // Berlin
    ]

    struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }

    struct PlannedTrip {
        var start: Date
        var days: Int
        var destination: GeoCoordinate
        var photos: [AssetID]
    }

    struct Library {
        var assets: [AssetSnapshot]
        var trips: [PlannedTrip]
        var albums: [CollectionSnapshot]
        var description: String
        /// The photos with a place for which the library itself has no country (at sea). None in a random library: its geocoder
        /// names every place.
        var withoutCountry: Set<AssetID> = []
    }

    static func day(_ base: String, plus days: Int) -> Date {
        Fixture.calendar.date(byAdding: .day, value: days, to: Fixture.date(base))!
    }

    static func iso(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Fixture.calendar
        f.timeZone = Fixture.utc
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    static func offset(_ c: GeoCoordinate, km: Double, bearing degrees: Double) -> GeoCoordinate {
        let rad = degrees * .pi / 180
        let lat = c.latitude + km / 111.0 * cos(rad)
        let lon = c.longitude + km / (111.0 * cos(c.latitude * .pi / 180)) * sin(rad)
        return GeoCoordinate(latitude: lat, longitude: lon)
    }

    /// A random but reproducible library for one seed.
    static func library(seed: Int) -> Library {
        var rng = Seeded(state: UInt64(seed) &* 0x2545F4914F6CDD1D)
        var lib = LibraryBuilder()
        let home = homes[Int.random(in: 0..<homes.count, using: &rng)]
        let farAway = LoadTests.destinations.filter { GeoMath.distance($0, home) > 400_000 }

        // Trips in distinct months of 2024 and 2025, 2 to 9 days each.
        let tripCount = Int.random(in: 0...6, using: &rng)
        let months = Array(Array(0..<24).shuffled(using: &rng).prefix(tripCount)).sorted()
        var plans: [(start: Date, days: Int, destination: GeoCoordinate, perDay: Int)] = []
        for month in months {
            let start = day("2024-01-05", plus: month * 30 + Int.random(in: 0..<10, using: &rng))
            // Mostly far away; sometimes a short trip 80 to 250 km from home (lakes, mountains).
            let near = Bool.random(using: &rng) && Bool.random(using: &rng)
            let destination = near
                ? offset(home, km: Double.random(in: 80...250, using: &rng), bearing: Double.random(in: 0..<360, using: &rng))
                : farAway[Int.random(in: 0..<farAway.count, using: &rng)]
            plans.append((start, Int.random(in: 2...9, using: &rng), destination, Int.random(in: 3...25, using: &rng)))
            // Sometimes a second trip right after: two days at home, then somewhere else.
            if Bool.random(using: &rng), let last = plans.last {
                let next = day(iso(last.start), plus: last.days + 2)
                let other = farAway.filter { GeoMath.distance($0, last.destination) > 400_000 }
                if let destination = other.randomElement(using: &rng) {
                    plans.append((next, Int.random(in: 2...6, using: &rng), destination, Int.random(in: 5...25, using: &rng)))
                }
            }
        }

        // Everyday life at home: busy (daily) or sparse (every few days), never during a trip.
        let skipping = plans.map { (iso($0.start), iso(day(iso($0.start), plus: $0.days - 1))) }
        let homePerDay = Int.random(in: 1...3, using: &rng)
        let everyNth = Int.random(in: 1...4, using: &rng)
        lib.daily(from: "2023-06-01", to: "2026-03-31", at: home, perDay: homePerDay, everyNthDay: everyNth, hour: 18, skipping: skipping)

        var trips: [PlannedTrip] = []
        for plan in plans {
            let ids = lib.daily(from: iso(plan.start), to: iso(day(iso(plan.start), plus: plan.days - 1)),
                                at: plan.destination, perDay: plan.perDay, hour: 9)
            trips.append(PlannedTrip(start: plan.start, days: plan.days, destination: plan.destination, photos: ids))
        }

        // Photos without a place, and screenshots, at random times.
        for _ in 0..<Int.random(in: 0...30, using: &rng) {
            _ = lib.photo(at: day("2023-06-01", plus: Int.random(in: 0..<1000, using: &rng)), nil)
        }
        for _ in 0..<Int.random(in: 0...20, using: &rng) {
            _ = lib.photo(at: day("2023-06-01", plus: Int.random(in: 0..<1000, using: &rng)), nil, subtypes: .screenshot)
        }

        // A few albums the user made, some of them with part of a trip.
        var albums: [CollectionSnapshot] = []
        for i in 0..<Int.random(in: 0...4, using: &rng) {
            let source = trips.isEmpty || Bool.random(using: &rng) ? lib.assets.map(\.id) : trips[Int.random(in: 0..<trips.count, using: &rng)].photos
            let members = Set(source.shuffled(using: &rng).prefix(Int.random(in: 1...max(1, source.count / 2), using: &rng)))
            albums.append(CollectionSnapshot(id: CollectionID("user-\(i)"), title: "Mein Album \(i)", assetIDs: members))
        }
        let description = "seed \(seed): \(lib.assets.count) photos, \(trips.count) trips, home \(homePerDay)/day every \(everyNth) days, \(albums.count) albums"
        return Library(assets: lib.assets, trips: trips, albums: albums, description: description)
    }

    func pipeline(_ library: Library, store: AlbumistStore, reader: InMemoryLibraryReader) -> AnalysisPipeline {
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        return AnalysisPipeline(
            store: store, reader: reader, analyzer: FakeContentAnalyzer(labels: { _ in [] }, text: { _ in "" }),
            geocoder: FakeGeocoder(), map: DecisionLifecycleTests.map, conditions: FakeConditions(pauseAfterChecks: nil),
            settings: settings, calendar: Fixture.calendar, time: ManualTime().source, batchSize: 200
        )
    }

    /// 16 libraries per run; `ALBUMIST_STRESS_SEEDS=500` checks more. A seed that once failed
    /// runs every time (230: the first analysis counted the days of frequent places before the
    /// clocks of their places were known, and a second one found a place more; 3.12.2026).
    /// 582, 967, 1667: three or four weekends in Paris, Athens or Rome within a year are routine
    /// visits that the album of their town holds (rule 3; Z193, E30-50, 14.12.2026). 1830: two
    /// nine-day holidays in Paris made it home for someone with few photos at home, and neither
    /// was a trip (Z193, 14.12.2026). 16314: the third of four holidays in Barcelona within a year
    /// was hidden by the limit of four arrivals that Z207 removed (Oracle campaign A136, 15.12.2026).
    /// 175182: the second analysis took the region from 45 photos of a trip, and the album of the two trips to that
    /// region went: the map's answer for a 100 m cell came from the photo looked up first (Z229, campaign A137, 16.12.2026).
    /// 240829: the same the other way round, the second analysis gave a suggestion more (Z229, Linux campaign run 8).
    /// 188395: the last two of four stays in Sydney, under three weeks apart with five days at home between, were one stay
    /// with too many days at home to be away; Sydney became habitual and two trips went (Z231, Linux campaign A137 run 5).
    /// 261320: four trips to the same far place in three months were all counted as days at home (Z255, run 9).
    /// 355647: the second analysis gave a suggestion more, as 240829 (Z229, Linux campaign run 13, green since the fix).
    /// 396745: two nine-day trips to one far place with 18 days at home between, as long back as there, were days at home
    /// (Z255, Linux campaign run 15: red with the first version of the fix, which counted only longer times back).
    static let regressions = [230, 582, 967, 1667, 1830, 16314, 175182, 188395, 240829, 261320, 355647, 396745]
    static let seeds: [Int] = {
        let count = ProcessInfo.processInfo.environment["ALBUMIST_STRESS_SEEDS"].flatMap(Int.init) ?? 16
        // Campaigns run blocks of new seeds (ALBUMIST_STRESS_FIRST_SEED=2001 ALBUMIST_STRESS_SEEDS=1000, A133).
        let first = ProcessInfo.processInfo.environment["ALBUMIST_STRESS_FIRST_SEED"].flatMap(Int.init) ?? 1
        let range = first..<(first + count)
        return Array(range) + regressions.filter { !range.contains($0) }
    }()

    @Test(arguments: seeds)
    func everyRuleHoldsForARandomLibrary(seed: Int) async throws {
        try await everyRuleHolds(Self.library(seed: seed))
    }

    /// The seven rules for one library; also for the shapes of G8 (`RandomLibraryTests+Shapes`), where rule 3 is left
    /// out when the app cannot know home without the user's answer (`findsEveryTrip`). Returns the suggestions of the
    /// first analysis.
    @discardableResult
    func everyRuleHolds(_ library: Library, findsEveryTrip: Bool = true) async throws -> ProposalSnapshot {
        let note = Comment(rawValue: library.description)
        let all = Set(library.assets.map(\.id))
        let initial = CollectionInventory(library.albums)
        let store = try AlbumistStore(url: nil)
        let reader = InMemoryLibraryReader(assets: library.assets, inventory: initial)
        let pipeline = pipeline(library, store: store, reader: reader)

        _ = try await pipeline.run()
        let snapshot = try #require(try await pipeline.latestProposals(), note)

        // 1. Suggestions contain only real photos, and have a name.
        for proposal in snapshot.proposals {
            #expect(!proposal.assetIDs.isEmpty, note)
            #expect(proposal.assetIDs.isSubset(of: all), note)
            #expect(!proposal.title.trimmingCharacters(in: .whitespaces).isEmpty, note)
        }

        // 2. Trips never share photos.
        let tripProposals = snapshot.proposals.filter { $0.kind == .trip }
        var seen: Set<AssetID> = []
        for trip in tripProposals {
            #expect(seen.isDisjoint(with: trip.assetIDs), "\(trip.title) shares photos with another trip. \(library.description)")
            seen.formUnion(trip.assetIDs)
        }

        // 3. Every real trip big enough for an album (5 shots by default since E30-58, R2; the
        //    libraries here make no bursts, so photos) is found:
        //    one trip suggestion holds at least 80 % of its photos. Three short trips (up to three
        //    days) to one place beginning within a year are routine visits: the album of that
        //    place that stands for them holds them instead (`ProposalEngine.regularDestinations`,
        //    E30-50; a day more here, the app counts the days on the photos' clocks).
        let minimum = OrganizationSettings().trips.minShots
        let open = Set(snapshot.proposals.map(\.id))
        let routineAlbums = snapshot.standIns.filter { $0.reason == .routineVisit && open.contains($0.suggestion) }.map(\.assetIDs)
        let year: TimeInterval = 366 * 86_400
        func isRoutineVisit(_ trip: PlannedTrip) -> Bool {
            guard trip.days <= 3 else { return false }
            let starts = library.trips.filter { $0.days <= 3 && GeoMath.distance($0.destination, trip.destination) <= 5_000 }.map(\.start)
            return starts.contains { first in
                first <= trip.start && trip.start.timeIntervalSince(first) <= year
                    && starts.filter { $0 >= first && $0.timeIntervalSince(first) <= year }.count >= 3
            }
        }
        for trip in library.trips where findsEveryTrip && trip.photos.count >= minimum {
            let photos = Set(trip.photos)
            let holders = tripProposals.map(\.assetIDs) + (isRoutineVisit(trip) ? routineAlbums : [])
            let best = holders.map { $0.intersection(photos).count }.max() ?? 0
            #expect(best * 5 >= photos.count * 4,
                    "Trip \(Self.iso(trip.start)) (\(trip.days) days, \(photos.count) photos) found only \(best). \(library.description)")
        }

        // 4. A second analysis of the same library gives the same suggestions.
        _ = try await pipeline.run()
        let again = try #require(try await pipeline.latestProposals(), note)
        #expect(Set(again.proposals.map(\.id)) == Set(snapshot.proposals.map(\.id)), note)

        // 5. Matches only point at albums that exist.
        for match in snapshot.matches.values {
            if let best = match.best { #expect(initial[best.albumID] != nil, note) }
        }

        // 6. Applying the safe suggestions never touches a photo, and every applied
        //    suggestion is complete in its album afterwards.
        let lifecycle = DecisionLifecycleTests()
        let photoLibrary = InMemoryPhotoLibrary(assets: all, collections: library.albums)
        let world = DecisionLifecycleTests.World(store: store, reader: reader, library: photoLibrary, pipeline: pipeline,
                                                 rome: [], paris: [], all: all, initial: initial)
        let items = lifecycle.acceptSafe(snapshot)
        let executed = try await lifecycle.apply(items, in: world)
        #expect(executed.status == .completed, note)
        #expect(await photoLibrary.assets == all, note)
        let after = try await photoLibrary.currentInventory()
        let states = try await store.managedAlbums()
        for item in items {
            let state = states.first { $0.allSourceIDs.contains(item.proposal.id) }
            let members = state.flatMap { after[$0.albumID] }?.assetIDs ?? []
            #expect(item.proposal.assetIDs.isSubset(of: members), "\(item.proposal.title) is not complete in its album. \(library.description)")
        }

        // 7. Undo brings back exactly the albums the user had.
        let undo = lifecycle.confirmed(UndoPlanner().undoPlan(for: executed, current: after))
        let undone = try await ChangeExecutor(library: photoLibrary, store: InMemoryPlanStore()).execute(undo)
        #expect(undone.status == .completed, note)
        let restored = try await photoLibrary.currentInventory()
        #expect(Set(restored.albums.map(\.id)) == Set(initial.albums.map(\.id)), note)
        for album in initial.albums { #expect(restored[album.id] == album, note) }
        return snapshot
    }
}
