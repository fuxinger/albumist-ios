import Foundation
import AlbumistCore
import AlbumistStore

/// The places Albumist finds by itself (`RegularPlace`, A274), in the analysis: after the answers and the home are known, before the trips.
extension AnalysisPipeline {
    /// The places of this analysis, with what the user `said` of places and homes; none where this build does not look for them.
    func regularPlaces(by detector: TripDetector, in all: [AssetSnapshot], corrections: TripCorrections,
                       said: (places: RecurringPlaceAnswers, home: HomeSettings), stoppingWhen stop: () -> Bool) async throws -> [RegularPlace] {
        guard findsRegularPlaces else { return [] }
        let report = try await recurringPlaceReport()
        var known = report?.regular ?? []
        // The user changed „Dein Zuhause“ since: only the homes there are now are asked.
        if report?.regularHome != said.home { for index in known.indices { known[index].homes = [] } }
        let found = try detector.regularPlaces(in: all, corrections: corrections, places: said.places, home: said.home, known: known, stoppingWhen: stop)
        guard !found.isEmpty else { return [] }
        let trips = try await tripsTheUserMeans(known)
        return found.map { place in
            var place = place
            place.trips = trips.filter { trip in place.times.contains(where: trip.intersects) }
            return place
        }
    }

    /// The trips the user chose or named (`meant(of:)`), at any place: while they last nothing is found another way. One of those kept already,
    /// `known`, stays also once its album is made. After „Analyse neu aufbauen“ the trips are those of before it (`rememberTripsFound`).
    private func tripsTheUserMeans(_ known: [RegularPlace]) async throws -> [DateInterval] {
        let trips = try await store.value([Trip].self, forKey: Key.trips)
        let rebuilt = trips == nil ? try await readable { try await store.value(TripsAsBefore.self, forKey: Key.tripsAsBefore) }?.onScreen : nil
        let spans = rebuilt ?? Dictionary((trips ?? []).map { ($0.id, $0.span) }, uniquingKeysWith: { first, _ in first })
        var before = TripsAsBefore(rule: .time, onScreen: spans)
        let kept = known.flatMap(\.trips)
        before.meant = Set(spans.filter { trip in kept.contains(where: trip.value.intersects) }.keys)
        return try await meant(of: before).compactMap { spans[$0] }.sorted()
    }

    /// The user's answers with the places of the last analysis, as its trips were found.
    public func answersAndRegularPlaces() async throws -> RecurringPlaceAnswers {
        var answers = try await recurringPlaceAnswers()
        if findsRegularPlaces { answers.regular = try await recurringPlaceReport()?.regular ?? [] }
        return answers
    }

    /// Before the places of this analysis are stored: a new one, or one that is none any more, is told like a change in „Dein Zuhause“. The
    /// suggestions the user chose stay as they are (`HeldSuggestions`), and the start page names the place (`HomeChangeNotice`): nothing
    /// changes in silence. That the user still goes there, or no longer, is no news.
    func tellOfRegularPlaces(_ answers: RecurringPlaceAnswers) async throws {
        var before = answers
        before.regular = try await recurringPlaceReport()?.regular ?? []
        func beginnings(_ answers: RecurringPlaceAnswers) -> [AlbumistID: Set<Date>] {
            Dictionary(answers.regularWithoutAnswer.map { ($0.id, Set($0.times.map(\.start))) }, uniquingKeysWith: { $0.union($1) })
        }
        let (old, new) = (beginnings(before), beginnings(answers))
        guard old != new, try await pendingHomeChange() == nil, let current = try await latestProposals() else { return }
        let found = answers.regularWithoutAnswer.map(\.id).filter { !(new[$0] ?? []).isSubset(of: old[$0] ?? []) }
        try await store.setValue(PendingHomeChange(before: current, date: now(), foundPlaces: found), forKey: Key.pendingHomeChange)
    }
}
