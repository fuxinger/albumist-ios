import Foundation
import AlbumistCore
import AlbumistStore

/// The places Albumist finds by itself (`RegularPlace`, A274), in the analysis: after the answers and the home are known, before the trips.
extension AnalysisPipeline {
    /// The places of this analysis, with what the user `said` of places and homes, and the `usual` trips, found without them; none where this
    /// build does not look for them.
    func regularPlaces(by detector: TripDetector, in all: [AssetSnapshot], corrections: TripCorrections,
                       said: (places: RecurringPlaceAnswers, home: HomeSettings), stoppingWhen stop: () -> Bool) async throws -> (found: [RegularPlace], usual: [Trip]) {
        guard findsRegularPlaces else { return ([], []) }
        let report = try await recurringPlaceReport()
        var known = report?.regular ?? []
        // The user changed „Dein Zuhause“ since: only the homes there are now are asked.
        if report?.regularHome != said.home { for index in known.indices { known[index].homes = [] } }
        let found = try detector.regularPlaces(in: all, corrections: corrections, places: said.places, home: said.home, known: known, stoppingWhen: stop)
        guard !found.isEmpty else { return ([], []) }
        let usual = try detector.analyse(in: all, corrections: corrections, places: said.places, home: said.home, stoppingWhen: stop).trips
        let times = found.flatMap(\.times), meant = try await tripsTheUserMeans(known).filter { trip in times.contains(where: trip.intersects) }
        let kept = whole(meant, among: usual.map(\.span), corrections: corrections, during: times, gap: detector.configuration.maxGap)
        return (found.map { place in
            var place = place
            place.trips = kept.filter { trip in place.times.contains(where: trip.intersects) }
            return place
        }, usual)
    }

    /// The trips on screen the user means, at any place: chosen, named, or with their album. While they last nothing is found another way. One
    /// of those kept already, `known`, stays one until it is put aside: with its choice or its album taken back it is a suggestion like before.
    /// After „Analyse neu aufbauen“ the trips are those of before it (`rememberTripsFound`).
    private func tripsTheUserMeans(_ known: [RegularPlace]) async throws -> [DateInterval] {
        let trips = try await store.value([Trip].self, forKey: Key.trips)
        let rebuilt = trips == nil ? try await readable { try await store.value(TripsAsBefore.self, forKey: Key.tripsAsBefore) }?.onScreen : nil
        var spans = rebuilt ?? Dictionary((trips ?? []).map { ($0.id, $0.span) }, uniquingKeysWith: { first, _ in first })
        // The suggestions on screen are those of before until new ones are made, hours later perhaps: one of their trips can be meant meanwhile.
        for old in try await pendingHomeChange()?.before.proposals ?? [] where old.kind == .trip && spans[old.id] == nil { spans[old.id] = old.dateRange }
        let overrides = OverrideSet(try await store.overrides())
        let putAside = spans.filter { overrides.isRejected($0.key) || overrides.mustNotRecreate($0.key) }
        let meant = try await meant(of: TripsAsBefore(rule: .time, onScreen: spans)).union(try await store.albumSources()).subtracting(putAside.keys)
        let kept = known.flatMap(\.trips).filter { trip in !putAside.values.contains(where: trip.intersects) }
        return Array(Set(meant.compactMap { spans[$0] } + kept)).sorted()
    }

    /// `spans` as long as their trips are today without the found places, `trips`: later photos of a visit that went on, or that came late, belong to them.
    /// With them the trips the user joined or split in the Reise-Werkstatt: those are theirs as well.
    private func whole(_ spans: [DateInterval], among trips: [DateInterval], corrections: TripCorrections, during times: [DateInterval],
                       gap: TimeInterval) -> [DateInterval] {
        let joins = corrections.forcedJoins.filter { join in times.contains(where: join.intersects) }
        let breaks = corrections.forcedBreaks.filter { date in times.contains { $0.contains(date) } }
        // The two parts next to each other.
        let parts = breaks.flatMap { date in
            [trips.filter { $0.end <= date }.max { $0.end < $1.end }, trips.filter { $0.start >= date }.min { $0.start < $1.start }].compactMap(\.self)
                .filter { max($0.start.timeIntervalSince(date), date.timeIntervalSince($0.end)) <= gap }
        }
        return Array(Set(spans + parts + trips.filter { trip in (spans + joins).contains(where: trip.intersects) })).sorted()
    }

    /// Whether the user means a trip since that the places found leave no trip: chosen or named while the run still worked.
    func aTripAtARegularPlaceIsMeantSince() async throws -> Bool {
        guard findsRegularPlaces, let known = try await recurringPlaceReport()?.regular, !known.isEmpty else { return false }
        let meant = try await tripsTheUserMeans(known)
        return known.contains { place in
            meant.contains { trip in place.times.contains(where: trip.intersects) && !place.trips.contains(where: trip.intersects) }
        }
    }

    /// The user's answers with the places of the last analysis, as its trips were found.
    public func answersAndRegularPlaces() async throws -> RecurringPlaceAnswers {
        var answers = try await recurringPlaceAnswers()
        if findsRegularPlaces { answers.regular = try await recurringPlaceReport()?.regular ?? [] }
        return answers
    }

    /// Before the places and `trips` of this analysis are stored: a new place, one that is none any more, or one whose time went on after a
    /// pause and takes trips along, is told like a change in „Dein Zuhause“. The suggestions the user chose stay as they are
    /// (`HeldSuggestions`), and the start page names the place (`HomeChangeNotice`): nothing changes in silence. That the user still goes there,
    /// or no longer, is no news.
    func tellOfRegularPlaces(_ answers: RecurringPlaceAnswers, trips: [Trip]) async throws {
        guard findsRegularPlaces else { return }
        var before = answers
        before.regular = try await recurringPlaceReport()?.regular ?? []
        let old = Dictionary(before.regularWithoutAnswer.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }), new = answers.regularWithoutAnswer
        func beginnings(_ place: RegularPlace?) -> Set<Date> { Set((place?.times ?? []).map(\.start)) }
        let stay = Set(trips.map(\.id)), gone = try await store.value([Trip].self, forKey: Key.trips)?.filter { !stay.contains($0.id) } ?? []
        let found = new.filter { place in
            !beginnings(place).isSubset(of: beginnings(old[place.id])) || gone.contains { trip in
                place.holds(at: trip.start) && !(old[place.id]?.holds(at: trip.start) ?? false)
            }
        }
        let isAnyLess = old.values.contains { before in !beginnings(before).isSubset(of: beginnings(new.first { $0.id == before.id })) }
        guard !found.isEmpty || isAnyLess, try await pendingHomeChange() == nil, let current = try await latestProposals() else { return }
        try await store.setValue(PendingHomeChange(before: current, date: now(), foundPlaces: found.map(\RegularPlace.id)), forKey: Key.pendingHomeChange)
    }
}
