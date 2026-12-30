import Foundation
import AlbumistCore
import AlbumistEngine

/// What the start page "Reisen" reads from the model (design wave 1, drafts E1, E6, E7; draft 1 of A95).
/// The decisions are in the core (`StartPage`, `ProposalCardText`, `FinishNotice`,
/// `AnalysisDoneLine`); this only hands them the model's facts. The cards' words and covers are
/// the suggestion list's (`proposalCard(for:)`, `proposalCoverIDs(for:)`).
extension AppModel {
    /// The first analysis went through once (the same fact the ring and the card for an empty
    /// library read).
    var analysedOnce: Bool {
        AnalysisMarker.completedOnce || analysis.lastReport?.isComplete == true
    }

    /// An analysis runs that may bring suggestions: not a quick check for new photos, not the
    /// overnight refinement. Read by the page above (it changes with the analysis). Also while
    /// the card still shows a run whose end refreshes the overview (Z181, review K1): its
    /// suggestions come with that refresh, so the page's end does not say "Alles erledigt" yet.
    var analysisMayBringSuggestions: Bool {
        analysisRunsOrSettles && analysis.kind != .check && !analysis.refining
    }

    /// The suggestions are being made anew: a recount ("Nur 2026" → "Alle Jahre", "Analyse neu
    /// aufbauen", the labels of a new area), the tables being cleared, a change in "Dein Zuhause".
    var suggestionsRebuilding: Bool {
        recount != nil || analysisResetting || homeChangeRunning
    }

    /// The suggestions open on the start page (`StartPage.isOpen`): no decision, or an accepted
    /// one that still changes something in Photos, and not complete in Photos already.
    var startOpenIDs: Set<AlbumistID> {
        var open = Set<AlbumistID>()
        for proposal in proposals
        where StartPage.isOpen(decision: decisions[proposal.id], complete: match(for: proposal)?.status == .alreadyComplete) {
            open.insert(proposal.id)
        }
        return open
    }

    /// The trips whose album is complete in Photos: they stay on the page (`StartPage.Input.complete`).
    var startCompleteTrips: Set<AlbumistID> {
        var complete = Set<AlbumistID>()
        for proposal in proposals where proposal.kind.area == .trips && match(for: proposal)?.status == .alreadyComplete {
            complete.insert(proposal.id)
        }
        return complete
    }

    /// What the trips' facts are loaded for (`StartTravel.load`).
    var startTravelKey: StartTravel.Key {
        StartTravel.Key(suggestions: snapshot?.generatedAt, online: settings.privacy.allowOnlineGeocoding, analysedOnce: analysedOnce,
                        home: homes, takenOut: removedFromProposals, countedWithout: countedWithout, answered: countedAnswers)
    }

    /// The home now, set or found (`StartTravel.film`).
    var homes: StartTravel.Homes { StartTravel.Homes(set: homeSettings, found: detectedHome) }

    /// The areas the start page shows: the app's, those the user turned on.
    var startAreas: [OrganizationArea] {
        OrganizationArea.available.filter { settings.enabledAreas.contains($0) }
    }

    /// How many suggestions are open (`StartPage.openCount`): while some are and nothing is sorted yet, the page shows no
    /// ring at "0 %" (U-01).
    var startOpenCount: Int {
        StartPage.openCount(proposals: proposals, open: startOpenIDs, areas: startAreas)
    }

    /// A trip's words on the start page and on its page (`StartTravel.words`), with the days of its photos on their own
    /// clocks for the time before the map is made, and without it (`FactsByID.tripDays`): of those the user did not take out.
    func tripWords(for proposal: AlbumProposal, card: ProposalCardText) -> TripWords {
        travel.words(for: proposal, card: card, days: days(of: proposal), named: userTitles[proposal.id] != nil)
    }

    /// The first and the last day of a trip as the user has it, without the photos they took out of it: for its words, its reminders and Siri
    /// (`FactsByID.days`). Kept for the trips with photos taken out: the start page asks for all of them each time it draws.
    func days(of trip: AlbumProposal) -> ClosedRange<Int>? {
        let facts = factsByID, removed = removedFromProposals[trip.id] ?? []
        guard !removed.isEmpty else { return facts.tripDays[trip.id] }
        let key = ShortenedTrip(photos: trip.assetIDs, removed: removed)
        if let known = shortenedTrips[trip.id], known.key == key { return known.days }
        let days = facts.days(of: trip, leavingOut: removed)
        shortenedTrips[trip.id] = (key, days)
        return days
    }

    /// What the days of a trip with photos taken out were worked out from, besides the photos' facts.
    struct ShortenedTrip: Equatable {
        var photos: Set<AssetID>
        var removed: Set<AssetID>
    }

    /// The sections of the start page for this visit, with what the page knows itself (`page`).
    func startPage(_ page: StartPageState) -> StartPage {
        StartPage.make(.init(
            proposals: proposals, open: startOpenIDs, complete: startCompleteTrips,
            areas: startAreas,
            analysedOnce: page.analysedOnce, showsMosaic: page.showsMosaic, starterSet: page.starterSet.map(\.id),
            starterSetLimit: page.starterSetLimit,
            nothingMadeYet: history.isEmpty && acceptedProposals.isEmpty, libraryHint: page.libraryHint,
            rebuilding: page.rebuilding, analysing: page.analysing, interruptedPlan: interruptedPlan != nil,
            tripFacts: page.tripFacts, offering: page.offering, anniversaries: startAnniversaries(on: .now), visit: page.visit))
    }
}

// MARK: - How the analysis stands (E30-134)

/// What the start page and the first section of the settings say about the sorted count and the analysis
/// (`AnalysisPlace`, `StatusRows`): one set of facts for both, so they never disagree.
extension AppModel {
    /// What the ring's row says about the sorted count, decided in `SortedCountCard` (tested on
    /// Linux, review P3-03): with the same facts about the analysis as the card for an
    /// empty library (`EmptyLibraryCard.state(for:)`), so the two never both stay away and
    /// "0 von 0 sortiert" never shows; and with the analysis card, so "Wird gezählt"
    /// turns only while that card shows the analysis working.
    var sortedCount: SortedCountCard { SortedCountCard.make(countInput) }

    /// The facts of the sorted count, also read by the analysis line below it (`doneLine`): whether the analysis went
    /// through is one fact for both (D-19).
    var countInput: SortedCountCard.Input {
        SortedCountCard.Input(
            progress: progress, leftOut: leftOut, recount: recount, settings: settings,
            hasSuggestions: !proposals.isEmpty, analysisRunning: analysisRunsOrSettles,
            analysisPaused: analysisEnded || analysis.needsResume, analysedOnce: analysedOnce,
            analysisCard: analysisCard, openSuggestions: startOpenCount,
            recounted: recountNote != nil)
    }

    /// The last run was ended by the device, iOS or the photo access: the start page shows the reason and "Fortsetzen". Not a night's
    /// after everything was analysed (Z657).
    var analysisEnded: Bool { analysis.lastReport?.pausedBecause != nil && !analysis.onlyNightWorkLeft }

    /// Where the analysis shows now.
    var analysisPlace: AnalysisPlace {
        AnalysisPlace.make(card: analysisCard, refining: analysis.refining, ended: analysisEnded)
    }

    /// The first section of the settings.
    var statusRows: StatusRows? {
        StatusRows.make(count: sortedCount, card: analysisCard, ended: analysisEnded, done: doneLine)
    }

    /// Nothing runs: what the analysis has to say (`AnalysisDoneLine`), nil when it has nothing: no photo, or the
    /// analysis not through with every photo looked at (the count above says that it comes, D-19).
    var doneLine: AnalysisDoneLine? {
        let counts = analysisCounts
        let report = analysis.lastReport
        // Each of these has its count in the sheet. Photos given up are said by themselves (Z490).
        let later = counts.unreadable - counts.givenUp.count + counts.labelsMissing + (report?.placesPendingOnline ?? 0)
            + (report?.textWaitingForOriginal ?? 0)
        return AnalysisDoneLine.make(photos: counts.photos, analyzed: counts.analyzed, givenUp: counts.givenUp.count,
                                     later: later, wentThrough: countInput.wentThrough)
    }
}

/// What the start page knows itself when it asks for its sections (`AppModel.startPage`).
/// `analysedOnce`, `showsMosaic`, `rebuilding` and `analysing` come from the page above
/// (`analysedOnce`, `showsScanShow`, `suggestionsRebuilding`, `analysisMayBringSuggestions`):
/// read there, so the analysis' frequent changes redraw its card and not every
/// suggestion's card.
struct StartPageState {
    var visit: StartVisit
    /// The card for an empty library is shown.
    var libraryHint: Bool
    /// "Deine ersten Alben" now (`AppModel.starterSet(limit:)`).
    var starterSet: [AlbumProposal]
    /// How many albums "Deine ersten Alben" may hold now (`StartPage.starterSetLimit`).
    var starterSetLimit: Int
    var analysedOnce: Bool
    var showsMosaic: Bool
    var rebuilding: Bool
    var analysing: Bool
    /// Per trip its favourites and whether it plays as a film (`StartTravel.facts`); nil until worked out.
    var tripFacts: [AlbumistID: StartPage.TripFacts]?
    /// The film offer may show: not over (`FilmOfferStore.mayShow`) and allowed on this iPhone (`Purchases.mayOfferFilm`).
    var offering: Bool
}
