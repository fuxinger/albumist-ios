import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// What the user does with a trip that is found another way since (`TripsAsBefore`, A249): the same steps with the way of before all along and
/// with the change give the same trips. The cases of the last check of the change (30.12.2026).
@Suite("A chosen trip goes on as before when the home is found another way")
struct HomeRuleChangeCasesTests {
    typealias Setup = HomePipelineTests.Setup
    private static let palma = GeoCoordinate(latitude: 39.57, longitude: 2.65), berlin = GeoCoordinate(latitude: 52.52, longitude: 13.4)
    private static let rome = GeoCoordinate(latitude: 41.9, longitude: 12.5)
    private let base = HomePipelineTests()

    struct Life { var months = Set<AssetID>(), rome = Set<AssetID>(), palma = Set<AssetID>() }

    /// Moved to Munich in February 2023, the next visit to Hamburg at Christmas (Z608): by the days with photos one long trip of the months until
    /// then with two holidays in it, by the time the holidays alone. `commute`: weeks to and fro at the end.
    @discardableResult
    private static func moved(_ lib: inout LibraryBuilder, commute: Int = 0, more: Bool = false) -> Life {
        let munich = Fixture.Places.munichHome
        lib.daily(from: "2019-01-01", to: "2023-02-15", at: HomePipelineTests.hamburg, perDay: 4, everyNthDay: 14)
        var months = lib.daily(from: "2023-02-20", to: "2023-05-07", at: munich, perDay: 4, everyNthDay: 5)
        let inRome = lib.daily(from: "2023-05-10", to: "2023-05-17", at: rome, perDay: 8)
        months += lib.daily(from: "2023-05-20", to: "2023-08-03", at: munich, perDay: 4, everyNthDay: 5)
        let inPalma = lib.daily(from: "2023-08-06", to: "2023-08-16", at: palma, perDay: 8)
        months += lib.daily(from: "2023-08-20", to: "2023-12-17", at: munich, perDay: 4, everyNthDay: 5)
        lib.daily(from: "2023-12-20", to: "2024-01-06", at: HomePipelineTests.hamburg, perDay: 4)
        lib.daily(from: "2024-01-09", to: "2026-06-01", at: munich, perDay: 4, everyNthDay: 5)
        if more { months += lib.daily(from: "2023-09-01", to: "2023-11-01", at: munich, perDay: 2, everyNthDay: 20, hour: 20) }
        for day in 0..<commute * 7 {
            let date = RecurringHolidayReferenceTests.day("2026-06-08", plus: day)
            lib.daily(from: date, to: date, at: day % 7 < 5 ? berlin : munich, perDay: 3)
        }
        return Life(months: Set(months), rome: Set(inRome), palma: Set(inPalma))
    }
    private func trips(_ s: Setup) async throws -> [AlbumProposal] {
        try #require(try await s.pipeline.latestProposals()).proposals.filter { $0.kind == .trip }.sorted { $0.dateRange!.start < $1.dateRange!.start }
    }
    private func choose(_ ids: [AlbumistID], named names: [AlbumistID: String] = [:], _ s: Setup) async throws {
        let chosen = Dictionary(uniqueKeysWithValues: ids.map { ($0, ProposalDecision.createNew(title: nil, folderPath: nil)) })
        try await s.store.setValue(chosen, forKey: AnalysisPipeline.Key.decisions)
        try await s.store.setValue(names, forKey: AnalysisPipeline.Key.titles)
    }

    enum Case: String, CaseIterable, Sendable {
        case nothing, more, deleted, takenOut, split, splitAtOnce, merged, oneYear, tripsOff, answer, home, rebuilt, meanwhile, setAside
    }

    private static let split = TripCorrections().splitting(at: Fixture.date("2023-07-01 00:00"))

    /// One library through the steps of `which`, with the way of before all along (`changes` false) or found the new way from the update on.
    private func result(_ which: Case, named: Bool, changes: Bool) async throws -> [[AlbumProposal]] {
        var life = Life()
        let s = try base.setup { life = Self.moved(&$0) }
        await s.pipeline.setHomeRule(.photoDays)
        _ = try await s.pipeline.run()
        let before = try await trips(s), long = try #require(before.first)
        let mean = { try await choose(named ? [] : which == .merged ? before.map(\.id) : [long.id], named: named ? [long.id: "Neue Wohnung"] : [:], s) }
        if which != .meanwhile { try await mean() }
        try await atTheUpdate(which, s, without: life.rome)
        if changes { await s.pipeline.setHomeRule(nil) }
        if which == .meanwhile {
            let control = AnalysisRunControl()
            await s.pipeline.setStopPointProbe { if $0 == .suggestionsBeforeSaving { control.pause() } }
            _ = try await s.pipeline.run(control: control)
            await s.pipeline.setStopPointProbe(nil)
            // Also a run that still works finds the trips again then (`patternsAfterAHomeChange`).
            #expect(try await !s.pipeline.aTripOfBeforeIsMeantSince())
            try await mean()
            #expect(try await s.pipeline.aTripOfBeforeIsMeantSince() == changes)
        }
        _ = try await s.pipeline.run(scope: which == .oneYear ? .year(2025) : .all)
        var results = [try await trips(s)]
        try await afterwards(which, s, life, long)
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            results.append(try await trips(s))
        }
        return results
    }

    /// What is so in the run of the update.
    private func atTheUpdate(_ which: Case, _ s: Setup, without photos: Set<AssetID>) async throws {
        switch which {
        case .oneYear: _ = try await s.pipeline.run(scope: .year(2025))
        case .tripsOff:
            var without = s.settings
            without.enabledAreas.remove(.trips)
            await s.pipeline.update(settings: without)
            _ = try await s.pipeline.run()
        case .setAside:
            await s.reader.set(selection: Set(s.lib.assets.map(\.id)).subtracting(photos))
            await s.reader.set(access: .limited)
        case .splitAtOnce: try await s.pipeline.setTripCorrections(Self.split)
        case .home: try await s.pipeline.setHomeSettings(HomeSettings(mode: .none))
        default: break
        }
    }

    /// What comes after that run.
    private func afterwards(_ which: Case, _ s: Setup, _ life: Life, _ long: AlbumProposal) async throws {
        switch which {
        case .more, .deleted:
            var lib = LibraryBuilder()
            Self.moved(&lib, more: which == .more)
            await s.reader.set(assets: lib.assets.filter { which == .more || !life.palma.contains($0.id) })
        case .takenOut:
            for photo in life.rome.sorted().prefix(3) {
                try await s.store.addOverride(UserOverride(scope: .assetInSource(photo, long.id), decision: .neverAdd))
            }
        case .split: try await s.pipeline.setTripCorrections(Self.split)
        case .merged:
            let both = DateInterval(start: Fixture.date("2023-02-19"), end: Fixture.date("2024-01-07"))
            try await s.pipeline.setTripCorrections(TripCorrections().merging(both))
        case .tripsOff: await s.pipeline.update(settings: s.settings)
        case .answer:
            let vienna = PlaceAnswer(id: AlbumistID("vienna"), center: GeoCoordinate(latitude: 48.2, longitude: 16.37), oftenHere: true, name: nil,
                                     answeredAt: Fixture.date("2026-11-15"))
            try await s.pipeline.setRecurringPlaceAnswers(RecurringPlaceAnswers(places: [vienna]))
        case .rebuilt: try await s.pipeline.resetAnalysis()
        case .setAside:
            await s.reader.set(selection: nil)
            await s.reader.set(access: .full)
        default: break
        }
    }

    @Test(arguments: Case.allCases, [true, false]) func theChosenTripGoesOn(_ which: Case, named: Bool) async throws {
        let before = try await result(which, named: named, changes: false), after = try await result(which, named: named, changes: true)
        for (run, (old, new)) in zip(before, after).enumerated() {
            #expect(new.map(\.id) == old.map(\.id) && new.map(\.assetIDs) == old.map(\.assetIDs),
                    "run \(run): \(old.map(\.assetIDs.count)) \(new.map(\.assetIDs.count))")
            #expect(new.map(\.title) == old.map(\.title) && new.map(\.dateRange) == old.map(\.dateRange), "run \(run)")
        }
    }

    // MARK: Someone begins to go to and fro

    private func beginToCommute(_ s: Setup) async throws {
        var lib = LibraryBuilder()
        Self.moved(&lib, commute: 6)
        await s.reader.set(assets: lib.assets)
    }

    /// One holiday chosen or both: they stay, and no photo of them is in the long trip as well.
    @Test(arguments: ["rome", "palma", "both"]) func noPhotoIsInTwoTrips(chosen: String) async throws {
        var life = Life()
        let s = try base.setup { life = Self.moved(&$0) }
        _ = try await s.pipeline.run()
        let holidays = try await trips(s).filter { [life.rome, life.palma].contains($0.assetIDs) }
        try #require(holidays.count == 2)
        try await choose(chosen == "both" ? holidays.map(\.id) : [holidays[chosen == "rome" ? 0 : 1].id], s)
        try await beginToCommute(s)
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            let now = try await trips(s)
            #expect(try await s.pipeline.latestProposals()?.homeRule == .photoDays)
            #expect(now.filter { [life.rome, life.palma].contains($0.assetIDs) }.map(\.id) == holidays.map(\.id))
            #expect(now.reduce(0) { $0 + $1.assetIDs.count } == now.reduce(into: Set<AssetID>()) { $0.formUnion($1.assetIDs) }.count)
        }
    }

    /// The album of one holiday: the long trip around it is no trip its photos are missing from.
    @Test(arguments: ["rome", "palma"]) func theAlbumOfAHolidayIsNotToGrow(of: String) async throws {
        var life = Life()
        let s = try base.setup { life = Self.moved(&$0) }
        _ = try await s.pipeline.run()
        let photos = of == "rome" ? life.rome : life.palma, album = CollectionID("album")
        let trip = try #require(try await trips(s).first { $0.assetIDs == photos })
        try await s.store.saveManagedAlbums([ManagedAlbumState(albumID: album, sourceID: trip.id, lastKnownTitle: of, lastKnownParentID: nil,
                                                               lastKnownMembers: photos, addedByAlbumist: photos, createdByAlbumist: true)])
        await s.reader.set(inventory: CollectionInventory([CollectionSnapshot(id: album, title: of, assetIDs: photos)]))
        _ = try await s.pipeline.run()
        try await beginToCommute(s)
        for _ in 1...2 {
            _ = try await s.pipeline.run()
            let shown = try #require(try await s.pipeline.latestProposals())
            #expect(shown.homeRule == .photoDays && !shown.proposals.contains { $0.id == trip.id })
            #expect(!shown.matches.values.contains { $0.status == .extendable })
        }
    }
}
