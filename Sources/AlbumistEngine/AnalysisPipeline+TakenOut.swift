import Foundation
import AlbumistCore
import AlbumistStore

/// The photos the user took out of a trip, when the trips are others (`TakenOutOfTrips`, Z594).
extension AnalysisPipeline {
    /// "Rückgängig" after "Aus Vorschlag entfernen": these photos are in `proposal` again. For a trip, what was said of the trips they
    /// were in since goes too (`TakenOutOfTrips.puttingBack`); for another suggestion exactly what was said of it.
    /// - Parameter earlier: the IDs the suggestion had since (`ChangeNote.earlier`).
    /// - Returns: what is stored now.
    ///
    /// Not a step of the analysis: "Rückgängig" does not wait for the trips it works out just then.
    public nonisolated func putBack(_ photos: Set<AssetID>, into proposal: AlbumProposal, earlier: Set<AlbumistID> = []) async throws -> [UserOverride] {
        try await store.putBack(photos, into: earlier.union([proposal.id]), ofATrip: proposal.kind == .trip)
    }

    /// What the user decided, for a plan made before ("Rest anlegen", "Fehlendes erneut versuchen"; `TakenOutOfTrips.heldAgainst`).
    public nonisolated func overrides(for plan: ChangePlan) async throws -> OverrideSet {
        OverrideSet(try await store.overrides(for: plan))
    }

    /// Before `trips` are stored, and before suggestions are made or matched with the albums (the user may have taken photos out of
    /// the trips shown until then): what was taken out of a trip is out of the one it is in now.
    /// - Parameter trips: nil: those stored.
    func keepTakenOutPhotosOut(of trips: [Trip]? = nil) async throws {
        try await store.keepTakenOutPhotosOut(of: trips)
    }

    /// Before suggestions are made of `trips`: a trip the user did not want that falls apart because of other photos stays away as a
    /// whole (`TripIdentity.otherPartsDeclined`). Stored with the suggestions, for the trips they still do not want then (`save`).
    ///
    /// Not where the user made it fall apart: split or merged in the workshop, which shows in other `corrections` than the suggestions
    /// on screen were made with, or by a change in "Dein Zuhause" (then this is not asked). Nor where the home is found another way since
    /// (`HomeRule`): the holidays inside a wrong long trip were never shown.
    /// - Parameter corrections: those `trips` were found with.
    func otherPartsDeclined(_ trips: [Trip], corrections: TripCorrections?, _ overrides: [UserOverride]) async throws -> [UserOverride] {
        // Mostly none: then the suggestions on screen are not read.
        let said = Set(overrides.compactMap { word -> AlbumistID? in
            guard word.decision == .rejectProposal || word.decision == .doNotRecreateAlbum, case .source(let id) = word.scope else { return nil }
            return id
        })
        guard !said.isEmpty, let known = try await store.value([TripIdentity].self, forKey: Key.tripIdentities),
              known.contains(where: { said.contains($0.id) }), let shown = try await latestProposals(),
              try await recurringPlaceReport()?.homeRule ?? .photoDays == shown.homeRule ?? .photoDays else { return [] }
        // Not noted yet by a build before: any split or merge at a trip may be new.
        let before = try await store.value(TripCorrections.self, forKey: Key.suggestedCorrections) ?? TripCorrections()
        let now = corrections ?? TripCorrections(), chosen = try await chosenSuggestions()
        let found = trips.filter {
            let span = DateInterval(start: $0.start, end: $0.end)
            return !chosen.contains($0.id) && before.changes(around: span) == now.changes(around: span)
        }
        return TripIdentity.otherPartsDeclined(found, shown: shown.proposals + shown.dismissed, known: known, overrides,
                                               albums: try await store.albumSources())
    }

    /// The trips' photos under their IDs, for the next analysis (`mergedIdentities`).
    func rememberIdentities(_ known: [TripIdentity], _ trips: [Trip], library: Set<AssetID>, setAside: Set<AssetID>) async throws {
        let spokenOf = Set(DerivedLibrary.removedFromProposals(try await store.overrides()).keys)
        try await store.setValue(Self.mergedIdentities(known, trips, library: library, setAside: setAside, spokenOf: spokenOf), forKey: Key.tripIdentities)
    }
}

/// Reading and writing in one step each: nothing the user takes out or puts back meanwhile is missed or written over.
extension AlbumistStore {
    fileprivate typealias Key = AnalysisPipeline.Key

    /// The detected trips with the ids of the remembered ones (`known`), and those with what the user did not want of them: a trip that
    /// has grown far beyond it is another one (Z648).
    /// - Parameter homeRule: how the home was found for `detected`; the suggestions on screen may have been made with the other one.
    func carryOver(_ detected: [Trip], from known: [TripIdentity], homeRule: HomeRule?) throws -> (known: [TripIdentity], trips: [Trip]) {
        let albums = try albumSources(), known = TripIdentity.withWhatTheUserDeclined(known, try overrides(), albums: albums)
        // Mostly none: then the suggestions are not read.
        let anotherWay = try known.contains { $0.declined != nil || albums.contains($0.id) }
            && value(ProposalSnapshot.self, forKey: Key.proposals)?.homeRule ?? .photoDays != homeRule ?? .photoDays
        return (known, TripIdentity.carryOver(detected, from: known, albums: albums, homeFoundAnotherWay: anotherWay))
    }

    /// The user did not want a trip that has grown far beyond what they saw of it, and said so after the trips were stored.
    func aTripIsBeyondWhatTheUserDeclined() throws -> Bool {
        let overrides = try overrides()
        // Mostly none: then the trips are not read.
        guard overrides.contains(where: { $0.photos != nil }) else { return false }
        return TripIdentity.isBeyondWhatTheUserDeclined(try value([TripIdentity].self, forKey: Key.tripIdentities) ?? [], current: Set(try trips().map(\.id)),
                                                        overrides, albums: try albumSources())
    }

    /// The user removed an album Albumist made: the suggestions it stood for are not offered again, a trip for the photos of the album
    /// alone (`UserOverride.photos`).
    public func forget(_ sources: Set<AlbumistID>, of album: ManagedAlbumState) throws {
        let trips = try tripsEver(), photos = album.declined(with: OverrideSet(try overrides())).sorted()
        try changeOverrides(adding: sources.map {
            UserOverride(scope: .source($0), decision: .rejectProposal, photos: trips.contains($0) ? photos : nil)
        })
    }

    /// The user takes „Nicht jetzt“ back, of `sources` or (nil) of all, with what followed from it (`UserOverride.takingBackNotNow`).
    public func takeBackNotNow(_ sources: Set<AlbumistID>?) throws {
        let change = UserOverride.takingBackNotNow(sources, in: try overrides())
        try changeOverrides(adding: change.changed, removing: change.removed.sorted { $0.rawValue < $1.rawValue })
    }

    func albumSources() throws -> Set<AlbumistID> {
        try managedAlbums().reduce(into: []) { $0.formUnion($1.allSourceIDs) }
    }

    fileprivate func keepTakenOutPhotosOut(of trips: [Trip]?) throws {
        let overrides = try overrides()
        // Mostly none: then the trips are not read.
        guard overrides.contains(where: { if case .assetInSource = $0.scope { $0.decision == .neverAdd } else { false } }) else { return }
        try changeOverrides(adding: TakenOutOfTrips.goingOn(overrides, trips: try trips ?? self.trips(), known: try tripsEver()))
    }

    fileprivate func overrides(for plan: ChangePlan) throws -> [UserOverride] {
        let overrides = try overrides()
        return overrides + TakenOutOfTrips.heldAgainst(plan, overrides, trips: try trips(), known: try tripsEver())
    }

    fileprivate func putBack(_ photos: Set<AssetID>, into sources: Set<AlbumistID>, ofATrip: Bool) throws -> [UserOverride] {
        let overrides = try overrides()
        let back = ofATrip ? TakenOutOfTrips.puttingBack(photos, into: sources, overrides, trips: try trips(), known: try tripsEver())
            : sources.flatMap { DerivedLibrary.takenOut(photos, of: $0, in: overrides) }
        try changeOverrides(removing: back)
        return try self.overrides()
    }

    private func trips() throws -> [Trip] { try value([Trip].self, forKey: Key.trips) ?? [] }

    /// The IDs of all trips found so far whose photos are still there. One this build cannot read counts as none.
    func tripsEver() throws -> Set<AlbumistID> {
        do { return Set(try value([TripIdentity].self, forKey: Key.tripIdentities)?.map(\.id) ?? []) } catch is DecodingError { return [] }
    }
}
