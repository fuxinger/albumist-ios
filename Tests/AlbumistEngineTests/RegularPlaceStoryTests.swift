import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A place found by itself (`RegularPlace`, A274) through whole stories: albums made and taken back before and after it was found, the trial year, two
/// places side by side, months with a visit every week. Each is played twice, without the rule and with it, and compared: no photo may be in no
/// suggestion any more that was in one, none in two trips, no trip may come up. From the review of 30.12.2026. Invented lives.
@Suite("Places the user is regularly at: undo, trial year, two places")
struct RegularPlaceStoryTests {
    private static let flat = HomePipelineTests.hamburg, coast = GeoCoordinate(latitude: 54.8, longitude: 9.4)
    private static func north(_ kilometers: Double) -> GeoCoordinate {
        GeoCoordinate(latitude: flat.latitude + kilometers / 111.2, longitude: flat.longitude)
    }

    private struct Stay {
        var first: Int, last: Int
        var place = RegularPlaceStoryTests.flat
    }
    private static func visits(_ count: Int, every step: Int = 21, nights: Int, from: Int = 0, at place: GeoCoordinate = flat) -> [Stay] {
        (0..<count).map { Stay(first: from + step * $0, last: from + step * $0 + nights, place: place) }
    }

    /// One user with one store and one photo library: with the app of before, or with the rule.
    private final class World {
        let lib: LibraryBuilder, library: InMemoryPhotoLibrary, store: AlbumistStore, journal = InMemoryPlanStore()
        var setup: HomePipelineTests.Setup

        init(_ stays: [Stay], finds: Bool) throws {
            func day(_ plus: Int) -> String { RecurringHolidayReferenceTests.day("2025-06-06", plus: plus) }
            var lib = LibraryBuilder()
            lib.daily(from: "2024-10-01", to: "2026-11-10", at: Fixture.Places.munichHome, perDay: 2, hour: 18,
                      skipping: stays.map { (day($0.first), day($0.last)) })
            for stay in stays { lib.daily(from: day(stay.first), to: day(stay.last), at: stay.place, perDay: 8, hour: 6) }
            self.lib = lib
            library = InMemoryPhotoLibrary(assets: Set(lib.assets.map(\.id)))
            store = try AlbumistStore(url: nil)
            setup = try HomePipelineTests().setup({ [lib] in $0 = lib }, store: store, findsRegularPlaces: finds)
        }
        func update() async throws {
            setup = try HomePipelineTests().setup({ [lib] in $0 = lib }, inventory: try await library.currentInventory(), store: store,
                                                  findsRegularPlaces: true)
        }
        func run(_ scope: OrganizationScope? = nil) async throws { _ = try await setup.pipeline.run(scope: scope) }
        func proposals() async throws -> [AlbumProposal] {
            try #require(try await setup.pipeline.latestProposals()).proposals
                .sorted { ($0.dateRange?.start ?? .distantPast, $0.id.rawValue) < ($1.dateRange?.start ?? .distantPast, $1.id.rawValue) }
        }

        /// „Umsetzen“, as the app does it: the albums of `proposals`.
        func make(_ proposals: [AlbumProposal]) async throws -> ChangePlan {
            let yes = ProposalDecision.createNew(title: nil, folderPath: nil)
            var plan = OrganizationPlanner(rootFolderTitle: "Albumist", chunkSize: 50).makePlan(
                from: proposals.map { ConfirmedProposal(proposal: $0, decision: yes) }, inventory: try await library.currentInventory(),
                overrides: OverrideSet(try await store.overrides()))
            (plan.confirmedAt, plan.status) = (Date(), .confirmed)
            return try await execute(plan)
        }
        /// „Alles rückgängig machen“.
        func undo(_ plan: ChangePlan) async throws {
            var undo = UndoPlanner().undoPlan(for: plan, albums: try await store.managedAlbums(), current: try await library.currentInventory(),
                                              foldersByAlbumist: [], keptForOthers: [:], earlierUndos: [])
            (undo.confirmedAt, undo.status) = (Date(), .confirmed)
            _ = try await execute(undo)
            #expect(try await library.currentInventory().albums.isEmpty)
        }
        private func execute(_ plan: ChangePlan) async throws -> ChangePlan {
            let done = try await ChangeExecutor(library: library, store: journal).execute(plan), after = try await library.currentInventory()
            #expect(done.status == .completed)
            try await store.saveInventory(after)
            try await store.saveManagedAlbums(ManagedAlbumTracker().record(done, into: try await store.managedAlbums(), inventory: after))
            await setup.reader.set(inventory: after)
            _ = try await setup.pipeline.rematch()
            return done
        }
    }

    /// `now` (with the rule) beside `before` (without it).
    private func compare(_ before: World, _ now: World, _ step: String) async throws {
        let old = try await before.proposals(), new = try await now.proposals()
        let lost = Set(old.flatMap(\.assetIDs)).subtracting(new.flatMap(\.assetIDs))
        #expect(lost.isEmpty, "\(step): \(lost.count) photos in no suggestion")
        let trips = new.filter { $0.kind == .trip }, photos = trips.flatMap(\.assetIDs)
        #expect(photos.count == Set(photos).count, "\(step): photos in two trips")
        for trip in trips { #expect(old.contains { $0.id == trip.id && $0.assetIDs == trip.assetIDs }, "\(step): \(trip.title) \(trip.assetIDs.count)") }
        #expect(Set(new.map(\.title)).count == new.count || Set(old.map(\.title)).count != old.count, "\(step): two albums of one name")
    }

    /// Albums of trips and of the town, made before the place is found or after it, then taken back: what stands then is what would without them.
    @Test(arguments: [2, 3], [false, true]) func anAlbumIsMadeAndTakenBack(nights: Int, afterFinding: Bool) async throws {
        let stays = Self.visits(24, nights: nights) + [Stay(first: 21 * 6 + 5 + nights, last: 21 * 6 + 10 + nights, place: Self.coast)]
        let before = try World(stays, finds: false), now = try World(stays, finds: false), untouched = try World(stays, finds: true)
        for world in [before, now, untouched] { try await world.run() }
        if afterFinding {
            try await now.update()
            try await now.run()
        }
        var plans: [ChangePlan] = []
        for world in [before, now] {
            let all = try await world.proposals()
            plans.append(try await world.make(all.count > 4 ? [all[1], all[3], all[6]] : all))
        }
        try await now.update()
        for world in [before, now] { try await world.run() }
        try await compare(before, now, "made")
        #expect(try await now.library.currentInventory().albums.count == plans[1].appliedSources.count)
        for (world, plan) in zip([before, now], plans) { try await world.undo(plan) }
        for step in ["taken back, a run", "another run"] {
            for world in [before, now] { try await world.run() }
            try await compare(before, now, step)
            #expect(try await now.proposals().map(\.assetIDs) == untouched.proposals().map(\.assetIDs), "\(step)")
        }
    }

    /// Every third weekend for ten months, then every weekend for half a year: in the dense months the flat counts as a home (`CommuterArea`), and
    /// their photos are in the album of the town with or without the rule.
    @Test(arguments: [2, 3]) func thePhotosOfTheDenseMonthsStayInASuggestion(nights: Int) async throws {
        let stays = Self.visits(14, nights: nights) + Self.visits(12, every: 7, nights: 2, from: 300)
        let before = try World(stays, finds: false), now = try World(stays, finds: true)
        for world in [before, now] { try await world.run() }
        try await compare(before, now, "dense")
        #expect(try await now.proposals().allSatisfy { $0.kind != .trip })
    }

    /// Two such places `apart` km from each other, one after the other, and rare visits to the second one in the time of the first.
    @Test(arguments: [14.0, 20, 40]) func twoPlacesSideBySide(apart: Double) async throws {
        let second = Self.north(apart), rare = [10, 115, 220].map { Stay(first: $0, last: $0 + 2, place: second) }
        let stays = (Self.visits(14, nights: 2) + rare + Self.visits(9, nights: 2, from: 330, at: second)).sorted { $0.first < $1.first }
        let before = try World(stays, finds: false), now = try World(stays, finds: true)
        for _ in 1...2 {
            for world in [before, now] { try await world.run() }
            try await compare(before, now, "\(apart) km")
            #expect(try await now.setup.pipeline.recurringPlaceReport()?.regular?.count == (apart < 15 ? 1 : 2))
            // Each photo is in the album it was in.
            #expect(try await now.proposals().map(\.assetIDs) == before.proposals().map(\.assetIDs))
        }
    }

    /// The trial year first, the whole library, and back; the regular time ends before it, goes over New Year or begins later.
    @Test(arguments: [0, 100, 190]) func theTrialYearAndTheWholeLibrary(from: Int) async throws {
        let stays = Self.visits(9, nights: 3, from: from) + Self.visits(2, every: 80, nights: 3, from: from + 21 * 8 + 80)
        let before = try World(stays, finds: false), now = try World(stays, finds: true)
        for scope in [OrganizationScope.year(2026), .all, .year(2025), .all] {
            for world in [before, now] { try await world.run(scope) }
            try await compare(before, now, "\(scope)")
        }
        #expect(try await now.proposals().filter { $0.kind == .trip }.count == 2)
    }
}
