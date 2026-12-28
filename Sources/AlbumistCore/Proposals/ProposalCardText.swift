import Foundation

/// What a suggestion's card says (design wave 1: E1, E6 "Karten-Arten", E7): the album's name,
/// one line of status as a sentence with the album's name (Punkt 3), and its one action.
///
/// - The title is exactly the name of the album that creating it makes in Photos
///   (`ProposalOutcome`); a trip in an album of the user's has the album's name, as everywhere
///   (`TripName`), any other suggestion for the user's own album keeps its own title. The status names the album.
/// - "16 Fotos · Neues Album"; "Kommt in dein Album „Toskana“ · +12 Fotos"; "Schon in deinem
///   Album „Island“"; "Name fehlt · 38 Fotos"; "9 Fotos · Persönlicher Inhalt"; "Benennt dein
///   Album „Sommer“ um"; "Verschiebt dein Album „Garten“".
/// - "Sicher", "Wahrscheinlich", "Möglich" are said only when the user should look before
///   anything is created: "16 Fotos · Möglich · Bitte kurz ansehen" (`needsLook`). A choice the
///   user made in the suggestion ("Anpassen") needs no second look.
public struct ProposalCardText: Equatable, Sendable {
    /// The status line, for views that style a part of it (the badge "Name fehlt", the lock of
    /// personal content).
    public enum Status: Equatable, Sendable {
        case newAlbum
        case addsTo(album: String, newPhotos: Int)
        case alreadyIn(album: String)
        case nameMissing
        /// Personal or sensitive content (`AlbumProposal.isSensitive`, or every photo is a
        /// sensitive document): looked at before it becomes an album.
        case personal
        /// Albumist is unsure: the confidence when that is the reason, nil when an album of the
        /// user only possibly fits or several fit.
        case pleaseLook(Reliability?)
        /// The user's album `album` gets a new name (the card's title); nothing is added to it.
        case renames(album: String)
        /// The user's album `album` moves into another folder; nothing is added to it.
        case moves(album: String)
    }

    public let title: String
    /// The status line, its parts joined with " · ".
    public let subtitle: String?
    public private(set) var action: ProposalCardAction
    /// The user should look at the suggestion before anything is created ("Bitte kurz ansehen").
    public let needsLook: Bool

    public let status: Status
    public let outcome: ProposalOutcome
    /// The folders a new album makes besides, from the top down (`ProposalOutcome.newFolders`): "Anlegen" makes them at once too, so the
    /// status names them (A229; „Keine stillen Änderungen an der Mediathek“). Empty where the way is there already, as for most.
    public let newFolders: [String]
    /// The photos of the suggestion without those the user took out of it.
    public let photoCount: Int
    /// Personal or sensitive content (`AlbumProposal.isSensitive`, or every photo is a sensitive
    /// document): never created without a look. Its status says so ("Persönlicher Inhalt") once
    /// it has a name.
    public let isPersonal: Bool
    /// Every photo is a sensitive document: the card shows "Vorschau ausgeblendet" instead of a cover.
    public let hidesPreview: Bool
    /// `subtitle` shorter and shorter, for a card with one line left for it: only where its cut end would be a folder nobody has read
    /// before it is made (`newFolders`), else empty.
    public let shorterSubtitles: [String]
    /// The parts of `subtitle`, in order: "Name fehlt" is the first part of `.nameMissing`.
    public let subtitleParts: [String]
    /// What VoiceOver says after the name: the status line's parts in words, never a symbol
    /// drawn with them (the lock of "Persönlicher Inhalt"), and "Vorschau ausgeblendet", which
    /// only the cover shows. A card reads "name, status" (`PhotoCard`), so the status line
    /// speaks this (review B of design wave 1, 5).
    public let spokenStatus: String
    /// The card as VoiceOver reads it, one element: name, status, count.
    public let accessibilityLabel: String

    /// - Parameters:
    ///   - decision: the user's decision (`AppModel.decisions`); one that creates or changes
    ///     something is what the card shows, any other (none, "Nicht jetzt") shows what Albumist
    ///     recommends (`ProposalDecision.recommended`).
    ///   - userTitle: the name the user gave it (`AppModel.userTitles`), or the one typed in the
    ///     open suggestion.
    ///   - removed: photos the user took out of it.
    ///   - overrides: what the user decided about single photos (`OverrideSet`): a photo taken
    ///     out of an album by hand, ignored or left out of the analysis is not counted as one the
    ///     user's album gets, as the plan leaves it out (second check of A101, N-1); with the
    ///     album out of reach, only one taken out of it by hand (Fable K-1). A new album still
    ///     counts every photo of the suggestion (`photoCount`).
    ///   - hidesPreview: every photo is a sensitive document (`AppModel.previewHidden(for:)`).
    ///   - rootFolderTitle: the folder Albumist puts its albums in (`OrganizationSettings`).
    public init(proposal: AlbumProposal, decision: ProposalDecision?, userTitle: String?, match: MatchResult?,
                inventory: CollectionInventory, removed: Set<AssetID> = [], overrides: OverrideSet = OverrideSet(),
                hidesPreview: Bool = false, rootFolderTitle: String = "", knownFolders: KnownFolders = KnownFolders(),
                words: ProposalWords = .german) {
        let chosen = decision?.isAccepted == true
        let effective = ProposalDecision.shown(decision, for: proposal, match: match, userTitle: userTitle)
        let outcome = ProposalOutcome(proposal: proposal, decision: effective, userTitle: userTitle, match: match,
                                      inventory: inventory, removed: removed, overrides: overrides,
                                      rootFolderTitle: rootFolderTitle, knownFolders: knownFolders)
        let count = proposal.assetIDs.subtracting(removed).count
        let personal = proposal.isSensitive || hidesPreview

        let (status, action) = Self.statusAndAction(of: outcome)
            ?? Self.newAlbum(proposal, chosen: chosen, personal: personal, match: match, count: count)
        let folders = ProposalOutcome.newFolders(of: proposal, decision: effective, inventory: inventory, rootFolderTitle: rootFolderTitle,
                                                 knownFolders: knownFolders)
        self.title = TripName.of(proposal, outcome: outcome, userTitle: userTitle, match: match, inventory: inventory)
        let parts = Self.parts(of: status, title: title, count: count, folders: folders, words: words)
        self.subtitle = parts.joined(separator: " · ")
        self.subtitleParts = parts
        self.action = action
        self.needsLook = { if case .pleaseLook = status { true } else { false } }()
        self.status = status
        self.outcome = outcome
        self.newFolders = folders
        self.shorterSubtitles = status == .newAlbum && !folders.isEmpty ? words.newAlbumShorter(inNew: folders) : []
        self.photoCount = count
        self.isPersonal = personal
        self.hidesPreview = hidesPreview
        let said = status == .newAlbum && !folders.isEmpty ? [words.spokenNewAlbum(inNew: folders), words.photos(count)] : parts
        let spoken = said + (hidesPreview ? [words.previewHidden] : [])
        self.spokenStatus = spoken.joined(separator: ", ")
        self.accessibilityLabel = ([self.title] + spoken).joined(separator: ", ")
    }

    /// The status and the action of a card whose outcome alone decides them: every one but a
    /// new album.
    private static func statusAndAction(of outcome: ProposalOutcome) -> (Status, ProposalCardAction)? {
        switch outcome {
        case .needsName: (.nameMissing, .name)
        case .addsTo(_, let album, let newPhotos): (.addsTo(album: album, newPhotos: newPhotos), .add(albumName: album, newPhotos: newPhotos))
        case .alreadyIn(_, let album): (.alreadyIn(album: album), .look)
        case .renames(_, let album, _): (.renames(album: album), .look)
        case .moves(_, let album, _): (.moves(album: album), .look)
        case .chooseAlbum: (.pleaseLook(nil), .look)
        case .newAlbum: nil
        }
    }

    /// The status and the action of a new album: looked at first when it is personal, when
    /// Albumist is unsure and the user did not choose it, or when a similar album of the user
    /// exists.
    private static func newAlbum(_ proposal: AlbumProposal, chosen: Bool, personal: Bool, match: MatchResult?,
                                 count: Int) -> (Status, ProposalCardAction) {
        if personal { return (.personal, .look) }
        if !chosen && proposal.reliability < .likely { return (.pleaseLook(proposal.reliability), .look) }
        // A similar album of the user exists: the user sees it first (review 16.11.).
        if !chosen && match?.status == .possibleMatch { return (.pleaseLook(nil), .look) }
        // An album without photos is no album: nothing to create at once.
        return (.newAlbum, count > 0 ? .create : .look)
    }

    /// The parts of the status line, in order.
    private static func parts(of status: Status, title: String, count: Int, folders: [String], words: ProposalWords) -> [String] {
        switch status {
        // The folder first: under a name of two lines the status has one, and its end is cut.
        case .newAlbum: folders.isEmpty ? [words.photos(count), words.newAlbum] : [words.newAlbum(inNew: folders), words.photos(count)]
        case .addsTo(let album, let newPhotos): [words.addsTo(album: album), words.addedPhotos(newPhotos)]
        // Under the album's own name nothing is left to name: twice, the line is cut in the middle of it.
        case .alreadyIn(let album): [words.alreadyIn(album: album == title ? "" : album)]
        case .nameMissing: [words.nameMissing, words.photos(count)]
        case .personal: [words.photos(count), words.personal]
        case .renames(let album): [words.renames(album: album)]
        case .moves(let album): [words.moves(album: album)]
        case .pleaseLook(let reliability):
            [words.photos(count)] + (reliability.map { [words.reliability($0)] } ?? []) + [words.pleaseLook]
        }
    }
}

/// The one action a suggestion's card offers (decision "Punkt 2" of 16.11.2026): "Anlegen"
/// creates the album at once (7B), the others open a page first, which their "…" says.
extension ProposalCardText {
    /// The card on a stack where "Anlegen" would not make the album at once (a sheet's own stack: no note with
    /// "Rückgängig" shows there): its button opens the suggestion first, so it says so, "Ansehen …" (A159 point 20, Fuchs
    /// 17.12.2026, E30-90: „„Anlegen“ nur dort, wo sofort angelegt wird … Wo erst eine Vorschau kommt, heißt der Knopf
    /// „Ansehen““). Every other action already opens a page first and keeps its word.
    public func onStack(createsAtOnce: Bool) -> ProposalCardText {
        guard action == .create, !createsAtOnce else { return self }
        var shown = self
        shown.action = .look
        return shown
    }
}

public enum ProposalCardAction: Equatable, Sendable {
    /// "Anlegen": a new album, created at once.
    case create
    /// "Ergänzen …": the photos go into the user's own album, through the preview (Punkt 5).
    case add(albumName: String, newPhotos: Int)
    /// "Benennen …": a place or group only the user can name.
    case name
    /// "Ansehen …": personal content, an album that is complete or that the suggestion renames or
    /// moves, or Albumist is unsure.
    case look
}

/// What creating a suggestion would do in Photos, worked out exactly as the plan does it
/// (`OrganizationPlanner`, `AppModel.buildPlan`), so the card and the open suggestion name the
/// album that the plan and the receipt will name.
public enum ProposalOutcome: Equatable, Sendable {
    /// A new album with exactly this name, in this folder path (below the root folder, which is
    /// part of it when it is set).
    case newAlbum(title: String, folderPath: [String])
    /// A place or group only the user can name, without a name yet: nothing is created before
    /// it has one. It then becomes a new album in `folderPath`.
    case needsName(folderPath: [String])
    /// The photos go into the user's album `title` (its name in Photos); `newPhotos` are not in
    /// it yet.
    case addsTo(album: CollectionID, title: String, newPhotos: Int)
    /// The user's album already holds every photo: nothing changes.
    case alreadyIn(album: CollectionID, title: String)
    /// The user's album, called `from` in Photos, gets the name `to`; no photos are added (it
    /// holds every one, or the decision adds none).
    case renames(album: CollectionID, from: String, to: String)
    /// The user's album `title` moves into the folder `folderPath` (below the root folder, which
    /// is part of it when it is set); no photos are added.
    case moves(album: CollectionID, title: String, folderPath: [String])
    /// Several albums fit (or none clearly): the user chooses, Albumist does not guess.
    case chooseAlbum

    /// What accepting the suggestion does with `decision`, as `AppModel.buildPlan` hands it to
    /// the planner: a new album without a name of its own takes the user's name for it
    /// (`userTitle`), else the suggestion's title, with its period when an album has that name (`newAlbumTitle`); the
    /// planner tidies it (`AlbumTitle.sanitize`)
    /// and puts it below the root folder. A name typed but not stored yet may be passed as
    /// `userTitle` too: blank is no name (`UserTitle.stored`). The photos an album of the user's
    /// gets are those the planner adds: not one the user took out of the suggestion (`removed`),
    /// nor one `overrides` keep out of the album or the suggestion (`OverrideSet.mayAdd`). With
    /// the album out of reach, a count that never names fewer (`UserAlbums.missing`).
    public init(proposal: AlbumProposal, decision: ProposalDecision, userTitle: String?, match: MatchResult?,
                inventory: CollectionInventory, removed: Set<AssetID> = [], overrides: OverrideSet = OverrideSet(),
                rootFolderTitle: String = "", knownFolders: KnownFolders = KnownFolders()) {
        let name = userTitle.flatMap(UserTitle.stored)
        let root = OrganizationPlanner(rootFolderTitle: rootFolderTitle).rootFolderTitle
        func folder(_ path: [String]?) -> [String] { knownFolders.shown(path ?? proposal.folderPath, root: root, in: inventory) }
        let albums = UserAlbums(inventory: inventory, match: match, photos: proposal.assetIDs,
                                members: proposal.assetIDs.subtracting(removed), overrides: overrides, source: proposal.id,
                                root: root, knownFolders: knownFolders)

        switch decision.withoutBlankName {
        case .undecided, .reject:
            self = proposal.requiresUserName && name == nil ? .needsName(folderPath: folder(nil)) : .chooseAlbum
        case .createNew(let title, let path):
            self = .newAlbum(title: (title ?? name).map(AlbumTitle.sanitize) ?? Self.newAlbumTitle(proposal, match: match, inventory: inventory),
                             folderPath: folder(path))
        case .keepExisting(let id):
            self = albums.existing(id, adds: false)
        case .extendExisting(let id):
            self = albums.existing(id, adds: true)
        case .renameExisting(let id, let newTitle, let extend):
            self = albums.renamed(id, to: newTitle, adds: extend)
        case .moveExisting(let id, let path, let extend):
            self = albums.moved(id, into: path, adds: extend)
        case .merge(let target, _, let title, let path):
            if let target {
                self = albums.existing(target, title: title.map(AlbumTitle.sanitize), adds: true)
            } else {
                self = .newAlbum(title: AlbumTitle.sanitize(title ?? proposal.title), folderPath: folder(path))
            }
        }
    }

    /// The folders the plan makes for `decision` with the new album, from the top down (`OrganizationPlanner`'s `folder(for:)`); empty when
    /// they are all there, or when it makes no album.
    public static func newFolders(of proposal: AlbumProposal, decision: ProposalDecision, inventory: CollectionInventory,
                                  rootFolderTitle: String = "", knownFolders: KnownFolders = KnownFolders()) -> [String] {
        let path: [String]?
        switch decision {
        case .createNew(_, let own): path = own
        case .merge(nil, _, _, let own): path = own
        default: return []
        }
        let root = OrganizationPlanner(rootFolderTitle: rootFolderTitle).rootFolderTitle
        return knownFolders.missing(path ?? proposal.folderPath, root: root, in: inventory)
    }

    /// The name the planner gives a new album nobody named (`AlbumProposal.newAlbumTitle`). Other albums are read
    /// only where the match found one with the suggestion's name, and then few (`hasAlbum`): a list of cards asks this for each.
    public static func newAlbumTitle(_ proposal: AlbumProposal, match: MatchResult?, inventory: CollectionInventory) -> String {
        let own = AlbumTitle.normalized(AlbumTitle.sanitize(proposal.title))
        guard let same = match?.sameNameAlbums, same.contains(where: { inventory[$0].map { AlbumTitle.normalized($0.title) } == own }) else {
            return AlbumTitle.sanitize(proposal.title)
        }
        return proposal.newAlbumTitle { $0 == own || inventory.hasAlbum(named: $0) }
    }

    /// The name of the new album this makes, nil when it makes none.
    public var newAlbumName: String? { if case .newAlbum(let title, _) = self { title } else { nil } }

    /// The user's albums as a decision for the suggestion's photos (`members`) meets them: in
    /// the inventory, or out of reach (limited access, a sync) as the match measured them.
    private struct UserAlbums {
        var inventory: CollectionInventory
        var match: MatchResult?
        /// Every photo of the suggestion, as the match counted them.
        var photos: Set<AssetID>
        /// `photos` without those the user took out of the suggestion.
        var members: Set<AssetID>
        var overrides: OverrideSet
        var source: AlbumistID
        var root: String
        var knownFolders: KnownFolders

        func albumTitle(_ id: CollectionID) -> String {
            if let album = inventory[id] { return album.title }
            return ([match?.best].compactMap { $0 } + (match?.alternatives ?? [])).first { $0.albumID == id }?.albumTitle ?? ""
        }

        /// The photos the album does not hold yet and Albumist may add, as the matcher and the
        /// planner count them (`OverrideSet.mayAdd`): one the user took out of the album by hand
        /// stays out, so the card never says "2 Fotos ergänzen" for a plan that adds none (second
        /// check of A101, N-1).
        ///
        /// Without the album at hand (limited access, a sync), as the match measured it: every
        /// photo of the suggestion the album did not hold, as the match counted all of them,
        /// less those taken out of this album by hand, which are not in it. One ignored or taken
        /// out of the suggestion may be in the album, and leaving it out too would subtract it
        /// twice and could say "Schon in deinem Album" for an album that lacks a photo (Fable K-1,
        /// R2-1): rather one too many until the album is back than a false "fertig". The plan
        /// adds nothing to an album out of reach.
        func missing(in id: CollectionID) -> Int {
            if let album = inventory[id] {
                return overrides.countAddable(members.subtracting(album.assetIDs), toAlbum: id, source: source)
            }
            let candidate = ([match?.best].compactMap { $0 } + (match?.alternatives ?? [])).first { $0.albumID == id }
            let takenOut = photos.intersection(overrides.takenOut(of: id)).count
            return max(0, photos.count - takenOut - (candidate?.metrics.intersection ?? 0))
        }

        func existing(_ id: CollectionID, title: String? = nil, adds: Bool) -> ProposalOutcome {
            let shown = title ?? albumTitle(id)
            let count = adds ? missing(in: id) : 0
            return count > 0 ? .addsTo(album: id, title: shown, newPhotos: count) : .alreadyIn(album: id, title: shown)
        }

        /// Renamed only when the name differs (`OrganizationPlanner`): its own name again is no
        /// change.
        func renamed(_ id: CollectionID, to newTitle: String, adds: Bool) -> ProposalOutcome {
            let clean = AlbumTitle.sanitize(newTitle), current = albumTitle(id)
            let added = adds ? missing(in: id) : 0
            if added > 0 { return .addsTo(album: id, title: clean, newPhotos: added) }
            if clean != current { return .renames(album: id, from: current, to: clean) }
            return .alreadyIn(album: id, title: current)
        }

        func moved(_ id: CollectionID, into path: [String], adds: Bool) -> ProposalOutcome {
            let added = adds ? missing(in: id) : 0
            if added > 0 { return .addsTo(album: id, title: albumTitle(id), newPhotos: added) }
            if isMoved(id, into: path) {
                return .moves(album: id, title: albumTitle(id), folderPath: knownFolders.shown(path, root: root, in: inventory))
            }
            return .alreadyIn(album: id, title: albumTitle(id))
        }

        /// Whether the plan moves album `id` into `path` (below the root folder): the folder the
        /// planner finds for it (`KnownFolders`) is not the album's own, or is not there yet and
        /// is made. An album out of reach moves as the decision says.
        func isMoved(_ id: CollectionID, into path: [String]) -> Bool {
            guard let album = inventory[id] else { return true }
            let there = knownFolders.existing(path, root: root, in: inventory)
            return there.count < path.count + (root.isEmpty ? 0 : 1) || there.last != album.parentID
        }
    }
}

extension ProposalOutcome {
    /// Albumist made or extended this suggestion's album, and the album holds every photo of it:
    /// nothing is left to do (BEFUNDE Z236). A made suggestion stays among the analysis'
    /// suggestions, its pick cleared and its album matched as complete (`AppModel.finalize`), so
    /// its page read it as an album of the user's that holds everything and asked "Nicht jetzt" /
    /// "Album so lassen". `records`: the albums Albumist made or extended, each with the
    /// suggestions it stands for (`ManagedAlbumState`). An album of the user's that held every
    /// photo before is none of them: its page still asks.
    public func isMade(for proposal: AlbumistID, records: [ManagedAlbumState]) -> Bool {
        guard case .alreadyIn(let album, _) = self else { return false }
        return records.contains { $0.albumID == album && $0.allSourceIDs.contains(proposal) }
    }
}
