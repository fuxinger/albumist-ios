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
    /// "Nochmal" was tapped: map and ground stay for the same film.
    @State private var playsAgain = false
    /// Its number among the films the ground was made for (`FilmSnapshotGround.film`).
    @State private var film: Int?
    /// The app's memory before anything of the film was there.
    @State private var before: FilmMemoryMeasurement.Reading?
    @State private var holdingInspect = false
    @State private var screenTop: CGFloat = 0
    @State private var titlesTop: CGFloat?
    /// The album that opens the film (A185).
    @State private var album = TravelBookBeginning()
    /// The film's sound (E30-146).
    @State private var sound = FilmSoundPlayer()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The trip as a picture, from the closing titles (A68); not where a check plays the film, nor without the app's model.
    @State private var sharesPicture = false
    @Environment(AppModel.self) private var model: AppModel?

    var body: some View {
        ZStack {
            FilmStyle.cover.opacity(request.stage?.isLeaving == true ? 0 : 1).ignoresSafeArea()
            if let player {
                FilmStage(player: player, onShare: share, onClose: close, onAgain: again, stage: request.stage)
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
                if let book = album.book { TravelBookOpeningLayer(request: request, book: book) }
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
            TravelBookStillLayer(stage: request.stage)
            let controls = FilmControls(player: player, pausedEarly: pausedEarly != nil, onEarlyPause: pauseEarly, onClose: close, sound: sound)
            if (player?.flight.edition ?? edition) == .journey {
                controls
                    .opacity(holdingInspect ? 0.18 : 1.0)
                    .animation(.easeOut(duration: 0.2), value: holdingInspect)
                    .modifier(TravelBookStageButtons(stage: request.stage))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            } else {
                controls
            }
            if activePlan?.ending == .lightRun, player == nil {
                FilmEndCard(title: request.title, when: request.when, facts: request.facts, buttons: 1, album: true, onShare: share, onClose: {},
                            onAgain: {}, onBand: { titlesTop = $0 })
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .background { FilmScreenReader(size: $screen, top: $screenTop).ignoresSafeArea() }
        // The film is always on the dark satellite map: its buttons and cards are dark too. Like a film in Photos it
        // takes the whole screen: no status bar, and the home indicator fades after a moment.
        .environment(\.colorScheme, .dark)
        // From the start page's stage it lies over the page unseen until the album goes over into it (A204).
        .modifier(TravelBookStageScreen(stage: request.stage, close: close))
        .persistentSystemOverlays(.hidden)
        .keepsScreenAwake(while: player.map { $0.isRunning && !$0.isFinished } ?? false)
        .task(id: FilmScreen(size: screen, titles: titlesTop)) { await prepare() }
        .task(id: watching) { await watch(watching) }
        // The next time the trip's film begins with the short album, unless this one was closed before it was over.
        .onChange(of: album.hasPlayed) { _, begins in
            if begins, !closing, !request.isCheck, let trip = request.tripID { TravelBookSeen.insert(trip) }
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
        .onAppear { if !request.isCheck { FilmOfferStore.shared.filmPlayed() } }
        .onAppear { sound.begin(request, album: album) { standStill() } }
        .onDisappear { sound.end() }
        .onAppear { AppStateReporter.shared.film(appears: true) }
        .onDisappear { AppStateReporter.shared.film(appears: false) }
        .onDisappear {
            player?.stop()
            album.close()
            #if ALBUMIST_OWNER
            if let player { request.check?.ended(player.measurement) }
            #endif
            leave()
        }
        #if ALBUMIST_OWNER
        .onChange(of: player?.isFinished) { if let player, player.isFinished { request.check?.ended(player.measurement) } }
        #endif
        .sheet(isPresented: $sharesPicture) { if let trip = request.tripID { TripShareSheet(trip: trip).sheetSize(.page) } }
    }

    private var showsBook: Bool { album.isShown(before: player == nil, of: request, calm: reduceMotion) }

    /// The film that plays (E30-42): the request's; with Reduce Motion always today's calm version, of the request's places
    /// (the new film has no calm version of its own).
    private var edition: FilmEdition { request.resolvedProfile(reduceMotion: reduceMotion).edition }

    /// How far under the screen's middle Apple's map shows the point its camera looks at (`FilmLens.below`): in the middle of
    /// its safe area.
    private static var mapMiddle: Double { Double(insets.top - insets.bottom) / 2 }

    private func prepare() async {
        guard player == nil, screen.width > 0, screen.height > 0 else { return }
        await request.stage?.stood()
        if before == nil { before = FilmMemory.reading() }
        let titleSince = CACurrentMediaTime()
        openAlbum()
        let resolved = request.resolvedProfile(reduceMotion: reduceMotion)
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
        // One after the other: where the film lands depends on what Apple has of a place's streets in 3D, and the roads are asked for
        // between these points (Z473, Z474). That is one question of 0.65 s at most.
        let enrichedStops = await FilmLookAroundProbe.enrich(
            stops: stops, passing: passing, highlight: plan?.highlight, enabled: journey && !calm
        )
        let landings = journey && !calm ? plan?.landings(enrichedStops) : nil
        let roads = if let own = request.ownRoads { own } else {
            await FilmRoads.between(landings, seen: plan?.seen ?? [], homes: request.homes)
        }
        let book = await album.begun()
        guard !Task.isCancelled, player == nil else { return }
        let filmed = book == nil ? resolved : resolved.withAlbum()
        let (flight, supports, shots) = await Task.detached(priority: .userInitiated) { [stops = enrichedStops] in
            let lens = FilmLens(width: size.width, height: size.height, below: below)
            let flight = filmed.makeFlight(stops: stops, home: home, lens: lens, calm: calm, titles: titles,
                                           postcardLengths: postcardLengths, accessibilityText: accessibilityText, roads: roads)
            let fans = Set(fanCounts.indices.filter { flight.fans($0, photos: fanCounts[$0]) })
            return (flight, journey ? flight.lightSupports() : [], flight.groundShots(fans: fans))
        }.value
        // Closed meanwhile: nothing is taken any more, `close` has cleared the pictures already.
        guard !Task.isCancelled, player == nil, !closing else { return }
        #if DEBUG
        FilmSnapshotGround.shared.log = log
        #endif
        FilmSnapshotGround.shared.take(request.asksForOwnGround ? [] : shots, scale: displayScale, drawn: plan?.mapLook == .drawn)
        film = FilmSnapshotGround.shared.film
        book?.film(flight, below: below, of: request)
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
        if journey && !calm { await pictures.preloadInitialBuffer() }
        // Making Apple's map takes the screen for a moment: not while a page turns.
        await book?.calm()
        guard !Task.isCancelled, player == nil, !closing else {
            // Closed meanwhile: only the film's player stops its pictures, and there is none (second check of 23.12.2026: two photos were
            // still taken apart, and the depth model stayed in memory until the next film was over).
            pictures.stopAll()
            return
        }
        FilmGauge.makeRoom()
        let made = FilmPlayer(title: request.title, when: request.when, facts: flight.counted(request.facts), flight: flight, supports: supports,
                              captions: request.shownCaptions(flight), jumpWords: request.jumpWords(flight), legWords: request.legWords(flight),
                              postcardWords: journey ? request.postcardWords(flight) : [], postcardLines: postcards, pictures: pictures, size: size,
                              titleSince: titleSince + pausedEarlyFor, asked: request.edition, mapLook: plan?.mapLook ?? .satellite)
        #if DEBUG
        made.log = log
        made.onFrame = onFrame
        #endif
        made.gauge.opened(before)
        made.map.tonesLine = tonesLine
        made.map.relief = FilmReliefMarkers(flight, shots: shots)
        made.map.relief?.put(on: made.map.view)
        made.lineup.liveTitlesTop = titles
        album.join(made, titlesTop: titles ?? size.height * 0.62)
        if let anchors = plan?.solarAnchors, !anchors.isEmpty {
            made.map.solarTimeline = FilmSolarTimeline(anchors: anchors)
        }
        sound.join(made)
        #if ALBUMIST_OWNER
        made.goOnOwnWorld(request, fanCounts: fanCounts)
        request.check?.plays(made)
        #endif
        player = made
        begin(made)
    }

    private func begin(_ made: FilmPlayer) {
        made.start()
        // Paused with the button before, or the app left meanwhile: it starts paused, the title card's time so far kept.
        if let pausedEarly {
            made.pause(at: pausedEarly)
        } else if scenePhase != .active {
            made.pause()
        }
    }

    /// Right after the tap; the film is worked out behind it.
    private func openAlbum() {
        #if DEBUG
        (album.log, album.onFrame) = (log, onFrame)
        #endif
        // Notification centre, Siri or a call lies over the app as the film comes: a pause like the one for leaving it, with
        // „Fortsetzen“. Held without one, nothing let the album go on, and the screen stayed dark (Z513).
        if scenePhase != .active, pausedEarly == nil, edition == .journey { pauseEarly() }
        album.open(request, calm: reduceMotion, isPaused: pausedEarly != nil)
    }

    /// Whether the film plays now: from the tap on (the title card too, until paused with the early button, except while
    /// stalled waiting for the map), then the film itself while it runs; never with the app off screen.
    private var watching: FilmWatching {
        let playing = player.map { $0.isRunning && !$0.isFinished && !$0.waitsForMap } ?? (pausedEarly == nil)
        // The album is not the film yet: closed during it, none of the free films is used (E30-28: „echte Wiedergabe“). Nor are
        // the clouds of a skipped album while the film is worked out and its map warms up (Z514).
        // Nor is the still album that lies there first without motion (finding Z624).
        let begun = (!showsBook || album.book?.isAtCut == true && player?.isWarm == true) && (request.stage?.standing ?? 0) < 1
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
            album.isPaused = false
        } else {
            pausedEarly = now
            album.isPaused = true
        }
    }
}

extension TripFlightView {
    private var share: (() -> Void)? { model == nil || request.tripID == nil || request.isCheck ? nil : { sharesPicture = true } }

    private static var insets: UIEdgeInsets {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.compactMap(\.keyWindow).first?.safeAreaInsets ?? .zero
    }

    /// The whole film once more, as at the first time, with the whole album (E30-147).
    private func again() {
        if let trip = request.tripID { TravelBookSeen.forget(trip) }
        sound.end()
        player?.map.keepMapWarm = true
        player?.stop()
        album.close()
        playsAgain = true
        onAgain()
    }

    /// What only a film needs. The ground may be the next film's already.
    private func leave() {
        let ended = film
        func letGo() {
            FilmWarmMapPool.shared.purge()
            if ended == FilmSnapshotGround.shared.film { FilmSnapshotGround.shared.rest() }
        }
        // Closed by a notification, Siri or VoiceOver's gesture, not by the X: up to 240 MB of the ground stayed (finding Z618).
        guard playsAgain else { return letGo() }
        // „Nochmal“: the next film stands already and goes on with what this one had. Not where the purchase sheet came instead and
        // this one was closed from outside after it: nobody needs its ground any more (BEFUNDE Z793).
        Task { if !AppStateReporter.shared.states.showsAFilm { letGo() } }
    }

    /// A call, or headphones pulled out: the film waits until the user lets it go on.
    private func standStill() {
        if let player { player.pause() } else if pausedEarly == nil { pauseEarly() }
    }

    private func close() {
        closing = true
        sound.end()
        // Back to the start page's stage first; this comes again once the page lies there.
        if let stage = request.stage, !stage.isClosed { return stage.close(player, book: album.book) { close() } }
        player?.map.keepMapWarm = false
        player?.stop()
        album.close()
        FilmWarmMapPool.shared.purge()
        FilmSnapshotGround.shared.rest()
        onClose()
    }
}

/// What the film is worked out for: the screen's size, and where the closing titles' band begins (Fable's idea 9).
private struct FilmScreen: Equatable {
    var size: CGSize
    var titles: CGFloat?
}

/// How large the film's screen is, and where it begins.
private struct FilmScreenReader: View {
    @Binding var size: CGSize
    @Binding var top: CGFloat

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { read(proxy) }
                .onChange(of: proxy.size) { read(proxy) }
        }
    }

    private func read(_ proxy: GeometryProxy) {
        size = proxy.size
        top = proxy.frame(in: .global).minY
    }
}
