import MapKit
import SwiftUI
import AlbumistCore
import AlbumistMap

/// The map for laypeople (Fuchs, 26.11.2026: "Das müssen Laien bedienen können"; approved with
/// the clickable draft "Karte für alle"): Apple's map, calm and muted, with the user's countries,
/// trips and places as pins that all answer a tap (`MapTapAction`), a sheet below with one main
/// button, and "Reise abspielen" as a calm film over the region (`TripFilm`).
///
/// Opened from the start page's card "Deine Welt" in every build (A43, U-05; Fuchs approved the
/// draft on 29.11.2026). The country list stays one tap away: "Alle Länder als Liste" in the sheet.
struct WorldMapView: View {
    /// Where the map opens (A69, Fuchs 30.11.2026: the tiles of the travel atlas open the map).
    enum Start: Hashable {
        /// All trips.
        case home
        /// One trip, its sheet with "Reise abspielen".
        case trip(AlbumistID)
    }

    /// Asked for the country list: the map closes and the caller opens the atlas list.
    var onCountryList: (() -> Void)?
    var start: Start = .home
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var data = WorldMapData()
    @State private var position: MapCameraPosition = .automatic
    @State private var groups: [MapPinGroup] = []
    @State private var selection: WorldMapSelection = .home
    @State private var playing: PlayingFilm?
    @State private var size: CGSize = .zero

    /// The film being played, with a new identity for each start.
    struct PlayingFilm: Identifiable {
        let id = UUID()
        let trip: MapTrip
        let film: TripFilm
        /// The camera's moves, from the map as the sheet showed the trip.
        let camera: TripFilmCamera
        /// Each station's card, worked out once (`TripFilmOverlay.Card`).
        let cards: [TripFilmOverlay.Card]
        let clock = FilmClock()

        init(trip: MapTrip, film: TripFilm, photos: TripPhotos) {
            self.trip = trip
            self.film = film
            camera = TripFilmCamera(film: film, startCoveredShare: WorldMapCamera.coveredShare)
            cards = TripFilmOverlay.Card.cards(trip, film, photos)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            MapReader { reader in
                map
                    .overlay {
                        if let playing {
                            TripFilmOverlay(layer: .route, playing: playing, photos: data.photos(playing.trip), reader: reader)
                                .id(playing.id)
                                .task(id: playing.id) { await driveCamera(playing) }
                        }
                    }
            }
            .onAppear { size = proxy.size }
            .onChange(of: proxy.size) { size = proxy.size }
        }
        .ignoresSafeArea()
        .overlay {
            if let playing {
                TripFilmOverlay(layer: .controls, playing: playing, photos: data.photos(playing.trip)) {
                    stopFilm()
                } onAgain: {
                    play(playing.trip)
                }
                .id(playing.id)
            }
        }
        .overlay(alignment: .top) {
            if playing == nil {
                WorldMapTopBar(onClose: { dismiss() }, onAll: {
                    selection = .home
                    showAll(animated: true)
                })
                // A bar over the map, like the system's toolbars: it stops growing at the largest normal text size,
                // and a long press shows its buttons in the large content viewer (Apple's way for bars). Before, the
                // close button grew so large at the accessibility sizes that "Deine Welt" broke into one letter per
                // line down the map (screenshot w6-map-largest, 1.12.2026). Set out here, so the bar's own
                // `@ScaledMetric` sees the cap.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
        }
        .overlay { if !data.loaded { ProgressView().accessibilityLabel(Text("Karte wird geladen")) } }
        // VoiceOver's escape (senior review 4, V-02): stops the film, or closes the map. Over the
        // sheet the sheet's own escape does it (`WorldMapSheet`).
        .accessibilityAction(.escape) { if playing != nil { stopFilm() } else { dismiss() } }
        .sheet(isPresented: sheetShown) {
            WorldMapSheet(data: data, selection: $selection, onTap: perform, onPlay: play,
                          onCountryList: onCountryList.map { list in { list(); dismiss() } }, onCloseMap: { dismiss() })
                .environment(model)
        }
        .task {
            await data.load(model)
            showAll(animated: false)
            // A trip that is gone since (a new run) opens all trips.
            if case .trip(let id) = start, data.trip(id) != nil { perform(.showTrip(id)) }
        }
    }

    private var sheetShown: Binding<Bool> {
        Binding(get: { data.loaded && playing == nil }, set: { _ in })
    }

    // MARK: The map

    private var map: some View {
        // During the film the camera travels with it (`driveCamera`): the route is drawn on the
        // screen over the map, nobody else moves it.
        Map(position: $position, interactionModes: playing == nil ? .all : []) {
            if playing == nil {
                ForEach(groups) { group in
                    Annotation(WorldMapPinText.name(of: group.pin), coordinate: group.pin.coordinate.clCoordinate, anchor: .center) {
                        WorldMapPin(group: group, data: data) { perform(MapTapAction.action(for: group, pins: data.pinsByID)) }
                    }
                    .annotationTitles(.hidden)
                }
                if let home = data.summary?.home {
                    Annotation("Zuhause", coordinate: home.coordinate.clCoordinate, anchor: .center) {
                        Image(systemName: "house.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(8)
                            .background(.regularMaterial, in: Circle())
                            .accessibilityLabel(Text("Zuhause"))
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .onMapCameraChange(frequency: .onEnd) { context in
            regroup(context.region)
        }
    }

    // MARK: Moving the map

    private func regroup(_ region: MKCoordinateRegion) {
        guard let pins = data.summary?.pins, size.width > 0 else { return }
        let viewport = MapViewport(center: GeoCoordinate(latitude: region.center.latitude, longitude: region.center.longitude),
                                   widthMeters: WorldMapCamera.widthMeters(of: region),
                                   widthPoints: size.width, heightPoints: size.height)
        groups = MapPins.onGlobe(pins, in: viewport)
    }

    private func move(to region: MKCoordinateRegion, seconds: Double = 1.1) {
        if reduceMotion {
            position = .region(region)
        } else {
            withAnimation(.easeInOut(duration: seconds)) { position = .region(region) }
        }
        regroup(region)
    }

    private func showAll(animated: Bool) {
        guard let summary = data.summary else { return }
        let focus = summary.focus ?? WorldMapCamera.focus(on: summary.trips.map(\.geometry.destination), minimumRadiusMeters: 300_000)
        guard let focus else { return }
        let region = WorldMapCamera.region(focus: focus, size: size)
        if animated { move(to: region) } else { position = .region(region); regroup(region) }
    }

    /// What a tap on a pin or a row does.
    private func perform(_ action: MapTapAction) {
        switch action {
        case .zoom(let focus):
            move(to: WorldMapCamera.region(focus: focus, size: size))
        case .showRegion(let region):
            if let focus = WorldMapCamera.focus(on: data.coordinates(ofRegion: region), minimumRadiusMeters: 400_000) {
                move(to: WorldMapCamera.region(focus: focus, size: size))
            }
        case .showCountry(let key):
            selection = .country(key)
            if let focus = WorldMapCamera.focus(on: data.coordinates(ofCountry: key), minimumRadiusMeters: 120_000) {
                move(to: WorldMapCamera.region(focus: focus, size: size))
            }
        case .showTrip(let id):
            selection = .trip(id)
            if let trip = data.trip(id) {
                let film = data.film(trip)
                move(to: WorldMapCamera.region(center: film.center, widthMeters: film.viewWidthMeters, size: size), seconds: 1.3)
            }
        case .showPlace(let id, let index):
            selection = .place(trip: id, placeIndex: index)
            if let trip = data.trip(id), trip.geometry.places.indices.contains(index) {
                move(to: WorldMapCamera.region(center: trip.geometry.places[index].coordinate, widthMeters: 60_000, size: size), seconds: 0.9)
            }
        }
    }

    // MARK: The film

    private func play(_ trip: MapTrip) {
        let film = data.film(trip)
        guard film.kind == .film else { return }
        playing = PlayingFilm(trip: trip, film: film, photos: data.photos(trip))
        // With Reduce Motion the camera stays on the whole trip; otherwise it travels with the
        // film (`driveCamera`), from where the map is now.
        if reduceMotion {
            // The whole trip above the photo card.
            position = .region(filmRegion(TripFilmCamera(film: film).stillOverview))
        }
    }

    private func filmRegion(_ view: TripFilmCamera.View) -> MKCoordinateRegion {
        WorldMapCamera.region(center: view.center, widthMeters: view.widthMeters, size: size, covered: view.coveredShare)
    }

    /// Moves the map with the film (`TripFilmCamera`, Fuchs 30.11.2026): each move is handed to
    /// the map as one animation when its time comes; a pause stops the camera where it is (as
    /// `camera(at:)` says), and going on starts the running move again for the time it has left.
    /// Ends after the last move, or when the film closes or plays again (a new `PlayingFilm`).
    private func driveCamera(_ playing: PlayingFilm) async {
        guard !reduceMotion else { return }
        let camera = playing.camera
        var applied: Int?
        var wasRunning = true
        while !Task.isCancelled {
            let running = playing.clock.isRunning
            switch camera.step(at: playing.clock.time(at: .now), running: running, wasRunning: wasRunning, applied: applied) {
            case .keep:
                break
            case .animate(let index, let view, let seconds):
                withAnimation(.easeInOut(duration: seconds)) { position = .region(filmRegion(view)) }
                applied = index
            case .hold(let view):
                position = .region(filmRegion(view))
                applied = nil
            case .finished:
                // Lands on the whole route even if the last zoom was cut short in the background (second review, round 2).
                position = .region(filmRegion(camera.camera(at: camera.end)))
                return
            }
            wasRunning = running
            // Paused: a slower look at the clock is enough.
            try? await Task.sleep(for: .milliseconds(running ? 40 : 200))
        }
    }

    private func stopFilm() {
        playing = nil
        if case .trip(let id) = selection, let trip = data.trip(id) {
            let film = data.film(trip)
            move(to: WorldMapCamera.region(center: film.center, widthMeters: film.viewWidthMeters, size: size), seconds: 0.8)
        } else if selection == .home {
            // Played from the list (A69): the map goes back to all trips, as the sheet shows them.
            showAll(animated: true)
        }
    }
}

/// One pin on the map: a country or world region as a capsule with its name, a trip or a place
/// as its cover photo with its name below, a group of pins as a round badge with their number.
/// All of them are buttons of at least 44 points.
struct WorldMapPin: View {
    let group: MapPinGroup
    let data: WorldMapData
    let action: () -> Void

    var body: some View {
        Button(action: action) { label }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: WorldMapPinText.label(for: group.pin, groupSize: group.memberIDs.count)))
            .accessibilityHint(Text(group.memberIDs.count > 1 ? "Zoomt hinein" : "Öffnet die Fotos"))
            .accessibilityIdentifier("worldmap.pin.\(levelName)")
    }

    private var levelName: String {
        if group.memberIDs.count > 1 { return "group" }
        switch group.pin.level {
        case .worldRegion: return "region"
        case .country: return "country"
        case .trip: return "trip"
        case .place: return "place"
        }
    }

    @ViewBuilder private var label: some View {
        let pin = group.pin
        switch pin.level {
        case .worldRegion, .country:
            HStack(spacing: 8) {
                cover(side: 34)
                Text(verbatim: group.memberIDs.count > 1 ? countText : WorldMapPinText.name(of: pin))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .padding(.leading, 5).padding(.trailing, 12)
            .frame(minHeight: 44)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        case .trip, .place:
            VStack(spacing: 3) {
                if group.memberIDs.count > 1 {
                    Text(verbatim: String(group.memberIDs.count))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(Theme.onAccent)
                        .frame(width: 46, height: 46)
                        .background(Theme.accent, in: Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 3))
                } else {
                    cover(side: 46).overlay(Circle().stroke(.white, lineWidth: 3))
                }
                Text(verbatim: WorldMapPinText.name(of: pin))
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(.regularMaterial, in: Capsule())
                    .frame(maxWidth: 140)
            }
            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        }
    }

    /// "3 Länder" for a group of countries or regions.
    private var countText: String {
        let n = group.memberIDs.count
        return group.pin.level == .worldRegion
            ? String(localized: "\(n) Weltgegenden")
            : String(localized: "\(n) Länder")
    }

    @ViewBuilder private func cover(side: CGFloat) -> some View {
        if let cover = group.pin.cover {
            AssetThumbnail(id: cover, side: side * 2).environment(\.thumbnailShowsVideoLength, false)
                .frame(width: side, height: side).clipShape(Circle())
        } else {
            Image(systemName: group.pin.level == .country ? "flag.fill" : "camera.fill")
                .font(.footnote)
                .foregroundStyle(Theme.onAccent)
                .frame(width: side, height: side)
                .background(Theme.accent, in: Circle())
        }
    }
}

/// The bar over the map: close on the left, "Deine Welt" (all trips) in the middle. The map caps its text size.
private struct WorldMapTopBar: View {
    let onClose: () -> Void
    let onAll: () -> Void
    /// Round buttons grow with the text size (their size at the default text size), up to the map's cap.
    @ScaledMetric(relativeTo: .body) private var buttonSide: CGFloat = 44

    var body: some View {
        HStack {
            Button(action: onClose) {
                Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: buttonSide, height: buttonSide)
            }
            .buttonStyle(.plain)
            .background(.regularMaterial, in: Circle())
            .accessibilityLabel(Text("Schließen"))
            .accessibilityIdentifier("worldmap.close")
            .accessibilityShowsLargeContentViewer { Label("Schließen", systemImage: "xmark") }
            Spacer()
            Button(action: onAll) {
                Label("Deine Welt", systemImage: "globe.europe.africa").font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 14).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .background(.regularMaterial, in: Capsule())
            .accessibilityIdentifier("worldmap.all")
            .accessibilityShowsLargeContentViewer { Label("Deine Welt", systemImage: "globe.europe.africa") }
            Spacer()
            // Keeps "Deine Welt" in the middle, as wide as the close button.
            Color.clear.frame(width: buttonSide, height: buttonSide).accessibilityHidden(true)
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
    }
}
