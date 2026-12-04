import SwiftUI
import AlbumistCore
import AlbumistEngine

/// The start page "Reisen" under what needs the user first, as `StartPage` decides it (draft 1 of A95 with the film
/// offer A92, Fuchs 4.12.2026): the photo mosaic of the first analysis, "Deine Welt" with the tile of the map, the big
/// trip, the shelf "Deine Reisen" ("Schon gefunden" while the first analysis runs), then "Vorschläge" with the ring card
/// (`ring`, from the page above), "Dein Startpaket", "Länder und Orte" as cards, every other area as one line, one calm
/// card that says why when nothing is open, and "Alle Vorschläge" at the end.
///
/// Its own view with plain values from the page above, so the analysis' many changes do not redraw the cards: it reads
/// the suggestions, the decisions, the purchases and what the page knows of the trips (`StartTravel`). What it keeps
/// for one visit (`StartVisit`) begins afresh each time the page appears. The shelves run from edge to edge;
/// everything else keeps the page's margin. What a card's long press opens ("Anpassen", the trip workshop, "Keine
/// Reise?") is the page's scroll view's (`suggestionMenuFlows(_:)` in `OverviewView`), not this tall stack's (review C
/// of design wave 2, M1).
struct StartSections<Ring: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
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
    /// Opens the map from "Deine Welt" (`OverviewView` presents it).
    var openMap: () -> Void
    /// Plays a trip's film (`OverviewView` presents it).
    var playFilm: (FilmRequest) -> Void
    /// VoiceOver follows "Ansehen" on "16 Vorschläge bereit" to the suggestions under the ring card.
    var suggestionsFocus: AccessibilityFocusState<Bool>.Binding
    /// The ring card, under the title of "Vorschläge".
    var ring: Ring

    @State private var visit = StartVisit()
    /// The suggestion whose preview ("Ergänzen …") is being made.
    @State private var previewing: AlbumistID?
    /// The app went to the background since: its return begins a new visit.
    @State private var wasInBackground = false
    /// The note under the shelf where the map and the films are, with "Orte online genauer bestimmen" off, was hidden.
    @AppStorage(FilmOfferStore.offlineNoteHiddenKey) private var offlineNoteHidden = false

    /// At the accessibility text sizes a row is one column of whole cards (draft E7): three of
    /// them, "Alle anzeigen" shows the rest.
    private static var rowLimitAtLargestText: Int { 3 }
    /// Each trip on the shelf takes this share of the width, the next one peeks in (draft 1: 268 of 370 pt).
    private static var tripShare: CGFloat { 0.72 }
    /// The trips' photos: 4:3 (draft 1: 268 × 200 pt).
    private static var tripAspect: CGFloat { 4.0 / 3.0 }
    init(libraryHint: Bool, analysedOnce: Bool, showsMosaic: Bool, rebuilding: Bool, analysing: Bool, travel: StartTravel,
         openMap: @escaping () -> Void, playFilm: @escaping (FilmRequest) -> Void,
         suggestionsFocus: AccessibilityFocusState<Bool>.Binding, @ViewBuilder ring: () -> Ring) {
        self.libraryHint = libraryHint
        self.analysedOnce = analysedOnce
        self.showsMosaic = showsMosaic
        self.rebuilding = rebuilding
        self.analysing = analysing
        self.travel = travel
        self.openMap = openMap
        self.playFilm = playFilm
        self.suggestionsFocus = suggestionsFocus
        self.ring = ring()
    }

    /// "Alle anzeigen" of one area: "startPage.all.<area>", each spelled out, so the Linux rule
    /// test_ui_identifiers.py sees every identifier a UI test may ask for (an interpolated one it
    /// cannot see). A new area without its line here does not build. The lines of the other areas
    /// carry the same identifiers (`StartAreaLines`).
    static func allIdentifier(_ area: OrganizationArea) -> String {
        switch area {
        case .places: identifier("startPage.all.places")
        case .trips: identifier("startPage.all.trips")
        case .frequentPlaces: identifier("startPage.all.frequentPlaces")
        case .peopleAndPets: identifier("startPage.all.peopleAndPets")
        case .messenger: identifier("startPage.all.messenger")
        case .screenshots: identifier("startPage.all.screenshots")
        case .imageCategories: identifier("startPage.all.imageCategories")
        case .documents: identifier("startPage.all.documents")
        case .chronology: identifier("startPage.all.chronology")
        case .mediaTypes: identifier("startPage.all.mediaTypes")
        }
    }

    private static func identifier(_ fixed: String) -> String { fixed }

    var body: some View {
        // How often the page is drawn, for the main thread's stall lines in UI runs.
        let _: Void = MainThreadWatch.shared.count("start page body")
        let page = makePage(for: visit)
        let byID = Dictionary(model.proposals.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // The trips above "Vorschläge", the albums for everything else below it.
        let split = page.sections.firstIndex(of: .suggestions)
        let head = split.map { Array(page.sections[..<$0]) } ?? page.sections
        let tail = split.map { Array(page.sections[($0 + 1)...]) } ?? []
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            ForEach(head) { section in
                self.section(section, page: page, proposals: byID)
            }
            if split != nil {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    StartSuggestionsHeader()
                    ring
                }
                .padding(.horizontal, Theme.Spacing.l)
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                ForEach(tail) { section in
                    self.section(section, page: page, proposals: byID)
                }
            }
            .id(StartPageAnchor.suggestions)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("overview.suggestions")
            .accessibilityFocused(suggestionsFocus)
        }
        .onAppear {
            // A new visit, but not under a swipe back that has not ended: the page appears when
            // the swipe begins, while the screen above is still on the path and a preview's
            // picks are still chosen; the visit would have no "Dein Startpaket" until the swipe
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
        // "Widerrufen" on the banner, or the history, took back a plan a card made here: the
        // card says "Anlegen" again.
        .onChange(of: model.undonePlans) { _, plans in visit.undone(plans) }
        // The banner "„Name“ angelegt" for a card tapped here says "Angelegt" on it, also when
        // the album was made only after the purchase sheet (`continueQuickCreate`).
        .onChange(of: model.quickCreateBanner?.id) { _, _ in
            if let banner = model.quickCreateBanner { visit.announced(banner.proposalID, by: banner.plan.id) }
        }
    }

    /// A new visit (`StartVisit`), which remembers at once what it shows (whatever runs first,
    /// this or a change of the page).
    private func beginVisit() {
        var fresh = StartVisit()
        fresh.saw(makePage(for: fresh))
        visit = fresh
    }

    /// How many albums "Dein Startpaket" may hold now (`StartPage.starterSetLimit`).
    private var starterSetLimit: Int {
        StartPage.starterSetLimit(unlocked: purchases.isUnlocked || Purchases.unlockedForUITests,
                                  freeAlbumsLeft: purchases.remainingFreeAlbums)
    }

    private func makePage(for visit: StartVisit) -> StartPage {
        let limit = starterSetLimit
        return model.startPage(StartPageState(visit: visit, libraryHint: libraryHint, starterSet: model.starterSet(limit: limit),
                                              starterSetLimit: limit, analysedOnce: analysedOnce, showsMosaic: showsMosaic,
                                              rebuilding: rebuilding, analysing: analysing, tripFacts: travel.facts,
                                              offering: FilmOfferStore.shared.isShowing))
    }

    /// "Dein Startpaket": the preview of the set, each album picked for the preview only.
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
            StartWorldTile(onOpen: openMap)
                .padding(.horizontal, Theme.Spacing.l)
        case .hero(let hero):
            if let proposal = proposals[hero.trip] {
                heroCard(hero, proposal: proposal)
                    .padding(.horizontal, Theme.Spacing.l)
            }
        case .shelf(let shelf):
            self.shelf(shelf, page: page, proposals: proposals)
        case .suggestions:
            // Drawn between the two parts (`body`).
            EmptyView()
        case .starterSet(let ids):
            // What is left of the set shown in this visit (`StartPage`).
            let set = ids.compactMap { proposals[$0] }
            StarterSetCard(set: set) { openStarterPreview(set) }
                .padding(.horizontal, Theme.Spacing.l)
        case .row(let row):
            self.row(row, page: page, proposals: proposals)
        case .areaLines(let lines):
            StartAreaLines(lines: lines, identifier: Self.allIdentifier) { area in
                Navigator.push(.areaProposals(area), on: navigator)
            }
            .padding(.horizontal, Theme.Spacing.l)
        case .caughtUp:
            StartQuietCard(title: Text("Alles erledigt"), symbol: "checkmark.circle",
                           text: Text("Neue Vorschläge kommen von selbst, sobald du neue Fotos machst."))
                .accessibilityIdentifier("startPage.caughtUp")
                .padding(.horizontal, Theme.Spacing.l)
        case .rebuilding:
            StartQuietCard(title: Text("Wird neu berechnet"), symbol: "arrow.triangle.2.circlepath",
                           text: Text("Vorschläge erscheinen hier, sobald Albumist sie findet."))
                .accessibilityIdentifier("startPage.rebuilding")
                .padding(.horizontal, Theme.Spacing.l)
        case .noSuggestionsYet(let running):
            StartQuietCard(title: Text("Noch keine Vorschläge"), symbol: "sparkles",
                           text: running ? Text("Vorschläge erscheinen hier, sobald Albumist sie findet.")
                               : Text("Neue Vorschläge kommen von selbst, sobald du neue Fotos machst."))
                .accessibilityIdentifier("startPage.noSuggestionsYet")
                .padding(.horizontal, Theme.Spacing.l)
        case .allSuggestions(let all):
            StartAllSuggestionsRow(all: all) { Navigator.push(.proposals, on: navigator) }
                .padding(.horizontal, Theme.Spacing.l)
        }
    }

    /// The big trip: its words as its card on the shelf has them, its time as the film counts it, its favourites first
    /// on the photo.
    private func heroCard(_ hero: TravelHero, proposal: AlbumProposal) -> some View {
        let text = model.proposalCard(for: proposal)
        let covers = text.hidesPreview ? [] : model.proposalCoverIDs(for: proposal, favorites: model.proposalFavorites(for: proposal))
        return TravelHeroCard(hero: hero, proposal: proposal, title: text.title, line: travel.line(for: proposal, title: text.title),
                              covers: covers, hidesPreview: text.hidesPreview, plays: travel.plays(hero.trip),
                              onOpen: { open(proposal) }, onPlay: { play(hero.trip) })
    }

    /// "Deine Reisen": every trip side by side, the big one too, newest first; "Alle anzeigen" opens all of them. While
    /// the first analysis runs "Schon gefunden": the trips found so far, without buttons (draft 1). With "Orte online
    /// genauer bestimmen" off a note under it says where the map and the films are, until it is hidden.
    private func shelf(_ shelf: StartPage.Shelf, page: StartPage, proposals: [AlbumistID: AlbumProposal]) -> some View {
        let trips = shelf.trips.compactMap { proposals[$0] }
        let shown = typeSize.isAccessibilitySize ? Array(trips.prefix(Self.rowLimitAtLargestText)) : trips
        let offline = !model.settings.privacy.allowOnlineGeocoding
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            StartSectionHeader(title: shelf.finding ? Text("Schon gefunden") : Text("Deine Reisen"), showsAll: shelf.showsAll,
                               allIdentifier: Self.allIdentifier(.trips)) {
                Navigator.push(.areaProposals(.trips), on: navigator)
            }
            .padding(.horizontal, Theme.Spacing.l)
            CardShelf(share: Self.tripShare) {
                ForEach(shown) { proposal in
                    if shelf.finding {
                        foundTrip(proposal)
                    } else {
                        trip(proposal, page: page, done: shelf.done.contains(proposal.id))
                    }
                }
            }
            if offline && !shelf.finding && !offlineNoteHidden {
                StartOfflineNote { offlineNoteHidden = true }
                    .padding(.horizontal, Theme.Spacing.l)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("startPage.trips")
    }

    /// A trip of the shelf: its card with the suggestion's button ("Anlegen"; "Angelegt" once its album is in Photos)
    /// and "▶" on its photo when it plays as a film.
    private func trip(_ proposal: AlbumProposal, page: StartPage, done: Bool) -> some View {
        let text = model.proposalCard(for: proposal)
        let accessory = travel.plays(proposal.id)
            ? AnyView(TripPlayButton(title: text.title) { play(proposal.id) }) : nil
        return card(proposal, page: page, style: .compact, done: done, aspect: Self.tripAspect, accessory: accessory)
    }

    /// A trip found while the first analysis runs: its photo and words, no button yet (draft 1: "noch ohne Film und
    /// Album").
    private func foundTrip(_ proposal: AlbumProposal) -> some View {
        let text = model.proposalCard(for: proposal)
        return PhotoCard(coverIDs: text.hidesPreview ? [] : model.proposalCoverIDs(for: proposal), title: Text(verbatim: text.title),
                         subtitle: text.styledSubtitle, hidesPreview: text.hidesPreview, aspectRatio: Self.tripAspect,
                         style: .compact, placeholderSymbol: OrganizationArea.trips.symbol)
            .accessibilityIdentifier("startPage.trip.found")
    }

    /// "Länder und Orte": its title with "Alle anzeigen", then the cards side by side (one column at the accessibility
    /// sizes); a single card goes across the page.
    private func row(_ row: StartPage.Row, page: StartPage, proposals: [AlbumistID: AlbumProposal]) -> some View {
        let cards = row.cards.compactMap { proposals[$0] }
        let shown = typeSize.isAccessibilitySize ? Array(cards.prefix(Self.rowLimitAtLargestText)) : cards
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            StartSectionHeader(title: Text(row.area.title), showsAll: row.showsAll,
                               allIdentifier: Self.allIdentifier(row.area)) {
                Navigator.push(.areaProposals(row.area), on: navigator)
            }
            .padding(.horizontal, Theme.Spacing.l)
            if shown.count == 1, let only = shown.first {
                card(only, page: page, style: .large)
                    .padding(.horizontal, Theme.Spacing.l)
            } else {
                CardShelf(count: 2) {
                    ForEach(shown) { proposal in
                        card(proposal, page: page, style: .compact)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("startPage.row.\(row.area.rawValue)")
    }

    private func card(_ proposal: AlbumProposal, page: StartPage, style: PhotoCardStyle, done: Bool = false,
                      aspect: CGFloat? = nil, accessory: AnyView? = nil) -> some View {
        let text = model.proposalCard(for: proposal)
        let creating = model.quickCreating
        let shownAspect = aspect ?? (style == .large ? 2 : 3.0 / 2.0)
        return StartProposalCard(
            proposal: proposal, text: text, covers: text.hidesPreview ? [] : model.proposalCoverIDs(for: proposal),
            // Made here in this visit, or a trip whose album is in Photos already: "Angelegt".
            made: page.made.contains(proposal.id) || done,
            working: creating == proposal.id || previewing == proposal.id,
            // One album at a time (`createNow`): the other cards wait meanwhile.
            waits: (creating != nil && creating != proposal.id) || (previewing != nil && previewing != proposal.id),
            style: style, onOpen: { open(proposal) }, onAction: { perform(text.action, on: proposal) },
            aspect: aspect, accessory: accessory)
        .quickCreateMomentSource(proposal, aspectRatio: shownAspect) // Design W2 H6: moment source
    }

    /// Plays the trip's film as the map plays it; the film offer ends with it (`FilmOfferStore`).
    private func play(_ id: AlbumistID) {
        guard let request = travel.film(id) else { return }
        playFilm(request)
    }

    // MARK: Actions

    /// The card itself opens the suggestion, as "Benennen …" and "Ansehen …" do.
    private func open(_ proposal: AlbumProposal) {
        Navigator.push(.proposal(ProposalRef(proposal)), on: navigator)
    }

    /// Whether "Anlegen" makes the album at once on this stack: only on a tab's, where its banner
    /// shows (`NavigationRoot`).
    @Environment(\.quickCreateAtOnce) private var quickCreateAtOnce

    private func perform(_ action: ProposalCardAction, on proposal: AlbumProposal) {
        // The suggestion as the analysis has it now: the card's menu stays open while it may
        // change, or go, which is said then (review C of design wave 2, H1).
        guard let proposal = model.currentSuggestion(proposal) else { return }
        switch action {
        case .create:
            // 7B: made at once, then the banner "„Name“ angelegt · Widerrufen" (`createNow`).
            // The card keeps its place from the tap on; while the album is made it shows its
            // work, then "Angelegt", which it keeps until the plan is taken back
            // (`StartVisit.made`). What cannot be made at once opens its page, the purchase
            // sheet or a message (`createNow`), and the card offers "Anlegen" again.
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
                await preview(proposal)
                previewing = nil
            }
        case .name, .look:
            open(proposal)
        }
    }

    /// The preview of this one suggestion, as "Album ergänzen" on its page makes it: selected
    /// only while the preview is open, pushed only if this page is still the one on top. The
    /// albums changed meanwhile: made once more, then said to be busy, as on the page.
    private func preview(_ proposal: AlbumProposal, attempt: Int = 1) async {
        let request = PlanRequest(model: model, navigator: navigator)
        let chosen = model.decision(for: proposal)
        let pick = chosen.isAccepted ? chosen : model.recommendedDecision(for: proposal)
        let selection = model.selectForPreview([(proposal, pick)])
        guard let plan = await model.singlePlan(for: proposal) else {
            // Nothing to change after all (the album holds every photo by now): its page says
            // what there is, if this page is still the one on top (review A of design wave 1).
            model.endPreview(selection)
            if model.message == nil {
                Navigator.push(.proposal(ProposalRef(proposal)), on: navigator, ifStill: request.mark)
            }
            return
        }
        switch request.verdict(model: model, navigator: navigator) {
        case .show:
            let token = PlanToken(plan)
            if Navigator.push(.prebuiltPlan(token), on: navigator, ifStill: request.mark) == .pushed, let navigator {
                navigator.onLeave(.prebuiltPlan(token)) { [model] in model.endPreview(selection) }
            } else {
                model.endPreview(selection)
            }
        case .busy:
            model.endPreview(selection)
            model.message = .busy
        case .stale:
            model.endPreview(selection)
            if attempt > 1 {
                model.message = .busy
            } else {
                await preview(proposal, attempt: attempt + 1)
            }
        case .wait, .gone:
            // Another tab, or another screen on this one meanwhile: nothing is pushed there,
            // the card can be tapped again.
            model.endPreview(selection)
        }
    }
}

/// Where "Ansehen" on "16 Vorschläge bereit" scrolls to (U-01): the suggestions under the ring card.
enum StartPageAnchor {
    static let suggestions = "overview.suggestions"
}

/// A section's title ("Deine Reisen", "Schon gefunden") with "Alle anzeigen" at the side, below it at
/// the accessibility text sizes. Without a number, as in Apple's own apps (Fuchs' iPhone finding
/// I-15, 2.12.2026): "Reisen · Alle N" counted the open suggestions only, yet read as all trips,
/// beside the map's number of trips, which counts every trip found.
struct StartSectionHeader: View {
    var title: Text
    /// "Alle anzeigen" opens the area's list (`StartPage.Row.showsAll`).
    var showsAll = false
    /// The identifier of "Alle anzeigen" (UI tests); on the button only, not on the title too.
    var allIdentifier = ""
    var onAll: () -> Void = {}

    var body: some View {
        AdaptiveStack(verticalAlignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
            title
                .font(.title2.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if showsAll {
                Spacer(minLength: Theme.Spacing.s)
                Button(action: onAll) {
                    HStack(spacing: Theme.Spacing.xs) {
                        Text("Alle anzeigen")
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .font(.body)
                    .foregroundStyle(Theme.accent)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // Every row has one: VoiceOver names the area, Voice Control knows the button by
                // the words it shows too (as the cards' buttons, `actionInputLabels`).
                .accessibilityLabel(spokenAll)
                .accessibilityInputLabels([Text("Alle anzeigen"), spokenAll])
                .accessibilityIdentifier(allIdentifier)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Reisen, alle anzeigen".
    private var spokenAll: Text { Text("\(title), alle anzeigen") }
}
