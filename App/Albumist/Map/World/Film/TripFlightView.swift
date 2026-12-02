import MapKit
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// What a trip film needs from the map's data, worked out once when it starts (`WorldMapView.play`).
struct FilmRequest: Identifiable {
    let id = UUID()
    /// The trip it plays ("Nochmal" plays it again); nil in the Mac proof.
    let tripID: AlbumistID?
    let title: String
    let when: String
    /// The trip's numbers on the title card and under the closing titles, the same as everywhere in the app.
    let facts: FilmFacts
    let stops: [TripFlight.Stop]
    /// Home of the trip's time, rounded (`MapTrip.home`): the film starts and ends there when it is near enough.
    let home: GeoCoordinate?
    let captions: [FilmPlayer.Caption]
    /// Each stop's best photos, best first (`TripPhotos.best`): the next when Photos no longer has one on the iPhone.
    let photos: [[AssetID]]
    /// Photos given instead of the library's (the Mac proof).
    var given: [UIImage?]?
    /// Wow draft 3 (the Mac proof): each stop's further photos, shown after its first, and the trip's best photo under
    /// the title at the start.
    var givenShots: [[UIImage]]?
    var hero: UIImage?

    init(trip: MapTrip, film: TripFilm, photos: TripPhotos) {
        tripID = trip.id
        title = trip.title
        when = WorldMapText.when(trip.geometry)
        facts = FilmFacts(trip: trip, film: film)
        stops = TripFlight.stops(of: film, geometry: trip.geometry)
        home = trip.home?.coordinate
        captions = FilmTexts.captions(trip, film)
        self.photos = film.stations.map { photos.best(ofPlaces: $0.placeIndices, limit: FilmPictures.choices) }
    }

    #if DEBUG
    /// The Mac proof's film and the screen images' cards (`ScreenImageTests`), with photos given; not in the release build.
    init(title: String, when: String, facts: FilmFacts, stops: [TripFlight.Stop], home: GeoCoordinate?, captions: [FilmPlayer.Caption],
         given: [UIImage?]) {
        tripID = nil
        self.title = title
        self.when = when
        self.facts = facts
        self.stops = stops
        self.home = home
        self.captions = captions
        photos = Array(repeating: [], count: stops.count)
        self.given = given
    }
    #endif
}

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
    #endif
    @State private var player: FilmPlayer?
    /// Paused before the film was worked out: since when (the screen's clock), and how long such pauses took so far.
    @State private var pausedEarly: Double?
    @State private var pausedEarlyFor = 0.0
    @State private var screen: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZStack {
            FilmStyle.cover.ignoresSafeArea()
            if let player {
                FilmStage(player: player, hero: request.hero != nil, onClose: close, onAgain: again)
            }
            // From the tap on, before the film is worked out: the trip while the map loads under it.
            FilmTitleCard(request: request, player: player)
            FilmControls(player: player, pausedEarly: pausedEarly != nil, onEarlyPause: pauseEarly, onClose: close)
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { screen = proxy.size }
                    .onChange(of: proxy.size) { screen = proxy.size }
            }
            .ignoresSafeArea()
        }
        // The film is always on the dark satellite map: its buttons and cards are dark too. Like a film in Photos it
        // takes the whole screen: no status bar, and the home indicator fades after a moment.
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task(id: screen) { await prepare() }
        .onChange(of: scenePhase) {
            if scenePhase != .active { player?.pause() }
        }
        .onDisappear { player?.stop() }
    }

    private func prepare() async {
        guard player == nil, screen.width > 0, screen.height > 0 else { return }
        // The title card shows from here on (it stays at most `FilmTimeline.longestTitle`, building the film included).
        let titleSince = CACurrentMediaTime()
        let size = screen, calm = reduceMotion, stops = request.stops, home = request.home
        // A few milliseconds, but not on the main thread: up to 14 stops, each leg tried at several heights.
        let flight = await Task.detached(priority: .userInitiated) {
            TripFlight(stops: stops, home: home, lens: FilmLens(width: size.width, height: size.height), calm: calm)
        }.value
        guard !Task.isCancelled, player == nil else { return }
        let pixels = CGSize(width: size.width * displayScale, height: size.height * displayScale)
        let pictures = FilmPictures(ids: request.photos, pixels: pixels, given: request.given, givenShots: request.givenShots)
        let made = FilmPlayer(title: request.title, when: request.when, facts: request.facts, flight: flight, captions: request.captions,
                              pictures: pictures, size: size, titleSince: titleSince + pausedEarlyFor)
        #if DEBUG
        made.log = log
        #endif
        player = made
        made.start()
        // Paused with the button before, or the app left meanwhile: it starts paused, the title card's time so far kept.
        if let pausedEarly {
            made.pause(at: pausedEarly)
        } else if scenePhase != .active {
            made.pause()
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
        player?.stop()
        onClose()
    }

    private func again() {
        player?.stop()
        onAgain()
    }
}

/// The map and the layers over it: the map hidden under a photo by a soft wash of the photo's colours, the photo, the
/// cover, then (inside the safe area) the photo's words and the closing titles with their buttons.
private struct FilmStage: View {
    let player: FilmPlayer
    /// Wow draft 3: the title card shows the trip's best photo, which dissolves into the map itself (no dark cover).
    var hero = false
    let onClose: () -> Void
    let onAgain: () -> Void

    var body: some View {
        ZStack {
            FilmMapView(map: player.map)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            FilmBackdrop(image: player.photo.flatMap { player.pictures.soft[$0.stop] })
                .opacity(player.mapDim)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            FilmPhotoLayer(player: player)
                .ignoresSafeArea()
            FilmStyle.cover.opacity(hero ? 0 : player.cover)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            FilmCaption(player: player)
            FilmClosingTitles(player: player, onClose: onClose, onAgain: onAgain)
        }
    }
}

private struct FilmMapView: UIViewRepresentable {
    let map: FilmMap

    func makeUIView(context: Context) -> MKMapView { map.view }

    func updateUIView(_ view: MKMapView, context: Context) {}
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
                        .scaledToFill()
                }
            }
            .clipped()
    }
}

/// The stop's photo, from its round marker on the map to the whole screen and back (`FilmPhoto.growth`).
private struct FilmPhotoLayer: View {
    let player: FilmPlayer

    var body: some View {
        GeometryReader { proxy in
            if let photo = player.photo {
                let rect = Self.rect(photo.growth, origin: player.photoOrigin, screen: proxy.size)
                let shape = RoundedRectangle(cornerRadius: FilmPictures.roundSide / 2 * (1 - photo.growth), style: .continuous)
                FilmPhotoContent(image: image(photo.stop, shot: photo.shot), size: rect.size, scale: photo.scale, scrim: photo.caption,
                                 shot: photo.shot, motion: photo.motion, incoming: photo.incoming.flatMap { image(photo.stop, shot: $0) },
                                 incomingShot: photo.incoming ?? 0, incomingOpacity: photo.incomingOpacity,
                                 incomingMotion: photo.incomingMotion)
                    .clipShape(shape)
                    .mask { FilmClearBottom(clear: photo.clearBottom) }
                    .overlay(shape.stroke(FilmStyle.warmWhite.opacity(1 - photo.growth), lineWidth: 2))
                    .shadow(color: .black.opacity(0.4 * (1 - photo.growth)), radius: 4, y: 1)
                    .position(x: rect.midX, y: rect.midY)
                    .opacity(photo.opacity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Foto"))
                    .accessibilityValue(Text(verbatim: caption(photo.stop)))
                    .accessibilityIdentifier("worldmap.film.station")
            }
        }
        .allowsHitTesting(false)
    }

    private func caption(_ stop: Int) -> String {
        player.captions.indices.contains(stop) ? player.captions[stop].spoken : ""
    }

    /// The stop's photo `shot`: its first, or one of its further photos (wow draft 3).
    private func image(_ stop: Int, shot: Int) -> UIImage? {
        if shot > 0, let shots = player.pictures.shots[stop], shots.indices.contains(shot - 1) { return shots[shot - 1] }
        return player.pictures.large[stop]
    }

    /// The photo's frame at `growth`: the round marker's square at `origin`, the whole screen at 1.
    static func rect(_ growth: Double, origin: CGPoint?, screen: CGSize) -> CGRect {
        let side = FilmPictures.roundSide
        let point = origin ?? CGPoint(x: screen.width / 2, y: screen.height / 2)
        let g = CGFloat(min(max(growth, 0), 1))
        return CGRect(x: (point.x - side / 2) * (1 - g), y: (point.y - side / 2) * (1 - g),
                      width: side + (screen.width - side) * g, height: side + (screen.height - side) * g)
    }
}

private struct FilmPhotoContent: View {
    let image: UIImage?
    let size: CGSize
    let scale: Double
    /// How much of the dark wash under the place's name shows (0 ... 1). Over a white photo the name keeps at least 3:1
    /// where it starts (large text) and the day under it 7:1; with Increase Contrast the name 5:1 (second check
    /// 2.12.2026, K10).
    let scrim: Double
    /// Wow draft 3: which of the place's photos it is and how far its slow move has come, and the next one coming over it.
    var shot = 0
    var motion = 0.0
    var incoming: UIImage?
    var incomingShot = 0
    var incomingOpacity = 0.0
    var incomingMotion = 0.0
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            layer(image, shot: shot, motion: motion)
            if incomingOpacity > 0, let incoming {
                layer(incoming, shot: incomingShot, motion: incomingMotion)
                    .opacity(incomingOpacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .overlay {
            let increased = contrast == .increased
            LinearGradient(stops: [Gradient.Stop(color: .clear, location: 0.35),
                                   Gradient.Stop(color: .black.opacity(increased ? 0.6 : 0.45), location: 0.6),
                                   Gradient.Stop(color: .black.opacity(increased ? 0.8 : 0.7), location: 0.85)],
                           startPoint: .top, endPoint: .bottom)
                .opacity(scrim)
        }
    }

    /// One photo, moving slowly (wow draft 3): the even ones come closer, the odd ones go back and drift sideways.
    @ViewBuilder
    private func layer(_ image: UIImage?, shot: Int, motion: Double) -> some View {
        if let image {
            let even = shot.isMultiple(of: 2)
            let zoom = even ? 1 + 0.09 * motion : 1.09 - 0.07 * motion
            let drift = (even ? 0.02 : -0.03) * (motion - 0.5)
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .scaleEffect(CGFloat(scale * zoom))
                .offset(x: size.width * CGFloat(drift))
        } else {
            Rectangle().fill(Color(white: 0.16))
        }
    }
}

/// Wow draft 3: keeps the bottom clear of the photo while it dissolves over the map, so Apple's logo and legal link show
/// there until the map is covered (`FilmPhoto.clearBottom`).
private struct FilmClearBottom: View {
    let clear: Double

    var body: some View {
        LinearGradient(stops: [Gradient.Stop(color: .black, location: 0),
                               Gradient.Stop(color: .black, location: 1 - 0.24 * clear),
                               Gradient.Stop(color: .black.opacity(1 - clear), location: 1 - 0.1 * clear),
                               Gradient.Stop(color: .black.opacity(1 - clear), location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }
}

/// The place and its day on the photo, bottom left; large text wraps and shrinks a little, never cut (S-39).
private struct FilmCaption: View {
    let player: FilmPlayer

    var body: some View {
        if let photo = player.photo, photo.caption > 0, player.captions.indices.contains(photo.stop) {
            let caption = player.captions[photo.stop]
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: caption.place)
                    .font(.largeTitle.weight(.semibold))
                    .lineLimit(3)
                    .minimumScaleFactor(0.6)
                if !caption.detail.isEmpty {
                    Text(verbatim: caption.detail)
                        .font(.body)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
            }
            .foregroundStyle(FilmStyle.warmWhite)
            .shadow(color: .black.opacity(0.35), radius: 8, y: 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.bottom, 40)
            .opacity(photo.caption)
            // The photo's element says it (`FilmPhotoLayer`).
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        }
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
                if !player.isFinished {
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
