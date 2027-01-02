#if ALBUMIST_OWNER
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistEngine

/// The new start page (A299, draft A289 part VI): one trip, one photo, one name, and the silk thread that leads from trip to trip and ends in the
/// newest. A swipe leads through time, the magnifier to the search. Pulled up, the earth rises, and under it stands everything else.
///
/// From the back to the front: the photos, all drawn by the graphics chip; the pages with their words and buttons, which move as the iPhone moves
/// pages; and the thread over everything. The first opening uses the same two layers, so it ends in the page without a break.
struct VoyageStart: View {
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(VoyageBackdrop.self) private var backdrop: VoyageBackdrop?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var speaks
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .largeTitle) private var letters: CGFloat = 92
    @State private var canvas = VoyageCanvas()
    @State private var photos: VoyagePhotos
    @State private var strip = VoyageStrip()
    @State private var earth = VoyageEarth()
    /// The page with the photo and, under it, the one with the earth.
    @State private var pull = ScrollPosition(edge: .top)
    @State private var isUp = false
    /// The screen as the page finds it, without a note.
    @State private var bare = VoyageScreen()
    /// The trip in the middle; nil until somebody swiped: the newest.
    @State private var seen: AlbumistID?
    @State private var playing: AlbumistID?
    @State private var showsNeeds = false
    @State private var asksForAccess = VoyageAccessAsk.isDue
    /// The first opening while it has the two layers.
    @State private var story: VoyageStory?
    /// It has just gone on to its end, and the page comes piece by piece (`VoyageComes`): so long after it the bar's buttons do.
    @State private var late: Double?
    @Namespace private var zoom

    private var screen: VoyageScreen { bare.under(foot: backdrop?.foot ?? 0) }

    /// Where the words stand. At the largest text sizes the letters stay as large as the screen can carry, on more lines.
    private var plan: VoyagePlan {
        let isLow = screen.size.height < 740
        return VoyagePlan(screen, letters: min(Double(letters) * (isLow ? 0.87 : 1), isLow ? 80 : 104), isLarge: typeSize.isAccessibilitySize)
    }

    init(photos: VoyagePhotos = VoyagePhotos()) { _photos = State(initialValue: photos) }

    var body: some View {
        let trips = model.voyageTrips, begins = begins(trips), isTold = begins || story != nil
        ZStack {
            // A pushed page has another bar for a moment; the photos stay as they are cut.
            VoyageMeasure(screen: $bare, holds: navigator?.path.isEmpty == false)
            Color.black
                .overlay { if screen.isMeasured { layers(trips, isTold: isTold) } }
                .ignoresSafeArea()
        }
        .task {
            await canvas.begins()
            canvas.silk.map { strip.stands(on: $0) }
        }
        // Not a `task`: an analysis that starts meanwhile does not end it.
        .onChange(of: begins && screen.isMeasured, initial: true) { _, isTime in if isTime { Task { await tells(trips) } } }
        .onChange(of: story?.phase == .over) { _, isOver in if isOver { wasTold(story) } }
        .onChange(of: backdrop?.wanted, initial: true) { _, trip in if let trip { fetches(trip) } }
        .onChange(of: seen) { turnsTheEarth() }
        .toolbar { if isTold { away } else { bar } }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .modifier(TripPageFilm(playing: $playing))
        .sheet(isPresented: $showsNeeds) { VoyageNeedsSheet().sheetSize(.short) }
        // Which trips play as a film (`StartTravel`), as on today's start page.
        .task(id: model.startTravelKey) { await model.travel.load(model, for: model.startTravelKey) }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                strip.returns()
                earth.wakes()
            case .background:
                model.startPageLeft()
                earth.sleeps()
                story?.leaves()
            default: break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in earth.sleeps() }
        .onDisappear {
            model.startPageLeft()
            earth.sleeps()
        }
        .onAppear {
            VoyageAccessAsk.wasSeen(limited: model.access == .limited)
            strip.returns()
            earth.wakes()
        }
    }

    @ViewBuilder
    private func layers(_ trips: [AlbumProposal], isTold: Bool) -> some View {
        // Until the first opening begins the page is dark.
        let isDark = isTold && story == nil, comes = story?.isComing == true
        ZStack {
            if let silk = canvas.silk { VoyageFloorView(silk: silk).opacity(isDark ? 0 : 1) }
            pages(trips, isTold: isTold)
                .opacity(isTold && !comes ? 0 : 1)
                .animation(.easeOut(duration: 0.3), value: isTold && !comes)
                .environment(\.voyageTelling, .init(isOn: isTold && !comes, isWhole: comes || late != nil))
                .allowsHitTesting(!isTold)
                .accessibilityHidden(isTold)
            if let silk = canvas.silk { VoyageSilkView(silk: silk).opacity(isDark ? 0 : 1) }
            VoyageTilt(strip: strip, mayMove: !isTold && !isUp && !reduceMotion && !typeSize.isAccessibilitySize && navigator?.path.isEmpty != false)
            if let story { VoyageBeginning(story: story, screen: screen, words: { words(of: $0, trips) }, onSkip: { story.ends() }).transition(.opacity) }
        }
    }

    // MARK: The photo, and the earth under it

    private func pages(_ trips: [AlbumProposal], isTold: Bool) -> some View {
        let height = Double(screen.size.height), sky = VoyageGlobe.Sky(top: screen.clock, height: height), isCalm = reduceMotion
        return ScrollView(.vertical) {
            VStack(spacing: 0) {
                Group {
                    if trips.isEmpty { VoyageFirstDay(screen: screen) } else { sideBySide(trips, isTold: isTold) }
                }
                .frame(width: screen.size.width, height: height)
                VoyageBelow(earth: earth, screen: screen, sky: sky, isUp: isUp, showsAccess: model.access == .limited && !asksForAccess, trips: trips.count,
                            onWorld: openWorld, onNeeds: { showsNeeds = true })
                    .modifier(VoyageComes(turn: .rest))
            }
        }
        .scrollPosition($pull)
        .scrollTargetBehavior(VoyagePull(height: height))
        .scrollIndicators(.hidden)
        .scrollEdgeEffectHidden(true, for: .all)
        .onScrollGeometryChange(for: Double.self) { Double($0.contentOffset.y + $0.contentInsets.top) } action: { _, way in
            pulled(VoyageRise(height: height, way: way, isCalm: isCalm, rim: sky.rim))
        }
        .accessibilityIdentifier("voyage.pull")
        .frame(width: screen.size.width, height: height)
        .onChange(of: Standing(height: height, isCalm: isCalm, rim: sky.rim), initial: true) { _, now in
            strip.rise = VoyageRise(height: now.height, way: strip.rise?.way ?? 0, isCalm: now.isCalm, rim: now.rim)
            strip.isCalm = now.isCalm
        }
        .onChange(of: trips.isEmpty, initial: true) { _, isEmpty in
            guard isEmpty else { return }
            strip.shows([], in: plan.room)
            backdrop?.photo = nil
        }
        .onAppear { earth.moved = { [strip] in strip.ground = $0 } }
        .task(id: Ground(trips: trips.map(\.id), map: model.travel.map.map(ObjectIdentifier.init), width: Double(screen.size.width), height: height, sky: sky,
                         scale: Double(displayScale), highContrast: contrast == .increased, isCalm: isCalm, waits: story != nil)) {
            await drawsEarth(trips, sky)
        }
    }

    private struct Standing: Equatable {
        var height: Double
        var isCalm: Bool
        var rim: Double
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
        var isCalm: Bool
        /// The first opening needs the graphics chip for itself.
        var waits: Bool
    }

    private func pulled(_ rise: VoyageRise) {
        if rise.way > 0, strip.rise?.way ?? 0 <= 0 { turnsTheEarth() }
        // The photo is down at its place: one feels it, softly.
        if rise.share > 0.97, strip.rise?.share ?? 1 <= 0.97 { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5) }
        strip.rise = rise
        earth.rises(to: rise.share)
        let up = rise.share > 0.5
        if up != isUp { isUp = up }
    }

    /// To where this photo's trip was: at the photo's foot once it rests, else as the page is pulled up.
    private func turnsTheEarth() {
        let trips = model.voyageTrips
        earth.goal = trips.first { $0.id == seen }?.id ?? trips.last?.id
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
        await earth.draw(VoyageEarth.Order(stops: model.voyageStops(of: trips), countries: model.travelCount.countries.map(\.code).sorted(),
                                           room: VoyageGrasp.Room(screen), sky: sky, scale: Double(displayScale),
                                           highContrast: contrast == .increased, isCalm: reduceMotion))
        turnsTheEarth()
    }

    // MARK: The trips side by side

    private func sideBySide(_ trips: [AlbumProposal], isTold: Bool) -> some View {
        let ids = trips.map(\.id), hashes = ids.map { VoyageHash.of($0.rawValue) }, plan = plan, step = plan.room.step
        let middle = seen.flatMap(ids.firstIndex(of:)) ?? trips.count - 1
        let near = [0, -1, 1, -2, 2].map { middle + $0 }.filter(trips.indices.contains)
        let loading = Loading(wanted: near.map { number in
            VoyagePhotos.Wanted(trip: ids[number], photos: model.voyagePhotos(of: trips[number]), lies: VoyageLies(number, of: hashes, in: plan.room),
                                stage: isTold && number == trips.count - 1 ? stage : nil)
        }, size: .init(room: plan.room, scale: displayScale, words: plan.words, isStrong: contrast == .increased), times: BackOnScreen.shared.times)
        let lying = Lying(pages: zip(ids, hashes).map { id, trip in
            VoyageStrip.Page(trip: trip, photo: photos[id], isBare: photos.shown[id]?.isBare ?? false)
        }, room: plan.room)
        return ScrollView(.horizontal) {
            LazyHStack(spacing: VoyageRoom.gap) {
                ForEach(Array(trips.enumerated()), id: \.element.id) { index, trip in
                    page(trip, plan, older: index > 0 ? ids[index - 1] : nil, newer: index < trips.count - 1 ? ids[index + 1] : nil)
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
        .onScrollPhaseChange { [strip] _, phase in strip.isSwiped = phase != .idle }
        // The thread has the next photo: one feels it, softly. Not when a new trip comes by itself.
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.5), trigger: middle) { [strip] _, _ in strip.isSwiped }
        // Two fingers together: away from the photo, to the earth. The globe does the same.
        .background(VoyageFingers(strip: strip, step: Double(step), isCalm: reduceMotion))
        .accessibilityIdentifier("voyage.strip")
        .task(id: loading) { await photos.load(loading.wanted, size: loading.size) }
        .onChange(of: lying, initial: true) { _, now in strip.shows(now.pages, in: now.room) }
        // The search behind the magnifier lies over this photo.
        .onChange(of: photos[ids[middle]]?.name, initial: true) { backdrop?.photo = photos[ids[middle]]?.soft }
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

    private func page(_ trip: AlbumProposal, _ plan: VoyagePlan, older: AlbumistID?, newer: AlbumistID?) -> some View {
        let card = model.proposalCard(for: trip), plays = model.travel.plays(trip.id)
        return VoyagePageView(words: model.tripWords(for: trip, card: card), title: card.title, shown: photos.shown[trip.id],
                              hidesPreview: card.hidesPreview, plays: plays,
                              isLocked: plays && purchases.filmBadge(model.travel.freeFilm(trip.id)).isLocked, screen: screen, plan: plan,
                              older: older.map { id in { go(to: id) } }, newer: newer.map { id in { go(to: id) } },
                              onOpen: { Navigator.push(.proposal(ProposalRef(trip)), on: navigator) }, onPlay: { playing = trip.id })
    }

    private func go(to trip: AlbumistID) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.5)) { seen = trip }
    }

    /// „Zeig mir Rom“ (`VoyageHits`): while the search closes the page is dark and goes over to that trip, and then the thread fetches its photo.
    private func fetches(_ trip: AlbumistID) {
        backdrop?.wanted = nil
        guard model.voyageTrips.contains(where: { $0.id == trip }) else { return }
        strip.holds()
        withTransaction(Transaction(animation: nil)) {
            seen = trip
            pull.scrollTo(edge: .top)
        }
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            strip.fetches()
        }
    }
}

// MARK: The bar

extension VoyageStart {
    private func openWorld() { Navigator.push(.world(WorldEntry()), on: navigator) }

    private func goesUp() {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.8)) { pull.scrollTo(y: screen.size.height) }
    }

    @ToolbarContentBuilder
    private var bar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            VoyageRound { Navigator.push(.voyage(VoyageEntry(place: .search, zoom: zoom)), on: navigator) } sign: {
                Image(systemName: "magnifyingglass").font(.system(size: 18)).imageScale(.medium)
            }
            .accessibilityLabel(Text(verbatim: "Suchen"))
            .accessibilityShowsLargeContentViewer { Label { Text(verbatim: "Suchen") } icon: { Image(systemName: "magnifyingglass") } }
            .accessibilityIdentifier("voyage.search")
            .modifier(VoyageComesLast(after: late))
        }
        .sharedBackgroundVisibility(.hidden)
        .matchedTransitionSource(id: VoyageEntry.source, in: zoom)
        ToolbarItem(placement: .principal) {
            if let first = VoyageNeed.first(of: model.voyageNeeds(asksForAccess: asksForAccess)) {
                VoyageCapsule(need: first.need, more: first.more) { showsNeeds = true }.modifier(VoyageComesLast(after: late))
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            // First to the earth under the photo, from there to the large one.
            VoyageRound { if isUp { openWorld() } else { goesUp() } } sign: { VoyageSmallEarth(picture: earth.small) }
                .accessibilityLabel(Text(verbatim: isUp ? "Weltkugel und Reisepass" : "Zur Weltkugel und zu allem anderen"))
                .accessibilityShowsLargeContentViewer { Label { Text(verbatim: "Weltkugel") } icon: { Image(systemName: "globe.europe.africa") } }
                .accessibilityIdentifier("voyage.world")
                .modifier(VoyageComesLast(after: late))
        }
        .sharedBackgroundVisibility(.hidden)
    }

    /// The first opening has the page for itself. Its way out stands in the bar too: so the bar keeps its height, and the thread its place at the end.
    private var away: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) { VoyageAway(isThere: story?.showsWayOut == true && story?.isComing != true) { story?.ends() } }
            .sharedBackgroundVisibility(.hidden)
    }
}

// MARK: The first opening

extension VoyageStart {
    /// Where its photos stand.
    private var stage: VoyageStage { VoyageStage(width: screen.size.width, height: screen.size.height) }

    /// Once there are trips, never over another page, and not while the first analysis still finds more. For VoiceOver the start page says it all.
    private func begins(_ trips: [AlbumProposal]) -> Bool {
        VoyageSwitch.shared.beginningIsDue && !trips.isEmpty && (model.analysedOnce || !model.analysisRunsOrSettles) && !speaks
            && navigator?.path.isEmpty != false && !canvas.isMissing
    }

    private func words(of number: Int, _ trips: [AlbumProposal]) -> VoyageCaption.Words {
        guard trips.indices.contains(number) else { return .init(place: "", when: "") }
        let words = model.tripWords(for: trips[number], card: model.proposalCard(for: trips[number]))
        return .init(place: words.name, when: words.when)
    }

    private func tells(_ trips: [AlbumProposal]) async {
        await canvas.begins()
        guard story == nil, let newest = trips.last, let silk = canvas.silk else { return }
        strip.waits = true
        let made = VoyageStory(stage: stage, isCalm: reduceMotion, on: silk)
        story = made
        // The start page's own photo comes first: the opening ends with it.
        var waits = 0
        while photos[newest.id]?.cut.onStage == nil, Double(waits) < VoyageStory.patience * 5, made.phase != .over {
            waits += 1
            try? await Task.sleep(for: .milliseconds(100))
        }
        if let page = photos[newest.id], let tale = await model.voyageTale(trips, last: page.id) {
            let caption = VoyageCaption(stage: made.stage, large: Double(letters) / 92)
            let wide = Dictionary(tale.photos.map { ($0.id, caption.half($0, of: tale, words(of: $0.trip, trips))) }, uniquingKeysWith: max)
            var order = VoyageStory.Order(tale: tale, page: page, words: wide, scale: displayScale, source: photos.source, finder: photos.finder)
            for case .again(let old, let new, _) in tale.parts { order.years = caption.years(old, new) }
            if await made.prepares(order) { return }
        }
        // Nothing to tell with: its two sentences, and the start page.
        while made.phase == .words, made.time < VoyageFilm.words { try? await Task.sleep(for: .milliseconds(100)) }
        made.ends()
    }

    /// It is over: its last picture is the page's own, and the page's words come. Whoever left it early sees the photo arrive.
    private func wasTold(_ told: VoyageStory?) {
        VoyageSwitch.shared.beginningWasSeen()
        if let told, told.isWhole { late = VoyageComes.Turn.rest.rawValue - told.ahead }
        strip.takesOver(arriving: late == nil)
        withAnimation(.easeInOut(duration: 0.8)) { story = nil }
        Task {
            try? await Task.sleep(for: .seconds(VoyageComes.all + 0.5))
            late = nil
        }
    }
}
#endif
