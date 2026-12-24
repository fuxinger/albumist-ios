import Foundation
import AlbumistCore
import AlbumistStore

/// What the user decided about a place goes on when its suggestion gets another name, and with it another ID (`DecidedPlaces`, Z508).
extension AnalysisPipeline {
    /// Worked out for the suggestions made now, and stored with them (`store(_:)`).
    struct DecisionsGoingOn {
        var places = DecidedPlaces()
        var renamed: [RenamedPlace] = []
        /// As they are once `renamed` is stored.
        var decisions: [AlbumistID: ProposalDecision] = [:]
        /// To be added.
        var overrides: [UserOverride] = []

        /// Whether this decided suggestion is another one now.
        func isRenamed(_ id: AlbumistID) -> Bool { renamed.contains { $0.before == id } }
        /// Of `earlier`, what the user chose as it was: neither a renamed one, nor the few photos its new name had until now.
        func chosenAsTheyWere(_ earlier: [AlbumProposal]) -> [AlbumProposal] {
            earlier.filter { p in !renamed.contains { $0.before == p.id || $0.now == p.id } }
        }
    }

    /// Which of `suggestions` are one the user decided on in `previous` (or before, `Key.decidedPlaces`). One whose place was
    /// dismissed is dismissed too.
    func decisionsGoingOn(from previous: ProposalSnapshot?, to suggestions: inout Suggestions, library: Set<AssetID>) async throws -> DecisionsGoingOn {
        var result = DecisionsGoingOn()
        result.decisions = try await readable { try await store.value([AlbumistID: ProposalDecision].self, forKey: Key.decisions) } ?? [:]
        result.places = try await readable { try await store.value(DecidedPlaces.self, forKey: Key.decidedPlaces) } ?? DecidedPlaces()
        let before = previous.map { $0.proposals + $0.unshown } ?? []
        let decided = try await suggestionsWithADecision()
        result.places.note(before, decided: decided, library: library)
        guard !result.places.photos.isEmpty else { return result }
        let chosen = Set(result.decisions.filter { $0.value.isAccepted }.keys)
        // Held as it was instead: the choice of an album of the user's ("Ergänzen") is of that suggestion, and one kept back now is
        // still made with its own photos.
        let keptBack = Set(suggestions.withheld.map(\.id)), shown = suggestions.open + suggestions.dismissed
        var mayGoOn = result.places
        for (id, decision) in result.decisions where decision.isAccepted && (!RenamedPlace.goesOn(decision) || keptBack.contains(id)) {
            mayGoOn.forget(id)
        }
        let taken = try await store.managedAlbums().reduce(into: decided) { $0.formUnion($1.allSourceIDs) }
        result.renamed = mayGoOn.successors(among: shown, decided: taken, first: chosen).map { RenamedPlace(before: $0.key, now: $0.value) }
            .sorted { $0.before.rawValue < $1.before.rawValue }
        guard !result.renamed.isEmpty else { return result }
        var overrides = try await store.overrides(), noTitles: [AlbumistID: String] = [:]
        for place in result.renamed {
            if let now = shown.first(where: { $0.id == place.now }) { result.places.goOn(place.before, as: now) }
            place.goOn(decisions: &result.decisions, titles: &noTitles)
            let more = place.goOn(overrides)
            overrides += more
            result.overrides += more
        }
        let said = OverrideSet(result.overrides)
        let dismissed = { (p: AlbumProposal) in said.isRejected(p.id) || said.mustNotRecreate(p.id) }
        suggestions.dismissed += suggestions.open.filter(dismissed)
        suggestions.open.removeAll(where: dismissed)
        return result
    }

    /// The suggestions held as the user chose them, with those that `new` would change: since a change in "Dein Zuhause", and since
    /// the towns came (a suggestion of an area switched off meanwhile goes all the same).
    func toBeHeld(_ goingOn: DecisionsGoingOn, since pending: PendingHomeChange?, onlyTownsSince previous: ProposalSnapshot?,
                  new: Suggestions) async throws -> [AlbumProposal] {
        var held = try await heldSuggestions().filter { !goingOn.isRenamed($0.id) }
        if let pending {
            held = HeldSuggestions.adding(goingOn.chosenAsTheyWere(pending.before.proposals), to: held, decisions: goingOn.decisions, new: new)
        }
        if let previous {
            let shown = goingOn.chosenAsTheyWere(previous.proposals).filter { settings.enabledAreas.contains($0.kind.area) }
            held = HeldSuggestions.adding(shown, to: held, decisions: goingOn.decisions, new: new, onlyTowns: true)
        }
        return held
    }

    /// Before the suggestions are saved: stopped in between, a decision more is stored about a suggestion nobody has seen yet.
    func store(_ goingOn: DecisionsGoingOn) async throws {
        guard !goingOn.renamed.isEmpty else { return }
        try await store.changeOverrides(adding: goingOn.overrides)
        // The app stores a decision whenever the user taps: only over what was read (`replaceValue`), else once more.
        var isStored = true
        repeat {
            let decisions = try await readable { try await store.value([AlbumistID: ProposalDecision].self, forKey: Key.decisions) } ?? [:]
            let titles = try await readable { try await store.value([AlbumistID: String].self, forKey: Key.titles) } ?? [:]
            var (nextDecisions, nextTitles) = (decisions, titles)
            for place in goingOn.renamed { place.goOn(decisions: &nextDecisions, titles: &nextTitles) }
            isStored = true
            if nextDecisions != decisions {
                isStored = try await store.replaceValue(decisions, with: nextDecisions, forKey: Key.decisions, defaults: [:])
            }
            if isStored, nextTitles != titles {
                isStored = try await store.replaceValue(titles, with: nextTitles, forKey: Key.titles, defaults: [:])
            }
        } while !isStored
        renamedPlaces += goingOn.renamed
    }

    /// The suggestions that are another one since the last call, in their order: the app holds the decisions and names itself and
    /// lets them go on too (`RenamedPlace.goOn`). Each only once: created or set back since, a suggestion is not chosen again.
    public func takeRenamedPlaces() -> [RenamedPlace] {
        defer { renamedPlaces = [] }
        return renamedPlaces
    }
}
