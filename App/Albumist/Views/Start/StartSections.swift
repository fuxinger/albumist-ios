import SwiftUI
import AlbumistCore
import AlbumistEngine
import AlbumistMap

/// The start page "Reisen", as `StartPage` decides it (Entwurf A „Plakat“, Fuchs 21.12.2026, E30-100, tidied up with A159, points 1
/// and 2; the big trip as the page's stage since A204, E30-142): the big trip with the page's one main action from edge to edge under the
/// clock (`TravelStageView`), and over its foot the rest as a sheet (`TravelStageSheet`): what needs the user first (`top`), the free
/// films' line, the shelf "Deine Reisen" with the other trips, "Deine Welt" with the tile of the map, then "Alben in Fotos": "Deine ersten
/// Alben", or one calm card that says why when nothing is open, the one line "Weitere Alben", and at the end the page's own card (`note`)
/// while it has something to say. Without a big trip (the first analysis with its photo mosaic and "Schon gefunden", an empty library) there
/// is no stage, and the page is as every other.
///
/// Its own view with plain values from the page above, so the analysis' many changes do not redraw the cards: it reads
/// the suggestions, the decisions, the purchases and what the page knows of the trips (`StartTravel`). What it keeps
/// for one visit (`StartVisit`) begins afresh each time the page appears. The shelves run from edge to edge;
/// everything else keeps the page's margin. What a card's long press opens ("Anpassen", the trip workshop, "Keine
/// Reise?") is the page's scroll view's (`suggestionMenuFlows(_:)` in `OverviewView`), not this tall stack's (review C
/// of design wave 2, M1).
struct StartSections<Note: View, Top: View, Foot: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    /// Whether "Anlegen" makes the album at once on this stack: only on a tab's, where its banner
    /// shows (`NavigationRoot`).
    @Environment(\.quickCreateAtOnce) private var quickCreateAtOnce
    /// The card for an empty library is shown above: it explains the empty page itself.
    var libraryHint: Bool
    /// The first analysis went through once (`AppModel.analysedOnce`).
    var analysedOnce: Bool
    /// The photo mosaic of the first analysis is shown (`AppModel.showsScanShow`).
    var showsMosaic: Bool
    /// The suggestions are being made anew (`AppModel.suggestionsRebuilding`).
    var rebuilding: Bool
    /// An analysis runs that may bring suggestions (`AppModel.analysisMayBringSuggestions`).
    var analysing: Bool
    /// The trips' films and favourites (loaded by the page above).
    var travel: StartTravel
    /// What the page knows of its stage, and the way from it into the film.
    let stage: TravelStageState
    let flight: TravelStageFlight
    /// Plays a trip's film (`OverviewView` presents it); on the main actor, so the free films' gate (`FilmStarter`) may.
    var playFilm: @MainActor (FilmRequest) -> Void
    /// The page's card at the end has something to say (`OverviewView`): the title "Alben in Fotos" never stands alone.
    var showsNote: Bool
    /// The page's card at the end of "Alben in Fotos": a longer check for new photos, the trial year.
    var note: Note
    /// What needs the user first (`StartTopCards`): above everything, on the sheet where the page has a stage.
    var top: Top
    /// The page's last lines, under everything.
    var foot: Foot

    @State private var visit = StartVisit()
    /// The suggestion whose preview ("Ergänzen …") is being made.
    @State private var previewing: AlbumistID?
    /// The app went to the background since: its return begins a new visit.
    @State private var wasInBackground = false
    /// The note under the shelf where the map and the films are, with "Orte online genauer bestimmen" off, was hidden.
    @AppStorage(FilmOfferStore.offlineNoteHiddenKey) private var offlineNoteHidden = false

    /// At the accessibility text sizes the shelf is one column of whole cards (draft E7): three of them, "Alle anzeigen"
    /// shows the rest.
    private static var shelfLimitAtLargestText: Int { 3 }
    /// Each trip on the shelf takes this share of the width, the next one peeks in (draft 1: 268 of 370 pt).
    private static var tripShare: CGFloat { 0.72 }
    /// The trips' photos: 4:3 (draft 1: 268 × 200 pt).
    private static var tripAspect: CGFloat { 4.0 / 3.0 }
    /// The first line on the sheet stands so far under its edge.
    private static var sheetTop: CGFloat { 26 }
    init(libraryHint: Bool, analysedOnce: Bool, showsMosaic: Bool, rebuilding: Bool, analysing: Bool, travel: StartTravel,
         stage: TravelStageState, flight: TravelStageFlight, playFilm: @escaping @MainActor (FilmRequest) -> Void,
         showsNote: Bool, @ViewBuilder note: () -> Note, @ViewBuilder top: () -> Top, @ViewBuilder foot: () -> Foot) {
        self.libraryHint = libraryHint
        self.analysedOnce = analysedOnce
        self.showsMosaic = showsMosaic
        self.rebuilding = rebuilding
        self.analysing = analysing
        self.travel = travel
        self.stage = stage
        self.flight = flight
        self.playFilm = playFilm
        self.showsNote = showsNote
        self.note = note()
        self.top = top()
        self.foot = foot()
    }

    var body: some View {
        // How often the page is drawn, for the main thread's stall lines in UI runs.
        let _: Void = MainThreadWatch.shared.count("start page body")
        let page = makePage(for: visit)
        let byID = Dictionary(model.proposals.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // The trips, then "Alben in Fotos"; without a trip "Deine Welt" stands under them (`StartPage.make`).
        let split = page.sections.firstIndex(of: .suggestions)
        let hero = page.hero.flatMap { hero in byID[hero.trip].map { (hero: hero, trip: $0) } }
        let trips = (split.map { Array(page.sections[..<$0]) } ?? page.sections).filter { !$0.isHero }
        let rest = split.map { Array(page.sections[($0 + 1)...]) } ?? []
        let albums = rest.filter { $0 != .world }
        VStack(alignment: .leading, spacing: 0) {
            if let hero { stageView(hero.hero, trip: hero.trip) }
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                top
                if let hero { underStage(hero.hero, alone: page.shelf == nil) }
                ForEach(trips) { section in
                    self.section(section, page: page, proposals: byID)
                }
                if split != nil, showsNote || !albums.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                        StartSectionHeader(title: Text("Alben in Fotos"))
                            .accessibilityIdentifier("startPage.suggestions")
                        ForEach(albums) { section in
                            self.section(section, page: page, proposals: byID)
                        }
                        if showsNote { note }
                    }
                    .padding(.horizontal, Theme.Spacing.l)
                }
                if rest.contains(.world) {
                    self.section(.world, page: page, proposals: byID)
                }
                foot
            }
            .padding(.top, hero == nil ? Theme.Spacing.s : Self.sheetTop)
            .padding(.bottom, Theme.Spacing.xl)
            .modifier(TravelStageSheet(stage: stage, flight: flight, isOn: hero != nil && !typeSize.isAccessibilitySize))
        }
        .onChange(of: hero == nil, initial: true) { _, isEmpty in
            stage.shows(!isEmpty)
            if isEmpty { flight.stands(nil, trip: nil, screen: stage.screen) }
        }
        .onAppear {
            // A new visit, but not under a swipe back that has not ended: the page appears when
            // the swipe begins, while the screen above is still on the path and a preview's
            // picks are still chosen; the visit would have no "Deine ersten Alben" until the swipe
            // ends (review A of design wave 1).
            if navigator?.path.isEmpty != false { beginVisit() }
        }
        // Back on top: the swipe back ended (the preview's picks are given back by then), Back,
        // or the tab tapped again.
        .onChange(of: navigator?.path.isEmpty ?? true) { _, onTop in
            if onTop { beginVisit() }
        }
        // The app opened again from the background is a new visit too.
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                wasInBackground = true
            case .active where wasInBackground:
                wasInBackground = false
                if navigator?.path.isEmpty != false { beginVisit() }
            default:
                break
            }
        }
        .onChange(of: page) { _, shown in visit.saw(shown) }
        // "Rückgängig" on the banner, or the history, took back a plan a card made here: the
        // card says "Anlegen" again.
        .onChange(of: model.undonePlans) { _, plans in visit.undone(plans) }
        // "Nicht an diese Reise erinnern", on the big photo itself or elsewhere: another trip takes its place at once.
        .onChange(of: model.settings.reminders) {
            if let hero, model.isLeftOut(hero.trip.id) { visit.remindsNoMore(of: hero.trip.id) }
        }
        // The banner "„Name“ angelegt" for a card tapped here says "Angelegt" on it, also when
        // the album was made only after the purchase sheet (`continueQuickCreate`).
        .onChange(of: model.quickCreateBanner?.id) { _, _ in
            if let banner = model.quickCreateBanner { visit.announced(banner.proposalID, by: banner.plan.id) }
        }
        .filmGate(travel.films, play: playFilm)
        .modifier(FilmOfferSeen(page: page))
    }

    /// A new visit (`StartVisit`), which remembers at once what it shows (whatever runs first,
    /// this or a change of the page).
    private func beginVisit() {
        var fresh = StartVisit()
        fresh.saw(makePage(for: fresh))
        visit = fresh
    }

    /// How many albums "Deine ersten Alben" may hold now (`StartPage.starterSetLimit`): the free ones only once read as not bought.
    private var starterSetLimit: Int {
        StartPage.starterSetLimit(unlocked: purchases.purchaseState != .locked,
                                  freeAlbumsLeft: purchases.remainingFreeAlbums)
    }

    private func makePage(for visit: StartVisit) -> StartPage {
        let limit = starterSetLimit
        return model.startPage(StartPageState(visit: visit, libraryHint: libraryHint, starterSet: model.starterSet(limit: limit),
                                              starterSetLimit: limit, analysedOnce: analysedOnce, showsMosaic: showsMosaic,
                                              rebuilding: rebuilding, analysing: analysing, tripFacts: travel.facts,
                                              offering: FilmOfferStore.shared.mayShow && purchases.mayOfferFilm))
    }

    /// "Deine ersten Alben": the preview of the set, each album picked for the preview only.
    /// Leaving it without creating gives every pick back (`AppModel.endPreview`), whichever way
    /// it goes: Back, the tab tapped again, this page going along. A second tap pushes nothing.
    private func openStarterPreview(_ set: [AlbumProposal]) {
        guard !set.isEmpty, let navigator else { return }
        let selection = model.selectForPreview(set.map { ($0, model.recommendedDecision(for: $0)) })
        guard navigator.push(.starterPlan(selection)) else {
            model.endPreview(selection)
            return
        }
        navigator.onLeave(.starterPlan(selection)) { [model] in model.endPreview(selection) }
    }

    @ViewBuilder
    private func section(_ section: StartPage.Section, page: StartPage, proposals: [AlbumistID: AlbumProposal]) -> some View {
        switch section {
        case .mosaic:
            ScanShow()
                .padding(.horizontal, Theme.Spacing.l)
        case .world:
            StartWorldTile()
                .padding(.horizontal, Theme.Spacing.l)
                .id(StartWorldTile.place)
        case .hero:
            // The page's stage, over all the others (`body`).
            EmptyView()
        case .shelf(let shelf):
            self.shelf(shelf, page: page, proposals: proposals)
        case .suggestions:
            // The title of the second part (`body`).
            EmptyView()
        case .starterSet(let ids):
            // What is left of the set shown in this visit (`StartPage`).
            let set = ids.compactMap { proposals[$0] }
            StarterSetCard(set: set) { openStarterPreview(set) }
        case .moreAlbums(let more):
            StartMoreAlbumsRow(more: more) { Navigator.push(.moreAlbums(withTrips: more.withTrips), on: navigator) }
        case .caughtUp:
            StartQuietCard(title: Text("Alles erledigt"), symbol: "checkmark.circle",
                           text: Text("Neue Vorschläge kommen von selbst, sobald du neue Fotos machst."))
                .accessibilityIdentifier("startPage.caughtUp")
        case .rebuilding:
            StartQuietCard(title: Text("Wird neu berechnet"), symbol: "arrow.triangle.2.circlepath",
                           text: Text("Vorschläge erscheinen hier, sobald Albumist sie findet."))
                .accessibilityIdentifier("startPage.rebuilding")
        case .noSuggestionsYet(let running):
            StartQuietCard(title: Text("Noch keine Vorschläge"), symbol: "sparkles",
                           text: running ? Text("Vorschläge erscheinen hier, sobald Albumist sie findet.")
                               : Text("Neue Vorschläge kommen von selbst, sobald du neue Fotos machst."))
                .accessibilityIdentifier("startPage.noSuggestionsYet")
        }
    }

    // MARK: Actions

    private func perform(_ action: ProposalCardAction, on proposal: AlbumProposal) {
        // The suggestion as the analysis has it now: the card's menu stays open while it may
        // change, or go, which is said then (review C of design wave 2, H1).
        guard let proposal = model.currentSuggestion(proposal) else { return }
        switch action {
        case .create:
            // 7B: made at once, then the banner "„Name“ angelegt · Rückgängig" (`createNow`).
            // The trip keeps its place from the tap on; while the album is made its card shows
            // the work, and it stays until the plan is taken back (`StartVisit.made`). What
            // cannot be made at once opens its page, the purchase sheet or a message
            // (`createNow`), and the long press offers "Anlegen" again.
            guard model.quickCreating == nil, previewing == nil else { return }
            // Where no banner shows (a sheet's own stack), the suggestion opens instead.
            guard quickCreateAtOnce else {
                open(proposal)
                return
            }
            visit.create(proposal.id)
            Task {
                guard await model.createNow(proposal) == .created else { return }
                let banner = model.quickCreateBanner
                visit.made(proposal.id, by: banner?.proposalID == proposal.id ? banner?.plan.id : nil)
            }
        case .add:
            // The user's own album changes: through the preview first (Punkt 5).
            guard model.quickCreating == nil, previewing == nil else { return }
            previewing = proposal.id
            Task {
                await StartPreview.show(proposal, model: model, navigator: navigator)
                previewing = nil
            }
        case .name, .look:
            open(proposal)
        }
    }
}

// MARK: - The trips

extension StartSections {
    /// The big trip as the page's stage: its words as its card on the shelf would have them, its favourites first on the photo.
    private func stageView(_ hero: TravelHero, trip proposal: AlbumProposal) -> some View {
        let text = model.proposalCard(for: proposal)
        return TravelStageView(hero: hero, title: text.title, words: model.tripWords(for: proposal, card: text),
                               covers: text.hidesPreview ? [] : model.proposalCoverIDs(for: proposal), hidesPreview: text.hidesPreview,
                               plays: travel.plays(hero.trip), badge: badge(hero), stage: stage, flight: flight,
                               onOpen: { open(proposal) }, onPlay: { flight.play(hero.trip, model: model, purchases: purchases) })
    }

    /// The big trip as the free films count it: the lock on "Film abspielen" while its film waits for the full version, and the line under
    /// the stage (`Purchases.filmBadge`, draft 1); the trip itself opens as always.
    private func badge(_ hero: TravelHero) -> FilmBadge { purchases.filmBadge(travel.freeFilm(hero.trip), offer: hero.reason.isOffer) }

    /// The sheet's first lines under what needs the user: how many films are free, and where the map and the films are when they are off.
    /// `alone`: no shelf stands under it, whose note about the map and the films it shows then.
    @ViewBuilder
    private func underStage(_ hero: TravelHero, alone: Bool) -> some View {
        if travel.plays(hero.trip) { StartFreeFilmsLine(badge: badge(hero)) }
        if alone { offlineNote }
    }

    /// "Deine Reisen": every trip but the big one side by side, newest first; "Alle anzeigen" opens all of them. While
    /// the first analysis runs "Schon gefunden": the trips found so far (draft 1).
    private func shelf(_ shelf: StartPage.Shelf, page: StartPage, proposals: [AlbumistID: AlbumProposal]) -> some View {
        let trips = shelf.trips.compactMap { proposals[$0] }
        let shown = typeSize.isAccessibilitySize ? Array(trips.prefix(Self.shelfLimitAtLargestText)) : trips
        let countries = shelf.finding ? [:] : Passport(count: model.travelCount).countriesByFirstTrip
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            StartSectionHeader(title: shelf.finding ? Text("Schon gefunden") : Text("Deine Reisen"), showsAll: shelf.showsAll,
                               identifier: "startPage.all.trips") {
                Navigator.push(.areaProposals(.trips), on: navigator)
            }
            .padding(.horizontal, Theme.Spacing.l)
            CardShelf(share: Self.tripShare) {
                ForEach(shown) { proposal in
                    if shelf.finding {
                        foundTrip(proposal)
                    } else {
                        trip(proposal, made: page.made.contains(proposal.id) || shelf.done.contains(proposal.id), country: countries[proposal.id])
                    }
                }
            }
            .modifier(JourneyLandingPlace(isOn: shelf.finding && !shown.isEmpty, share: Self.tripShare, aspect: Self.tripAspect))
            if !shelf.finding { offlineNote }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("startPage.trips")
    }

    /// With "Orte online genauer bestimmen" off a note under the trips says where the map and the films are, until it is
    /// hidden.
    @ViewBuilder
    private var offlineNote: some View {
        if !model.settings.privacy.allowOnlineGeocoding && !offlineNoteHidden {
            StartOfflineNote { offlineNoteHidden = true }
                .padding(.horizontal, Theme.Spacing.l)
        }
    }

    /// A trip of the shelf (`StartTripCard`). `made`: its album was made here in this visit, or is in Photos already.
    /// `country`: the one it brought into the passport.
    private func trip(_ proposal: AlbumProposal, made: Bool, country: Passport.Country?) -> some View {
        let text = model.proposalCard(for: proposal)
        let creating = model.quickCreating
        return StartTripCard(
            trip: proposal, text: text, words: model.tripWords(for: proposal, card: text),
            covers: text.hidesPreview ? [] : model.proposalCoverIDs(for: proposal), aspectRatio: Self.tripAspect, made: made,
            working: creating == proposal.id || previewing == proposal.id,
            // One album at a time (`createNow`): the other cards wait meanwhile.
            waits: (creating != nil && creating != proposal.id) || (previewing != nil && previewing != proposal.id),
            plays: travel.plays(proposal.id), free: travel.freeFilm(proposal.id), country: country,
            onOpen: { open(proposal) }, onPlay: { play(proposal.id) },
            onCountry: { Navigator.push(.passport(PassportEntry(country: country?.code)), on: navigator) }, onAlbum: { perform(text.action, on: proposal) })
        .quickCreateMomentSource(proposal, aspectRatio: Self.tripAspect) // Design W2 H6: moment source
    }

    /// A trip found while the first analysis runs: its photo and words, nothing to tap yet (draft 1: "noch ohne Film und
    /// Album").
    private func foundTrip(_ proposal: AlbumProposal) -> some View {
        let text = model.proposalCard(for: proposal), words = model.tripWords(for: proposal, card: text)
        return PhotoCard(coverIDs: text.hidesPreview ? [] : model.proposalCoverIDs(for: proposal), title: Text(verbatim: words.name),
                         subtitle: Text(verbatim: words.line), hidesPreview: text.hidesPreview,
                         aspectRatio: Self.tripAspect, style: .compact, placeholderSymbol: OrganizationArea.trips.symbol)
            .singleLines(words.lines, spoken: words.spoken(title: text.title))
            .accessibilityIdentifier("startPage.trip.found")
    }

    /// Plays the trip's film as the map plays it, through the free films' gate (`FilmStarter`); the offer ends with it.
    private func play(_ id: AlbumistID) {
        travel.films.start({ await travel.film(id, in: model) }, purchases: purchases, play: playFilm)
    }

    /// The card itself opens the suggestion, as "Benennen …" and "Ansehen …" do.
    private func open(_ proposal: AlbumProposal) {
        Navigator.push(.proposal(ProposalRef(proposal)), on: navigator)
    }
}

private extension StartPage.Section {
    var isHero: Bool { if case .hero = self { true } else { false } }
}
