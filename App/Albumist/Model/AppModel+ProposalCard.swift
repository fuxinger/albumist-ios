import Foundation
import AlbumistCore
import AlbumistMap

/// What a suggestion's card and its open page show, from the model's state (design wave 1: E1,
/// E2, E6): the card's words (`ProposalCardText`, the same album name and folder the plan and the
/// receipt will name), its cover candidates and its photos by day. The words are in the app's
/// language (`ProposalWords`): "16 photos · New album" in English.
extension AppModel {
    /// The language the app shows (its localization, not the first language of the device) with
    /// the region's number format ("1.354" in Germany, "1,354" in the US).
    var proposalWords: ProposalWords {
        ProposalWords(localization: Bundle.main.preferredLocalizations.first, region: Locale.current.region?.identifier)
    }

    /// The card of `proposal` as it stands: the user's decision and name for it, the photos taken
    /// out of it or kept out of an album (`userOverrides`), the folder for new albums. `typedTitle`: a name typed in the open suggestion
    /// that is not stored yet (blank is no name).
    func proposalCard(for proposal: AlbumProposal, typedTitle: String? = nil) -> ProposalCardText {
        ProposalCardText(proposal: proposal, decision: shownDecision(for: proposal, typedTitle: typedTitle),
                         userTitle: typedTitle ?? userTitles[proposal.id], match: match(for: proposal),
                         inventory: inventory, removed: removedFromProposals[proposal.id] ?? [], overrides: userOverrides,
                         hidesPreview: previewHidden(for: proposal),
                         rootFolderTitle: settings.rootFolderTitle, knownFolders: knownFolders, words: proposalWords)
    }

    /// The name of `proposal` as its card has it, for what says it without a card: Siri, the iPhone's search, a note (`TripName`).
    func name(of proposal: AlbumProposal) -> String {
        TripName.of(proposal, decision: decisions[proposal.id], userTitle: userTitles[proposal.id], match: match(for: proposal), inventory: inventory)
    }

    /// The names of the trips, those set aside too, for the map, the globe and the films: the same (`TripName`).
    var tripNames: [AlbumistID: String] {
        MapInput.tripTitles(shown: proposals, dismissed: snapshot?.dismissed ?? [], userTitles: userTitles, decisions: decisions,
                            matches: snapshot?.matches ?? [:], inventory: inventory)
    }

    /// Albumist made or extended the album of `proposal`, and it holds every photo: nothing is left
    /// to do (BEFUNDE Z236, `ProposalOutcome.isMade`). Its page says "schon erledigt" and asks
    /// nothing (`ProposalDetailView.isCurrent`), as for a suggestion that went meanwhile.
    func isMade(_ proposal: AlbumProposal) -> Bool {
        // Only a suggestion with an album of Albumist's can be: for every other one (most of them, and the page asks
        // at each of its buttons) the card is not worked out a second time.
        let records = managedAlbums.filter { $0.sourceID == proposal.id || $0.otherSourceIDs.contains(proposal.id) }
        guard !records.isEmpty else { return false }
        return proposalCard(for: proposal).outcome.isMade(for: proposal.id, records: records)
    }

    /// The user's decision as the card shows it. A name typed in the open suggestion is the new
    /// album's name, also over one chosen before under "Anpassen" ("Fertig" stores it
    /// with the decision, where it would win over the field: second review of design wave 1);
    /// with the field blank there is no name yet.
    private func shownDecision(for proposal: AlbumProposal, typedTitle: String?) -> ProposalDecision? {
        let decision = decisions[proposal.id]
        guard let typedTitle, case .createNew(_, let folderPath)? = decision else { return decision }
        return UserTitle.stored(typedTitle) == nil ? nil : .createNew(title: nil, folderPath: folderPath)
    }

    /// The photos a cover of `proposal` tries, best first, by the one rule of every screen
    /// (`SuggestionCovers`, `BeautifulCovers`): a trip's most beautiful photo, favourites first; never a
    /// screenshot, a document or a sensitive photo, and none it no longer holds. Kept per
    /// suggestion until its photos, its cover or the photos' facts change
    /// (`CoverCandidatesCache`): the start page and the list ask for every card in each pass of
    /// their body, and working them out goes once over all photos of the suggestion (review A of
    /// design wave 1). The work is a marked section of the main thread (`MainThreadWatch`).
    func proposalCoverIDs(for proposal: AlbumProposal) -> [AssetID] {
        let removed = removedFromProposals[proposal.id] ?? []
        let dates = creationDates
        let ranks = previewRanks
        let facts = factsByID
        let source = CoverCandidatesCache.Source(photos: proposal.assetIDs, removed: removed,
                                                 cover: proposal.coverAssetID, favorites: facts.favorites, looksMark: facts.looksMark)
        return CoverCandidatesCache.shared.candidates(of: proposal.id, from: source, dates: dates, ranks: ranks) {
            MainThreadWatch.shared.section("cover candidates") {
                SuggestionCovers(dates: dates, ranks: ranks, facts: facts).candidates(of: proposal, removed: removed)
            }
        }
    }

    /// The one photo of a suggestion where there is room for one (a row of a list): the one its big cover shows
    /// (`CoverChoices`).
    func proposalRowCover(for proposal: AlbumProposal) -> AssetID? {
        CoverLoader.choices.shown(of: proposalCoverIDs(for: proposal)) ?? coverID(for: proposal)
    }

    /// The photo each trip shows, by the same rule, for the map's pins and rows: worked out off the main thread.
    func proposalCovers() async -> [AlbumistID: AssetID] {
        guard !facts.isEmpty else { return [:] }
        await makeDatesAndRanksOffMain()
        let covers = SuggestionCovers(dates: creationDates, ranks: previewRanks, facts: factsByID)
        let trips = proposals.filter { $0.kind == .trip }, removed = removedFromProposals
        let candidates = await Task.detached(priority: .userInitiated) { covers.candidates(of: trips, removed: removed) }.value
        return candidates.compactMapValues(CoverLoader.choices.shown(of:))
    }

    /// The photos of `proposal` by day, as Photos shows its days: each photo on the day of the
    /// clock where it was taken, oldest day first, photos without a date last (`PhotoDays`).
    func proposalPhotoDays(for proposal: AlbumProposal) -> [PhotoDay] {
        PhotoDays.group(members(of: proposal), facts: factsByID, fallback: .current, words: proposalWords)
    }
}
