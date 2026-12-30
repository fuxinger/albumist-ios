import Foundation
import AlbumistCore
import AlbumistStore

/// What the user decided about a place goes on when its suggestion gets another name, and with it another ID (`DecidedPlaces`, Z508).
extension AnalysisPipeline {
    /// Worked out for the suggestions made now, and stored with them (`save`).
    struct DecisionsGoingOn {
        var places = DecidedPlaces()
        var renamed: [RenamedPlace] = []
        /// Those nothing was decided about yet: the user sees the old ones until the app shows the new, and may decide until then.
        var undecided: [RenamedPlace] = []
        /// As they are once `renamed` is stored.
        var decisions: [AlbumistID: ProposalDecision] = [:]
        /// Dismissed for what was said of their old names.
        var setAside: Set<AlbumistID> = []

        /// Whether this decided suggestion is another one now.
        func isRenamed(_ id: AlbumistID) -> Bool { renamed.contains { $0.before == id } }
        /// Of `earlier`, what the user chose as it was: neither a renamed one, nor the few photos its new name had until now.
        func chosenAsTheyWere(_ earlier: [AlbumProposal]) -> [AlbumProposal] {
            earlier.filter { p in !renamed.contains { $0.before == p.id || $0.now == p.id } }
        }

        /// The full set after an early one (`previous`): a suggestion of the early set the user already decided on stays, even when the full analysis
        /// would not make it any more (review minor: a decision must not lose its suggestion). Without the photos deleted since (Z523); those only set
        /// aside under "Ausgewählte Fotos" stay, or a later run with all photos again would make an album of the shared ones.
        func decidedEarly(in previous: ProposalSnapshot?, missingIn suggestions: inout Suggestions, library: Set<AssetID>) -> Set<AlbumistID> {
            guard let previous, previous.isEarly else { return [] }
            let present = Set((suggestions.open + suggestions.dismissed + suggestions.withheld).map(\.id))
            let kept = previous.proposals.filter { p in
                !present.contains(p.id) && !isRenamed(p.id) && (decisions[p.id] ?? .undecided) != .undecided && !p.assetIDs.isDisjoint(with: library)
            }
            suggestions.open += kept.map { HeldSuggestions.only(library, of: $0) }
            return Set(kept.map(\.id))
        }
    }

    /// Which of `suggestions` are one the user decided on in `previous` (or before, `Key.decidedPlaces`), or may until they are
    /// shown. One whose place was dismissed is dismissed too.
    /// - Parameter earlier: of the suggestions made before in the same step, when more visits were in the album of their place (A274). What went on to
    ///   one that is still there goes on to it, however many photos it has now: else an album the user put aside would be offered again.
    func decisionsGoingOn(from previous: ProposalSnapshot?, to suggestions: inout Suggestions, library: Set<AssetID>,
                          after earlier: DecisionsGoingOn = DecisionsGoingOn()) async throws -> DecisionsGoingOn {
        var result = DecisionsGoingOn()
        result.decisions = try await readable { try await store.value([AlbumistID: ProposalDecision].self, forKey: Key.decisions) } ?? [:]
        result.places = try await readable { try await store.value(DecidedPlaces.self, forKey: Key.decidedPlaces) } ?? DecidedPlaces()
        let seen = previous.map { $0.proposals + $0.dismissed } ?? []
        let decided = try await suggestionsWithADecision()
        result.places.note(seen + (previous?.withheld ?? []), decided: decided, library: library)
        let chosen = Set(result.decisions.filter { $0.value.isAccepted }.keys)
        // Held as it was instead: the choice of an album of the user's ("Ergänzen") is of that suggestion, and one kept back now is
        // still made with its own photos.
        let keptBack = Set(suggestions.withheld.map(\.id)), shown = suggestions.open + suggestions.dismissed
        var mayGoOn = result.places
        for (id, decision) in result.decisions where decision.isAccepted && (!RenamedPlace.goesOn(decision) || keptBack.contains(id)) {
            mayGoOn.forget(id)
        }
        let stay = earlier.renamed.filter { place in shown.contains { $0.id == place.now } }
        for place in stay { mayGoOn.forget(place.before) }
        let taken = try await store.managedAlbums().reduce(into: decided.union(stay.map(\.now))) { $0.formUnion($1.allSourceIDs) }
        result.renamed = stay + Self.renamed(mayGoOn.successors(among: shown, decided: taken, first: chosen))
        var others = DecidedPlaces()
        others.note(seen, decided: Set(seen.map(\.id)).subtracting(decided), library: library)
        result.undecided = Self.renamed(others.successors(among: shown, decided: taken.union(result.renamed.map(\.now)), first: []))
        guard !result.renamed.isEmpty else { return result }
        var overrides = try await store.overrides(), noTitles: [AlbumistID: String] = [:], change = RenamedPlaces.Change()
        for place in result.renamed {
            if let now = shown.first(where: { $0.id == place.now }) { result.places.goOn(place.before, as: now) }
            place.goOn(decisions: &result.decisions, titles: &noTitles)
        }
        var going = RenamedPlaces(result.renamed, madeAt: now())
        going.follow(&overrides, &change)
        let said = OverrideSet(change.adding), dismissed = { (p: AlbumProposal) in said.isRejected(p.id) || said.mustNotRecreate(p.id) }
        result.setAside = Set(suggestions.open.filter(dismissed).map(\.id))
        suggestions.dismissed += suggestions.open.filter(dismissed)
        suggestions.open.removeAll(where: dismissed)
        return result
    }

    private static func renamed(_ successors: [AlbumistID: AlbumistID]) -> [RenamedPlace] {
        successors.map { RenamedPlace(before: $0.key, now: $0.value) }.sorted { $0.before.rawValue < $1.before.rawValue }
    }

    /// The suggestions held as the user chose them, with those that `new` would change: since a change in "Dein Zuhause", and since
    /// the towns came (a suggestion of an area switched off meanwhile goes all the same).
    /// - Parameter onlyTowns: nothing else came. In a run a chosen place is held when it is gone and one of its photos was given
    ///   its town since the last ones: with new photos it grows as it always did.
    /// - Parameter mayLeave: photos no suggestion can have any more (`HeldSuggestions.adding`).
    func toBeHeld(_ goingOn: DecisionsGoingOn, since last: (home: PendingHomeChange?, shown: ProposalSnapshot?), onlyTowns: Bool, new: Suggestions,
                  mayLeave: (AssetID) -> Bool) async throws -> [AlbumProposal] {
        var held = try await heldSuggestions().filter { !goingOn.isRenamed($0.id) }
        if let pending = last.home {
            held = HeldSuggestions.adding(goingOn.chosenAsTheyWere(pending.before.proposals), to: held, decisions: goingOn.decisions, new: new)
        }
        guard let previous = last.shown else { return held }
        var shown = goingOn.chosenAsTheyWere(previous.proposals).filter { settings.enabledAreas.contains($0.kind.area) }
        if !onlyTowns {
            // One kept back for its only town is gone too.
            let there = Set((new.open + new.dismissed).map(\.id))
            shown.removeAll { !DecidedPlaces.isOfAPlace($0) || there.contains($0.id) || goingOn.decisions[$0.id]?.isAccepted != true }
            guard !shown.isEmpty else { return held }
            let places = try await store.places(includingOutOfView: true)
            shown.removeAll { !$0.assetIDs.contains { places[$0].map { $0.resolvedAt > previous.generatedAt } ?? false } }
        }
        return HeldSuggestions.adding(shown, to: held, decisions: goingOn.decisions, new: new, onlyTowns: true, mayLeave: mayLeave)
    }

    /// What the user said since the last suggestions of one that is another in them, while the app still showed the old ones: before
    /// the next are made.
    func followRenamedPlaces() async throws {
        let sets = try await store.save([:], goingOn: renamedPlaces).sets
        take(sets)
    }

    /// The new suggestions, with what was said of their old names until this moment, in one step.
    /// - Parameters:
    ///   - known: the overrides they were made with.
    ///   - parts: those that came with them, of trips the user does not want (`otherPartsDeclined`).
    func save(_ values: [String: any Encodable & Sendable], removing: Set<String>, goingOn: DecisionsGoingOn, known: Set<AlbumistID>,
              madeAt: Date, parts: [UserOverride] = []) async throws {
        let new = RenamedPlaces(goingOn.renamed + goingOn.undecided, madeAt: madeAt, setAside: goingOn.setAside, known: known)
        // These were made with all that was known when they were begun (`followRenamedPlaces`).
        var sets = renamedPlaces
        for i in sets.indices { sets[i].isReplaced() }
        // One without a name of its own too, while an earlier one waits: the app shows this set, not that.
        if !sets.isEmpty || !new.places.isEmpty { sets.append(new) }
        sets = try await store.save(values, removing: removing, goingOn: sets, parts: parts).sets
        guard let last = sets.popLast() else { return }
        take(sets)
        renamedPlaces.append(last)
    }

    /// Those the app showed meanwhile are gone.
    private func take(_ sets: [RenamedPlaces]) {
        let byID = Dictionary(uniqueKeysWithValues: sets.map { ($0.id, $0) })
        renamedPlaces = renamedPlaces.map { byID[$0.id] ?? $0 }
    }

    /// The suggestions with another name in the set made at `date`, and in those before it that the app has not shown: the app holds
    /// the decisions and names itself and lets them go on when it shows the set (`RenamedPlace.goOn`).
    public func renamedPlaces(shownIn date: Date?) -> [RenamedPlaces] {
        renamedPlaces.lastIndex { $0.madeAt == date }.map { Array(renamedPlaces[...$0]) } ?? []
    }

    /// The app shows them now: what the user said, or took back, of an old one until then holds for the new one.
    /// - Returns: whether the suggestions have to be made again for it.
    public func areShown(_ sets: [RenamedPlaces]) async throws -> Bool {
        let shown = renamedPlaces.filter { sets.map(\.id).contains($0.id) }
        guard !shown.isEmpty else { return false }
        let change = try await store.save([:], goingOn: shown).change
        renamedPlaces.removeAll { set in shown.contains { $0.id == set.id } }
        return change.asksForNewSuggestions
    }
}

extension AlbumistStore {
    /// Stores `values`, and with them what the user said of the old names of `sets` as said of the new ones: in one step with
    /// reading it, so nothing the user taps meanwhile is missed or written over, and nothing is stored by half when the app is ended.
    /// - Parameter parts: stored too, each only while the word it comes from is.
    func save(_ values: [String: any Encodable & Sendable], removing: Set<String> = [], goingOn sets: [RenamedPlaces],
              parts: [UserOverride] = []) throws -> (sets: [RenamedPlaces], change: RenamedPlaces.Change) {
        var (values, sets, change) = (values, sets, RenamedPlaces.Change())
        if !sets.isEmpty {
            var overrides = try overrides()
            for i in sets.indices { sets[i].follow(&overrides, &change) }
            // One this build cannot read is left as it is.
            let decisions = try readable([AlbumistID: ProposalDecision].self, AnalysisPipeline.Key.decisions) ?? [:]
            let titles = try readable([AlbumistID: String].self, AnalysisPipeline.Key.titles) ?? [:]
            var (nextDecisions, nextTitles) = (decisions, titles)
            for set in sets { set.goOn(decisions: &nextDecisions, titles: &nextTitles) }
            if nextDecisions != decisions { values[AnalysisPipeline.Key.decisions] = nextDecisions }
            if nextTitles != titles { values[AnalysisPipeline.Key.titles] = nextTitles }
        }
        if !parts.isEmpty {
            let there = Set(try overrides().map(\.id))
            change.adding += parts.filter { there.contains($0.partOf ?? $0.id) }
        }
        if !values.isEmpty || !removing.isEmpty || !change.adding.isEmpty || !change.removing.isEmpty {
            try setValues(values, removing: removing, adding: change.adding, lifting: change.removing)
        }
        return (sets, change)
    }

    private func readable<T: Decodable>(_ type: T.Type, _ key: String) throws -> T? {
        do { return try value(T.self, forKey: key) } catch is DecodingError { return nil }
    }
}
