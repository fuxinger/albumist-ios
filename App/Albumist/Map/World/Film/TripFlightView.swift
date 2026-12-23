import MapKit
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// "Reise abspielen" (`TripFlightView`): plays the trip film frame by frame (`FilmPlayer`), keeping `.today` frozen at
/// Build 73 parity (`E30-42`) while layering `.journey`'s solar atmosphere, Metal EDR route line, and Editorial Finale.
struct TripFlightView: View {
    let request: FilmRequest
    let onClose: () -> Void
    let onAgain: () -> Void
    #if DEBUG
    /// What the film notes while it plays (the Mac proof); nil in the app, not in its release build.
    var log: (@MainActor (String) -> Void)?
    /// The film's time after each frame it showed (the Mac proof's film clock); nil in the app.
    var onFrame: (@MainActor (Double) -> Void)?
    #endif
    @State private var player: FilmPlayer?
    @State private var pausedEarly: Double?
    @State private var pausedEarlyFor = 0.0
    @State private var screen: CGSize = .zero
    @State private var clock = FilmWatchClock()
    @State private var watched = false
    @State private var closing = false
    @State private var holdingInspect = false
    @State private var screenTop: CGFloat = 0
    @State private var titlesTop: CGFloat?
    /// The album that opens the film (A185): whether there is one is decided once, as the film begins.
    @State private var book: TravelBookPlayer?
    @State private var bookTask: Task<TravelBookPlayer?, Never>?
    @State private var hasNoBook = false
    /// For the diagnostics report: why there is none.
    @State private var whyNoBook: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ZStack {
            FilmStyle.cover.ignoresSafeArea()
            if let player {
                FilmStage(player: player, onClose: close, onAgain: again)
                    .filmHoldToInspect(
                        enabled: scenePhase == .active && player.flight.edition == .journey
                            && !player.isFinished && player.endButtons < 0.5,
                        isRunning: { player.isRunning },
                        isHolding: $holdingInspect,
                        onPause: { player.pause() },
                        onResume: { if scenePhase == .active { player.resume() } }
                    )
            }
            let activePlan = request.resolvedProfile(reduceMotion: reduceMotion).journeyPlan
            if showsBook {
                if let book { TravelBookOpeningLayer(request: request, book: book) }
            } else if activePlan?.opening == .signature, (player?.flight.opening ?? .signature) == .signature {
                FilmOpeningCard(request: request, player: player)
            } else if activePlan?.opening == .midst, (player?.flight.opening ?? .midst) == .midst {
                FilmMidstCard(request: request, player: player)
            } else {
                FilmTitleCard(request: request, player: player, editorial: (player?.flight.edition ?? edition) == .journey)
            }
            // The combined film opens on its first photo, over the paper (film review 4.12.2026, `FilmColdOpen`).
            if !showsBook, activePlan?.combined == true, activePlan?.beginning != .tightRide, activePlan?.opening == .signature,
               player?.flight.opensOnPhoto ?? true {
                FilmColdOpenLayer(player: player)
            }
            let controls = FilmControls(player: player, pausedEarly: pausedEarly != nil, onEarlyPause: pauseEarly, onClose: close)
            if (player?.flight.edition ?? edition) == .journey {
                controls
                    .opacity(holdingInspect ? 0.18 : 1.0)
                    .animation(.easeOut(duration: 0.2), value: holdingInspect)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            } else {
                controls
            }
            if activePlan?.ending == .lightRun, player == nil {
                FilmEndCard(title: request.title, when: request.when, facts: request.facts, buttons: 1, album: true, onClose: {},
                            onAgain: {}, onBand: { titlesTop = $0 })
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        screen = proxy.size
                        screenTop = proxy.frame(in: .global).minY
                    }
                    .onChange(of: proxy.size) {
                        screen = proxy.size
                        screenTop = proxy.frame(in: .global).minY
                    }
            }
            .ignoresSafeArea()
        }
        // The film is always on the dark satellite map: its buttons and cards are dark too. Like a film in Photos it
        // takes the whole screen: no status bar, and the home indicator fades after a moment.
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task(id: FilmScreen(size: screen, titles: titlesTop)) { await prepare() }
        .task(id: watching) { await watch(watching) }
        // The next time the trip's film begins with the short album.
        .onChange(of: book?.isAtCut == true && book?.problem == nil) { _, begins in
            if begins, let trip = request.tripID { TravelBookSeen.insert(trip) }
        }
        .onChange(of: titlesTop) { _, top in
            player?.lineup.liveTitlesTop = top.map { Double($0 - screenTop) }
        }
        .onChange(of: scenePhase) {
            if scenePhase != .active { player?.pause() }
            // The new film only (E30-42; review 4.12.2026, P44): leaving the app while it is worked out counts as a pause.
            // Today's film is main's: it starts paused only if the app is still away once it is worked out (`prepare`).
            if scenePhase != .active, player == nil, pausedEarly == nil, edition == .journey { pauseEarly() }
        }
        // The first film played, whichever trip and wherever, ends the start page's film offer (A92).
        .onAppear { FilmOfferStore.shared.filmPlayed() }
        .onDisappear {
            player?.stop()
            closeBook()
        }
    }

    // MARK: The album

    /// The album plays, or will in a moment: no title card, no paper.
    private var showsBook: Bool { !hasNoBook && book?.problem == nil && (bookTask != nil || canOpenBook) }

    private var canOpenBook: Bool { request.book != nil && player == nil && !reduceMotion && edition == .journey && TravelBookPlayer.obstacle == nil }

    /// Begins the album right after the tap; the film is worked out behind it.
    private func openBook() -> Task<TravelBookPlayer?, Never>? {
        if let bookTask { return bookTask }
        guard !hasNoBook, canOpenBook, let source = request.book else {
            if !hasNoBook, request.book != nil { whyNoBook = reduceMotion ? "Reduce Motion" : TravelBookPlayer.obstacle }
            hasNoBook = true
            return nil
        }
        let isSeen = request.tripID.map(TravelBookSeen.contains) ?? false
        let made = Task { () -> TravelBookPlayer? in
            guard let asked = await source.request(), !Task.isCancelled else {
                (hasNoBook, whyNoBook) = (true, "no photo")
                return nil
            }
            let made = TravelBookPlayer(asked, version: isSeen ? .short : .long)
            #if DEBUG
            made.log = log
            // The album's time stands in the recording before the film's own.
            made.onFrame = { [weak made] in if made?.isAtCut == false { onFrame?($0 - 60) } }
            #endif
            book = made
            made.start()
            if pausedEarly != nil || scenePhase != .active { made.pause() }
            return made
        }
        bookTask = made
        return made
    }

    private func closeBook() {
        bookTask?.cancel()
        book?.close()
    }

    /// The film that plays (E30-42): the request's; with Reduce Motion always today's calm version, of the request's places
    /// (the new film has no calm version of its own).
    private var edition: FilmEdition { request.resolvedProfile(reduceMotion: reduceMotion).edition }

    /// How far under the screen's middle Apple's map shows the point its camera looks at (`FilmLens.below`): in the middle of
    /// its safe area.
    private static var mapMiddle: Double { Double(insets.top - insets.bottom) / 2 }

    private static var insets: UIEdgeInsets {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.compactMap(\.keyWindow).first?.safeAreaInsets ?? .zero
    }

    private func prepare() async {
        guard player == nil, screen.width > 0, screen.height > 0 else { return }
        let titleSince = CACurrentMediaTime(), opens = openBook()
        var resolved = request.resolvedProfile(reduceMotion: reduceMotion)
        let plan = resolved.journeyPlan
        if plan?.ending == .lightRun, titlesTop == nil {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, player == nil else { return }
        }
        let titles = titlesTop.map { Double($0 - screenTop) }
        let size = screen, calm = reduceMotion, stops = request.stops, home = request.home
        let below = Self.mapMiddle
        let accessibilityText = typeSize.isAccessibilitySize
        let journey = resolved.edition == .journey
        let postcards = journey ? request.postcardLines(count: stops.count) : []
        let passing = plan?.passing ?? []
        let fanCounts = request.fanCounts(plan)
        let postcardLengths = Dictionary(uniqueKeysWithValues: passing.filter { postcards.indices.contains($0) }.map { ($0, postcards[$0].joined().count) })
        let enrichedStops = await FilmLookAroundProbe.enrich(
            stops: stops, passing: passing, highlight: plan?.highlight, enabled: journey && !calm
        )
        let roads = await FilmRoads.between(journey && !calm ? enrichedStops : [], vias: plan?.vias ?? [], home: home)
        let book = await opens?.value, hasBook = await book?.hasBegun() ?? false
        guard !Task.isCancelled, player == nil else { return }
        if hasBook { resolved = resolved.withAlbum() }
        let (flight, supports, shots) = await Task.detached(priority: .userInitiated) { [stops = enrichedStops, resolved] in
            let lens = FilmLens(width: size.width, height: size.height, below: below)
            let flight = resolved.makeFlight(stops: stops, home: home, lens: lens, calm: calm, titles: titles,
                                             postcardLengths: postcardLengths, accessibilityText: accessibilityText, roads: roads)
            let fans = Set(fanCounts.indices.filter { flight.fans($0, photos: fanCounts[$0]) })
            return (flight, journey ? flight.lightSupports() : [], flight.groundShots(fans: fans))
        }.value
        // Closed meanwhile: nothing is taken any more, `close` has cleared the pictures already.
        guard !Task.isCancelled, player == nil, !closing else { return }
        #if DEBUG
        FilmSnapshotGround.shared.log = log
        #endif
        FilmSnapshotGround.shared.take(shots, scale: displayScale, drawn: plan?.mapLook == .drawn)
        if hasBook, let book {
            book.film(TravelBookPlayer.Film(stops: flight.stops.map(\.coordinate), line: flight.albumLine, camera: flight.albumCamera, below: below,
                                            photos: flight.stops.indices.map { request.photos.indices.contains($0) ? request.photos[$0].first : nil },
                                            title: FilmTitleText.parts(title: request.title, when: request.when).name))
        }
        let pixels = CGSize(width: size.width * displayScale, height: size.height * displayScale)
        let tonesLine = plan?.lineTones == true
        let pictures = FilmPictures(ids: request.photos, pixels: pixels, given: request.given, pairs: flight.pairs,
                                    wholeFirst: flight.wholeFirst, secondIDs: plan?.seconds ?? [:],
                                    givenSeconds: request.givenSeconds, passing: flight.passing, readsTones: tonesLine,
                                    coldOpenID: plan?.coldOpenPhoto, givenColdOpen: request.givenColdOpen,
                                    enablesDepth: journey && !calm,
                                    highlightStop: journey ? flight.highlight : nil,
                                    givenMontage: request.givenMontage,
                                    coldOpenTrioIDs: plan?.coldOpenPhotos ?? [],
                                    fanIDs: plan?.fanPhotos ?? [],
                                    finaleIDs: plan?.finalePhotos ?? [:])
        pictures.showcases = FilmShowcaseWanted.all(flight, names: request.shownCaptions(flight).map(\.place), top: Self.insets.top)
        if journey && !calm {
            await pictures.preloadInitialBuffer()
            guard !Task.isCancelled, player == nil, !closing else { return }
        }
        // Making Apple's map takes the screen for a moment: not while a page turns.
        if hasBook { await book?.calm() }
        guard !Task.isCancelled, player == nil, !closing else { return }
        let made = FilmPlayer(title: request.title, when: request.when, facts: flight.counted(request.facts), flight: flight, supports: supports,
                              captions: request.shownCaptions(flight), jumpWords: request.jumpWords(flight), legWords: request.legWords(flight),
                              postcardWords: journey ? request.postcardWords(flight) : [], postcardLines: postcards, pictures: pictures, size: size,
                              titleSince: titleSince + pausedEarlyFor, asked: request.edition, mapLook: plan?.mapLook ?? .satellite)
        #if DEBUG
        made.log = log
        made.onFrame = onFrame
        #endif
        made.map.tonesLine = tonesLine
        made.map.relief = FilmReliefMarkers(flight, shots: shots)
        made.map.relief?.put(on: made.map.view)
        made.lineup.liveTitlesTop = titles
        if let why = whyNoBook ?? book?.problem {
            made.measurement.book = TravelBookMeasurement()
            made.measurement.book?.problem = why
        }
        if hasBook, let book {
            made.book = book
            made.farewell = TravelBookFarewellPlayer(book: book, flight: flight, titlesTop: titles ?? size.height * 0.62)
        }
        if let anchors = plan?.solarAnchors, !anchors.isEmpty {
            made.map.solarTimeline = FilmSolarTimeline(anchors: anchors)
        }
        player = made
        made.start()
        // Paused with the button before, or the app left meanwhile: it starts paused, the title card's time so far kept.
        if let pausedEarly {
            made.pause(at: pausedEarly)
        } else if scenePhase != .active {
            made.pause()
        }
    }

    /// Whether the film plays now: from the tap on (the title card too, until paused with the early button, except while
    /// stalled waiting for the map), then the film itself while it runs; never with the app off screen.
    private var watching: FilmWatching {
        let playing = player.map { $0.isRunning && !$0.isFinished && !$0.waitsForMap } ?? (pausedEarly == nil)
        // The album is not the film yet: closed during it, none of the free films is used (E30-28: „echte Wiedergabe“).
        let begun = !showsBook || book?.isAtCut == true
        return FilmWatching(playing: playing && begun && scenePhase == .active && !closing, finished: player?.isFinished ?? false)
    }

    private func watch(_ state: FilmWatching) async {
        guard let free = request.free, !watched else { return }
        let now = CACurrentMediaTime()
        if state.playing { clock.play(at: now) } else { clock.stop(at: now) }
        while !Task.isCancelled {
            if clock.isDue(at: CACurrentMediaTime(), finished: state.finished) {
                watched = true
                Purchases.shared.claimFilm(free.trip, in: free.trips)
                return
            }
            guard state.playing else { return }
            try? await Task.sleep(for: .seconds(clock.remaining(at: CACurrentMediaTime()) + 0.05))
        }
    }

    /// The pause button before the film is worked out (Anhalten is there from the tap on).
    private func pauseEarly() {
        let now = CACurrentMediaTime()
        if let since = pausedEarly {
            pausedEarlyFor += max(now - since, 0)
            pausedEarly = nil
            book?.resume()
        } else {
            pausedEarly = now
            book?.pause()
        }
    }

    private func close() {
        closing = true
        player?.map.keepMapWarm = false
        player?.stop()
        closeBook()
        FilmWarmMapPool.shared.purge()
        FilmSnapshotGround.shared.clear()
        onClose()
    }

    private func again() {
        player?.map.keepMapWarm = true
        player?.stop()
        closeBook()
        onAgain()
    }
}

/// What the film is worked out for: the screen's size, and where the closing titles' band begins (Fable's idea 9).
private struct FilmScreen: Equatable {
    var size: CGSize
    var titles: CGFloat?
}

/// The map and the layers over it: the map hidden under a photo by a soft wash of the photo's colours, the photo, the
/// cover, then (inside the safe area) the photo's words and the closing titles with their buttons.
private struct FilmStage: View {
    let player: FilmPlayer
    let onClose: () -> Void
    let onAgain: () -> Void

    var body: some View {
        ZStack {
            FilmMapView(map: player.map)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            // The new film's layers (E30-42) only: today's film shows main's layers alone.
            let journey = player.flight.edition == .journey
            if journey {
                FilmAtmosphereLayer(map: player.map)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                FilmLightLayer(map: player.map)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                FilmVeil(player: player)
            }
            FilmBackdropLayer(player: player)
            if journey {
                FilmFinalPhotoLayer(player: player)
                FilmNameScrim(player: player)
                    .ignoresSafeArea()
            }
            FilmPhotoLayer(player: player)
                .ignoresSafeArea()
            if journey {
                FilmStopFanLayer(player: player)
                    .ignoresSafeArea()
                FilmSecondLayer(player: player)
                    .ignoresSafeArea()
                FilmPostcardLayer(player: player)
                    .ignoresSafeArea()
                FilmLineupLayer(player: player)
            }
            TravelBookFarewellLayer(player: player)
            FilmCoverLayer(motion: player.motion)
            FilmCaption(player: player)
            if journey {
                FilmLegLineView(player: player)
                FilmApproachLayer(player: player)
            }
            FilmClosingTitles(player: player, onClose: onClose, onAgain: onAgain)
        }
    }
}

private struct FilmMapView: UIViewRepresentable {
    let map: FilmMap

    func makeUIView(context: Context) -> MKMapView { map.view }

    func updateUIView(_ view: MKMapView, context: Context) {}
}

/// The Metal EDR light line over the map (`FilmLightView`), under the photo and the titles.
private struct FilmLightLayer: UIViewRepresentable {
    let map: FilmMap

    func makeUIView(context: Context) -> FilmLightView { map.light }

    func updateUIView(_ view: FilmLightView, context: Context) {}
}

/// What hides the map while a photo fills the screen, faded in before the photo reaches Apple's logo and out after it
/// left it (`FilmFrame.mapDim`, blind check 6, M5): the photo's own colours, soft (`FilmPictures.soft`), so the photo
/// seems to flow out over the map; black only while its photo has not come. The fifth recording (M3): black, the map
/// went dark around the growing photo like a flash, five times a film.
/// Leaf backdrop view (`H3`): observes only `activePhotoStop` + `motion.mapDim` so `FilmStage.body` never re-evaluates
/// on 60-Hz `photo.scale` ticks.
private struct FilmBackdropLayer: View {
    let player: FilmPlayer

    var body: some View {
        let usesOrbitFan = player.activePhotoStop.map { player.usesOrbitFan(for: $0) } ?? false
        let dim = usesOrbitFan ? 0 : player.motion.mapDim
        if dim > 0 {
            let image = player.activePhotoStop.flatMap { player.pictures.soft[$0] }
            Color.black
                .overlay {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .interpolation(.high)
                            .accessibilityIgnoresInvertColors()
                            .scaledToFill()
                    }
                }
                .clipped()
                .opacity(dim)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct FilmCoverLayer: View {
    let motion: FilmMotion

    var body: some View {
        if motion.cover > 0 {
            FilmStyle.cover.opacity(motion.cover)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
