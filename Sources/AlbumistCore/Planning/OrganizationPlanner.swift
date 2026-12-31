import Foundation

/// The user's decision for one proposal (prompt §5.4).
public enum ProposalDecision: Hashable, Sendable, Codable {
    case undecided
    case reject
    /// Create a new album (also used for "zusätzliches Album erstellen").
    case createNew(title: String?, folderPath: [String]?)
    /// Keep the existing album unchanged (counts as organized).
    case keepExisting(CollectionID)
    /// Add missing matching media to the existing album (default for "ergänzbar").
    case extendExisting(CollectionID)
    case renameExisting(CollectionID, newTitle: String, extend: Bool)
    case moveExisting(CollectionID, folderPath: [String], extend: Bool)
    /// Merge several albums into one target: their media are added to it, the source albums
    /// stay as they are. `title` nil keeps an existing target's name exactly as the user wrote it.
    /// (Removing the source albums is not offered: it would delete the user's own albums without
    /// a delete guard, review P2-06. Decisions stored with `removeSourceAlbums` still decode; the
    /// key is ignored.)
    case merge(target: CollectionID?, sources: [CollectionID], title: String?, folderPath: [String]?)
}

extension ProposalDecision {
    /// With a name that is none (`UserTitle.stored`), as if none was given: a new album takes the suggestion's, one that is there keeps its own.
    var withoutBlankName: ProposalDecision {
        switch self {
        case .createNew(let title?, let path) where UserTitle.stored(title) == nil: .createNew(title: nil, folderPath: path)
        case .renameExisting(let id, let title, let extend) where UserTitle.stored(title) == nil: extend ? .extendExisting(id) : .keepExisting(id)
        case .merge(let target, let sources, let title?, let path) where UserTitle.stored(title) == nil:
            .merge(target: target, sources: sources, title: nil, folderPath: path)
        default: self
        }
    }
}

/// A proposal together with the user's selection.
public struct ConfirmedProposal: Hashable, Sendable, Codable {
    public var proposal: AlbumProposal
    public var decision: ProposalDecision
    /// Optional (weak-evidence) members the user accepted.
    public var acceptedOptional: Set<AssetID>
    /// Members the user deselected.
    public var excluded: Set<AssetID>

    public init(proposal: AlbumProposal, decision: ProposalDecision, acceptedOptional: Set<AssetID> = [], excluded: Set<AssetID> = []) {
        self.proposal = proposal
        self.decision = decision
        self.acceptedOptional = acceptedOptional
        self.excluded = excluded
    }

    public var selectedAssets: Set<AssetID> {
        // One accepted stays accepted, also when it is not offered any more because it came through a messenger (E30-117).
        let maybe = proposal.optionalAssetIDs.union(proposal.unofferedAssetIDs ?? [])
        return proposal.assetIDs.union(acceptedOptional.intersection(maybe)).subtracting(excluded)
    }
}

/// Turns confirmed decisions into a concrete `ChangePlan`. Pure function of its inputs:
/// planning never touches the photo library (prompt §16).
public struct OrganizationPlanner: Sendable {
    /// Root folder for everything Albumist creates ("Albumist"). Empty = top level.
    public var rootFolderTitle: String
    /// Maximum assets per add step – keeps each PhotoKit transaction small and resumable.
    public var chunkSize: Int
    /// The folders by their names in both languages (E30-128).
    public var knownFolders: KnownFolders

    public init(rootFolderTitle: String = "Albumist", chunkSize: Int = 500, knownFolders: KnownFolders = KnownFolders()) {
        self.rootFolderTitle = rootFolderTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        self.chunkSize = max(1, chunkSize)
        self.knownFolders = knownFolders
    }

    public func makePlan(
        id: AlbumistID = AlbumistID(),
        from items: [ConfirmedProposal],
        inventory: CollectionInventory,
        overrides: OverrideSet = OverrideSet(),
        now: Date = Date()
    ) -> ChangePlan {
        var builder = Builder(inventory: inventory, root: rootFolderTitle, planID: id, chunkSize: chunkSize, knownFolders: knownFolders)
        var conflicts: [PlanConflict] = []
        var notes: [PlanNote] = []
        var respectedRemovals = 0
        var optionalNotIncluded = 0
        /// Every photo each suggestion wants in its album, also those there already (P2-09).
        var wanted: [AlbumWish] = []
        func wish(_ assets: [AssetID], in album: AlbumRef, for source: AlbumistID) {
            if !assets.isEmpty { wanted.append(AlbumWish(album: album, assets: assets, sourceID: source)) }
        }

        var items = items
        for index in items.indices { items[index].decision = items[index].decision.withoutBlankName }
        // One whose photos are all taken out by now makes no album and no folder, nor does one without any name (BEFUNDE Z644).
        items.removeAll { item in
            switch item.decision {
            case .createNew(let title, _):
                UserTitle.stored(title ?? item.proposal.title) == nil || Self.photos(of: item, overrides: overrides).isEmpty
            case .merge(nil, _, let title, _):
                UserTitle.stored(title ?? item.proposal.title) == nil
            default: false
            }
        }
        let named = Self.newAlbumTitles(items, inventory: inventory)
        // Detect duplicate titles among new albums before building.
        var newTitles: [String: [AlbumistID]] = [:]
        for item in items {
            if case .createNew(let title, let path) = item.decision {
                let t = title ?? named[item.proposal.id] ?? item.proposal.title
                let p = path ?? item.proposal.folderPath
                let folder = p.enumerated().map { knownFolders.meaning(of: $1, level: $0) }
                newTitles[(folder + [AlbumTitle.normalized(t)]).joined(separator: "/"), default: []].append(item.proposal.id)
            }
        }
        for (key, sources) in newTitles where sources.count > 1 {
            let parts = key.split(separator: "/").map(String.init)
            let title = items.first { $0.proposal.id == sources[0] }.map { item -> String in
                if case .createNew(let t, _) = item.decision { return t ?? named[item.proposal.id] ?? item.proposal.title }
                return item.proposal.title
            } ?? parts.last ?? key
            conflicts.append(.duplicatePlannedTitle(title: title, folderPath: Array(parts.dropLast()), sources: sources))
        }

        for item in items.sorted(by: { $0.proposal.id.rawValue < $1.proposal.id.rawValue }) {
            let sourceID = item.proposal.id
            if overrides.isRejected(sourceID) { notes.append(.skippedRejected(sourceID)); continue }
            optionalNotIncluded += item.proposal.optionalAssetIDs.subtracting(item.acceptedOptional).count

            func filtered(for album: CollectionID?) -> [AssetID] {
                let candidates = Self.photos(of: item, overrides: overrides)
                guard let album else { return candidates.sorted() }
                let allowed = candidates.filter { overrides.mayAdd($0, toAlbum: album) }
                respectedRemovals += candidates.count - allowed.count
                return allowed.sorted()
            }

            func requireEditable(_ id: CollectionID) -> Bool {
                guard let album = inventory[id] else { conflicts.append(.albumMissing(id)); return false }
                guard album.isEditableAlbum else { conflicts.append(.albumNotEditable(id)); return false }
                builder.touch(id)
                return true
            }

            switch item.decision {
            case .undecided, .reject, .keepExisting:
                continue

            case .createNew(let title, let path):
                if overrides.mustNotRecreate(sourceID) { notes.append(.skippedDeletedByUser(sourceID)); continue }
                let albumTitle = AlbumTitle.sanitize(title ?? named[sourceID] ?? item.proposal.title)
                let folderPath = path ?? item.proposal.folderPath
                let parent = builder.folder(for: folderPath, source: sourceID)
                if let existing = builder.existingAlbum(titled: albumTitle, in: parent) {
                    conflicts.append(.titleExistsInFolder(title: albumTitle, existing: existing))
                }
                let key = builder.createAlbum(title: albumTitle, parent: parent, source: sourceID)
                let assets = filtered(for: nil)
                wish(assets, in: .planned(key), for: sourceID)
                builder.add(assets, to: .planned(key), source: sourceID)

            case .extendExisting(let albumID):
                guard requireEditable(albumID) else { continue }
                let assets = filtered(for: albumID)
                wish(assets, in: .existing(albumID), for: sourceID)
                let missing = assets.filter { !(inventory[albumID]?.assetIDs.contains($0) ?? false) }
                builder.add(missing, to: .existing(albumID), source: sourceID)

            case .renameExisting(let albumID, let newTitle, let extend):
                guard requireEditable(albumID), let album = inventory[albumID] else { continue }
                let clean = AlbumTitle.sanitize(newTitle)
                if clean != album.title {
                    builder.append(.renameCollection(albumID, from: album.title, to: clean), source: sourceID)
                }
                if extend {
                    let assets = filtered(for: albumID)
                    wish(assets, in: .existing(albumID), for: sourceID)
                    builder.add(assets.filter { !album.assetIDs.contains($0) }, to: .existing(albumID), source: sourceID)
                }

            case .moveExisting(let albumID, let path, let extend):
                guard requireEditable(albumID), let album = inventory[albumID] else { continue }
                let target = builder.folder(for: path, source: sourceID)
                if target != builder.currentParentRef(of: album) {
                    builder.append(.moveCollection(albumID, from: album.parentID, to: target), source: sourceID)
                }
                if extend {
                    let assets = filtered(for: albumID)
                    wish(assets, in: .existing(albumID), for: sourceID)
                    builder.add(assets.filter { !album.assetIDs.contains($0) }, to: .existing(albumID), source: sourceID)
                }

            case .merge(let target, let sources, let title, let path):
                let validSources = sources.filter { requireEditable($0) }
                guard validSources.count == sources.count else { continue }
                var union = Set<AssetID>()
                for s in validSources { union.formUnion(inventory[s]?.assetIDs ?? []) }
                union.formUnion(filtered(for: nil))
                let ref: AlbumRef
                let targetMembers: Set<AssetID>
                if let target, requireEditable(target), let album = inventory[target] {
                    ref = .existing(target)
                    targetMembers = album.assetIDs
                    // Renamed only when a new name was asked for; extending is no reason to
                    // touch the name the user gave the album.
                    if let title {
                        let clean = AlbumTitle.sanitize(title)
                        if clean != album.title { builder.append(.renameCollection(target, from: album.title, to: clean), source: sourceID) }
                    }
                } else {
                    let parent = builder.folder(for: path ?? item.proposal.folderPath, source: sourceID)
                    ref = .planned(builder.createAlbum(title: AlbumTitle.sanitize(title ?? item.proposal.title), parent: parent, source: sourceID))
                    targetMembers = []
                }
                wish(union.sorted(), in: ref, for: sourceID)
                builder.add(union.subtracting(targetMembers).sorted(), to: ref, source: sourceID)
            }
        }

        if respectedRemovals > 0 { notes.append(.respectedManualRemovals(count: respectedRemovals)) }
        if optionalNotIncluded > 0 { notes.append(.optionalItemsNotIncluded(count: optionalNotIncluded)) }

        return ChangePlan(
            id: id,
            createdAt: now,
            confirmedAt: nil,
            status: .draft,
            baseline: builder.baseline,
            baselineCollectionIDs: Set(inventory.collections.keys),
            steps: builder.steps,
            conflicts: conflicts,
            notes: notes,
            resolvedKeys: [:],
            wanted: wanted
        )
    }

    /// The photos of `item` that may go into an album.
    private static func photos(of item: ConfirmedProposal, overrides: OverrideSet) -> Set<AssetID> {
        item.selectedAssets.filter { overrides.mayAdd($0, toSource: item.proposal.id) && !overrides.isIgnored($0) && !overrides.isExcluded($0) }
    }

    // MARK: - Builder

    struct Builder {
        let inventory: CollectionInventory
        let root: String
        let planID: AlbumistID
        let chunkSize: Int
        let knownFolders: KnownFolders
        var steps: [PlanStep] = []
        var baseline: [CollectionID: String] = [:]
        var plannedFolders: [String: String] = [:]           // path as `KnownFolders.meaning` → key
        var plannedAlbums: [String: [String: String]] = [:]  // parent → normalized title → key

        init(inventory: CollectionInventory, root: String, planID: AlbumistID, chunkSize: Int, knownFolders: KnownFolders) {
            self.inventory = inventory
            self.root = root
            self.planID = planID
            self.chunkSize = chunkSize
            self.knownFolders = knownFolders
        }

        mutating func touch(_ id: CollectionID) {
            if let c = inventory[id] { baseline[id] = c.fingerprint }
        }

        mutating func append(_ op: PlannedOperation, source: AlbumistID?) {
            let index = steps.count
            let content = String(describing: op)
            steps.append(PlanStep(id: "\(planID.rawValue)-\(index)-\(StableHash.hex(content).prefix(12))", operation: op, sourceID: source))
        }

        func refKey(_ ref: FolderRef) -> String {
            switch ref {
            case .topLevel: "top"
            case .existing(let id): "e:\(id.rawValue)"
            case .planned(let k): "p:\(k)"
            }
        }

        func currentParentRef(of album: CollectionSnapshot) -> FolderRef {
            album.parentID.map { .existing($0) } ?? .topLevel
        }

        /// Resolves `[root] + path` to existing folders where possible (`KnownFolders`), planning the rest: one folder also
        /// for two suggestions that name it in different languages.
        mutating func folder(for path: [String], source: AlbumistID?) -> FolderRef {
            let full = (root.isEmpty ? [] : [root]) + path, top = root.isEmpty ? 0 : 1
            let there = knownFolders.existing(path, root: root, in: inventory)
            var parent: FolderRef = there.last.map { .existing($0) } ?? .topLevel
            for index in there.count..<full.count {
                let meant = full[...index].enumerated().map { knownFolders.meaning(of: $1, level: $0 - top) }.joined(separator: "/")
                if let key = plannedFolders[meant] {
                    parent = .planned(key)
                    continue
                }
                let key = "folder:" + full[...index].joined(separator: "/")
                append(.createFolder(key: key, title: full[index], parent: parent), source: source)
                plannedFolders[meant] = key
                parent = .planned(key)
            }
            return parent
        }

        func existingAlbum(titled title: String, in parent: FolderRef) -> CollectionID? {
            let parentID: CollectionID?
            switch parent {
            case .topLevel: parentID = nil
            case .existing(let id): parentID = id
            case .planned: return nil
            }
            let normalized = AlbumTitle.normalized(title)
            return inventory.albums.first { $0.parentID == parentID && AlbumTitle.normalized($0.title) == normalized }?.id
        }

        mutating func createAlbum(title: String, parent: FolderRef, source: AlbumistID?) -> String {
            let parentKey = refKey(parent)
            let normalized = AlbumTitle.normalized(title)
            var key = "album:\(parentKey)/\(normalized)"
            var suffix = 2
            while plannedAlbums[parentKey]?.values.contains(key) == true {
                key = "album:\(parentKey)/\(normalized)#\(suffix)"
                suffix += 1
            }
            plannedAlbums[parentKey, default: [:]][normalized + "#\(steps.count)"] = key
            append(.createAlbum(key: key, title: title, parent: parent), source: source)
            return key
        }

        mutating func add(_ assets: [AssetID], to album: AlbumRef, source: AlbumistID?) {
            guard !assets.isEmpty else { return }
            var start = 0
            while start < assets.count {
                let chunk = Array(assets[start..<min(start + chunkSize, assets.count)])
                append(.addAssets(album: album, assets: chunk), source: source)
                start += chunkSize
            }
        }
    }
}

extension ProposalDecision {
    /// What "Übernehmen" does for a proposal (prompt §5.4): keep a complete album, extend a
    /// matching one, otherwise create a new album. Ambiguous cases and unnamed personal
    /// places/groups stay undecided until the user chooses.
    ///
    /// Only a certain match (`extendable`) changes an album of the user. A possible match
    /// (`possibleMatch`) gets an album of its own; the user can still pick the existing album
    /// under "Anpassen" (review 16.11., A1–A4: "Unklar heißt nicht erledigt").
    public static func recommended(for proposal: AlbumProposal, match: MatchResult?, userTitle: String? = nil) -> ProposalDecision {
        let title = userTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        if proposal.requiresUserName && (title ?? "").isEmpty { return .undecided }
        switch match?.status {
        case .alreadyComplete:
            if let id = match?.best?.albumID { return .keepExisting(id) }
        case .extendable:
            if let best = match?.best, best.isEditable { return .extendExisting(best.albumID) }
        case .multipleMatches, .ambiguous:
            return .undecided
        default:
            break
        }
        return .createNew(title: (title?.isEmpty ?? true) ? nil : title, folderPath: nil)
    }

    /// Whether a suggestion may be accepted without the user looking at it ("Deine ersten Alben",
    /// "Empfohlene auswählen"): at least likely, nothing sensitive, no name needed, a clear
    /// action, and no similar album of the user that only possibly fits (review 16.11.).
    /// An album that already holds everything is no action: "15 empfohlene auswählen" turned
    /// 15 complete suggestions into "Ausgewählt" without anything to create (UI run
    /// 43823834271), and once their albums were taken back they stayed that way.
    ///
    /// An album of the user that also holds other photos is extended only when the user looked
    /// at it: "Italien" with the way there through Austria, extended because of its name
    /// ("Gleicher Name gewinnt", review P1-02).
    ///
    /// A second album of a name whose album already holds some of the suggestion's photos is made only when the user
    /// looked at it: while the album another suggestion owns under that name waited for the new photos of both, „Empfohlene
    /// auswählen“ made a second album of the name with them (Fable review of A160 F16, M-B2-1).
    public static func isSafeToAcceptUnseen(_ proposal: AlbumProposal, match: MatchResult?) -> Bool {
        let recommended = recommended(for: proposal, match: match)
        // Also an album that is mostly the suggestion's: "Italien" with 180 of its photos and 20 of the user's others was chosen
        // unseen, because only the two looser relations counted as mixed (Z827).
        let holdsOthers = match?.reasons.contains { if case .albumHasOtherItems = $0 { true } else { false } } == true
        let extendsMixedAlbum = recommended.extendedAlbum != nil
            && (holdsOthers || match?.best?.relation == .partialOverlap || match?.best?.relation == .broaderCollection)
        let doublesAnAlbumOfTheName = match?.status == .nameConflict && match?.reasons.contains {
            if case .sameNameDifferentContent(_, let shared) = $0 { return shared > 0 }
            return false
        } == true
        return proposal.reliability >= .likely && !proposal.isSensitive && !proposal.requiresUserName
            && match?.status != .possibleMatch && recommended.isAccepted && !recommended.isKeepExisting
            && !extendsMixedAlbum && !doublesAnAlbumOfTheName
    }

    /// "So lassen" decisions for albums an undo deleted: such a decision changes nothing and
    /// is not counted as open either, so its suggestion could never be created again (UI run
    /// 43823834271: two plans taken back, their 15 suggestions stayed "Ausgewählt" with "Neues
    /// Album" and nothing to create). They go back to open.
    ///
    /// Only albums the undo's own deletion steps removed (verified by the executor), never an
    /// album that an album list lacks: with limited access or during an iCloud sync the list can
    /// hold few or no albums, and a deliberate "So lassen" must not be lost to that (review of
    /// 697852f: the Startpaket could then extend that album).
    public static func keepsOfAlbumsDeleted(by plan: ChangePlan, in decisions: [AlbumistID: ProposalDecision]) -> Set<AlbumistID> {
        guard plan.reverts != nil else { return [] }
        let deleted = Set(plan.steps.compactMap { step -> CollectionID? in
            guard case .deleteCollection(let id, _) = step.operation, case .succeeded = step.state else { return nil }
            return id
        })
        guard !deleted.isEmpty else { return [] }
        return Set(decisions.compactMap { id, decision in
            if case .keepExisting(let album) = decision, deleted.contains(album) { return id }
            return nil
        })
    }

    /// The existing album an accepted decision adds photos to: "ergänzen", or renaming or
    /// moving with extending. nil when it adds nothing to an album of the user.
    public var extendedAlbum: CollectionID? {
        switch self {
        case .extendExisting(let id): id
        case .renameExisting(let id, _, true), .moveExisting(let id, _, true): id
        default: nil
        }
    }

    /// After the matching rules changed (a new `AlbumMatcher.version`): the suggestions whose
    /// accepted, not yet applied decision still adds photos to an album that is no longer a
    /// certain match for it (`AlbumMatcher.sortingAlbums`). They go back to open, so the user
    /// decides again (re-check 16.11.: a Startpaket "ergänzen" on what is now only a possible
    /// match must not run). Applied suggestions have no decision any more; `protected` are the
    /// suggestions of a plan that already started (an interrupted one): never touched.
    public static func uncertainExtensions(_ decisions: [AlbumistID: ProposalDecision], proposals: [AlbumProposal],
                                           matches: [AlbumistID: MatchResult], protected: Set<AlbumistID> = []) -> Set<AlbumistID> {
        let matcher = AlbumMatcher()
        var result = Set<AlbumistID>()
        for proposal in proposals where !protected.contains(proposal.id) {
            guard let decision = decisions[proposal.id], decision.isAccepted, let album = decision.extendedAlbum else { continue }
            if !matcher.sortingAlbums(matches[proposal.id], kind: proposal.kind, title: proposal.title).contains(album) {
                result.insert(proposal.id)
            }
        }
        return result
    }

    /// After matching again under "Gleicher Name gewinnt" (`AlbumMatcher.version` 5, decision
    /// Fuchs 16.11., second review 19.11.): accepted, not yet applied decisions that go against
    /// it. They go back to open, so the user decides again:
    /// - a new album for a suggestion that is now recommended to extend (or keep) the user's
    ///   album of its own name: it would make a second "Italien". Not a new album the user
    ///   gave another name;
    /// - a decision about a user album (keep, extend, rename, move) that the suggestion's new
    ///   match no longer recommends, because the album now goes to another suggestion of the
    ///   album's name: the trip "Italien · Mai 2019" that kept "Italien" under the old rules.
    /// `protected` as in `uncertainExtensions`.
    public static func sameNameConflicts(_ decisions: [AlbumistID: ProposalDecision], proposals: [AlbumProposal],
                                         matches: [AlbumistID: MatchResult], protected: Set<AlbumistID> = []) -> Set<AlbumistID> {
        // The album the recommendation keeps or extends, when it is the suggestion's album by name.
        func namedAlbum(of proposal: AlbumProposal) -> CollectionID? {
            guard let match = matches[proposal.id] else { return nil }
            let recommended = recommended(for: proposal, match: match)
            guard let album = recommended.existingAlbum, match.sameNameAlbums.contains(album) else { return nil }
            return album
        }
        let named = Dictionary(proposals.compactMap { p in namedAlbum(of: p).map { ($0, p.id) } }, uniquingKeysWith: { first, _ in first })
        var result = Set<AlbumistID>()
        for proposal in proposals where !protected.contains(proposal.id) {
            guard let decision = decisions[proposal.id], decision.isAccepted else { continue }
            switch decision {
            case .createNew(let title, _):
                let ownName = title.map { AlbumTitle.normalized($0) == AlbumTitle.normalized(proposal.title) } ?? true
                if ownName, namedAlbum(of: proposal) != nil { result.insert(proposal.id) }
            default:
                guard let album = decision.existingAlbum, let owner = named[album], owner != proposal.id,
                      recommended(for: proposal, match: matches[proposal.id]).existingAlbum != album else { continue }
                result.insert(proposal.id)
            }
        }
        return result
    }

    /// After matching again under the rules of `AlbumMatcher.completeElsewhereVersion` (A160 F13 and F16, Fable review
    /// M-B3-1): accepted, not yet applied „Album anlegen“ for a suggestion that is now complete in an album. It would make
    /// the second album of the same photos that these rules prevent: a trip whose album was only „Ähnliches Album“
    /// because of its maybe photos, or „Gleicher Name, anderer Inhalt“ with every photo in the album of the name. They go
    /// back to open, so the user decides again with what the suggestion now says. Not a new album the user gave another
    /// name; `protected` as in `uncertainExtensions`.
    public static func newAlbumsOfCompleteSuggestions(_ decisions: [AlbumistID: ProposalDecision], proposals: [AlbumProposal],
                                                      matches: [AlbumistID: MatchResult],
                                                      protected: Set<AlbumistID> = []) -> Set<AlbumistID> {
        var result = Set<AlbumistID>()
        for proposal in proposals where !protected.contains(proposal.id) {
            guard case .createNew(let title, _)? = decisions[proposal.id], let match = matches[proposal.id],
                  match.status == .alreadyComplete, match.best?.isEditable == true else { continue }
            if title.map({ AlbumTitle.normalized($0) == AlbumTitle.normalized(proposal.title) }) ?? true { result.insert(proposal.id) }
        }
        return result
    }

    /// The user's album a decision keeps, extends, renames or moves.
    public var existingAlbum: CollectionID? {
        switch self {
        case .keepExisting(let id), .extendExisting(let id), .renameExisting(let id, _, _), .moveExisting(let id, _, _): id
        default: nil
        }
    }

    /// The suggestions whose accepted decision adds photos to an album recorded for their ID
    /// (`recorded`, from the managed-album records) while that album was made for other photos (`AlbumMatcher.isStillAlbum`):
    /// the ID went to another place (a frequent place that is gone leaves its ID to a new one in
    /// its cell). They go back to open after each analysis, so "ergänzen" never runs on photos
    /// the user did not choose it for. An album the user picked for a suggestion is not recorded
    /// for it and stays chosen; `protected` as in `uncertainExtensions`.
    public static func extensionsOfOtherPhotos(_ decisions: [AlbumistID: ProposalDecision], proposals: [AlbumProposal],
                                               inventory: CollectionInventory, recorded: [AlbumistID: Set<CollectionID>],
                                               overrides: OverrideSet, protected: Set<AlbumistID> = []) -> Set<AlbumistID> {
        var result = Set<AlbumistID>()
        for proposal in proposals where !protected.contains(proposal.id) {
            guard let decision = decisions[proposal.id], decision.isAccepted, let album = decision.extendedAlbum,
                  recorded[proposal.id]?.contains(album) == true, let members = inventory[album]?.assetIDs else { continue }
            let shared = members.isDisjoint(with: proposal.assetIDs) ? 0 : 1
            if !AlbumMatcher.isStillAlbum(album, of: proposal, shared: shared, inventory: inventory, overrides: overrides) {
                result.insert(proposal.id)
            }
        }
        return result
    }

    public var isAccepted: Bool {
        switch self {
        case .undecided, .reject: false
        default: true
        }
    }

    /// The album already holds everything: accepting changes nothing in Photos.
    public var isKeepExisting: Bool {
        if case .keepExisting = self { return true }
        return false
    }
}
