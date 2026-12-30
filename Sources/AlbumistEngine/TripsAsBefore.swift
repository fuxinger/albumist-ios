import Foundation
import AlbumistCore

/// The trips the user chose or named, when the home is found another way since (`HomeRule`): they began to go to and fro between two places,
/// or the app was updated. The user changed nothing, so these trips go on being found the way they were, in the photos of today: with later
/// ones, without deleted ones, split where the user splits them. Only where the two ways differ, and only as long as the user means the trip:
/// until it is made, put aside, or neither chosen nor named any more. They are held (`HeldSuggestions`) and worked out anew each time.
struct TripsAsBefore {
    /// Held for this in the suggestions before; each is decided anew.
    var before: Set<AlbumistID> = []
    /// Those that may have to stay as the other rule finds them.
    var trips: [AlbumProposal] = []
    /// Those of them that are not shown now: of another year than the one the user sorts, or trips are switched off. They stay held as they were.
    var hidden: Set<AlbumistID> = []
    /// The rule they are found with.
    var rule = HomeRule.time

    /// - Parameters:
    ///   - rule: how the home is found now (`RecurringPlaceReport.homeRule`).
    ///   - held: what stayed as it was chosen until now, those trips among them.
    ///   - choices: what the user chose, and named (`AnalysisPipeline.choicesAndNames`).
    ///   - shows: whether a trip may be shown now (`hidden`).
    init(previous: ProposalSnapshot?, now rule: HomeRule?, held: [AlbumProposal], choices: [AlbumistID: ProposalDecision],
         shows: (AlbumProposal) -> Bool) {
        guard let previous else { return }
        let now = rule ?? .photoDays
        (before, self.rule) = (previous.asBefore, now.other)
        // The same way as before: only those held already are found the other way. Now the other one: they are found this way again, and
        // what is found another way from now on are the others.
        trips = (previous.homeRule ?? .photoDays) == now ? held.filter { previous.asBefore.contains($0.id) }
            : previous.proposals.filter { trip in trip.kind == .trip && !previous.asBefore.contains(trip.id) && !held.contains { $0.id == trip.id } }
        trips.removeAll { choices[$0.id]?.isAccepted != true }
        hidden = Set(trips.filter { !shows($0) }.map(\.id))
    }

    /// Those to hold: as the other rule finds them (`found`), where that is another trip than in `new`. While photos are set aside under
    /// „Ausgewählte Fotos“ nothing can be found of those: then as the trip was (`found` nil).
    func held(against new: Suggestions, found: [AlbumProposal]?) -> [AlbumProposal] {
        let now = Dictionary((new.open + new.dismissed).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let versions = found.map { Dictionary($0.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
        return trips.compactMap { trip in
            // Gone both ways: its photos are deleted, as for any trip.
            guard let version = hidden.contains(trip.id) ? trip : versions.map({ $0[trip.id] }) ?? trip else { return nil }
            guard let other = now[trip.id] else { return version }
            return other.assetIDs == version.assetIDs && other.dateRange == version.dateRange && other.title == version.title ? nil : version
        }
    }

    /// A trip that lies within one of `held` is no suggestion beside it: its photos would be shown twice. As before it is part of that one.
    static func leaveOutParts(of held: [AlbumProposal], in suggestions: inout Suggestions, choices: [AlbumistID: ProposalDecision]) {
        let ids = Set(held.map(\.id))
        for part in suggestions.open where part.kind == .trip && !ids.contains(part.id) && choices[part.id]?.isAccepted != true {
            guard let whole = held.first(where: { part.assetIDs.isSubset(of: $0.assetIDs) }) else { continue }
            suggestions.open.removeAll { $0.id == part.id }
            // Its album stands for the part, and for what the part stood for.
            for index in suggestions.standIns.indices where suggestions.standIns[index].suggestion == part.id {
                suggestions.standIns[index].suggestion = whole.id
            }
            suggestions.standIns.append(StandIn(area: .trips, suggestion: whole.id, dropped: part.id, assetIDs: part.assetIDs, reason: .partOfTrip))
        }
    }
}

extension AnalysisPipeline {
    /// `decisions`, with each suggestion the user gave a name, decided nothing else about and has no album of, as if it was chosen. Not one
    /// they put aside: that may be stored as `overrides` alone.
    func choicesAndNames(_ decisions: [AlbumistID: ProposalDecision], _ overrides: OverrideSet) async throws -> [AlbumistID: ProposalDecision] {
        let titles = try await readable { try await store.value([AlbumistID: String].self, forKey: Key.titles) } ?? [:]
        let named = titles.filter { id, title in
            UserTitle.stored(title) != nil && (decisions[id] ?? .undecided) == .undecided && !overrides.isRejected(id) && !overrides.mustNotRecreate(id)
        }.keys
        guard !named.isEmpty else { return decisions }
        let made = try await store.managedAlbums().reduce(into: Set<AlbumistID>()) { $0.formUnion($1.allSourceIDs) }
        return named.filter { !made.contains($0) }.reduce(into: decisions) { $0[$1] = .createNew(title: nil, folderPath: nil) }
    }

    /// The suggestions of `asBefore.trips` in the photos of today, found by its rule. Each has the ID it had.
    /// - Parameters:
    ///   - all: nil: some are set aside, nothing can be found (nil).
    ///   - analysis: what the suggestions of now are made of.
    func tripsFound(_ asBefore: TripsAsBefore, in all: [AssetSnapshot]?, analysis: AnalysisSnapshot, overrides: OverrideSet,
                    unless stop: WorkStop) async throws -> [AlbumProposal]? {
        guard let all else { return nil }
        guard !asBefore.trips.isEmpty else { return [] }
        let corrections = try await tripCorrections(), answers = try await recurringPlaceAnswers(), home = try await homeCalendar()
        let detector = TripDetector(configuration: settings.trips.advanced, calendar: home, homeRule: asBefore.rule)
        let known = asBefore.trips.map { TripIdentity(id: $0.id, members: $0.assetIDs.sorted()) }
        let detected = try await offActor(unless: stop) {
            (try? detector.analyse(in: all, corrections: corrections, places: answers, home: analysis.home, stoppingWhen: { Task.isCancelled }))
                .map { TripIdentity.carryOver($0.trips, from: known) } ?? []
        }
        var input = analysis
        input.trips = try await onTheirClocks(detected, all: all)
        input.recurringPlaces = []
        let engine = ProposalEngine(settings: settings, calendar: home), ids = Set(known.map(\.id)), found = input
        return try await offActor(unless: stop) { engine.tripSuggestions(for: found, overrides: overrides).filter { ids.contains($0.id) } }
    }
}
