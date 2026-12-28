import Foundation
import AlbumistCore
@testable import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport
import Testing

/// BEFUNDE Z564: a trip the user chose is split or merged, its run is paused before it makes new suggestions, and "Dein Zuhause" is
/// changed: the trip came back whole. The change of home now waits until the split shows, so both come out as with a run between them.
@Suite("Home after split or merge")
struct HomeAfterSplitTests {
    enum Step: Hashable, Sendable {
        case split(Int), unsplit(Int), merge, unmerge, home(Int), run
        /// A run that found the trips and was paused before it saved the suggestions.
        case paused
    }

    static let homes = [Fixture.Places.gardaLake, Fixture.Places.rome, Fixture.Places.florence, Fixture.Places.naples,
                        GeoCoordinate(latitude: Fixture.Places.munichHome.latitude + 0.02, longitude: Fixture.Places.munichHome.longitude)]

    /// What the user has in the end: each trip's photos, and whether it is chosen.
    struct Trips: Hashable {
        var photos: [Set<AssetID>], chosen: [Bool]

        init(_ trips: [AlbumProposal], decisions: [AlbumistID: ProposalDecision]) {
            photos = trips.map(\.assetIDs)
            chosen = trips.map { decisions[$0.id]?.isAccepted == true }
        }
    }

    /// Rome from 12 to 19 May (32 photos) and Lake Garda on 20 and 21 May (8), one trip; Florence from 25 to 29 May (20); at home in
    /// Munich between them. Both trips are chosen.
    static func trips(after steps: [Step], onlyFirst: Bool = false) async throws -> Trips {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2026-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1,
                      skipping: [("2026-05-12", "2026-05-21"), ("2026-05-25", "2026-05-29")])
        let rome = lib.daily(from: "2026-05-12", to: "2026-05-19", at: Fixture.Places.rome, perDay: 4, hour: 10)
            + lib.daily(from: "2026-05-20", to: "2026-05-21", at: Fixture.Places.gardaLake, perDay: 4, hour: 10)
        let florence = lib.daily(from: "2026-05-25", to: "2026-05-29", at: Fixture.Places.florence, perDay: 4, hour: 10)
        let world = try SelectedPhotosTests.world(lib.assets), pipeline = world.pipeline, store = world.store
        let travelled = Set(rome + florence)
        func shown() async throws -> [AlbumProposal] {
            try #require(try await pipeline.latestProposals()).proposals.filter { $0.kind == .trip && !$0.assetIDs.isDisjoint(with: travelled) }
                .sorted { ($0.dateRange?.start ?? .distantPast, $0.id.rawValue) < ($1.dateRange?.start ?? .distantPast, $1.id.rawValue) }
        }
        #expect(try await pipeline.run().isComplete)
        let first = try await shown()
        try #require(first.map(\.assetIDs) == [Set(rome), Set(florence)])
        let chosen = Dictionary(uniqueKeysWithValues: first.prefix(onlyFirst ? 1 : 2).map { ($0.id, ProposalDecision.createNew(title: nil, folderPath: nil)) })
        try await store.setValue(chosen, forKey: AnalysisPipeline.Key.decisions)
        let dates = Dictionary(uniqueKeysWithValues: lib.assets.map { ($0.id, $0.creationDate ?? .distantPast) })
        let both = TripWorkshop.mergeInterval(try #require(first[0].dateRange), try #require(first[1].dateRange), members: rome + florence, dates: dates)
        func change(_ how: (TripCorrections) -> TripCorrections) async throws {
            try await pipeline.setTripCorrections(how(try await pipeline.tripCorrections()))
        }
        func day(_ day: Int) -> Date { Fixture.date("2026-05-\(day) 00:00") }
        for step in steps {
            switch step {
            case .split(let d): try await change { $0.splitting(at: day(d)) }
            case .unsplit(let d): try await change { $0.removing(.split(day(d))) }
            case .merge: try await change { $0.merging(both) }
            case .unmerge: try await change { $0.removing(.merge(both)) }
            case .home(let place):
                try await pipeline.setHomeSettings(HomeSettings().choosing(HomePlace(center: homes[place], components: nil), from: Fixture.date("2026-05-01"),
                                                                           date: Fixture.date("2026-07-01 12:00")))
                _ = try await pipeline.resuggest()
            case .run: #expect(try await pipeline.run().isComplete)
            case .paused:
                let control = AnalysisRunControl()
                await pipeline.setStopPointProbe { if $0 == .suggestionsBeforeSaving { control.pause() } }
                #expect(try await pipeline.run(control: control).pausedBecause == .userPaused)
                await pipeline.setStopPointProbe(nil)
            }
        }
        #expect(try await pipeline.run().isComplete)
        return Trips(try await shown(), decisions: try await store.value([AlbumistID: ProposalDecision].self, forKey: AnalysisPipeline.Key.decisions) ?? [:])
    }

    @Test("The split or merge holds", arguments: [Step.split(14), .split(16), .split(20), .merge], Array(homes.indices))
    func theChangeHolds(change: Step, home: Int) async throws {
        async let atOnce = Self.trips(after: [change, .home(home)])
        async let paused = Self.trips(after: [change, .paused, .home(home)])
        async let withARun = Self.trips(after: [change, .run, .home(home)])
        let expected = try await withARun, results = try await (atOnce, paused)
        #expect(results.0 == expected && results.1 == expected)
        // Rome and Lake Garda whole again is what the user had split.
        if case .split = change { #expect(results.0.photos.allSatisfy { $0.count < 40 } && results.0.chosen.filter(\.self).count == 2) }
    }

    /// The suggestions that would show the split cannot be made (here: a stored value this build cannot read).
    @Test func theChoiceOfHomeIsStoredEvenIfTheSplitCannotBeShown() async throws {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2026-01-01", to: "2026-03-31", at: Fixture.Places.munichHome, perDay: 1)
        let world = try SelectedPhotosTests.world(lib.assets)
        #expect(try await world.pipeline.run().isComplete)
        try await world.store.setValue("unreadable", forKey: AnalysisPipeline.Key.suggestedCorrections)
        let chosen = HomeSettings().choosing(HomePlace(center: Fixture.Places.rome, components: nil), from: Fixture.date("2026-02-01"),
                                             date: Fixture.date("2026-07-01 12:00"))
        try await world.pipeline.setHomeSettings(chosen)
        #expect(try await world.pipeline.homeSettings() == chosen)
    }

    @Test("Any order of changes: as with a run before the change of home", arguments: 1...24)
    func anyOrder(seed: Int) async throws {
        var random = RandomLibraryTests.Seeded(state: UInt64(seed * 131))
        let all: [Step] = [.split(14), .split(16), .split(20), .split(27), .unsplit(14), .unsplit(16), .unsplit(20), .merge, .unmerge, .run, .paused]
        // Home changes only after the last split or merge: a trip held since one before does not take a split yet (Z573).
        let changes = (0..<4).map { _ in all.randomElement(using: &random) ?? .run }
        let home = Step.home(Int.random(in: Self.homes.indices, using: &random)), onlyFirst = Bool.random(using: &random)
        async let now = Self.trips(after: changes + [home], onlyFirst: onlyFirst)
        async let expected = Self.trips(after: changes + [.run, home], onlyFirst: onlyFirst)
        let (a, b) = try await (now, expected)
        #expect(a == b, "\(changes) \(home): \(a.photos.map(\.count)) \(b.photos.map(\.count))")
    }
}
