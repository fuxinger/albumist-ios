import MapKit
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// "Reise abspielen" as the film "Durch deine Augen" (Fuchs picked it on 1.12.2026, the second version "Viel besser"
/// on 2.12.2026, and then: "Am besten dann gleich in die App"): Apple's 3D satellite map flying from stop to stop of
/// the trip with the line growing behind the camera, each stop's best photo growing out of its place until it fills
/// the screen and going back into it.
///
/// After the first recording from the app (Fuchs 2.12.2026: "am Anfang ist noch nicht alles fertig geladen", "Da fehlt
/// ein richtig schönes Ende", "Evtl mit ein paar coolen Start Infos"): it opens at once on a title card with the trip's
/// name, time and numbers counting up while the hidden map loads the first flight under it, starts low over home, and
/// ends on the whole trip with the same numbers as closing titles, then "Nochmal" and "Fertig".
///
/// The film is worked out ahead (`TripFlight`, tested frame by frame on Linux) for this screen's size, and played
/// frame by frame (`FilmPlayer`). With Reduce Motion the camera stays on the whole trip, everything fades and the
/// numbers stand still (K7). Pause and close stay at the top right all the time; VoiceOver hears the title card, each
/// place as its photo comes, and the closing titles.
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
    /// Paused before the film was worked out: since when (the screen's clock), and how long such pauses took so far.
    @State private var pausedEarly: Double?
    @State private var pausedEarlyFor = 0.0
    @State private var screen: CGSize = .zero
    /// The free film's ten seconds (E30-28 (1)): pauses and the background do not count.
    @State private var clock = FilmWatchClock()
    /// The film counted once (`watch`).
    @State private var watched = false
    /// Closed: the clock stands from the tap on, while the film still fades out (second check 9.12.2026, K4).
    @State private var closing = false
    /// Where the screen begins, and where the closing titles' dark band begins on it (`.global` points): Fable's idea 9
    /// lays the whole trip above them (`TripFlight`, `titles`), measured on a hidden copy of them before the film is
    /// worked out (blind critique 3.12.2026, finding 1).
    @State private var screenTop: CGFloat = 0
    @State private var titlesTop: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ZStack {
            FilmStyle.cover.ignoresSafeArea()
            if let player {
                FilmStage(player: player, onClose: close, onAgain: again)
            }
            // From the tap on, before the film is worked out: the trip while the map loads under it. Beginning A's paper
            // instead (Fable's idea 7), or beginning B's (Fable's „Mitten hinein“), unless Reduce Motion or the film keeps
            // the title card (`TripFlight.opening`).
            if request.opening == .signature, !reduceMotion, (player?.flight.opening ?? .signature) == .signature {
                FilmOpeningCard(request: request, player: player)
            } else if request.opening == .midst, !reduceMotion, (player?.flight.opening ?? .midst) == .midst {
                FilmMidstCard(request: request, player: player)
                    .dynamicTypeSize(...FilmStyle.largestType)
            } else {
                FilmTitleCard(request: request, player: player)
            }
            // The combined film opens on its first photo, over the paper (film review 4.12.2026, `FilmColdOpen`).
            if request.combined, request.beginning != .tightRide, request.opening == .signature, !reduceMotion,
               player?.flight.opensOnPhoto ?? true {
                FilmColdOpenLayer(player: player)
            }
            let controls = FilmControls(player: player, pausedEarly: pausedEarly != nil, onEarlyPause: pauseEarly, onClose: close)
            if (player?.flight.edition ?? edition) == .journey {
                // The new film (E30-42): around the buttons, not only in them: their side (`@ScaledMetric`) reads the size
                // they are given (Mac run 47196972110 at the largest text: about 125 points, over beginning A's top line;
                // blind check of beginning A). Today's film keeps main's buttons.
                controls.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            } else {
                controls
            }
            if request.ending == .lightRun, !reduceMotion, player == nil {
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
        .onChange(of: scenePhase) {
            if scenePhase != .active { player?.pause() }
            // The new film only (E30-42; review 4.12.2026, P44): leaving the app while it is worked out counts as a pause.
            // Today's film is main's: it starts paused only if the app is still away once it is worked out (`prepare`).
            if scenePhase != .active, player == nil, pausedEarly == nil, edition == .journey { pauseEarly() }
        }
        // The first film played, whichever trip and wherever, ends the start page's film offer (A92).
        .onAppear { FilmOfferStore.shared.filmPlayed() }
        .onDisappear { player?.stop() }
    }

    /// The film that plays (E30-42): the request's; with Reduce Motion always today's calm version, of the request's places
    /// (the new film has no calm version of its own).
    private var edition: FilmEdition { reduceMotion ? .today : request.edition }

    private func prepare() async {
        guard player == nil, screen.width > 0, screen.height > 0 else { return }
        // The title card shows from here on (it stays at most `FilmTimeline.longestTitle`, building the film included).
        let titleSince = CACurrentMediaTime()
        // Fable's idea 9: the hidden closing titles are measured with the first layout; without them, Build 58's place.
        if request.ending == .lightRun, !reduceMotion, titlesTop == nil {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, player == nil else { return }
        }
        let titles = titlesTop.map { Double($0 - screenTop) }
        let size = screen, calm = reduceMotion, stops = request.stops, home = request.home, bloom = request.bloom, pairs = request.pairs
        let opening = request.opening, ending = request.ending, legLines = request.legLines, highlight = request.highlight
        let lineupPhotos = request.lineupPhotos, wholeFirst = request.wholeFirst, ride = request.ride, passing = request.passing
        // The combined film's captions stand a second longer at the accessibility sizes (film review 4.12.2026).
        let combined = request.combined, longerCaptions = request.combined && typeSize.isAccessibilitySize, beginning = request.beginning
        // The big trip (film review 4.12.2026, probe 5): the places each leg runs through.
        let vias = request.vias
        // Today's film takes none of the options above (`FilmAsk.asToday`): exactly main's (E30-42).
        let edition = edition, journey = edition == .journey
        // The new film's postcards: the place over its day, standing as long as their characters take to read
        // (`TripFlight.passCard(letters:)`, second check of #120).
        let postcards = journey ? request.postcardLines(count: stops.count) : []
        let postcardLengths = Dictionary(uniqueKeysWithValues: passing.filter { postcards.indices.contains($0) }.map { ($0, postcards[$0].joined().count) })
        // A few milliseconds, but not on the main thread: up to 14 stops, each leg tried at several heights. The new film's
        // light line only: where its markers stand (`TripFlight.lightSupports`), the whole film, every tenth of a second.
        let (flight, supports) = await Task.detached(priority: .userInitiated) {
            let flight = TripFlight(stops: stops, home: home, lens: FilmLens(width: size.width, height: size.height), calm: calm,
                                    bloom: bloom, pairs: pairs, opening: opening, ending: ending, titles: titles, legLines: legLines,
                                    highlight: highlight, lineupPhotos: lineupPhotos, wholeFirst: wholeFirst, ride: ride, passing: passing,
                                    postcardLengths: postcardLengths, combined: combined, longerCaptions: longerCaptions, beginning: beginning,
                                    vias: vias, edition: edition)
            return (flight, journey ? flight.lightSupports() : [])
        }.value
        guard !Task.isCancelled, player == nil else { return }
        let pixels = CGSize(width: size.width * displayScale, height: size.height * displayScale)
        let pictures = FilmPictures(ids: request.photos, pixels: pixels, given: request.given, pairs: flight.pairs, wholeFirst: flight.wholeFirst,
                                    secondIDs: request.seconds, givenSeconds: request.givenSeconds, passing: flight.passing,
                                    readsTones: journey && request.lineTones)
        let made = FilmPlayer(title: request.title, when: request.when, facts: request.facts, flight: flight, supports: supports,
                              captions: request.shownCaptions(flight), jumpWords: request.jumpWords(flight), legWords: request.legWords(flight),
                              postcardWords: journey ? request.postcardWords(flight) : [], postcardLines: postcards, pictures: pictures, size: size,
                              titleSince: titleSince + pausedEarlyFor, asked: request.edition, mapLook: journey ? request.mapLook : .satellite)
        #if DEBUG
        made.log = log
        made.onFrame = onFrame
        #endif
        made.map.tonesLine = journey && request.lineTones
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
        return FilmWatching(playing: playing && scenePhase == .active && !closing, finished: player?.isFinished ?? false)
    }

    /// After about ten seconds of playing, or at the film's end if that comes first, the film takes the trip's free film
    /// (`Purchases.claimFilm`, decided and taken in one step, E30-28 (1)): once. Closed, left, locked or ended by a
    /// crash before, it takes nothing; playing it again takes nothing more. A film whose free film is gone by then
    /// plays on to its end without the purchase sheet.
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
        } else {
            pausedEarly = now
        }
    }

    private func close() {
        closing = true
        player?.stop()
        onClose()
    }

    private func again() {
        player?.stop()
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
                FilmLightLayer(map: player.map)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                FilmVeil(player: player)
            }
            FilmBackdrop(image: player.photo.flatMap { player.pictures.soft[$0.stop] })
                .opacity(player.mapDim)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if journey {
                FilmFinalPhotoLayer(player: player)
                FilmNameScrim(player: player)
                    .ignoresSafeArea()
            }
            FilmPhotoLayer(player: player)
                .ignoresSafeArea()
            if journey {
                FilmSecondLayer(player: player)
                    .ignoresSafeArea()
                FilmPostcardLayer(player: player)
                    .ignoresSafeArea()
                FilmLineupLayer(player: player)
            }
            FilmStyle.cover.opacity(player.cover)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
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

/// The light line over the map (`FilmLightView`, Fable's idea 1), under the photo and the titles.
private struct FilmLightLayer: UIViewRepresentable {
    let map: FilmMap

    func makeUIView(context: Context) -> FilmLightView { map.light }

    func updateUIView(_ view: FilmLightView, context: Context) {}
}

/// What hides the map while a photo fills the screen, faded in before the photo reaches Apple's logo and out after it
/// left it (`FilmFrame.mapDim`, blind check 6, M5): the photo's own colours, soft (`FilmPictures.soft`), so the photo
/// seems to flow out over the map; black only while its photo has not come. The fifth recording (M3): black, the map
/// went dark around the growing photo like a flash, five times a film.
private struct FilmBackdrop: View {
    let image: UIImage?

    var body: some View {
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
    }
}

/// Pause and close, top right all the time, from the tap on (blind check 6: the buttons must not move). Like the
/// map's bar, they grow with the text up to the largest normal size, and a long press shows them in the large content
/// viewer. The whole round button answers a tap, not only its symbol (I-05).
private struct FilmControls: View {
    let player: FilmPlayer?
    /// Before the film is worked out (`player` nil): whether the pause button was pressed.
    let pausedEarly: Bool
    let onEarlyPause: () -> Void
    let onClose: () -> Void
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 44

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            if let player {
                if Self.pauses(player) {
                    pause(running: player.isRunning) { if player.isRunning { player.pause() } else { player.resume() } }
                }
            } else {
                pause(running: !pausedEarly, action: onEarlyPause)
            }
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: side, height: side)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .background(.regularMaterial, in: Circle())
            .accessibilityLabel(Text("Schließen"))
            .accessibilityIdentifier("worldmap.film.close")
            .accessibilityShowsLargeContentViewer { Label("Schließen", systemImage: "xmark") }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// Whether the pause button shows over the film that plays (`flight.edition`): today's film (E30-42: main's) until its
    /// clock ends; the new film only until „Nochmal“ and „Fertig“ show (review 4.12.2026, P36: pausing there stopped
    /// nothing one could see).
    static func pauses(_ player: FilmPlayer) -> Bool {
        guard player.flight.edition == .journey else { return !player.isFinished }
        return !player.isFinished && player.endButtons < 0.5
    }

    /// "Anhalten" while the film runs, "Fortsetzen" while it stands (English "Resume", not the "Continue" of a step,
    /// second check 2.12.2026, K3).
    private func pause(running: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: running ? "pause.fill" : "play.fill")
                .font(.body.weight(.semibold))
                .frame(width: side, height: side)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background(.regularMaterial, in: Circle())
        .accessibilityLabel(running ? Text("Anhalten") : Text("Fortsetzen"))
        .accessibilityIdentifier("worldmap.film.pause")
        .accessibilityShowsLargeContentViewer {
            if running { Label("Anhalten", systemImage: "pause.fill") } else { Label("Fortsetzen", systemImage: "play.fill") }
        }
    }
}
