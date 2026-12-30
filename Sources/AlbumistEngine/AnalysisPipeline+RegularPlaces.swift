import Foundation
import AlbumistCore
import AlbumistStore

/// The places Albumist finds by itself (`RegularPlace`, A274), in the analysis: found with the trips, applied when the suggestions are made.
extension AnalysisPipeline {
    /// `report` with the places `find` finds in this analysis, asked again for those found before; as it is where this build does not look for them.
    func withRegularPlaces(_ report: RecurringPlaceReport, home: HomeSettings, find: ([RegularPlace]) throws -> [RegularPlace]) async throws
        -> RecurringPlaceReport {
        guard findsRegularPlaces else { return report }
        let last = try await recurringPlaceReport()
        var known = last?.regular ?? []
        // The user changed „Dein Zuhause“ since: only the homes there are now are asked.
        if last?.regularHome != home { for index in known.indices { known[index].homes = [] } }
        return report.with(try find(known), home: home)
    }

    /// What the start page says when suggestions changed because of these places, and not by the user (`HomeChangeNotice`); nil: nothing new.
    func noticeOfRegularPlaces(_ analysis: AnalysisSnapshot, overrides: OverrideSet, before: ProposalSnapshot?,
                               after: ProposalSnapshot) async throws -> HomeChangeNotice? {
        guard findsRegularPlaces, let before else { return nil }
        let isTheirs = { analysis.applied.contains($0) || analysis.chosen.contains($0) || overrides.isRejected($0) }
        return HomeChangeNotice(regularVisits: analysis.regularVisits, isTheirs: isTheirs, before: before, after: after,
                                earlier: try await homeChangeNotice(), date: now())
    }

    /// Those the user gave no answer for.
    func regularPlacesWithoutAnswer(_ answers: RecurringPlaceAnswers? = nil) async throws -> [RegularPlace] {
        guard findsRegularPlaces, let found = try await recurringPlaceReport()?.regular else { return [] }
        if let answers { return found.without(answers) }
        return found.without(try await recurringPlaceAnswers())
    }
}

extension HomeChangeNotice {
    /// What the start page says when trips on screen went because Albumist found the user to be regularly there, or came back because they no
    /// longer are: nothing changes in silence, and the user changed nothing themselves (`isTheirs`: chosen, „Nicht jetzt“, or its album is
    /// back). nil: neither.
    init?(regularVisits: [AlbumistID: [RegularPlace]], isTheirs: (AlbumistID) -> Bool, before: ProposalSnapshot, after: ProposalSnapshot,
          earlier: HomeChangeNotice?, date: Date) {
        let shown = Set(after.proposals.map(\.id)), were = Set(before.proposals.lazy.filter { $0.kind == .trip }.map(\.id))
        let went = regularVisits.filter { were.contains($0.key) && !shown.contains($0.key) && !isTheirs($0.key) }.sorted { $0.key.rawValue < $1.key.rawValue }
        let visits = Set(before.standIns.lazy.filter { $0.reason == .routineVisit }.compactMap(\.dropped))
        let cameBack = after.proposals.contains { $0.kind == .trip && visits.contains($0.id) && !were.contains($0.id) && !isTheirs($0.id) }
        guard !went.isEmpty || cameBack else { return nil }
        self = earlier?.followed(by: after, held: [], date: date) ?? HomeChangeNotice(before: before, after: after, held: [], date: date)
        foundPlaces = (earlier?.foundPlaces ?? []) + went.flatMap { $0.value.map(\.id) }.reduce(into: [AlbumistID]()) { places, id in
            if !places.contains(id), earlier?.foundPlaces?.contains(id) != true { places.append(id) }
        }
    }
}
