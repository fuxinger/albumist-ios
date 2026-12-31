import Foundation
import AlbumistCore
import AlbumistStore

/// The trips the user chose or named, when the home is found another way since (`HomeRule`): they began to go to and fro between two places,
/// or the app was updated. The user changed nothing, so these trips go on being found the way they were, in the photos of today: with later
/// ones, without deleted ones, split where the user splits them (`TripAnalysis.keeping`). Only as long as the user means the trip: chosen, named
/// or made an album since, until it is put aside. Stored with the trips (`Key.tripsAsBefore`), so every screen, count and suggestion has the
/// same trips, whatever is shown of them just then.
struct TripsAsBefore: Codable, Hashable, Sendable {
    /// How they are found.
    var rule: HomeRule
    /// The trips found that way in the last analysis, and when they were.
    var spans: [AlbumistID: DateInterval] = [:]
    /// The times they are found that way in (`TripAnalysis.asBefore`): one can hold several trips, as the halves of one the user split.
    var times: [DateInterval] = []
    /// All trips of before, while the suggestions on screen are still made of them: the user may choose or name another one meanwhile.
    var onScreen: [AlbumistID: DateInterval]?
    /// Those of them the user means, as far as the last analysis knew.
    var meant: Set<AlbumistID> = []

    /// Where to find them that way again: as long as the user means one trip of a time, all of it.
    var meantSpans: [DateInterval] {
        let meant = (onScreen ?? spans).filter { meant.contains($0.key) }.values.sorted()
        return meant + (onScreen == nil ? times.filter { time in meant.contains(where: time.intersects) } : [])
    }

    /// `trips` are found now, those within `times` this way. One the user means that is not found at all, because its photos are set aside under
    /// „Ausgewählte Fotos“ or still load, may come back.
    mutating func found(_ trips: [Trip], in times: [DateInterval]) {
        let now = Set(trips.map(\.id)), away = (onScreen ?? spans).filter { meant.contains($0.key) && !now.contains($0.key) }
        self.times = times
        let kept = trips.filter { trip in times.contains { $0.intersects(trip.span) } }
        spans = Dictionary(kept.map { ($0.id, $0.span) }, uniquingKeysWith: { first, _ in first }).merging(away) { found, _ in found }
    }
}

extension AnalysisPipeline {
    /// The trips that may have to stay as they were, now that the home is found by `rule`; nil: none.
    func tripsAsBefore(now rule: HomeRule) async throws -> TripsAsBefore? {
        let stored = try await readable { try await store.value(TripsAsBefore.self, forKey: Key.tripsAsBefore) }
        var before: TripsAsBefore
        if let report = try await recurringPlaceReport(), report.homeRule ?? .photoDays != rule {
            // Found another way since the last analysis. Those kept until now were found this way all along.
            let trips = try await store.value([Trip].self, forKey: Key.trips) ?? []
            let others = trips.filter { stored?.spans[$0.id] == nil }.map { ($0.id, $0.span) }
            before = TripsAsBefore(rule: rule.other, onScreen: Dictionary(others, uniquingKeysWith: { first, _ in first }))
        } else {
            guard let stored, stored.rule != rule else { return nil }
            before = stored
            if try await latestProposals().map({ $0.homeRule ?? .photoDays }) == rule { before.onScreen = nil }
        }
        before.meant = try await meant(of: before)
        return before
    }

    /// Before the stored analysis goes („Analyse neu aufbauen“): how its trips were found, for the next one.
    func rememberTripsFound() async throws {
        guard let report = try await recurringPlaceReport(), try await store.value(TripsAsBefore.self, forKey: Key.tripsAsBefore) == nil else { return }
        let trips = (try await store.value([Trip].self, forKey: Key.trips) ?? []).map { ($0.id, $0.span) }
        try await remember(TripsAsBefore(rule: report.homeRule ?? .photoDays, onScreen: Dictionary(trips, uniquingKeysWith: { first, _ in first })))
    }

    /// Whether the user chose or named (or let go) a trip on screen that is found another way since: they did so while the run still worked.
    func aTripOfBeforeIsMeantSince() async throws -> Bool {
        guard let stored = try await readable({ try await store.value(TripsAsBefore.self, forKey: Key.tripsAsBefore) }), stored.onScreen != nil,
              let shown = try await latestProposals(), shown.homeRule ?? .photoDays == stored.rule else { return false }
        return try await meant(of: stored) != stored.meant
    }

    func remember(_ before: TripsAsBefore?) async throws {
        if let before, before.onScreen != nil || !before.spans.isEmpty {
            try await store.setValue(before, forKey: Key.tripsAsBefore)
        } else {
            try await store.removeValue(forKey: Key.tripsAsBefore)
        }
    }

    /// Those of `before` the user means: chosen or given a name, and no album of it yet, or the album was made while they were kept (then no
    /// holiday inside it is offered next to it, and after "Rückgängig" the trip is there as before). Not one they put aside: that may be stored
    /// as `overrides` alone.
    private func meant(of before: TripsAsBefore) async throws -> Set<AlbumistID> {
        let decisions = try await readable { try await store.value([AlbumistID: ProposalDecision].self, forKey: Key.decisions) } ?? [:]
        let titles = try await readable { try await store.value([AlbumistID: String].self, forKey: Key.titles) } ?? [:]
        let chosen = Set(decisions.filter { $0.value.isAccepted }.keys)
        let named = titles.filter { UserTitle.stored($1) != nil && (decisions[$0] ?? .undecided) == .undecided }.keys
        let albums = try await store.albumSources()
        let meant = chosen.union(named).subtracting(albums).union(before.meant.intersection(albums)).intersection((before.onScreen ?? before.spans).keys)
        guard !meant.isEmpty else { return [] }
        let overrides = OverrideSet(try await store.overrides())
        return meant.filter { !overrides.isRejected($0) && !overrides.mustNotRecreate($0) }
    }
}
