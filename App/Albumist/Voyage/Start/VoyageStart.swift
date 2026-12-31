#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore
import AlbumistEngine

/// The new start page (A299, draft A289 part VI): one trip, one photo, one name, and the silk thread that leads from trip to trip and ends in the
/// newest. A swipe leads through time, the globe to the world, and behind the magnifier lies everything else.
struct VoyageStart: View {
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(VoyageBackdrop.self) private var backdrop: VoyageBackdrop?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .largeTitle) private var letters: CGFloat = 92
    @State private var photos: VoyagePhotos
    @State private var strip = VoyageStrip()
    @State private var screen = VoyageScreen()
    /// The trip in the middle; nil until somebody swiped: the newest.
    @State private var seen: AlbumistID?
    @State private var playing: AlbumistID?
    @State private var showsNeeds = false
    @State private var asksForAccess = VoyageAccessAsk.isDue
    @Namespace private var zoom

    init(photos: VoyagePhotos = VoyagePhotos()) { _photos = State(initialValue: photos) }

    var body: some View {
        let trips = model.voyageTrips
        ZStack {
            Color.black.ignoresSafeArea()
            if trips.isEmpty {
                VoyageFirstDay()
            } else if screen.isMeasured {
                sideBySide(trips)
            }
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
        .sheet(isPresented: $showsNeeds) { VoyageNeedsSheet() }
        // Which trips play as a film (`StartTravel`), as on today's start page.
        .task(id: model.startTravelKey) { await model.travel.load(model, for: model.startTravelKey) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { strip.returns() }
            if phase == .background { model.startPageLeft() }
        }
        .onDisappear { model.startPageLeft() }
        .onAppear { VoyageAccessAsk.wasSeen(limited: model.access == .limited) }
    }

    // MARK: The trips side by side

    private func sideBySide(_ trips: [AlbumProposal]) -> some View {
        let ids = trips.map(\.id), middle = seen.flatMap(ids.firstIndex(of:)) ?? trips.count - 1, name = self.name, step = screen.size.width + VoyageRoom.gap
        let near = [0, -1, 1, -2, 2].map { middle + $0 }.filter(trips.indices.contains)
        let loading = Loading(wanted: near.map { VoyagePhotos.Wanted(trip: ids[$0], photos: model.voyagePhotos(of: trips[$0])) }, size: size(name),
                              times: BackOnScreen.shared.times)
        let lying = Lying(pages: ids.map { VoyageStrip.Page(trip: VoyageHash.of($0.rawValue), faces: photos[$0]?.faces) }, room: room(name))
        return ZStack {
            ScrollView(.horizontal) {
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
            // Two fingers together: away from the photo, to the world. The globe does the same.
            .simultaneousGesture(MagnifyGesture().onEnded { if $0.magnification < 0.8 { openWorld() } })
            .accessibilityIdentifier("voyage.strip")
            VoyageThreadView(strip: strip)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(width: screen.size.width, height: screen.size.height)
        .ignoresSafeArea()
        .task(id: loading) { await photos.load(loading.wanted, size: loading.size) }
        .onChange(of: lying, initial: true) { _, now in strip.shows(now.pages, in: now.room) }
        // The page behind the magnifier lies over this photo.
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

    @ToolbarContentBuilder
    private var bar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { Navigator.push(.voyage(VoyageEntry(place: .behind, zoom: zoom)), on: navigator) } label: { Image(systemName: "magnifyingglass") }
                .accessibilityLabel(Text(verbatim: "Suche, Alben und Einstellungen"))
                .accessibilityIdentifier("voyage.behind")
        }
        .matchedTransitionSource(id: VoyageEntry.source, in: zoom)
        ToolbarItem(placement: .principal) {
            if let first = VoyageNeed.first(of: model.voyageNeeds(asksForAccess: asksForAccess)) {
                VoyageCapsule(need: first.need, more: first.more) { showsNeeds = true }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(action: openWorld) { Image(systemName: "globe.europe.africa") }
                .accessibilityLabel(Text(verbatim: "Weltkugel und Reisepass"))
                .accessibilityIdentifier("voyage.world")
        }
    }
}

/// A trip's number for the thread: always the same one for the same trip (FNV-1a).
enum VoyageHash {
    static func of(_ text: String) -> UInt64 { text.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 } }
}

/// „Fotos freigeben“ is said on the first three visits only, then it stays behind the magnifier.
enum VoyageAccessAsk {
    static let key = "voyage.accessSeen"
    static var isDue: Bool { UserDefaults.standard.integer(forKey: key) < 3 }

    static func wasSeen(limited: Bool) {
        guard limited, isDue else { return }
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: key) + 1, forKey: key)
    }
}
#endif
