#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore
import AlbumistEngine

/// The new start page (A299, draft A289 part VI): one trip, one photo, one name, and the silk thread that leads from trip to trip and ends in the
/// newest. A swipe leads through time, the magnifier to the search. Pulled up, the earth rises, and under it stands everything else.
struct VoyageStart: View {
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(VoyageBackdrop.self) private var backdrop: VoyageBackdrop?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .largeTitle) private var letters: CGFloat = 92
    @State private var photos: VoyagePhotos
    @State private var strip = VoyageStrip()
    @State private var earth = VoyageEarth()
    /// The page with the photo and, under it, the one with the earth.
    @State private var pull = ScrollPosition(edge: .top)
    @State private var isUp = false
    @State private var screen = VoyageScreen()
    /// The trip in the middle; nil until somebody swiped: the newest.
    @State private var seen: AlbumistID?
    @State private var playing: AlbumistID?
    @State private var showsNeeds = false
    @State private var asksForAccess = VoyageAccessAsk.isDue
    /// The first opening while it lies over the page.
    @State private var story: VoyageStory?
    @Environment(\.accessibilityVoiceOverEnabled) private var speaks
    @Namespace private var zoom

    init(photos: VoyagePhotos = VoyagePhotos()) { _photos = State(initialValue: photos) }

    var body: some View {
        let trips = model.voyageTrips, begins = begins(trips)
        ZStack {
            Color.black.ignoresSafeArea()
            if screen.isMeasured { pages(trips).accessibilityHidden(begins || story != nil) }
            if let story {
                VoyageBeginning(story: story, screen: screen, words: { words(of: $0, trips) }, onSkip: { story.ends() })
                    .ignoresSafeArea()
                    .transition(.opacity)
            } else if begins {
                Color.black.ignoresSafeArea()
            }
        }
        // Not a `task`: an analysis that starts meanwhile does not end it.
        .onChange(of: begins && screen.isMeasured, initial: true) { _, isTime in if isTime { Task { await tells(trips) } } }
        .onChange(of: story?.phase == .over) { _, isOver in
            guard isOver else { return }
            VoyageSwitch.shared.beginningWasSeen()
            withAnimation(.easeInOut(duration: 0.8)) { story = nil }
        }
        .onGeometryChange(for: VoyageScreen.self) { proxy in
            let bars = proxy.safeAreaInsets
            return VoyageScreen(size: CGSize(width: proxy.size.width + bars.leading + bars.trailing, height: proxy.size.height + bars.top + bars.bottom),
                                top: bars.top, foot: bars.bottom)
        } action: { now in
            // A pushed page has another bar for a moment; the photos stay as they are cut.
            guard navigator?.path.isEmpty != false else { return }
            // The bar's own foot is the lowest one seen; what comes on top is a note.
            let foot = screen.isMeasured && screen.size == now.size ? min(screen.foot, now.foot) : now.foot
            screen = VoyageScreen(size: now.size, top: now.top, foot: foot, note: now.foot - foot)
        }
        .toolbar { bar }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .modifier(TripPageFilm(playing: $playing))
        .sheet(isPresented: $showsNeeds) { VoyageNeedsSheet().sheetSize(.short) }
        // Which trips play as a film (`StartTravel`), as on today's start page.
        .task(id: model.startTravelKey) { await model.travel.load(model, for: model.startTravelKey) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { strip.returns() }
            if phase == .background {
                model.startPageLeft()
                earth.sleeps()
                story?.leaves()
            }
            if phase == .active, isUp { earth.wakes() }
        }
        .onDisappear { model.startPageLeft() }
        .onAppear { VoyageAccessAsk.wasSeen(limited: model.access == .limited) }
    }

    // MARK: The photo, and the earth under it

    private func pages(_ trips: [AlbumProposal]) -> some View {
        let height = Double(screen.size.height), sky = VoyageGlobe.Sky(top: screen.top, height: height), isCalm = reduceMotion
        return ZStack {
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    Group {
                        if trips.isEmpty { VoyageFirstDay(screen: screen) } else { sideBySide(trips) }
                    }
                    .frame(width: screen.size.width, height: height)
                    VoyageBelow(earth: earth, screen: screen, sky: sky, isUp: isUp, showsAccess: model.access == .limited && !asksForAccess,
                                onWorld: openWorld, onNeeds: { showsNeeds = true })
                }
            }
            .scrollPosition($pull)
            .scrollTargetBehavior(VoyagePull(height: height))
            .scrollIndicators(.hidden)
            .scrollEdgeEffectHidden(true, for: .all)
            .onScrollGeometryChange(for: Double.self) { Double($0.contentOffset.y + $0.contentInsets.top) } action: { _, way in
                pulled(VoyageRise(height: height, way: way, isCalm: isCalm))
            }
            .accessibilityIdentifier("voyage.pull")
            if !trips.isEmpty {
                VoyageThreadView(strip: strip)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: screen.size.width, height: height)
        .ignoresSafeArea()
        .onChange(of: Standing(height: height, isCalm: isCalm), initial: true) { _, now in
            strip.rise = VoyageRise(height: now.height, way: strip.rise?.way ?? 0, isCalm: now.isCalm)
        }
        .onAppear { earth.moved = { [strip] in strip.spot = $0 } }
        .onChange(of: isUp) { _, up in if up { earth.wakes() } }
        .task(id: Ground(trips: trips.map(\.id), map: model.travel.map.map(ObjectIdentifier.init), width: Double(screen.size.width), height: height, sky: sky,
                         scale: Double(displayScale), highContrast: contrast == .increased, waits: story != nil)) { await drawsEarth(trips, sky) }
    }

    private struct Standing: Equatable {
        var height: Double
        var isCalm: Bool
    }

    /// What the picture of the earth hangs on.
    private struct Ground: Equatable {
        var trips: [AlbumistID]
        var map: ObjectIdentifier?
        var width: Double
        var height: Double
        var sky: VoyageGlobe.Sky
        var scale: Double
        var highContrast: Bool
        /// The first opening needs the graphics chip for itself.
        var waits: Bool
    }

    private func pulled(_ rise: VoyageRise) {
        strip.rise = rise
        let up = rise.share > 0.5
        if up != isUp { isUp = up }
        // The photo is back: the earth stands as it stood, and what turning needs is let go of.
        if rise.way <= 0 { earth.sleeps() }
    }

    /// The photo comes first, then the earth. The places come with the trips' map; without one the middles of the countries stand in after a while.
    private func drawsEarth(_ trips: [AlbumProposal], _ sky: VoyageGlobe.Sky) async {
        earth.opens = openWorld
        guard story == nil else { return }
        // One stands there already: while an analysis finds trip after trip it is not drawn for each of them.
        let wait = earth.still != nil ? 5_000 : model.travel.map == nil && !trips.isEmpty ? 4_000 : 600
        try? await Task.sleep(for: .milliseconds(wait))
        guard !Task.isCancelled else { return }
        await PassportGeography.shared.load(from: model.worldMap, countries: [])
        guard !Task.isCancelled else { return }
        await earth.draw(VoyageEarth.Order(places: model.voyagePlaces(of: trips), countries: model.travelCount.countries.map(\.code).sorted(),
                                           width: Double(screen.size.width), height: Double(screen.size.height), sky: sky, scale: Double(displayScale),
                                           highContrast: contrast == .increased))
        if isUp { earth.wakes() }
    }

    // MARK: The trips side by side

    private func sideBySide(_ trips: [AlbumProposal]) -> some View {
        let ids = trips.map(\.id), middle = seen.flatMap(ids.firstIndex(of:)) ?? trips.count - 1, name = self.name, step = screen.size.width + VoyageRoom.gap
        let near = [0, -1, 1, -2, 2].map { middle + $0 }.filter(trips.indices.contains)
        let loading = Loading(wanted: near.map { VoyagePhotos.Wanted(trip: ids[$0], photos: model.voyagePhotos(of: trips[$0])) }, size: size(name),
                              times: BackOnScreen.shared.times)
        let lying = Lying(pages: ids.map { VoyageStrip.Page(trip: VoyageHash.of($0.rawValue), stand: photos[$0]?.stand) }, room: room(name))
        return ScrollView(.horizontal) {
            LazyHStack(spacing: VoyageRoom.gap) {
                ForEach(Array(trips.enumerated()), id: \.element.id) { index, trip in
                    page(trip, name: name, older: index > 0 ? ids[index - 1] : nil, newer: index < trips.count - 1 ? ids[index + 1] : nil)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
        .scrollPosition(id: $seen)
        .defaultScrollAnchor(.trailing)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .onScrollGeometryChange(for: Double.self) { step > 0 ? $0.contentOffset.x / step : 0 } action: { _, place in strip.place = place }
        .gesture(VoyageFinger(strip: strip))
        // Two fingers together: away from the photo, to the earth. The globe does the same.
        .simultaneousGesture(MagnifyGesture().onEnded { if $0.magnification < 0.8 { goesUp() } })
        .accessibilityIdentifier("voyage.strip")
        .task(id: loading) { await photos.load(loading.wanted, size: loading.size) }
        .onChange(of: lying, initial: true) { _, now in strip.shows(now.pages, in: now.room) }
        // The search behind the magnifier lies over this photo.
        .onChange(of: photos[ids[middle]]?.id, initial: true) { backdrop?.photo = photos[ids[middle]]?.soft }
        .onChange(of: reduceMotion, initial: true) { strip.isCalm = reduceMotion }
        .onChange(of: ids) { old, new in
            // A new trip is there: the thread goes on into it, unless the person looks at another one.
            if seen == old.last { seen = new.last }
        }
    }

    private struct Loading: Equatable {
        var wanted: [VoyagePhotos.Wanted]
        var size: VoyagePhotos.Size
        var times: Int
    }

    private struct Lying: Equatable {
        var pages: [VoyageStrip.Page]
        var room: VoyageRoom
    }

    private func page(_ trip: AlbumProposal, name: VoyageName.Room, older: AlbumistID?, newer: AlbumistID?) -> some View {
        let card = model.proposalCard(for: trip), plays = model.travel.plays(trip.id)
        return VoyagePageView(words: model.tripWords(for: trip, card: card), title: card.title, shown: photos.shown[trip.id],
                              hidesPreview: card.hidesPreview, plays: plays,
                              isLocked: plays && purchases.filmBadge(model.travel.freeFilm(trip.id)).isLocked, screen: screen, name: name,
                              older: older.map { id in { go(to: id) } }, newer: newer.map { id in { go(to: id) } },
                              onOpen: { Navigator.push(.proposal(ProposalRef(trip)), on: navigator) }, onPlay: { playing = trip.id })
    }

    private func go(to trip: AlbumistID) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.5)) { seen = trip }
    }

    /// The name's place. At the largest text sizes the letters stay as large as the screen can carry, on more lines.
    private var name: VoyageName.Room {
        let low = screen.size.height < 740, most = low ? 80.0 : 104, size = min(Double(letters) * (low ? 0.87 : 1), most)
        return VoyageName.Room(size: size, height: size * (typeSize.isAccessibilitySize ? 1.5 : 1.12), lines: typeSize.isAccessibilitySize ? 3 : 2)
    }

    private func size(_ name: VoyageName.Room) -> VoyagePhotos.Size {
        VoyagePhotos.Size(width: screen.size.width, height: screen.size.height, scale: displayScale, words: wordsTop(name) / max(screen.size.height, 1))
    }

    private func wordsTop(_ name: VoyageName.Room) -> Double {
        Double(screen.size.height) - screen.foot - VoyageLook.foot - VoyageLook.button - 10 - 44 - name.height
    }

    private func room(_ name: VoyageName.Room) -> VoyageRoom {
        VoyageRoom(width: screen.size.width, height: screen.size.height, top: screen.top + 14, foot: wordsTop(name) - VoyageLook.air)
    }

    // MARK: The bar

    private func openWorld() { Navigator.push(.world(WorldEntry()), on: navigator) }

    private func goesUp() {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.8)) { pull.scrollTo(y: screen.size.height) }
    }

    @ToolbarContentBuilder
    private var bar: some ToolbarContent {
        // The first opening has the page for itself; the bar keeps its place.
        if story == nil {
            ToolbarItem(placement: .topBarLeading) {
                Button { Navigator.push(.voyage(VoyageEntry(place: .search, zoom: zoom)), on: navigator) } label: { Image(systemName: "magnifyingglass") }
                    .accessibilityLabel(Text(verbatim: "Suchen"))
                    .accessibilityIdentifier("voyage.search")
            }
            .matchedTransitionSource(id: VoyageEntry.source, in: zoom)
            ToolbarItem(placement: .principal) {
                if let first = VoyageNeed.first(of: model.voyageNeeds(asksForAccess: asksForAccess)) {
                    VoyageCapsule(need: first.need, more: first.more) { showsNeeds = true }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                // First to the earth under the photo, from there to the large one.
                Button { if isUp { openWorld() } else { goesUp() } } label: { Image(systemName: "globe.europe.africa") }
                    .accessibilityLabel(Text(verbatim: isUp ? "Weltkugel und Reisepass" : "Zur Weltkugel und zu allem anderen"))
                    .accessibilityIdentifier("voyage.world")
            }
        }
    }
}

// MARK: The first opening

extension VoyageStart {
    /// Once there are trips, never over another page, and not while the first analysis still finds more. For VoiceOver the start page says it all.
    private func begins(_ trips: [AlbumProposal]) -> Bool {
        VoyageSwitch.shared.beginningIsDue && !trips.isEmpty && (model.analysedOnce || !model.analysisRunsOrSettles) && !speaks
            && navigator?.path.isEmpty != false
    }

    private func words(of number: Int, _ trips: [AlbumProposal]) -> VoyageBeginning.Words {
        guard trips.indices.contains(number) else { return .init(place: "", when: "") }
        let words = model.tripWords(for: trips[number], card: model.proposalCard(for: trips[number]))
        return .init(place: words.name, when: words.when)
    }

    private func tells(_ trips: [AlbumProposal]) async {
        guard story == nil, let newest = trips.last else { return }
        let stage = VoyageStage(width: screen.size.width, height: screen.size.height, bar: max(screen.top - 54, 20))
        let made = VoyageStory(stage: stage, isCalm: reduceMotion)
        story = made
        // The start page's own photo comes first, under it: the opening ends with it.
        var waits = 0
        while photos[newest.id] == nil || strip.newest == nil, waits < 80, made.phase != .over {
            waits += 1
            try? await Task.sleep(for: .milliseconds(100))
        }
        if let page = photos[newest.id], let rest = strip.newest, let tale = await model.voyageTale(trips, last: page.id),
           await made.prepares(.init(tale: tale, newest: page, rest: rest, screen: screen.size, scale: displayScale, source: photos.source,
                                     finder: photos.finder)) { return }
        // Nothing to tell with: its two sentences, and the start page.
        while made.phase == .words, made.time < VoyageStory.words { try? await Task.sleep(for: .milliseconds(100)) }
        made.ends()
    }
}

/// A trip's number for the thread: always the same one for the same trip (FNV-1a).
enum VoyageHash {
    static func of(_ text: String) -> UInt64 { text.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 } }
}

/// „Fotos freigeben“ is said on the first three visits only, then it stands under the earth.
enum VoyageAccessAsk {
    static let key = "voyage.accessSeen"
    static var isDue: Bool { UserDefaults.standard.integer(forKey: key) < 3 }

    static func wasSeen(limited: Bool) {
        guard limited, isDue else { return }
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: key) + 1, forKey: key)
    }
}
#endif
