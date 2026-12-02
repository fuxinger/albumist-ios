import MapKit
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
    let stops: [TripFlight.Stop]
    /// Home of the trip's time, rounded (`MapTrip.home`): the film starts and ends there when it is near enough.
    let home: GeoCoordinate?
    let captions: [FilmPlayer.Caption]
    /// Each stop's best photo (`TripPhotos.best`).
    let photos: [AssetID?]
    /// Photos given instead of the library's (the Mac proof).
    var given: [UIImage?]?

    init(trip: MapTrip, film: TripFilm, photos: TripPhotos) {
        tripID = trip.id
        title = trip.title
        when = WorldMapText.when(trip.geometry)
        stops = TripFlight.stops(of: film, geometry: trip.geometry)
        home = trip.home?.coordinate
        captions = FilmTexts.captions(trip, film)
        self.photos = film.stations.map { photos.best(ofPlaces: $0.placeIndices, limit: 1).first }
    }

    init(title: String, when: String, stops: [TripFlight.Stop], home: GeoCoordinate?, captions: [FilmPlayer.Caption], given: [UIImage?]) {
        tripID = nil
        self.title = title
        self.when = when
        self.stops = stops
        self.home = home
        self.captions = captions
        photos = Array(repeating: nil, count: stops.count)
        self.given = given
    }
}

/// "Reise abspielen" as the film "Durch deine Augen" (Fuchs picked it on 1.12.2026, the second version "Viel besser"
/// on 2.12.2026, and then: "Am besten dann gleich in die App"): Apple's 3D satellite map flying from stop to stop of
/// the trip with the line growing behind the camera, each stop's best photo growing out of its place until it fills
/// the screen and going back into it, and at the end the whole trip from above with "Nochmal" and "Fertig".
///
/// The film is worked out ahead (`TripFlight`, tested frame by frame on Linux) for this screen's size, and played
/// frame by frame (`FilmPlayer`). With Reduce Motion the camera stays on the whole trip and everything fades (K7).
/// Pause and close stay at the top right all the time; VoiceOver hears each place as its photo comes.
struct TripFlightView: View {
    let request: FilmRequest
    let onClose: () -> Void
    let onAgain: () -> Void
    /// What the film notes while it plays (the Mac proof); nil in the app.
    var log: (@MainActor (String) -> Void)?
    @State private var player: FilmPlayer?
    @State private var screen: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZStack {
            FilmStyle.cover.ignoresSafeArea()
            if let player {
                FilmStage(player: player, onClose: close, onAgain: again)
            } else {
                ProgressView()
                    .tint(FilmStyle.warmWhite)
                    .accessibilityLabel(Text("Karte wird geladen"))
            }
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
        let size = screen, calm = reduceMotion, stops = request.stops, home = request.home
        // A few milliseconds, but not on the main thread: up to 14 stops, each leg tried at several heights.
        let flight = await Task.detached(priority: .userInitiated) {
            TripFlight(stops: stops, home: home, lens: FilmLens(width: size.width, height: size.height), calm: calm)
        }.value
        guard !Task.isCancelled, player == nil else { return }
        let pixels = CGSize(width: size.width * displayScale, height: size.height * displayScale)
        let pictures = FilmPictures(ids: request.photos, pixels: pixels, given: request.given)
        let made = FilmPlayer(title: request.title, when: request.when, flight: flight, captions: request.captions,
                              pictures: pictures, size: size)
        made.log = log
        player = made
        made.start()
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

/// The map and the layers over it: the map darkened under a photo, the photo, the cover, then (inside the safe
/// area) the title, the photo's words, the end card and the buttons.
private struct FilmStage: View {
    let player: FilmPlayer
    let onClose: () -> Void
    let onAgain: () -> Void

    var body: some View {
        ZStack {
            FilmMapView(map: player.map)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            Color.black.opacity(player.mapDim)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            FilmPhotoLayer(player: player)
                .ignoresSafeArea()
            FilmStyle.cover.opacity(player.cover)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if player.waitsForMap {
                ProgressView()
                    .tint(FilmStyle.warmWhite)
                    .accessibilityLabel(Text("Karte wird geladen"))
            }
            FilmTitle(player: player)
            FilmCaption(player: player)
            FilmEndCard(player: player, onClose: onClose, onAgain: onAgain)
            FilmControls(player: player, onClose: onClose)
        }
    }
}

private struct FilmMapView: UIViewRepresentable {
    let map: FilmMap

    func makeUIView(context: Context) -> MKMapView { map.view }

    func updateUIView(_ view: MKMapView, context: Context) {}
}

/// The stop's photo, from its round marker on the map to the whole screen and back (`FilmPhoto.growth`).
private struct FilmPhotoLayer: View {
    let player: FilmPlayer

    var body: some View {
        GeometryReader { proxy in
            if let photo = player.photo {
                let rect = Self.rect(photo.growth, origin: player.photoOrigin, screen: proxy.size)
                let shape = RoundedRectangle(cornerRadius: FilmPictures.roundSide / 2 * (1 - photo.growth), style: .continuous)
                FilmPhotoContent(image: player.pictures.large[photo.stop], size: rect.size, scale: photo.scale, scrim: photo.caption)
                    .clipShape(shape)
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
        guard player.captions.indices.contains(stop) else { return "" }
        let caption = player.captions[stop]
        return caption.detail.isEmpty ? caption.place : "\(caption.place), \(caption.detail)"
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
    /// The dark wash under the place's name (0 ... 1): white text keeps at least 4.5:1 over any photo where it stands.
    let scrim: Double

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(scale)
            } else {
                Rectangle().fill(Color(white: 0.16))
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .overlay {
            LinearGradient(stops: [Gradient.Stop(color: .clear, location: 0.35),
                                   Gradient.Stop(color: .black.opacity(0.45), location: 0.6),
                                   Gradient.Stop(color: .black.opacity(0.7), location: 0.85)],
                           startPoint: .top, endPoint: .bottom)
                .opacity(scrim)
        }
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

/// The trip's name and time at the start, high on the map, never near Apple's logo and legal link at the bottom.
private struct FilmTitle: View {
    let player: FilmPlayer

    var body: some View {
        if player.titleShown > 0 {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: player.title)
                    .font(.largeTitle.weight(.semibold))
                    .lineLimit(3)
                    .minimumScaleFactor(0.6)
                Text(verbatim: player.when)
                    .font(.body)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(FilmStyle.warmWhite)
            .shadow(color: .black.opacity(0.55), radius: 8, y: 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.top, 64)
            .background(alignment: .top) {
                LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 280)
                    .ignoresSafeArea()
            }
            .opacity(player.titleShown)
            .accessibilityElement(children: .combine)
            .allowsHitTesting(false)
        }
    }
}

/// At the end, under the whole trip and above Apple's logo: the trip's name, "Nochmal" and "Fertig".
private struct FilmEndCard: View {
    let player: FilmPlayer
    let onClose: () -> Void
    let onAgain: () -> Void

    var body: some View {
        if player.endCard > 0 {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Das war \(player.title)").font(.title3.weight(.bold))
                    Text(verbatim: player.when).font(.subheadline).foregroundStyle(.noteText)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Theme.Spacing.s) {
                        again
                        done
                    }
                    VStack(spacing: Theme.Spacing.s) {
                        again
                        done
                    }
                }
            }
            .padding(Theme.Spacing.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .padding(.horizontal, Theme.Spacing.l)
            // Above Apple's logo and legal link, which the map keeps at its bottom.
            .padding(.bottom, 44)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .opacity(player.endCard)
            .allowsHitTesting(player.endCard > 0.5)
        }
    }

    private var again: some View {
        Button("Nochmal", action: onAgain)
            .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large).frame(maxWidth: .infinity)
            .accessibilityIdentifier("worldmap.film.again")
    }

    private var done: some View {
        Button("Fertig", action: onClose)
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).frame(maxWidth: .infinity)
            .accessibilityIdentifier("worldmap.film.done")
    }
}

/// Pause and close, top right all the time (blind check 6: the buttons must not move). Like the map's bar, they grow
/// with the text up to the largest normal size, and a long press shows them in the large content viewer.
private struct FilmControls: View {
    let player: FilmPlayer
    let onClose: () -> Void
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 44

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            if !player.isFinished {
                Button {
                    if player.isRunning { player.pause() } else { player.resume() }
                } label: {
                    Image(systemName: player.isRunning ? "pause.fill" : "play.fill")
                        .font(.body.weight(.semibold))
                        .frame(width: side, height: side)
                }
                .buttonStyle(.plain)
                .background(.regularMaterial, in: Circle())
                .accessibilityLabel(player.isRunning ? Text("Anhalten") : Text("Weiter"))
                .accessibilityIdentifier("worldmap.film.pause")
                .accessibilityShowsLargeContentViewer {
                    if player.isRunning { Label("Anhalten", systemImage: "pause.fill") } else { Label("Weiter", systemImage: "play.fill") }
                }
            }
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: side, height: side)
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
}
