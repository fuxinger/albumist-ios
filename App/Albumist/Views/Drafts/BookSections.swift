import SwiftUI
import AlbumistCore
import AlbumistEngine

/// The start page "Reisen" of draft B „Reisebuch“ (A151, version 3; behind Fuchs' hidden switch „Entwurf (Test)“, E30-84)
/// in place of `StartSections`, from the same page (`StartPage`, with `everyTrip` for the book): the photo mosaic of the
/// first analysis and "Schon gefunden" while it runs; then the film offer as a bookmark (or, with the free films played,
/// the note about the full version), the newest year with up to three trips as large cards and one row for the rest, the
/// earlier years one row each (`TripBook`), "Deine Welt" and the albums as the book's last chapter ("Alben in Fotos":
/// "Deine ersten Alben" and "Album-Vorschläge"). Each trip in a colour of its own photos, never the one of the trip
/// before it in the book (`TripPalette.from(_:after:)`). The gear stays where it is (the page above).
struct BookSections: View {
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    var libraryHint: Bool
    var analysedOnce: Bool
    var showsMosaic: Bool
    var rebuilding: Bool
    var analysing: Bool
    var travel: StartTravel
    var openMap: () -> Void
    @State private var visit = StartVisit()
    @State private var wasInBackground = false
    /// The film the gate let play: the book shows it itself, the start page's own stays today's (`OverviewView`).
    @State private var film: FilmRequest?
    /// The large photos' calm colours, by trip (`TripCollage`), for the book's palettes.
    @State private var tints: [AlbumistID: PhotoTint] = [:]

    var body: some View {
        let page = makePage(for: visit)
        // The bookmark never beside the empty library's card or an interrupted plan: the page's one filled button is
        // theirs then (design rule 3, `filled_button_rule.py`), and nothing new runs before a plan is settled
        // (`PlanGate`). The film offer begins only where its bookmark shows (`FilmOfferSeen`, BEFUNDE Z130).
        let bookmarked = !libraryHint && model.interruptedPlan == nil
        let byID = Dictionary(model.proposals.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let book = TripBook.make(page.everyTrip.compactMap { byID[$0] }.compactMap(Self.bookTrip), calendar: .current)
        let large = book.largeTrips.compactMap { byID[$0] }.map { BookTrip($0, model: model) }
        let palettes = self.palettes(large.map(\.id))
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            if showsMosaic {
                ScanShow()
            }
            if let shelf = page.shelf, shelf.finding {
                found(shelf, byID: byID)
            }
            if bookmarked {
                bookmark(page, byID: byID)
            }
            if let newest = book.chapters.first {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    JournalHeading(title: Text(verbatim: String(newest.year)), summary: BookWords.summary(trips: newest.trips.count, days: newest.days))
                        .accessibilityIdentifier("book.year")
                    ForEach(large) { trip in
                        JournalTripCard(trip: trip, palette: palettes[trip.id] ?? .neutral, collage: shortScreen ? 150 : 210,
                                        tint: tintBinding(trip.id), onOpen: { open(trip.proposal) }, onPlay: { play(trip.id) })
                    }
                    if book.hasMoreInNewestYear {
                        BookRow(action: { Navigator.push(.tripYear(newest.year), on: navigator) }, words: {
                            Text("Alle \(newest.trips.count) Reisen von \(String(newest.year))")
                                .font(.body)
                                .foregroundStyle(.primary)
                        }, accessory: {
                            EmptyView()
                        })
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                        .accessibilityIdentifier("book.moreTrips")
                    }
                }
            }
            if !book.earlierYears.isEmpty {
                earlierYears(book.earlierYears, byID: byID)
            }
            if page.sections.contains(.world) {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    JournalHeading(title: Text("Deine Welt"))
                        .accessibilityIdentifier("book.world")
                    StartWorldTile(showsHeader: false, onOpen: openMap)
                }
            }
            if !libraryHint {
                BookAlbums(page: page, onStarter: openStarterPreview)
            }
        }
        .padding(.horizontal, Theme.Spacing.l)
        .onAppear { if navigator?.path.isEmpty != false { beginVisit() } }
        .onChange(of: navigator?.path.isEmpty ?? true) { _, onTop in
            if onTop { beginVisit() }
        }
        // The app opened again from the background is a new visit too (as `StartSections`).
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
        .filmGate(travel.films, play: playFilm)
        .modifier(FilmOfferSeen(page: page, shown: bookmarked))
        .fullScreenCover(item: $film) { request in
            StartFilm(request: request, again: { travel.film($0) }, onClose: { film = nil })
        }
    }

    private func playFilm(_ request: FilmRequest) {
        film = request
    }

    /// The trips' photos are lower on a short screen (the iPhone SE), so the first trip's name is on the first screen when
    /// the page opens (version 3, FABLE-11).
    private var shortScreen: Bool { PhotoPreview.screenSize().height < 760 }

    private static func bookTrip(_ proposal: AlbumProposal) -> TripBook.Trip? {
        proposal.dateRange.map { TripBook.Trip(id: proposal.id, start: $0.start, end: $0.end) }
    }

    /// Each trip's palette in the book's order: from its large photo's colour, never the same as the trip before it.
    private func palettes(_ order: [AlbumistID]) -> [AlbumistID: TripPalette] {
        var result: [AlbumistID: TripPalette] = [:]
        var previous: TripPalette?
        for id in order {
            let palette = TripPalette.from([tints[id]], after: previous)
            result[id] = palette
            previous = palette
        }
        return result
    }

    private func tintBinding(_ id: AlbumistID) -> Binding<PhotoTint?> {
        Binding(get: { tints[id] }, set: { tints[id] = $0 })
    }

    private func makePage(for visit: StartVisit) -> StartPage {
        let limit = StartPage.starterSetLimit(unlocked: purchases.purchaseState != .locked, freeAlbumsLeft: purchases.remainingFreeAlbums)
        return model.startPage(StartPageState(visit: visit, libraryHint: libraryHint, starterSet: model.starterSet(limit: limit),
                                              starterSetLimit: limit, analysedOnce: analysedOnce, showsMosaic: showsMosaic,
                                              rebuilding: rebuilding, analysing: analysing, tripFacts: travel.facts,
                                              offering: FilmOfferStore.shared.mayShow && purchases.mayOfferFilm))
    }

    private func beginVisit() {
        var fresh = StartVisit()
        fresh.saw(makePage(for: fresh))
        visit = fresh
    }

    /// The film offer as the bookmark; with the free films played the note about the full version instead.
    @ViewBuilder
    private func bookmark(_ page: StartPage, byID: [AlbumistID: AlbumProposal]) -> some View {
        // Only once read as not bought: a buyer whose purchase is not read yet never sees it.
        if purchases.purchaseState == .locked && !purchases.mayOfferFilm && analysedOnce && !page.everyTrip.isEmpty {
            LockedFilmsNote()
        } else if let hero = page.hero, hero.reason.isOffer, let proposal = byID[hero.trip] {
            let trip = BookTrip(proposal, model: model)
            FilmBookmark(trip: trip, palette: TripPalette.from(tints[trip.id]), onOpen: { open(proposal) }, onPlay: { play(trip.id) })
        }
    }

    /// "Schon gefunden" while the first analysis runs: the trips found so far as the book's cards, without "▶".
    private func found(_ shelf: StartPage.Shelf, byID: [AlbumistID: AlbumProposal]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            JournalHeading(title: Text("Schon gefunden"))
            ForEach(shelf.trips.prefix(TripBook.largeCards).compactMap { byID[$0] }) { proposal in
                let trip = BookTrip(proposal, model: model)
                JournalTripCard(trip: trip, palette: TripPalette.from(tints[trip.id]), collage: shortScreen ? 150 : 210,
                                tint: tintBinding(trip.id), onOpen: { open(proposal) }, onPlay: {})
            }
        }
        .accessibilityIdentifier("startPage.trip.found")
    }

    private func earlierYears(_ chapters: [TripBook.Chapter], byID: [AlbumistID: AlbumProposal]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            JournalHeading(title: Text("Frühere Jahre"))
            VStack(spacing: 0) {
                ForEach(Array(chapters.enumerated()), id: \.element.id) { index, chapter in
                    if index > 0 {
                        Divider().padding(.leading, Theme.Spacing.l)
                    }
                    let trips = chapter.trips.compactMap { byID[$0] }
                    YearRow(chapter: chapter, names: trips.map { model.proposalCard(for: $0).title },
                            covers: trips.prefix(3).map { Array(model.proposalCoverIDs(for: $0).prefix(2)) }) {
                        Navigator.push(.tripYear(chapter.year), on: navigator)
                    }
                }
            }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        }
    }

    private func play(_ id: AlbumistID) {
        guard let request = travel.film(id) else { return }
        travel.films.start(request, purchases: purchases, play: playFilm)
    }

    private func open(_ proposal: AlbumProposal) {
        Navigator.push(.proposal(ProposalRef(proposal)), on: navigator)
    }

    /// "Deine ersten Alben": the preview of the set, each album picked for the preview only (as `StartSections`).
    private func openStarterPreview(_ ids: [AlbumistID]) {
        let set = ids.compactMap { id in model.proposals.first { $0.id == id } }
        guard !set.isEmpty, let navigator else { return }
        let selection = model.selectForPreview(set.map { ($0, model.recommendedDecision(for: $0)) })
        guard navigator.push(.starterPlan(selection)) else {
            model.endPreview(selection)
            return
        }
        navigator.onLeave(.starterPlan(selection)) { [model] in model.endPreview(selection) }
    }
}

/// The albums as the book's last chapter, as calm rows (the albums are an extra that is not neglected, E30-17): the
/// promise, "Deine ersten Alben" while the page offers them, and "Album-Vorschläge" with how many are open, or why none is.
struct BookAlbums: View {
    /// The rows' symbols in one column, growing with the text (32 pt at the default size).
    @ScaledMetric(relativeTo: .title3) private var symbolWidth: CGFloat = 32
    var page: StartPage
    var onStarter: ([AlbumistID]) -> Void
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @Environment(Navigator.self) private var navigator: Navigator?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            JournalHeading(title: Text("Alben in Fotos"))
            // The promise, as the start page says it today (version 3, FABLE-10).
            Text("Du siehst vorher jedes Album und kannst alles rückgängig machen.")
                .font(.subheadline)
                .foregroundStyle(Color.noteText)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                if let set = page.starterSet {
                    row(symbol: "rectangle.stack.badge.plus", title: Text("Deine ersten Alben"), detail: starterWords(set.count)) {
                        onStarter(set)
                    }
                    .accessibilityIdentifier("book.firstAlbums")
                    Divider().padding(.leading, 56)
                }
                row(symbol: "square.grid.2x2", title: Text("Album-Vorschläge"), detail: state, value: openCount) {
                    Navigator.push(.proposals, on: navigator)
                }
                .accessibilityIdentifier("book.suggestions")
            }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        }
    }

    private func starterWords(_ count: Int) -> Text {
        purchases.purchaseState == .locked ? Text("\(count) Alben kostenlos anlegen") : Text("\(count) Alben anlegen")
    }

    /// How many suggestions are open (as "N Vorschläge bereit"), none when nothing is.
    private var openCount: String? {
        let count = StartPage.openCount(proposals: model.proposals, open: model.startOpenIDs, areas: model.startAreas)
        return count > 0 ? count.formatted() : nil
    }

    /// Why none is open, in the words of today's calm cards.
    private var state: Text? {
        for section in page.sections {
            switch section {
            case .caughtUp: return Text("Alles erledigt")
            case .rebuilding: return Text("Wird neu berechnet")
            case .noSuggestionsYet: return Text("Noch keine Vorschläge")
            default: continue
            }
        }
        return nil
    }

    private func row(symbol: String, title: Text, detail: Text? = nil, value: String? = nil, action: @escaping () -> Void) -> some View {
        BookRow(minHeight: 56, action: action) {
            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: symbolWidth)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    title.font(.body).foregroundStyle(.primary)
                    if let detail {
                        detail.font(.subheadline).foregroundStyle(Color.noteText)
                    }
                }
            }
        } accessory: {
            if let value {
                Text(verbatim: value)
                    .font(.body)
                    .foregroundStyle(Color.noteText)
                    .monospacedDigit()
            }
        }
    }
}

/// One year of the book as a page of its own ("Alle 7 Reisen von 2025", an earlier year's row): its heading with what it
/// holds and every trip of it as a large card, newest first, each in its own colour.
struct BookYearView: View {
    var year: Int
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @Environment(Navigator.self) private var navigator: Navigator?
    @State private var tints: [AlbumistID: PhotoTint] = [:]
    @State private var playing: AlbumistID?

    var body: some View {
        // Open or made as on the start page (`StartPage.trips`), read once per drawing.
        let open = model.startOpenIDs.union(model.startCompleteTrips)
        let trips = model.proposals.filter { $0.kind.area == .trips && Self.year(of: $0) == year && open.contains($0.id) }
        let book = TripBook.make(trips.compactMap { proposal in
            proposal.dateRange.map { TripBook.Trip(id: proposal.id, start: $0.start, end: $0.end) }
        }, calendar: .current)
        let byID = Dictionary(trips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let chapter = book.chapters.first
        let shown = (chapter?.trips ?? []).compactMap { byID[$0] }.map { BookTrip($0, model: model) }
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                if let chapter {
                    JournalHeading(title: Text(verbatim: String(year)), summary: BookWords.summary(trips: chapter.trips.count, days: chapter.days))
                }
                ForEach(shown) { trip in
                    JournalTripCard(trip: trip, palette: palette(for: trip.id, in: shown), tint: tintBinding(trip.id),
                                    onOpen: { Navigator.push(.proposal(ProposalRef(trip.proposal)), on: navigator) },
                                    onPlay: { playing = trip.id })
                }
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.bottom, Theme.Spacing.xl)
        }
        .background(Theme.background)
        .navigationTitle(Text(verbatim: String(year)))
        .navigationBarTitleDisplayMode(.inline)
        .modifier(DraftTripFilm(playing: $playing))
    }

    private static func year(of proposal: AlbumProposal) -> Int? {
        proposal.dateRange.map { Calendar.current.component(.year, from: $0.start) }
    }

    private func palette(for id: AlbumistID, in trips: [BookTrip]) -> TripPalette {
        var previous: TripPalette?
        for trip in trips {
            let palette = TripPalette.from([tints[trip.id]], after: previous)
            if trip.id == id { return palette }
            previous = palette
        }
        return .neutral
    }

    private func tintBinding(_ id: AlbumistID) -> Binding<PhotoTint?> {
        Binding(get: { tints[id] }, set: { tints[id] = $0 })
    }
}
