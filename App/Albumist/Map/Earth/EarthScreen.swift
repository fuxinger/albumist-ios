import SwiftUI
import AlbumistCore
import AlbumistMap
import AlbumistWorldMap

/// „Weltkugel“ behind the tile „Karte“ of the start page (draft 1, „So bauen“, Fuchs 22.12.2026, E30-111): where the user has been, the
/// earth has its colours; everywhere else it is paper, and in the dark appearance only visited countries have their lights on. The
/// earth is drawn on the iPhone from pictures in the app (`EarthRenderer`), nothing is loaded; nearer than those are sharp it goes over
/// into Apple's map, down to a street (`EarthMap`, E30-133). Apple's map with the lists of all places is one tap away.
struct EarthScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var phase
    private var zoom: Namespace.ID?
    /// Shown instead of the app's own trips: the screen images, which have no store.
    private var given: EarthContent?
    /// The tile on the start page it grows out of and goes back into (A197, E30-145); nil: iOS' own way.
    private var still: TileStill?
    static let zoomSource = "world"

    @State private var earth: EarthModel
    @State private var cards: [PassportTrip] = []
    @State private var isLoaded = false
    /// It lies on its tile again and is about to go (`Navigator.leave`).
    @State private var showsTabBar = false
    @State private var footHeight: CGFloat = 0
    @State private var map: MapRequest?
    /// „Alle Länder als Liste“ of Apple's map: the passport opens once the map is gone.
    @State private var listAsked = false
    @State private var film: FilmRequest?
    @State private var films = FilmStarter()
    /// What was asked for over the unfolded card: it comes once the card is folded up, for nothing opens over a sheet that still closes.
    @State private var afterCard: (@MainActor () -> Void)?
    /// The trip whose page was opened from its card: back on the globe the card is unfolded again.
    @State private var opened: AlbumistID?

    struct MapRequest: Identifiable {
        let id = UUID()
        var start: WorldMapView.Start
    }

    init(zoom: Namespace.ID? = nil, given: EarthContent? = nil, still: TileStill? = nil) {
        (self.zoom, self.given, self.still) = (zoom, given, still)
        // On its way before the first picture: nothing of the opened page shows before.
        _earth = State(wrappedValue: EarthModel(outOf: still))
    }

    var body: some View {
        if let zoom {
            screen.navigationTransition(.zoom(sourceID: Self.zoomSource, in: zoom))
        } else {
            screen
        }
    }

    private var screen: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let size = CGSize(width: proxy.size.width, height: proxy.size.height + insets.top + insets.bottom)
            ZStack {
                EarthStage(earth: earth, still: still, covers: covers, allowsMap: model.settings.privacy.allowOnlineGeocoding, onTrip: open)
                    .ignoresSafeArea()
                VStack(spacing: Theme.Spacing.m) {
                    Spacer(minLength: 0)
                    if let land = earth.tapped, earth.telling == nil {
                        EarthLandWords(land: land, onOpen: openCountry)
                            .transition(.opacity)
                    } else if earth.isAtEnd, !earth.isUnfolded {
                        EarthLimitWords(allowsMap: model.settings.privacy.allowOnlineGeocoding)
                            .transition(.opacity)
                    }
                    foot(width: size.width)
                        .onGeometryChange(for: CGFloat.self) {
                            GeometryCycleWatch.noteTransform("EarthScreen.foot", $0.size.height)
                        } action: { height in
                            GeometryCycleWatch.note("EarthScreen.foot", height)
                            footHeight = height
                        }
                        // Under the unfolded card the cards would look out at its sides; VoiceOver comes back to the one it left.
                        .opacity(earth.telling != nil || earth.isUnfolded && !voiceOver ? 0 : 1)
                        .offset(y: earth.telling == nil || reduceMotion ? 0 : 60)
                        .allowsHitTesting(earth.telling == nil)
                        .accessibilityHidden(earth.telling != nil)
                }
                .padding(.bottom, Self.gap(insets.bottom) - insets.bottom)
                .modifier(EarthArrives(earth: earth))
                EarthCompass(earth: earth)
                    .padding(.trailing, Theme.Spacing.l)
                    .padding(.top, Theme.Spacing.s)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .modifier(EarthArrives(earth: earth))
                if let telling = earth.telling {
                    EarthStoryWords(telling: telling) { earth.skip() }
                        .transition(.opacity)
                }
                if !isLoaded, earth.opening == nil { ProgressView().accessibilityLabel(Text("Weltkugel wird geladen")) }
            }
            .animation(.easeInOut(duration: 0.3), value: earth.telling == nil)
            .animation(.easeInOut(duration: 0.3), value: earth.isUnfolded)
            .animation(.easeOut(duration: 0.18), value: earth.tapped)
            .animation(.easeOut(duration: 0.18), value: earth.isAtEnd)
            .onChange(of: Room(size: size, top: insets.top, bottom: insets.bottom, foot: footHeight), initial: true) { _, room in room.lay(earth) }
        }
        .navigationTitle("Weltkugel")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .toolbarVisibility(showsTabBar ? .automatic : .hidden, for: .tabBar)
        .toolbar { bar }
        .accessibilityAction(.escape) { if earth.telling != nil { earth.skip() } else { close() } }
        .filmGate(films) { film = $0 }
        .fullScreenCover(item: $film) { request in
            StartFilm(request: request, again: { model.travel.film($0, home: model.homes) }, onClose: { film = nil })
        }
        .sheet(isPresented: Binding(get: { earth.isUnfolded }, set: { if !$0 { earth.fold() } }), onDismiss: folded) {
            if let trip = earth.trip(earth.current) {
                unfolded(trip)
                    .id(trip.id)
                    .sheetSize(.short)
                    // Where it stands: the earth has the room above it.
                    .onGeometryChange(for: CGFloat.self) {
                        GeometryCycleWatch.noteTransform("EarthScreen.card", $0.frame(in: .global).minY)
                    } action: { top in
                        GeometryCycleWatch.note("EarthScreen.card", top)
                        earth.cardStands(at: top)
                    }
                    // The earth above it moves on under a finger; for VoiceOver the card is all there is until it is folded up.
                    .presentationBackgroundInteraction(voiceOver ? .disabled : .enabled(upThrough: .medium))
            }
        }
        .fullScreenCover(item: $map, onDismiss: mapClosed) { request in
            WorldMapView(onCountryList: { listAsked = true }, start: request.start)
                .environment(model)
        }
        // Back in the app: iOS may have dropped the picture meanwhile.
        .onChange(of: phase) { _, now in if now == .active { earth.needsPicture() } }
        .onAppear(perform: appeared)
        .onChange(of: film != nil || map != nil) { _, isCovered in earth.isCovered = isCovered }
        .task {
            guard earth.opening != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { earth.stopWaiting() }
        }
        .task(id: model.startTravelKey) { await model.travel.load(model, for: model.startTravelKey) }
        .task(id: Moment(count: model.travelCount, map: model.travel.map.map(ObjectIdentifier.init), notToShow: notToShow)) { await load() }
        // A trip renamed on its page, which opens from its card: the card behind it has the new name.
        .onChange(of: model.userTitles) { cards = PassportTrip.make(model.travelCount.trips.reversed(), model: model) }
    }

    /// What the globe shows: again for every new count, and once the map made for it is there, with which the cards say their days and
    /// places and the house stands at the new home (second check, round 2, M1). And without a photo that may not be shown any more.
    private struct Moment: Equatable {
        var count: TravelCount
        var map: ObjectIdentifier?
        var notToShow: [AssetID]
    }

    /// The cards end as far above the lower edge as from the sides (A205, `EarthFrame.foot`).
    private static func gap(_ safe: CGFloat) -> CGFloat { EarthFrame.foot(safe: safe, margin: EarthCards.margin, least: Theme.Spacing.m) }

    /// What the earth's place on the screen depends on.
    private struct Room: Equatable {
        var size: CGSize
        var top: CGFloat
        var bottom: CGFloat
        var foot: CGFloat

        @MainActor
        func lay(_ earth: EarthModel) {
            guard size.width > 0, foot > 0 else { return }
            earth.layout(EarthFrame(width: size.width, height: size.height, top: top, bottom: size.height - EarthScreen.gap(bottom) - foot),
                         sizes: size.width < 390 ? .small : .large)
        }
    }

    // MARK: Data

    /// The photo of each trip as the lists show it (`CoverChoices`).
    private var covers: [AlbumistID: AssetID] {
        Dictionary(cards.compactMap { card in CoverLoader.choices.shown(of: card.covers).map { (card.id, $0) } }, uniquingKeysWith: { first, _ in first })
    }

    private func load() async {
        guard let (counted, trips) = await content(), !Task.isCancelled else { return }
        cards = PassportTrip.make(trips.reversed(), model: model)
        // Near, on the map, each photo stands where it was taken.
        let facts = model.factsByID, ranks = model.previewRanks
        let content = counted.standing(covers, mayShow: { ranks[$0].map { $0 < .document } ?? true }, at: { facts[$0]?.asset.location })
        // The trips first; the shapes of the countries take longer.
        earth.show(content, geography: nil)
        isLoaded = true
        let known = model.worldMap
        let geography = await Task.detached(priority: .userInitiated) {
            (known ?? (try? WorldMapResource.load())).map { EarthGeography.make(map: $0, story: content.story) }
        }.value
        guard !Task.isCancelled, let geography else { return }
        earth.show(content, geography: geography)
    }

    /// Count and places of one moment, never the new count on the places of before: the map the start page made only while it was made
    /// with today's count, for after an analysis it comes later than the count (second check, S1).
    private func content() async -> (EarthContent, [TravelCount.CountedTrip])? {
        if let given { return (given, model.travelCount.trips) }
        if let map = model.travel.map, let summary = map.summary, let count = map.count, count == model.travelCount {
            return (EarthContent(count: count, summary: summary), count.trips)
        }
        return await model.mapSummary().map { (EarthContent(count: $0.count, summary: $0.work.summary), $0.count.trips) }
    }

    // MARK: The bar

    @ToolbarContentBuilder
    private var bar: some ToolbarContent {
        // Not `navigationSubtitle`: its grey has 3.0 : 1 on the light sky (night run 51261275913). As large as the system's gets.
        if earth.telling == nil, isLoaded, earth.opening == nil {
            ToolbarItem(placement: .subtitle) {
                Text(verbatim: EarthWords.subtitle(earth.content, year: earth.year))
                    .font(.caption)
                    .foregroundStyle(.noteText)
                    .lineLimit(1)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            }
        }
        if earth.opening == nil {
            ToolbarItem(placement: .topBarLeading) {
                Button { leaveCard(close) } label: { Image(systemName: "xmark") }
                    .accessibilityLabel(Text("Schließen"))
                    .accessibilityIdentifier("world.close")
            }
        }
        if earth.opening != nil { ToolbarItem(placement: .principal) { TileOpeningBar() } }
        // With "Orte online genauer bestimmen" off there is no map of Apple's (`show`).
        if !earth.content.isEmpty, earth.telling == nil, earth.opening == nil, model.settings.privacy.allowOnlineGeocoding {
            ToolbarItem(placement: .topBarTrailing) {
                // Down on the map it is one already: what the other has besides are the lists of all places.
                Button { leaveCard(openMap) } label: { Image(systemName: earth.landing == 1 ? "list.bullet" : "map") }
                    .accessibilityLabel(earth.landing == 1 ? Text("Alle Orte") : Text("Karte öffnen, mit allen Orten"))
                    .accessibilityIdentifier("world.map")
            }
        }
    }

    // MARK: Under the earth

    @ViewBuilder
    private func foot(width: CGFloat) -> some View {
        if earth.content.isEmpty, isLoaded {
            VStack(spacing: Theme.Spacing.s) {
                Text("Noch ist die Erde aus Papier.").font(.title3.weight(.semibold))
                Group {
                    if earth.content.tripCount(year: nil) == 0 {
                        Text("Mit deiner ersten Reise bekommt sie Farbe. Dafür brauchen deine Fotos einen Aufnahmeort.")
                    } else {
                        Text("Farbe bekommt sie von Fotos mit einem Aufnahmeort.")
                    }
                }
                .font(.subheadline).foregroundStyle(EarthStyle.note)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            // Larger still, the words would leave no room for the earth above them on a small iPhone, and stand on it.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.bottom, Theme.Spacing.xl)
        } else {
            VStack(spacing: Theme.Spacing.m) {
                if earth.problem != nil {
                    Text("Die Weltkugel lässt sich auf diesem iPhone gerade nicht zeichnen. Deine Reisen und die Karte sind da.")
                        .font(.subheadline).foregroundStyle(EarthStyle.note).multilineTextAlignment(.center)
                        .padding(.horizontal, Theme.Spacing.xl)
                }
                EarthTools(earth: earth)
                EarthCards(earth: earth, cards: cards, width: width, travel: model.travel, onOpen: open, onPlay: play)
            }
        }
    }

    // MARK: Actions

    private func open(_ id: AlbumistID) { earth.unfold(id) }

    private func openCountry(_ code: String) {
        earth.closeWords()
        Navigator.push(.passport(PassportEntry(country: code)), on: navigator)
    }

    /// Near a trip the map opens at it, else with all of them.
    private func openMap() {
        show(earth.showsPhotos ? earth.current.map(WorldMapView.Start.trip) ?? .home : .home)
    }

    /// The only way to Apple's map, which loads its pictures from Apple: never with "Orte online genauer bestimmen" off, also when it was
    /// turned off while the globe stood under another page (docs/PRIVACY.md); the passport lists all countries and trips instead.
    private func show(_ start: WorldMapView.Start) {
        guard model.settings.privacy.allowOnlineGeocoding else {
            return Navigator.push(.passport(PassportEntry(listsCountries: true)), on: navigator)
        }
        map = MapRequest(start: start)
    }

    private func mapClosed() {
        guard listAsked else { return }
        listAsked = false
        Navigator.push(.passport(PassportEntry(listsCountries: true)), on: navigator)
    }

    private func play(_ id: AlbumistID) {
        films.start({ await model.travel.film(id, in: model) }, purchases: purchases, play: { film = $0 })
    }
}

// MARK: The unfolded card

extension EarthScreen {
    /// Photos here that the analysis, which goes on under the globe, has found to be a document or something sensitive since (E30-41):
    /// they stayed on their pins until the next suggestions (BEFUNDE Z653).
    private var notToShow: [AssetID] {
        let ranks = model.previewRanks
        return cards.flatMap(\.covers).filter { ranks[$0].map { $0 >= .document } ?? false }
            + earth.content.trips.flatMap(\.places).compactMap(\.cover).filter { ranks[$0].map { $0 >= .document } ?? false }
    }

    /// The card of the trip in the middle, unfolded. A trip put aside („Nicht jetzt“) counts but has no page: Apple's map shows it.
    private func unfolded(_ trip: EarthContent.Trip) -> some View {
        var onPage: (@MainActor () -> Void)?, onMap: (@MainActor () -> Void)?
        if let proposal = model.proposals.first(where: { $0.id == trip.id }) {
            onPage = { leaveCard { openPage(proposal) } }
        } else if model.settings.privacy.allowOnlineGeocoding, earth.landing < 1 {
            // With the map in sight above the card there is nothing to open.
            onMap = { leaveCard { show(.trip(trip.id)) } }
        }
        return EarthTripSheet(trip: trip, card: cards.first { $0.id == trip.id }, onPage: onPage, onMap: onMap,
                              chosen: earth.chosenPlace, onPlace: { earth.showPlace($0) }, onClose: { earth.fold() }, onCover: { earth.isCovered = $0 })
    }

    private func openPage(_ proposal: AlbumProposal) {
        opened = proposal.id
        Navigator.push(.proposal(ProposalRef(proposal)), on: navigator)
    }

    private func leaveCard(_ next: @escaping @MainActor () -> Void) {
        guard earth.isUnfolded else { return next() }
        afterCard = next
        earth.fold()
    }

    private func folded() {
        let next = afterCard
        afterCard = nil
        next?()
    }

    /// Back into its tile, while the start page still looks as it did; otherwise, and from Apple's map, as iOS closes a page.
    private func close() {
        guard let still, let place = still.earth, still.isCurrent, !reduceMotion, earth.isOpen, earth.opening == nil, earth.problem == nil,
              earth.landing == 0, let navigator else { return dismiss() }
        let mark = navigator.mark
        earth.goBack(still.opening, to: place) { Task { await leave(navigator, ifStill: mark) } }
        Task {
            try? await Task.sleep(for: .seconds(2))
            await leave(navigator, ifStill: mark)
        }
    }

    private func leave(_ navigator: Navigator, ifStill mark: Navigator.Mark) async {
        guard await !navigator.leave(ifStill: mark, showBar: { showsTabBar = true }) else { return }
        // Something opened over the page on its way back: it lies open under it.
        guard earth.stay() else { return }
        showsTabBar = false
    }

    private func appeared() {
        earth.needsPicture()
        guard let opened else { return }
        self.opened = nil
        earth.unfold(opened)
    }
}
