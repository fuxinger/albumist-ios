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

    /// What the start page says when suggestions changed because of these places, and not by the user (`HomeChangeNotice`). `before`: nil where the
    /// user changed „Dein Zuhause“ meanwhile, that is told instead.
    func newsOfRegularPlaces(_ analysis: AnalysisSnapshot, overrides: OverrideSet, before: ProposalSnapshot?,
                             after: ProposalSnapshot, held: [AlbumProposal]) async throws -> RegularPlacesNews {
        guard findsRegularPlaces, let before else { return .none }
        let isTheirs = { analysis.applied.contains($0) || analysis.chosen.contains($0) || overrides.isRejected($0) }
        // Only those an album stands for now: a holiday elsewhere in that time has nothing to do with the place.
        let standing = Set(after.standIns.lazy.filter { $0.isVisit(among: analysis.regularVisits) }.compactMap(\.dropped))
        // And of the places of that time the one it went to.
        let visits = analysis.trips.reduce(into: [AlbumistID: [RegularPlace]]()) { visits, trip in
            guard standing.contains(trip.id) else { return }
            let nearest = analysis.regularVisits[trip.id]?.min { GeoMath.distance($0.center, trip.centroid) < GeoMath.distance($1.center, trip.centroid) }
            visits[trip.id] = nearest.map { [$0] }
        }
        let earlier = try await homeChangeNotice()
        if let notice = HomeChangeNotice(regularVisits: visits, isTheirs: isTheirs, before: before, after: after, held: Set(held.map(\.id)),
                                         earlier: earlier, date: now()) { return .new(notice) }
        guard let earlier, let told = earlier.foundPlaces, !told.isEmpty, after.scope == .all else { return .none }
        let places = Set(visits.values.joined().map(\.id)), still = told.filter(places.contains)
        guard still != told else { return .none }
        guard !still.isEmpty else { return .over }
        var notice = earlier.followed(by: after, held: Set(held.map(\.id)), date: now())
        notice.foundPlaces = still
        return .new(notice)
    }

    /// Those the user gave no answer for.
    func regularPlacesWithoutAnswer(_ answers: RecurringPlaceAnswers? = nil) async throws -> [RegularPlace] {
        guard findsRegularPlaces, let found = try await recurringPlaceReport()?.regular else { return [] }
        if let answers { return found.without(answers) }
        return found.without(try await recurringPlaceAnswers())
    }

    /// Whether the answers find other trips than `old` did: at a place Albumist found by itself, or one whose stays count as time at home.
    func makesOtherTrips(_ answers: RecurringPlaceAnswers, after old: RecurringPlaceAnswers) async throws -> Bool {
        if try await regularPlacesWithoutAnswer(old) != regularPlacesWithoutAnswer(answers) { return true }
        return try await turnsStaysAtHomeIntoTrips(answers, after: old)
    }

    /// „Nein, das sind Reisen“ to a place whose stays count in part as time at home: where someone is every month and takes more photos than
    /// at home, half the visits were no trips, and the answer brought them back only with the next analysis (Z829). Everywhere else they are
    /// trips already, and it changes nothing.
    private func turnsStaysAtHomeIntoTrips(_ answers: RecurringPlaceAnswers, after old: RecurringPlaceAnswers) async throws -> Bool {
        let before = Set(old.staysAreTrips.map(\.id)), new = answers.staysAreTrips.filter { !before.contains($0.id) }
        guard !new.isEmpty, let home = try await store.value(Set<AssetID>.self, forKey: Key.home), !home.isEmpty else { return false }
        return try await store.allAssets().contains { asset in
            guard home.contains(asset.id), let place = asset.usableLocation else { return false }
            return new.contains { GeoMath.distance($0.center, place) <= RecurringPlaceAnswers.matchRadiusMeters }
        }
    }
}

enum RegularPlacesNews {
    case none, new(HomeChangeNotice)
    /// All visits to the places the card names are trips again (their album is not wanted): it is not true any more. Of some of them only: it is
    /// told anew, of the others.
    case over

    /// What to store with the suggestions.
    func store(in values: inout [String: any Encodable & Sendable], removing: inout Set<String>, key: String) {
        switch self {
        case .none: break
        case .new(let notice): values[key] = notice
        case .over: removing.insert(key)
        }
    }
}

extension HomeChangeNotice {
    /// What the start page says when trips on screen went because Albumist found the user to be regularly there: nothing changes in silence, and the
    /// user changed nothing themselves (`isTheirs`: chosen, „Nicht jetzt“, or its album is back). nil: none went. Trips that are back are
    /// suggestions like any new trip.
    init?(regularVisits: [AlbumistID: [RegularPlace]], isTheirs: (AlbumistID) -> Bool, before: ProposalSnapshot, after: ProposalSnapshot,
          held: Set<AlbumistID>, earlier: HomeChangeNotice?, date: Date) {
        let shown = Set(after.proposals.map(\.id)), were = Set(before.proposals.lazy.filter { $0.kind == .trip }.map(\.id))
        let went = regularVisits.filter { were.contains($0.key) && !shown.contains($0.key) && !isTheirs($0.key) }.sorted { $0.key.rawValue < $1.key.rawValue }
        guard !went.isEmpty else { return nil }
        self = earlier?.followed(by: after, held: held, date: date) ?? HomeChangeNotice(before: before, after: after, held: held, date: date)
        foundPlaces = (earlier?.foundPlaces ?? []) + went.flatMap { $0.value.map(\.id) }.reduce(into: [AlbumistID]()) { places, id in
            if !places.contains(id), earlier?.foundPlaces?.contains(id) != true { places.append(id) }
        }
    }
}
