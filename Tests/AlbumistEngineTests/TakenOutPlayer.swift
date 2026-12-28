import Foundation
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport

/// What the user does in `TakenOutCampaignTests`, and the dice it is chosen by: dropping one act leaves the others what they were.
struct TakenOutAct {
    enum Kind: CaseIterable {
        case takeOutSome, takeOutDays, putBack, putBackByAnOldNote
        case split, merge, undoChange, forgetChanges
        case name, notNow, startAgain, buildAnew, goneAndBack
    }

    var kind: Kind, dice: UInt64

    /// Mostly the acts it is about.
    static func some(_ count: Int, _ chance: inout RandomLibraryTests.Seeded) -> [TakenOutAct] {
        let often: [Kind] = [.takeOutSome, .takeOutSome, .takeOutDays, .putBack, .putBackByAnOldNote, .split, .split, .merge, .merge, .undoChange]
        return (0..<count).map { _ in TakenOutAct(kind: (often + Kind.allCases).randomElement(using: &chance)!, dice: chance.next()) }
    }
}

/// Plays the acts against the app. Each says what it was; "nothing" where there is nothing to do it with.
struct TakenOutPlayer {
    typealias Seeded = RandomLibraryTests.Seeded

    var user: TripUser
    let url: URL
    /// "Rückgängig" of the photos taken out before, with the trip it was then.
    var notes: [(photos: Set<AssetID>, trip: AlbumProposal)] = []
    /// What was wrong where a run was cut off: the trips may be new already then, and the suggestions not.
    var whereCutOff: [TakenOutCheck.Difference] = []

    private var pipeline: AnalysisPipeline { user.analysis.pipeline }

    init(user: TripUser, url: URL) { (self.user, self.url) = (user, url) }

    mutating func play(_ act: TakenOutAct) async throws -> String {
        var chance = Seeded(state: act.dice)
        let trips = try await user.trips(), index = trips.indices.randomElement(using: &chance)
        switch act.kind {
        case .takeOutSome, .takeOutDays: return try await takeOut(index, of: trips, days: act.kind == .takeOutDays, &chance)
        case .putBack, .putBackByAnOldNote: return try await putBack(index, of: trips, byNote: act.kind == .putBackByAnOldNote, &chance)
        case .split: return try await split(index, of: trips, &chance)
        case .merge: return try await merge(trips, &chance)
        case .undoChange, .forgetChanges: return try await takeBack(all: act.kind == .forgetChanges, &chance)
        case .name, .notNow: return try await decide(index, of: trips, notNow: act.kind == .notNow)
        case .startAgain:
            user.analysis = try user.analysis.restarted(at: url, pauseAfterChecks: nil)
        case .buildAnew:
            try await pipeline.resetAnalysis()
        case .goneAndBack: return try await goneAndBack(index, of: trips)
        }
        try await user.analyse()
        return act.kind == .startAgain ? "start again" : "build anew"
    }

    private mutating func takeOut(_ index: Int?, of trips: [AlbumProposal], days: Bool, _ chance: inout Seeded) async throws -> String {
        guard let index else { return "nothing" }
        let left = trips[index].assetIDs.subtracting(user.out).sorted { (user.dates[$0]!, $0) < (user.dates[$1]!, $1) }
        let photos = !days ? left.filter { _ in Int.random(in: 0..<4, using: &chance) == 0 }
            : Bool.random(using: &chance) ? Array(left.prefix(left.count / 2)) : Array(left.suffix(left.count / 3))
        // A photo without a place between two trips is offered in both: out of all that show it.
        for shown in trips { try await user.takeOut(shown.assetIDs.intersection(photos), of: shown) }
        notes.append((Set(photos), trips[index]))
        return "\(photos.count) out of trip \(index)"
    }

    /// All photos of a trip are deleted, and put back from Photos' "Recently Deleted" after an analysis.
    private func goneAndBack(_ index: Int?, of trips: [AlbumProposal]) async throws -> String {
        guard let index else { return "nothing" }
        try await user.withoutPhotos(of: trips[index]) { try await user.analyse() }
        try await user.analyse()
        return "trip \(index) gone and back"
    }

    private mutating func putBack(_ index: Int?, of trips: [AlbumProposal], byNote: Bool, _ chance: inout Seeded) async throws -> String {
        var photos: Set<AssetID>
        if byNote {
            guard let note = notes.randomElement(using: &chance) else { return "nothing" }
            photos = note.photos.intersection(user.out)
            try await user.putBack(photos, into: note.trip)
        } else {
            guard let index else { return "nothing" }
            photos = trips[index].assetIDs.intersection(user.out)
            for photo in photos.sorted() where Bool.random(using: &chance) { photos.remove(photo) }
        }
        for shown in trips { try await user.putBack(shown.assetIDs.intersection(photos), into: shown) }
        return "\(photos.count) back " + (byNote ? "by an old note" : "into trip \(index ?? 0)")
    }

    private mutating func split(_ index: Int?, of trips: [AlbumProposal], _ chance: inout Seeded) async throws -> String {
        guard let index else { return "nothing" }
        let days = try await user.days(of: trips[index])
        guard days.count > 1 else { return "nothing" }
        let day = Int.random(in: 1..<days.count, using: &chance)
        try await change(pipeline.tripCorrections().splitting(at: TripWorkshop.splitInstant(before: days[day])), &chance)
        return "split trip \(index) before day \(day)"
    }

    private mutating func merge(_ trips: [AlbumProposal], _ chance: inout Seeded) async throws -> String {
        guard trips.count > 1 else { return "nothing" }
        let index = Int.random(in: 1..<trips.count, using: &chance), (one, next) = (trips[index - 1], trips[index])
        let interval = TripWorkshop.mergeInterval(one.dateRange!, next.dateRange!, members: Array(one.assetIDs) + Array(next.assetIDs), dates: user.dates)
        try await change(pipeline.tripCorrections().merging(interval), &chance)
        return "merge trips \(index - 1) and \(index)"
    }

    private mutating func takeBack(all: Bool, _ chance: inout Seeded) async throws -> String {
        let corrections = try await pipeline.tripCorrections()
        let changes = corrections.forcedBreaks.map(TripChange.split) + corrections.forcedJoins.map(TripChange.merge)
        guard let one = changes.randomElement(using: &chance) else { return "nothing" }
        try await change(all ? corrections.withoutSplitsAndMerges() : corrections.removing(one), &chance)
        return all ? "forget all changes" : "take back a \(one)"
    }

    private func decide(_ index: Int?, of trips: [AlbumProposal], notNow: Bool) async throws -> String {
        guard let index, !notNow || trips.count > 2 else { return "nothing" }
        guard notNow else {
            try await user.analysis.store.setValue([trips[index].id: "Eine Reise"], forKey: AnalysisPipeline.Key.titles)
            return "name trip \(index)"
        }
        try await user.analysis.store.addOverride(UserOverride(scope: .source(trips[index].id), decision: .rejectProposal))
        _ = try await pipeline.resuggest(always: true)
        return "not now: trip \(index)"
    }

    /// Stores a split, a merge or its end and lets the analysis apply it. In one of three the app ends before or in the middle of it.
    private mutating func change(_ corrections: TripCorrections, _ chance: inout Seeded) async throws {
        try await pipeline.setTripCorrections(corrections)
        if Int.random(in: 0..<3, using: &chance) == 0 {
            user.analysis = try user.analysis.restarted(at: url, pauseAfterChecks: Int.random(in: 0..<6, using: &chance))
            _ = try await pipeline.run()
            user.analysis = try user.analysis.restarted(at: url, pauseAfterChecks: nil)
            whereCutOff = try await user.differences()
        }
        try await user.analyse()
    }
}
