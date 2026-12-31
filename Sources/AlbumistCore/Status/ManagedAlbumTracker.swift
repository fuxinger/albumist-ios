import Foundation

/// What Albumist remembers about an album it created or extended (prompt §5.6).
public struct ManagedAlbumState: Hashable, Sendable, Codable {
    public var albumID: CollectionID
    /// Internal proposal/rule identity the album belongs to.
    public var sourceID: AlbumistID
    public var lastKnownTitle: String
    public var lastKnownParentID: CollectionID?
    /// Members as of the last reconciliation.
    public var lastKnownMembers: Set<AssetID>
    /// Members Albumist added itself (needed for safe undo).
    public var addedByAlbumist: Set<AssetID>
    /// True if Albumist created the album (vs. extended an existing user album).
    public var createdByAlbumist: Bool
    /// Further suggestions that were applied to this album (two suggestions put into one album).
    public var otherSourceIDs: Set<AlbumistID> = []
    /// The user took the last photo out of it in Photos: it is empty, but not because Albumist never filled it (Z672).
    public var emptiedByUser: Bool?
    /// Photos Albumist added that the user deleted from the library, not out of the album: Albumist's again once they are back in it
    /// ("Zuletzt gelöscht", BEFUNDE Z644).
    public var deletedPhotos: Set<AssetID>?

    var wasNeverFilled: Bool { lastKnownMembers.isEmpty && addedByAlbumist.isEmpty && emptiedByUser != true && deletedPhotos == nil }

    /// Every suggestion this album stands for.
    public var allSourceIDs: Set<AlbumistID> { otherSourceIDs.union([sourceID]) }

    enum CodingKeys: String, CodingKey {
        case albumID, sourceID, lastKnownTitle, lastKnownParentID, lastKnownMembers, otherSourceIDs, emptiedByUser, deletedPhotos
        // Stored keys (database and safety backup) keep the old working name: records on devices
        // carry them.
        case addedByAlbumist = "addedBySortly"
        case createdByAlbumist = "createdBySortly"
    }

    public init(
        albumID: CollectionID,
        sourceID: AlbumistID,
        lastKnownTitle: String,
        lastKnownParentID: CollectionID?,
        lastKnownMembers: Set<AssetID>,
        addedByAlbumist: Set<AssetID>,
        createdByAlbumist: Bool
    ) {
        self.albumID = albumID
        self.sourceID = sourceID
        self.lastKnownTitle = lastKnownTitle
        self.lastKnownParentID = lastKnownParentID
        self.lastKnownMembers = lastKnownMembers
        self.addedByAlbumist = addedByAlbumist
        self.createdByAlbumist = createdByAlbumist
    }
}

extension ManagedAlbumState {
    /// Takes over which photos `album` holds now (`ManagedAlbumTracker.reconcile` says what the others are): what the user changed in
    /// it, and the photos they took out by hand.
    mutating func follow(_ album: CollectionSnapshot, unseen: Set<AssetID>, gone: Set<AssetID>,
                         broughtBack: Set<AssetID>) -> (changes: [ExternalAlbumChange], takenOut: Set<AssetID>) {
        var changes: [ExternalAlbumChange] = []
        let kept = unseen.isEmpty ? [] : lastKnownMembers.intersection(unseen).subtracting(album.assetIDs)
        let left = lastKnownMembers.subtracting(album.assetIDs).subtracting(kept)
        let deleted = left.intersection(gone), takenOut = left.subtracting(deleted)
        let back = (deletedPhotos ?? []).intersection(broughtBack.union(album.assetIDs))
        let added = album.assetIDs.subtracting(lastKnownMembers).subtracting(back)
        if !deleted.isEmpty || !back.isEmpty {
            let waiting = (deletedPhotos ?? []).subtracting(back).union(deleted.intersection(addedByAlbumist))
            deletedPhotos = waiting.isEmpty ? nil : waiting
            addedByAlbumist.subtract(deleted)
            // Back in the library, but not in the album: a photo like any other.
            addedByAlbumist.formUnion(back.intersection(album.assetIDs))
        }
        if !deleted.isEmpty { changes.append(.assetsDeletedByUser(albumID: album.id, assets: deleted)) }
        if !back.isEmpty { changes.append(.assetsBroughtBack(albumID: album.id, assets: back)) }
        if !takenOut.isEmpty {
            changes.append(.assetsRemovedByUser(albumID: album.id, assets: takenOut))
            addedByAlbumist.subtract(takenOut)
            emptiedByUser = album.assetIDs.isEmpty ? true : nil
        }
        if !added.isEmpty { changes.append(.assetsAddedByUser(albumID: album.id, assets: added)) }
        lastKnownMembers = album.assetIDs.union(kept)
        return (changes, takenOut)
    }

    /// Records saved before `otherSourceIDs` existed still load.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        albumID = try c.decode(CollectionID.self, forKey: .albumID)
        sourceID = try c.decode(AlbumistID.self, forKey: .sourceID)
        lastKnownTitle = try c.decode(String.self, forKey: .lastKnownTitle)
        lastKnownParentID = try c.decodeIfPresent(CollectionID.self, forKey: .lastKnownParentID)
        lastKnownMembers = try c.decode(Set<AssetID>.self, forKey: .lastKnownMembers)
        addedByAlbumist = try c.decode(Set<AssetID>.self, forKey: .addedByAlbumist)
        createdByAlbumist = try c.decode(Bool.self, forKey: .createdByAlbumist)
        otherSourceIDs = try c.decodeIfPresent(Set<AlbumistID>.self, forKey: .otherSourceIDs) ?? []
        emptiedByUser = try c.decodeIfPresent(Bool.self, forKey: .emptiedByUser)
        deletedPhotos = try c.decodeIfPresent(Set<AssetID>.self, forKey: .deletedPhotos)
    }
}

/// External change detected on a managed album.
public enum ExternalAlbumChange: Hashable, Sendable, Codable {
    case renamed(albumID: CollectionID, from: String, to: String)
    case moved(albumID: CollectionID, from: CollectionID?, to: CollectionID?)
    case assetsAddedByUser(albumID: CollectionID, assets: Set<AssetID>)
    case assetsRemovedByUser(albumID: CollectionID, assets: Set<AssetID>)
    /// They are not in the library any more: deleted there, not taken out of the album.
    case assetsDeletedByUser(albumID: CollectionID, assets: Set<AssetID>)
    /// Photos of `ManagedAlbumState.deletedPhotos` are in the library again, in the album or not.
    case assetsBroughtBack(albumID: CollectionID, assets: Set<AssetID>)
    case deleted(albumID: CollectionID, sourceID: AlbumistID)
}

/// Compares stored managed-album states with the current inventory and turns the
/// differences into user overrides, so manual decisions win (Scenarios E and F).
public struct ManagedAlbumTracker: Sendable {
    public init() {}

    public struct Reconciliation: Sendable {
        public var changes: [ExternalAlbumChange]
        public var updatedStates: [ManagedAlbumState]
        /// Overrides derived from the user's manual actions.
        public var newOverrides: [UserOverride]
        /// The deleted albums as they were, should they only be missing for a while (Z678).
        public var missing: [MissingAlbum] = []

        /// The deleted albums of trips with the photos the user did not want: what the album held, and what they took out of it before.
        /// Only for `trips`: a trip can grow into another one, and an album of thousands of photos of a theme need not be noted.
        public mutating func notePhotos(ofDeleted states: [ManagedAlbumState], trips: Set<AlbumistID>, before overrides: OverrideSet) {
            var held: [AlbumistID: Set<AssetID>] = [:]
            for case .deleted(let album, _) in changes {
                for state in states where state.albumID == album {
                    for source in state.allSourceIDs where trips.contains(source) { held[source, default: []].formUnion(state.declined(with: overrides)) }
                }
            }
            for index in newOverrides.indices where newOverrides[index].decision == .doNotRecreateAlbum {
                if case .source(let source) = newOverrides[index].scope { newOverrides[index].photos = held[source]?.sorted() }
            }
        }
    }

    /// - Parameter changing: albums an unfinished plan of Albumist is still changing (an
    ///   interrupted run or undo). What is missing there may be Albumist's own doing, not the
    ///   user's: such an album is compared again once that plan is settled, so an interrupted
    ///   undo never turns into "deleted by the user" decisions the user did not make.
    /// - Parameter unseen: photos Photos does not show at all right now, although they may still be there (`ManagedAlbumCheck`): the
    ///   user did not take those out of an album, so it keeps them until that is certain (BEFUNDE Z632).
    /// - Parameter gone: photos that certainly are in the library no more: the user deleted them, and says nothing about the album with it.
    /// - Parameter broughtBack: `deletedPhotos` that are in the library again (BEFUNDE Z644).
    public func reconcile(_ states: [ManagedAlbumState], with inventory: CollectionInventory, changing: Set<CollectionID> = [],
                          unseen: Set<AssetID> = [], gone: Set<AssetID> = [], broughtBack: Set<AssetID> = [],
                          now: Date = Date()) -> Reconciliation {
        var changes: [ExternalAlbumChange] = []
        var updated: [ManagedAlbumState] = []
        var overrides: [UserOverride] = []
        var missing: [MissingAlbum] = []

        for var state in states {
            if changing.contains(state.albumID) {
                updated.append(state)
                continue
            }
            guard let album = inventory[state.albumID] else {
                // Deleted on purpose by the user: never silently re-create it (for any of the
                // suggestions it stood for).
                changes.append(.deleted(albumID: state.albumID, sourceID: state.sourceID))
                missing.append(MissingAlbum(state: state))
                // An album that never held a photo, not one the user emptied, says nothing about the suggestion: Photos may have carried
                // out Albumist's own request to delete it only now (`ChangeExecutor.removingLeftEmpty`, Z643).
                if state.wasNeverFilled { continue }
                for source in state.allSourceIDs.sorted(by: { $0.rawValue < $1.rawValue }) {
                    let note = UserOverride(scope: .source(source), decision: .doNotRecreateAlbum, createdAt: now)
                    overrides.append(note)
                    missing[missing.count - 1].notes.insert(note.id)
                }
                continue
            }
            if album.title != state.lastKnownTitle {
                changes.append(.renamed(albumID: album.id, from: state.lastKnownTitle, to: album.title))
                state.lastKnownTitle = album.title
            }
            if album.parentID != state.lastKnownParentID {
                changes.append(.moved(albumID: album.id, from: state.lastKnownParentID, to: album.parentID))
                state.lastKnownParentID = album.parentID
            }
            let (seen, takenOut) = state.follow(album, unseen: unseen, gone: gone, broughtBack: broughtBack)
            changes += seen
            overrides += takenOut.map { UserOverride(scope: .assetInAlbum($0, album.id), decision: .neverAdd, createdAt: now) }
            updated.append(state)
        }
        return Reconciliation(changes: changes, updatedStates: updated, newOverrides: overrides, missing: missing)
    }

    /// Albums Albumist asked for whose request got no answer, and which have landed since
    /// (`lateCreates`, by plan, as `AlbumistStore.lateCreates` reads them): recorded as Albumist's like any
    /// album it made, when the album check sees them first, not only when their plan was
    /// finalized (round-3 review of the PhotoKit limits, L3). Albums a plan still changes
    /// (`changing`) are left to that plan.
    public func recordingLateAlbums(_ states: [ManagedAlbumState], lateCreates: [(plan: AlbumistID, ids: [CollectionID])],
                                    inventory: CollectionInventory, changing: Set<CollectionID> = []) -> [ManagedAlbumState] {
        var result = states
        var known = Set(states.map(\.albumID))
        for (plan, ids) in lateCreates {
            for id in ids where !known.contains(id) && !changing.contains(id) {
                guard let album = inventory[id], album.kind == .userAlbum else { continue }
                result.append(ManagedAlbumState(albumID: id, sourceID: plan, lastKnownTitle: album.title, lastKnownParentID: album.parentID,
                                                lastKnownMembers: album.assetIDs, addedByAlbumist: [], createdByAlbumist: true))
                known.insert(id)
            }
        }
        return result
    }

    /// `reconcile` against the library itself (plugin review W3). A deletion is recorded for
    /// good (the suggestion never comes back), so an album missing from the album list counts
    /// as deleted only once Photos confirms it when asked for that album on its own: the list
    /// can lack some albums for a while (iCloud still syncing after a restore from a backup, a
    /// library being updated). An album found that way, with the folders above it, is added to
    /// the list everything else works with. Only when every remembered album still seems gone,
    /// the whole list is read once more after `pause` (the user may also have deleted them all).
    /// A failed read throws: nothing is recorded, and planning waits (audit 2, 1.5).
    /// - Parameter listed: the album list as just read.
    /// - Returns: the reconciliation and the album list it compared with.
    public func reconcile(_ states: [ManagedAlbumState], listed: CollectionInventory, in library: any PhotoLibraryWriting,
                          changing: Set<CollectionID> = [], pause: Duration = .milliseconds(300),
                          now: Date = Date()) async throws -> (reconciliation: Reconciliation, inventory: CollectionInventory) {
        var current = try await completed(listed, states: states, changing: changing, in: library)
        var result = reconcile(states, with: current, changing: changing, now: now)
        if !states.isEmpty, result.updatedStates.isEmpty {
            try? await Task.sleep(for: pause)
            current = try await completed(try await library.currentInventory(), states: states, changing: changing, in: library)
            result = reconcile(states, with: current, changing: changing, now: now)
        }
        return (result, current)
    }

    /// The list with every remembered album it lacks looked up on its own, and the folders
    /// above an album found that way.
    private func completed(_ listed: CollectionInventory, states: [ManagedAlbumState], changing: Set<CollectionID>,
                           in library: any PhotoLibraryWriting) async throws -> CollectionInventory {
        try await Self.completed(listed, with: states.map(\.albumID).filter { !changing.contains($0) }, in: library)
    }

    /// The list with every album or folder of `ids` it lacks looked up on its own, and the folders above one found that way.
    public static func completed(_ listed: CollectionInventory, with ids: [CollectionID],
                                 in library: any PhotoLibraryWriting) async throws -> CollectionInventory {
        var current = listed
        for id in ids where current[id] == nil {
            guard let found = try await library.collection(id) else { continue }
            current.upsert(found)
            var parent = found.parentID
            var depth = 0
            while let id = parent, current[id] == nil, depth < 32, let folder = try await library.collection(id) {
                current.upsert(folder)
                parent = folder.parentID
                depth += 1
            }
        }
        return current
    }
}

/// A manual user decision that takes precedence over every automatic rule (prompt §8, §9).
public struct UserOverride: Hashable, Sendable, Codable, Identifiable {
    public enum Scope: Hashable, Sendable, Codable {
        case asset(AssetID)
        case assetInAlbum(AssetID, CollectionID)
        case assetInSource(AssetID, AlbumistID)
        case album(CollectionID)
        case source(AlbumistID)
        case area(OrganizationArea)
        /// One existing album for one suggestion.
        case albumForSource(CollectionID, AlbumistID)
    }

    public enum Decision: String, Hashable, Sendable, Codable {
        case neverAdd            // do not add this asset to that album again
        case alwaysAdd           // manual inclusion
        case ignoreAsset         // user does not want this asset organized
        case excludeFromAnalysis // do not analyze at all (sensitive)
        case doNotRecreateAlbum  // album was deleted by the user
        case rejectProposal      // proposal rejected, do not suggest again
        case notMatchingAlbum    // this album does not fit this suggestion, never offer it again
    }

    public var id: AlbumistID
    public var scope: Scope
    public var decision: Decision
    public var ruleID: AlbumistID?
    public var createdAt: Date
    /// The photos of the trip the user did not want, as they saw it: those of the suggestion („Nicht jetzt“) or of the album they
    /// deleted. The trip may have others by now, and those they did not turn down (`TripIdentity`, BEFUNDE Z648). Nil: said of no
    /// trip, or by an older build.
    public var photos: [AssetID]?
    /// Not said by the user but following from what they said (its `id`): of the trip this one was a part of
    /// (`TripIdentity.otherPartsDeclined`, BEFUNDE Z703).
    public var partOf: AlbumistID?

    public init(id: AlbumistID = AlbumistID(), scope: Scope, decision: Decision, ruleID: AlbumistID? = nil, createdAt: Date = Date(),
                photos: [AssetID]? = nil, partOf: AlbumistID? = nil) {
        self.id = id
        self.scope = scope
        self.decision = decision
        self.ruleID = ruleID
        self.createdAt = createdAt
        self.photos = photos
        self.partOf = partOf
    }

    /// „Nicht jetzt“ to a suggestion as it is shown.
    public static func notNow(_ proposal: AlbumProposal) -> UserOverride {
        UserOverride(scope: .source(proposal.id), decision: .rejectProposal, photos: proposal.kind == .trip ? proposal.assetIDs.sorted() : nil)
    }

    /// The user takes „Nicht jetzt“ back, of the suggestions in `sources` (nil: of all). What followed from it for other parts of the trip
    /// goes with it. A part taken back by itself is no longer among the photos the word for the whole trip names: they want them again.
    /// - Returns: the words that name other photos now, under their `id`, and the ids of those that go.
    public static func takingBackNotNow(_ sources: Set<AlbumistID>?, in overrides: [UserOverride]) -> (changed: [UserOverride], removed: Set<AlbumistID>) {
        let removed = withWhatFollowed(from: Set(overrides.filter { word in
            guard word.decision == .rejectProposal, case .source(let id) = word.scope else { return false }
            return sources?.contains(id) ?? true
        }.map(\.id)), in: overrides)
        let words = Dictionary(overrides.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var changed: [AlbumistID: UserOverride] = [:]
        for word in overrides where removed.contains(word.id) {
            guard let photos = word.photos.map(Set.init) else { continue }
            var whole = word.partOf, seen: Set<AlbumistID> = [word.id]
            while let id = whole, seen.insert(id).inserted, let before = changed[id] ?? words[id] {
                if !removed.contains(id), before.photos != nil {
                    var now = before
                    now.photos?.removeAll(where: photos.contains)
                    changed[id] = now
                }
                whole = before.partOf
            }
        }
        return (changed.values.sorted { $0.id.rawValue < $1.id.rawValue }, removed)
    }
}

extension UserOverride {
    /// The photo this override ignores ("Ignorieren"), or nil for any other decision.
    public var ignoredAsset: AssetID? {
        if case .asset(let id) = scope, decision == .ignoreAsset { return id }
        return nil
    }
}

extension ManagedAlbumState {
    /// The photos the user does not want as this album when it goes: those it held, and those they took out of it before.
    public func declined(with overrides: OverrideSet) -> Set<AssetID> { lastKnownMembers.union(overrides.takenOut(of: albumID)) }
}

/// Fast lookup over all overrides.
public struct OverrideSet: Sendable {
    /// Per album, the photos the user took out of it by hand; per suggestion, those taken out of
    /// it. Kept by album and by suggestion, not as one joined key, so that asking about a photo
    /// builds no string (second check of A101, Fable M-1: with the joined key, counting a
    /// suggestion of 20,000 photos took 14 to 21 ms instead of under 1 ms).
    private var neverAddInAlbum: [CollectionID: Set<AssetID>] = [:]
    private var neverAddInSource: [AlbumistID: Set<AssetID>] = [:]
    private var ignoredAssets: Set<AssetID> = []
    private var excludedAssets: Set<AssetID> = []
    private var rejectedSources: Set<AlbumistID> = []
    private var deletedSources: Set<AlbumistID> = []
    /// Each with when it was said last.
    private var rejectedMatches: [String: Date] = [:]

    public init(_ overrides: [UserOverride] = []) {
        for o in overrides { insert(o) }
    }

    public mutating func insert(_ o: UserOverride) {
        switch (o.scope, o.decision) {
        case let (.assetInAlbum(a, c), .neverAdd): neverAddInAlbum[c, default: []].insert(a)
        case let (.assetInSource(a, s), .neverAdd): neverAddInSource[s, default: []].insert(a)
        case let (.asset(a), .ignoreAsset): ignoredAssets.insert(a)
        case let (.asset(a), .excludeFromAnalysis): excludedAssets.insert(a)
        case let (.source(s), .rejectProposal): rejectedSources.insert(s)
        case let (.source(s), .doNotRecreateAlbum): deletedSources.insert(s)
        case let (.albumForSource(c, s), .notMatchingAlbum):
            let match = c.rawValue + "|" + s.rawValue
            rejectedMatches[match] = max(rejectedMatches[match] ?? o.createdAt, o.createdAt)
        // No screen records "always add" or an album left out of the analysis (Periphery,
        // 21.11.2026: nothing read them); the cases stay in `Decision` and `Scope` so stored
        // overrides still decode.
        default: break
        }
    }

    public func mayAdd(_ asset: AssetID, toAlbum album: CollectionID) -> Bool {
        neverAddInAlbum[album]?.contains(asset) != true && !ignoredAssets.contains(asset) && !excludedAssets.contains(asset)
    }
    public func mayAdd(_ asset: AssetID, toSource source: AlbumistID) -> Bool {
        neverAddInSource[source]?.contains(asset) != true && !ignoredAssets.contains(asset) && !excludedAssets.contains(asset)
    }
    /// The user took the photo out of the album by hand (seen by `ManagedAlbumTracker.reconcile`).
    public func tookOut(_ asset: AssetID, of album: CollectionID) -> Bool {
        neverAddInAlbum[album]?.contains(asset) == true
    }
    /// Every photo the user took out of `album` by hand.
    public func takenOut(of album: CollectionID) -> Set<AssetID> { neverAddInAlbum[album] ?? [] }

    /// How many of `assets` may go into `album` for the suggestion `source` (`mayAdd` both
    /// ways), counted by the decisions rather than photo by photo: each intersection walks the
    /// smaller side, so the cost follows the smaller of the two counts and no string is built
    /// per photo (second check of A101, Fable M-1: 20,000 photos 0.4 ms instead of 21 ms; with
    /// 2,000 ignored photos, 50,000 cost about 5 ms).
    public func countAddable(_ assets: Set<AssetID>, toAlbum album: CollectionID, source: AlbumistID) -> Int {
        var barred: Set<AssetID> = []
        for decided in [takenOut(of: album), neverAddInSource[source] ?? [], ignoredAssets, excludedAssets] where !decided.isEmpty {
            barred.formUnion(assets.intersection(decided))
        }
        return assets.count - barred.count
    }
    /// The suggestions the user took a photo out of.
    public var sourcesWithPhotosTakenOut: Set<AlbumistID> { Set(neverAddInSource.keys) }
    public func isIgnored(_ asset: AssetID) -> Bool { ignoredAssets.contains(asset) }
    /// Every photo the user ignored.
    public var ignored: Set<AssetID> { ignoredAssets }
    public func isExcluded(_ asset: AssetID) -> Bool { excludedAssets.contains(asset) }
    public func isRejected(_ source: AlbumistID) -> Bool { rejectedSources.contains(source) }
    public func mustNotRecreate(_ source: AlbumistID) -> Bool { deletedSources.contains(source) }
    /// The user said this album does not fit this suggestion.
    public func isRejectedMatch(_ album: CollectionID, for source: AlbumistID) -> Bool {
        rejectedMatches[album.rawValue + "|" + source.rawValue] != nil
    }
    /// They said so after `date`, when they had confirmed a change that fills it: one from before counts no more, they chose the album since.
    public func isRejectedMatch(_ album: CollectionID, for source: AlbumistID, since date: Date) -> Bool {
        rejectedMatches[album.rawValue + "|" + source.rawValue].map { $0 > date } ?? false
    }
}

// MARK: - Recording executed plans

extension ManagedAlbumTracker {
    /// Updates the managed-album states after a plan ran: albums Albumist created or extended
    /// are remembered together with exactly the media Albumist added, so they can be listed,
    /// removed again and checked for manual changes later. `inventory` is read after the run.
    public func record(_ plan: ChangePlan, into states: [ManagedAlbumState], inventory: CollectionInventory) -> [ManagedAlbumState] {
        var byID: [CollectionID: ManagedAlbumState] = [:]
        for state in states where byID[state.albumID] == nil { byID[state.albumID] = state }
        var touched: Set<CollectionID> = []
        /// This plan's own verified changes per album, and the albums it created.
        var addedNow: [CollectionID: Set<AssetID>] = [:]
        var removedNow: [CollectionID: Set<AssetID>] = [:]
        var createdNow: Set<CollectionID> = []

        let record = plan.record
        /// What a membership step really changed (planned media for plans from older versions).
        /// An unverified intent counts only in an album this plan created: in any other album a
        /// photo that is there may be the user's (audit 2, 1.1).
        func changed(_ step: PlanStep, album: CollectionID, planned: [AssetID], added: Bool) -> [AssetID] {
            if let media = record?.media[step.id] {
                guard record?.unverified.contains(step.id) == true else { return media }
                guard plan.createdVerifiably(album) else { return [] }
                let members = inventory[album]?.assetIDs ?? []
                return media.filter { members.contains($0) == added }
            }
            if case .succeeded = step.state { return planned }
            return []
        }

        for step in plan.steps {
            let source = step.sourceID ?? plan.id
            switch step.operation {
            case .createAlbum(let key, let title, _):
                guard case .succeeded(let createdID, _) = step.state, let id = createdID ?? plan.resolvedKeys[key] else { continue }
                // An album found after an interruption may be the user's: never marked as created
                // by Albumist, so removing it later only takes Albumist's photos out.
                let adopted = record?.adoptedKeys.contains(key) == true
                byID[id] = ManagedAlbumState(albumID: id, sourceID: source, lastKnownTitle: title, lastKnownParentID: nil,
                                             lastKnownMembers: [], addedByAlbumist: [], createdByAlbumist: !adopted)
                touched.insert(id)
                if !adopted { createdNow.insert(id) }
            case .addAssets(let ref, let assets):
                let albumID: CollectionID? = switch ref {
                case .existing(let id): id
                case .planned(let key): plan.resolvedKeys[key]
                }
                guard let albumID else { continue }
                let added = changed(step, album: albumID, planned: assets, added: true)
                if added.isEmpty, byID[albumID] == nil, step.state.isFailedOrSkipped { continue }
                var state = byID[albumID] ?? ManagedAlbumState(
                    albumID: albumID, sourceID: source, lastKnownTitle: inventory[albumID]?.title ?? "",
                    lastKnownParentID: nil, lastKnownMembers: [], addedByAlbumist: [], createdByAlbumist: false)
                state.addedByAlbumist.formUnion(added)
                addedNow[albumID, default: []].formUnion(added)
                if source != state.sourceID { state.otherSourceIDs.insert(source) }
                byID[albumID] = state
                touched.insert(albumID)
            case .removeAssets(let album, let assets):
                let removed = changed(step, album: album, planned: assets, added: false)
                byID[album]?.addedByAlbumist.subtract(removed)
                removedNow[album, default: []].formUnion(removed)
                touched.insert(album)
            case .deleteCollection(let id, _):
                if case .succeeded = step.state {
                    byID[id] = nil
                } else if let media = record?.media[step.id] {
                    // Kept because the user had put photos in: only Albumist's photos left it.
                    byID[id]?.addedByAlbumist.subtract(media)
                    touched.insert(id)
                }
            default:
                break
            }
        }
        // An album Albumist asked for whose request got no answer, and which landed next to the
        // one the plan settled on: Albumist's own, recorded like any album it made, so it can be
        // listed and removed (third review of the PhotoKit limits, N2).
        for late in record?.mayStillLand(resolved: plan.resolvedKeys) ?? [] where byID[late] == nil {
            guard let album = inventory[late], album.kind == .userAlbum else { continue }
            byID[late] = ManagedAlbumState(albumID: late, sourceID: plan.id, lastKnownTitle: album.title, lastKnownParentID: nil,
                                           lastKnownMembers: [], addedByAlbumist: [], createdByAlbumist: true)
            touched.insert(late)
            createdNow.insert(late)
        }

        var result: [ManagedAlbumState] = []
        for var state in byID.values {
            let id = state.albumID
            if touched.contains(id) {
                // Only albums this plan changed are refreshed; the others keep their last
                // known state so manual changes are still detected by `reconcile`.
                // The state is what the album held right after this plan, built from the last
                // known members and the plan's verified changes, not read from the library
                // now: if the user took photos out (or deleted the album) between the run and
                // this moment, the next `reconcile` sees it as their decision (audit 2, 1.4).
                let added = addedNow[id] ?? []
                let known = state.lastKnownMembers.isEmpty && !createdNow.contains(id)
                    ? (inventory[id]?.assetIDs ?? [])
                    : state.lastKnownMembers
                let expected = known.union(added).subtracting(removedNow[id] ?? [])
                if let album = inventory[id] {
                    state.lastKnownTitle = album.title
                    state.lastKnownParentID = album.parentID
                }
                state.lastKnownMembers = expected
                state.addedByAlbumist.formIntersection(expected)
                // Nothing of Albumist's left: no longer managed. An album this plan created or
                // filled stays, even if the user emptied it already, so a later deletion is seen.
                if state.addedByAlbumist.isEmpty && !createdNow.contains(id) && added.isEmpty { continue }
            }
            result.append(state)
        }
        return result.sorted { ($0.lastKnownTitle, $0.albumID.rawValue) < ($1.lastKnownTitle, $1.albumID.rawValue) }
    }

    /// The albums whose record ends with the finished `plan`: it deleted them, or took out the last photos that were Albumist's.
    public func ended(by plan: ChangePlan, in states: [ManagedAlbumState], inventory: CollectionInventory) -> Set<CollectionID> {
        Set(states.map(\.albumID)).subtracting(record(plan, into: states, inventory: inventory).map(\.albumID))
    }

    /// Plan that takes back what Albumist did to one album: an album Albumist created is deleted
    /// if it only holds media Albumist added, otherwise only Albumist's additions leave the album.
    /// Media the user added by hand always stay. Originals are never touched.
    /// - Parameter foldersByAlbumist: as for `UndoPlanner.undoPlan`: those the deleted album leaves empty go with it, each one above
    ///   too (E30-23, BEFUNDE Z644).
    /// - Parameter madeIn: the folder Albumist made the album in; it goes like that also when the user moved the album out of it.
    public func removalPlan(for state: ManagedAlbumState, current: CollectionInventory, foldersByAlbumist: Set<CollectionID> = [],
                            madeIn: CollectionID? = nil, id: AlbumistID = AlbumistID(), now: Date = Date()) -> ChangePlan {
        var steps: [PlanStep] = []
        var notes: [PlanNote] = []
        func append(_ op: PlannedOperation) {
            steps.append(PlanStep(id: "\(id.rawValue)-\(steps.count)-\(StableHash.hex(String(describing: op)).prefix(12))", operation: op, sourceID: state.sourceID))
        }
        if let album = current[state.albumID], album.isEditableAlbum {
            let ours = album.assetIDs.intersection(state.addedByAlbumist)
            if state.createdByAlbumist && album.assetIDs.isSubset(of: state.addedByAlbumist) {
                append(.deleteCollection(album.id, title: album.title))
                var going: Set<CollectionID> = [album.id]
                for start in [album.parentID, madeIn] {
                    var next = start
                    while let id = next, !going.contains(id), foldersByAlbumist.contains(id), let folder = current[id], folder.kind == .folder,
                          current.collections.values.allSatisfy({ $0.parentID != id || going.contains($0.id) }) {
                        append(.deleteCollection(id, title: folder.title))
                        going.insert(id)
                        next = folder.parentID
                    }
                }
            } else if !ours.isEmpty {
                append(.removeAssets(album: album.id, assets: ours.sorted()))
                let manual = album.assetIDs.subtracting(ours).count
                if state.createdByAlbumist && manual > 0 { notes.append(.respectedManualRemovals(count: manual)) }
            }
        }
        var plan = ChangePlan(
            id: id,
            createdAt: now,
            confirmedAt: nil,
            status: .draft,
            baseline: current[state.albumID].map { [$0.id: $0.fingerprint] } ?? [:],
            baselineCollectionIDs: Set(current.collections.keys),
            steps: steps,
            conflicts: [],
            notes: notes,
            resolvedKeys: [:]
        )
        // Deleted only while it still holds nothing but Albumist's photos.
        plan.deleteGuards = [state.albumID: state.addedByAlbumist]
        return plan
    }
}
