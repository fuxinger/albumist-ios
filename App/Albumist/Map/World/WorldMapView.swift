import MapKit
import SwiftUI
import AlbumistCore
import AlbumistMap

/// The map for laypeople (Fuchs, 26.11.2026: "Das müssen Laien bedienen können"; approved with
/// the clickable draft "Karte für alle"): Apple's map, calm and muted, with the user's countries,
/// trips and places as pins that all answer a tap (`MapTapAction`), a sheet below with one main
/// button, and "Reise abspielen" as the film "Durch deine Augen" over the whole screen (`TripFlightView`).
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
    @Environment(Purchases.self) private var purchases
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var data = WorldMapData()
    @State private var position: MapCameraPosition = .automatic
    @State private var groups: [MapPinGroup] = []
    @State private var selection: WorldMapSelection = .home
    /// The film being played, with a new identity for each start.
    @State private var playing: FilmRequest?
    /// The free films' gate (`FilmStarter`) of the sheet's "Reise abspielen" and of the film's "Nochmal", each over its own.
    @State private var films = FilmStarter()
    @State private var filmsAgain = FilmStarter()
    @State private var size: CGSize = .zero
    /// The map's top in the window's points, and the screen's safe area (status bar, home indicator).
    @State private var origin: CGFloat = 0
    @State private var insets = EdgeInsets()
    /// Where the bar over the map ends, in the window's points: what the map shows stands below it.
    @State private var barBottom: CGFloat = 0
    /// How the sheet stands, and its top as last measured (`WorldMapSheet`).
    @State private var stand: WorldMapSheet.Stand = .low
    @State private var sheetTop = WorldMapSheet.Top()
    /// The pins' sizes, for grouping those that would cover each other.
    @State private var measure = WorldMapPinMeasure()
    /// The title's line of the sheet, for its edge before the sheet has measured it.
    @ScaledMetric(relativeTo: .title2) private var sheetTitleLine: CGFloat = 28

    var body: some View {
        GeometryReader { proxy in
            // While the film plays it has Apple's 3D map of its own over the whole screen: this one goes, so the
            // iPhone draws only one map (it comes back where it was).
            Group {
                if playing == nil { map } else { Color.black }
            }
            .onAppear { measured(proxy) }
            .onChange(of: proxy.size) { measured(proxy) }
        }
        .ignoresSafeArea()
        .overlay {
            if let playing {
                TripFlightView(request: playing) {
                    stopFilm()
                } onAgain: {
                    // Gone or no film any more (a new analysis meanwhile): back to the map, never the film's last picture
                    // standing still (second check 2.12.2026, K11).
                    if let id = playing.tripID, let trip = data.trip(id), data.film(trip).kind == .film { play(trip, through: filmsAgain) } else { stopFilm() }
                }
                .id(playing.id)
                .filmGate(filmsAgain, play: playFilm)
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
                // What the map shows stands below the bar (Fuchs' iPhone, 4.12.2026: "Deine Welt" covered a pin).
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { barBottom = $0 }
            }
        }
        .overlay { if !data.loaded { ProgressView().accessibilityLabel(Text("Karte wird geladen")) } }
        // VoiceOver's escape (senior review 4, V-02): stops the film, or closes the map. Over the
        // sheet the sheet's own escape does it (`WorldMapSheet`).
        .accessibilityAction(.escape) { if playing != nil { stopFilm() } else { dismiss() } }
        .sheet(isPresented: sheetShown) {
            WorldMapSheet(data: data, selection: $selection, onTap: perform, onPlay: { play($0, through: films) },
                          onCountryList: onCountryList.map { list in { list(); dismiss() } }, onCloseMap: { dismiss() },
                          stand: $stand, top: sheetTop)
                .environment(model)
                .filmGate(films, play: playFilm)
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
        Map(position: $position, interactionModes: .all) {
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
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        // Apple's logo and its link "Rechtliches" stand above the low sheet, where they can be seen and tapped (Z42,
        // R-08: the sheet covered them, against Apple's licence for maps and a reason to reject the app). MapKit sets
        // them on the map's safe area and frames the camera there too: `show` and the camera's change make up for it.
        .safeAreaPadding(.bottom, legalPadding)
        .onMapCameraChange(frequency: .onEnd) { context in
            regroup(MapScreen.screenRect(seen: WorldMapCamera.screenRect(context.rect), frame: screen(sheet: resting), padding: legalPadding))
        }
    }

    /// The map's bottom kept free for Apple's logo and legal link: the low sheet as its height is made, and a gap. The
    /// sheet at its edge leaves them higher; full, the sheet covers the map as a page (Apple Maps does the same).
    private var legalPadding: CGFloat {
        guard size.height > 0 else { return 0 }
        return WorldMapSheet.cover(.low, screenHeight: size.height, insets: insets, accessibility: typeSize.isAccessibilitySize,
                                   titleLine: sheetTitleLine) + Theme.Spacing.s
    }

    // MARK: Moving the map

    private func measured(_ proxy: GeometryProxy) {
        size = proxy.size
        insets = proxy.safeAreaInsets
        origin = proxy.frame(in: .global).minY
    }

    /// The pins shown in `rect`, grouped where their marks would cover each other (`MapPins.onScreen`).
    /// Only pins whole between the bar and the sheet as it will stand: under them none can be seen or tapped (K-MAP1).
    private func regroup(_ rect: MapScreen.Rect, sheet target: WorldMapSheet.Stand? = nil) {
        guard let pins = data.summary?.pins, size.width > 0, size.height > 0 else { return }
        let screen = self.screen(sheet: target ?? resting)
        let typeSize = typeSize
        groups = MapPins.onScreen(pins, in: rect, frame: screen) { pin, members in
            measure.size(pin, members: members, typeSize: typeSize)
        }
    }

    /// The screen as the map frames what it shows: below the bar, above the sheet as it will stand (measured where it
    /// stands now, else as its heights are made).
    private func screen(sheet target: WorldMapSheet.Stand) -> MapScreen.Frame {
        let bar = barBottom - origin
        let top = bar > 0 && bar < size.height / 2 ? bar : insets.top + Theme.Spacing.s + WorldMapPinLayout.minimumSide
        var bottom = WorldMapSheet.cover(target, screenHeight: size.height, insets: insets, accessibility: typeSize.isAccessibilitySize,
                                         titleLine: sheetTitleLine)
        if target == stand, let y = sheetTop.y, y - origin > top, y - origin < size.height {
            bottom = size.height - (y - origin)
        }
        return MapScreen.Frame(width: size.width, height: size.height, top: top, bottom: bottom)
    }

    /// The sheet where the map is framed for: as it stands, full as low (the map is framed for when it comes down).
    private var resting: WorldMapSheet.Stand { stand == .full ? .low : stand }

    /// Shows `coordinates` whole between the bar and the sheet as it will stand, at least `minimumWidthMeters` wide.
    private func show(_ coordinates: [GeoCoordinate], minimumWidthMeters: Double, sheet target: WorldMapSheet.Stand,
                      seconds: Double = 1.1, animated: Bool = true) {
        guard let rect = MapScreen.rect(showing: coordinates, in: screen(sheet: target), margin: WorldMapCamera.pinMargin,
                                        minimumWidthMeters: minimumWidthMeters) else { return }
        // MapKit frames the rect above the logo's padding: the part of it that shows there (`MapScreen.safeAreaRect`).
        let framed = MapScreen.safeAreaRect(for: rect, frame: screen(sheet: target), padding: legalPadding)
        let camera = MapCameraPosition.rect(WorldMapCamera.mapRect(framed))
        if animated && !reduceMotion {
            withAnimation(.easeInOut(duration: seconds)) { position = camera }
        } else {
            position = camera
        }
        regroup(rect, sheet: target)
    }

    /// All trips: every pin of the levels above the places stands between the bar and the sheet, whichever level the
    /// width calls for (a country's or a region's pin stands at one of its trips' places).
    private func showAll(animated: Bool) {
        guard let summary = data.summary else { return }
        let pins = summary.pins.filter { $0.level != .place }.map(\.coordinate)
        show(pins.isEmpty ? summary.trips.map(\.geometry.destination) : pins, minimumWidthMeters: WorldMapCamera.allMinimumWidthMeters,
             sheet: resting, animated: animated)
    }

    /// A pin or a row chose something the sheet shows: a sheet at its edge comes up to show it. Its top measured at the
    /// edge no longer holds: the map frames for the low sheet's estimate until the sheet has measured itself again
    /// (second check 4.12.2026, M1: the map framed down to the edge, and the sheet coming up covered the south).
    private func raiseSheet() {
        guard stand == .edge else { return }
        sheetTop.y = nil
        stand = .low
    }

    /// What a tap on a pin or a row does.
    private func perform(_ action: MapTapAction) {
        switch action {
        case .zoom(let focus):
            show([focus.center], minimumWidthMeters: focus.radiusMeters * 2.4, sheet: resting)
        case .showRegion(let region):
            show(data.coordinates(ofRegion: region), minimumWidthMeters: WorldMapCamera.regionMinimumWidthMeters, sheet: resting)
        case .showCountry(let key):
            selection = .country(key)
            raiseSheet()
            show(data.coordinates(ofCountry: key), minimumWidthMeters: WorldMapCamera.countryMinimumWidthMeters, sheet: resting)
        case .showTrip(let id):
            selection = .trip(id)
            raiseSheet()
            if let trip = data.trip(id) {
                let film = data.film(trip)
                show([film.center], minimumWidthMeters: film.viewWidthMeters, sheet: resting, seconds: 1.3)
            }
        case .showPlace(let id, let index):
            selection = .place(trip: id, placeIndex: index)
            raiseSheet()
            if let trip = data.trip(id), trip.geometry.places.indices.contains(index) {
                show([trip.geometry.places[index].coordinate], minimumWidthMeters: WorldMapCamera.placeWidthMeters, sheet: resting,
                     seconds: 0.9)
            }
        }
    }

    // MARK: The film

    /// Plays the trip's film through the free films' gate (`FilmStarter`, KAUF-06), as the free films count the trip.
    private func play(_ trip: MapTrip, through starter: FilmStarter) {
        let film = data.film(trip)
        guard film.kind == .film else { return }
        let request = FilmRequest(trip: trip, film: film, photos: data.photos(trip), free: data.freeFilm(trip))
        starter.start(request, purchases: purchases, play: playFilm)
    }

    /// What the gate let play.
    private func playFilm(_ request: FilmRequest) {
        // The sheet goes while the film plays: measured anew when it comes back.
        sheetTop.y = nil
        playing = request
    }

    private func stopFilm() {
        playing = nil
        // The sheet comes back low, as it opens.
        stand = .low
        if case .trip(let id) = selection, let trip = data.trip(id) {
            let film = data.film(trip)
            show([film.center], minimumWidthMeters: film.viewWidthMeters, sheet: .low, seconds: 0.8)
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
            // Like the names on Apple's maps, a pin stops growing at the largest normal text size, and a long press
            // shows its name in the large content viewer (S-38: at the accessibility sizes the names ran over the
            // screen's edge, "2 world region…", "…rthern Europe").
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityShowsLargeContentViewer { Text(verbatim: shownName) }
            .accessibilityLabel(Text(verbatim: WorldMapPinText.label(for: group.pin, groupSize: group.memberIDs.count)))
            .accessibilityHint(Text(group.memberIDs.count > 1 ? "Zoomt hinein" : "Öffnet die Fotos"))
            .accessibilityIdentifier("worldmap.pin.\(levelName)")
    }

    /// The name the pin shows: "3 Länder" for a group of countries or regions, else the pin's name.
    private var shownName: String {
        WorldMapPinText.shownName(of: group.pin, members: group.memberIDs.count)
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
        // Its parts are `WorldMapPinLayout`'s: the map groups pins by the size they make (`WorldMapPinMeasure`).
        case .worldRegion, .country:
            HStack(spacing: WorldMapPinLayout.capsuleSpacing) {
                cover(side: WorldMapPinLayout.capsulePhoto)
                Text(verbatim: shownName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .padding(.leading, WorldMapPinLayout.capsuleLeading).padding(.trailing, WorldMapPinLayout.capsuleTrailing)
            .frame(minHeight: WorldMapPinLayout.minimumSide)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        case .trip, .place:
            VStack(spacing: WorldMapPinLayout.circleSpacing) {
                if group.memberIDs.count > 1 {
                    Text(verbatim: String(group.memberIDs.count))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(Theme.onAccent)
                        .frame(width: WorldMapPinLayout.circle, height: WorldMapPinLayout.circle)
                        .background(Theme.accent, in: Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 3))
                } else {
                    cover(side: WorldMapPinLayout.circle).overlay(Circle().stroke(.white, lineWidth: 3))
                }
                Text(verbatim: shownName)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, WorldMapPinLayout.captionHorizontal).padding(.vertical, WorldMapPinLayout.captionVertical)
                    .background(.regularMaterial, in: Capsule())
                    .frame(maxWidth: WorldMapPinLayout.captionMaxWidth)
            }
            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        }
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
            // The whole circle takes the tap, not only the xmark: a plain button reacts only where its label draws, and
            // the circle is put on outside it (Fuchs' iPhone, 2.12.2026, I-05: "das X muss einige Male geklickt
            // werden, bis es schließt"; `ButtonHitAreaSourceTests`).
            Button(action: onClose) {
                Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: buttonSide, height: buttonSide)
                    .contentShape(Circle())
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
                    .contentShape(Capsule())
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
