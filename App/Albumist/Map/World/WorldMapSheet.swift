import SwiftUI
import AlbumistCore
import AlbumistMap

/// The sheet under the map for laypeople: the trips, or the chosen country, trip or place, each
/// with one main button. Rows and photos are buttons; the close button goes back to the trips.
///
/// The sheet cannot be swiped away, and the map's own close button stands behind it (senior
/// review 4, V-02): VoiceOver's escape (a Z with two fingers) goes back to the trips, and on the
/// trips closes the map; each heading of the sheet has the action "Karte schließen".
struct WorldMapSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(Purchases.self) private var purchases
    let data: WorldMapData
    @Binding var selection: WorldMapSelection
    let onTap: (MapTapAction) -> Void
    let onPlay: (MapTrip) -> Void
    /// "Alle Länder als Liste" (A43): the passport's list stays one tap away. Hidden when nil.
    var onCountryList: (() -> Void)?
    /// Closes the whole map (VoiceOver's escape on the trips, "Karte schließen").
    var onCloseMap: () -> Void = {}
    @State private var story: WorldPhotoStory?
    @State private var openingStory = false
    /// Round buttons grow with the text size (their size at the default text size).
    @ScaledMetric(relativeTo: .body) private var buttonSide: CGFloat = 44
    @State private var viewing: PhotoViewer.Start?
    @State private var countryPhotos: CountryCode?
    /// How the sheet stands (it starts low), kept by the map (`WorldMapSheet+Stand`).
    @Binding var stand: Stand
    /// Where the sheet's top is, measured for the map.
    let top: Top
    /// The title's line, as large as the text size has it: the sheet's edge shows it (`edgeHeight`).
    @ScaledMetric(relativeTo: .title2) private var titleLine: CGFloat = 28

    struct CountryCode: Identifiable { let id: String }

    var body: some View {
        sheetContent
        .fullScreenCover(item: $story) { story in
            PhotoStoryView(story: story)
        }
        .fullScreenCover(item: $viewing) { start in
            PhotoViewer(ids: start.ids, current: start.id, showsInfo: true)
        }
        .sheet(item: $countryPhotos) { code in
            NavigationRoot {
                CountryPhotosView(code: code.id)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Fertig") { countryPhotos = nil }
                        }
                    }
            }
            .environment(model)
            // A whole page with its own navigation (DS-12b, `SheetSize`).
            .sheetSize(.page)
        }
        // The map's own heights (`SheetSizeSourceTests.mapsOwn`): 42 % like Apple Maps' sheet, the map above it usable,
        // 55 % at the accessibility text sizes, where 42 % held only the title (S-38); set in the sheet's own view. Pulled
        // down it keeps its edge with the grabber and the title (Fuchs' iPhone, 4.12.2026).
        .presentationDetents([edgeHeight, lowHeight, .large], selection: height)
        .presentationBackgroundInteraction(.enabled(upThrough: lowHeight))
        // Apple's way for a sheet that grows before its list scrolls (Fuchs' iPhone, 2.12.2026, I-06: "lässt sich
        // nicht ziehen"). On its own it did not do it here: on the Mac (proofs 46836403166 and 46935504623) and on
        // Fuchs' iPhone a pull on the list scrolled it in the low sheet; the low list does not scroll (`sheetContent`).
        .presentationContentInteraction(.resizes)
        // Solid, not iOS 26's see-through glass: on glass the sheet took the blue of the sea, and
        // "11 Länder, 12 Reisen", "Alle Länder als Liste" and "Oktober 2024 · 16 Fotos" fell below
        // 4.5:1 (Apple's audit, S-37; the same as the photo's details in `PhotoViewer`).
        .presentationBackground(Theme.background)
        .interactiveDismissDisabled()
        .accessibilityAction(.escape) { escape() }
    }

    /// VoiceOver's escape: back to the trips, as the sheet's close button; on the trips the map
    /// closes.
    private func escape() {
        if selection == .home { onCloseMap() } else { selection = .home }
    }

    /// The head (title, numbers, main button) stands above the list, so a pull on it moves the sheet as by its grabber
    /// (Fuchs 2.12.2026, I-06); the low list does not scroll either, so a pull on a trip moves the sheet, as in Apple Maps
    /// (Mac proof 46935504623); full, or with VoiceOver or Switch Control, it scrolls. At the accessibility sizes the
    /// head can be taller than the low sheet (S-38): there head and list scroll together and the grabber moves the sheet.
    private var sheetContent: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top.y = $0 }
    }

    @ViewBuilder private var content: some View {
        if typeSize.isAccessibilitySize {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    head
                    list
                }
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.vertical, Theme.Spacing.xl)
            }
            .scrollBounceBehavior(.basedOnSize)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) { head }
                    .padding(.horizontal, Theme.Spacing.l)
                    .padding(.top, Theme.Spacing.xl)
                    .padding(.bottom, Theme.Spacing.m)
                    // At its edge only the title's line (`edgeHeight`), cut from the top: the taller head stood centred
                    // and hid the title to pull on (K-MAP2, #98 full run 47416295807).
                    .frame(height: stand == .edge ? Self.edgeHeight(titleLine: titleLine) : nil, alignment: .top)
                    .clipped()
                if stand != .edge {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Theme.Spacing.m) { list }
                            .padding(.horizontal, Theme.Spacing.l)
                            .padding(.bottom, Theme.Spacing.xl)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollDisabled(stand != .full && !voiceOver && !switchControl)
                }
            }
        }
    }

    /// The head of what the sheet shows: its title, numbers and main button.
    @ViewBuilder private var head: some View {
        switch selection {
        case .home: home
        case .country(let key): country(key)
        case .trip(let id): if let trip = data.trip(id) { tripView(trip) } else { home }
        case .place(let id, let index): if let trip = data.trip(id) { placeView(trip, index) } else { home }
        }
    }

    /// The rest under the head: the trips, a trip's stops and photos, a place's photos.
    @ViewBuilder private var list: some View {
        switch selection {
        case .home: homeList
        case .country(let key): countryList(key)
        case .trip(let id): if let trip = data.trip(id) { tripList(trip) } else { homeList }
        case .place(let id, let index): if let trip = data.trip(id) { placeList(trip, index) } else { homeList }
        }
    }

    // MARK: Parts

    private func header(_ title: String, _ subtitle: String?, closable: Bool) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: 3) {
                // Wraps, never cut (S-38: Apple's audit called the title clipped at the largest text).
                Text(verbatim: title).font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("worldmap.sheet.title")
                    .accessibilityAction(named: Text("Karte schließen")) { onCloseMap() }
                if let subtitle { Text(verbatim: subtitle).font(.subheadline).foregroundStyle(.noteText).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            if closable {
                Button {
                    selection = .home
                } label: {
                    Image(systemName: "xmark").font(.subheadline.weight(.bold)).frame(width: buttonSide, height: buttonSide)
                        .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Schließen"))
                .accessibilityIdentifier("worldmap.sheet.close")
            }
        }
    }

    /// A trip: tapped, it shows on the map with its photos; a trip that plays as a film has its
    /// own "Abspielen" next to it, which plays it at once (A69, Fuchs 30.11.2026). The list
    /// stays in date order. At the large text sizes the button goes under the trip.
    private func tripRow(_ trip: MapTrip) -> some View {
        let plays = data.film(trip).kind == .film
        let open = Button {
            onTap(.showTrip(trip.id))
        } label: {
            HStack(spacing: Theme.Spacing.m) {
                Group {
                    if let cover = data.cover(trip) {
                        AssetThumbnail(id: cover, side: 112).environment(\.thumbnailShowsVideoLength, false).environment(\.photoPlace, .thumbnail(side: 56))
                    } else {
                        Rectangle().fill(Color(uiColor: .tertiarySystemFill))
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: trip.title).font(.body.weight(.semibold)).lineLimit(2)
                    Text(verbatim: WorldMapText.rowDetail(trip)).font(.subheadline).foregroundStyle(.noteText)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("worldmap.trip")
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
        return layout {
            open
            if plays {
                rowPlayButton(trip, locked: purchases.filmBadge(data.freeFilm(trip)).isLocked)
            }
        }
        .padding(Theme.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func grid(_ ids: [AssetID], all: [AssetID]) -> some View {
        let shown = Array(ids.prefix(9))
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
            ForEach(Array(shown.enumerated()), id: \.element) { offset, id in
                Button {
                    viewing = PhotoViewer.Start(id: id, ids: all)
                } label: {
                    AssetThumbnail(id: id, side: 240).environment(\.thumbnailShowsVideoLength, false)
                        .environment(\.photoPlace, offset == shown.count - 1 && ids.count > shown.count ? .covered : nil)
                        .aspectRatio(1, contentMode: .fill)
                        .overlay {
                            if offset == shown.count - 1 && ids.count > shown.count {
                                ZStack {
                                    Theme.OnPhoto.more
                                    Text(verbatim: "+\(ids.count - shown.count + 1)").font(.title3.weight(.bold)).foregroundStyle(.white)
                                }
                            }
                        }
                        .clipped()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Foto öffnen"))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
    }
}

// MARK: Screens

extension WorldMapSheet {
    @ViewBuilder private var home: some View {
        let trips = data.trips
        // Every country with photos and every trip, as start page and passport (Z41): the one count the map was made with (Fable
        // B1-W1). The map draws no photo near today's home: a trip to that town is in the number, not in the list below (Z598, B10).
        let countries = data.summary?.countries.count ?? 0, tripCount = data.count?.trips.count ?? trips.count
        let subtitle = [String(localized: "\(countries) Länder"), String(localized: "\(tripCount) Reisen")].joined(separator: ", ")
        // The map's one name, as the start page's heading above it (A159 point 9: the sheet said "Deine Reisen", the title of
        // the trips' own page too).
        header(String(localized: "Deine Welt"), trips.isEmpty ? nil : subtitle, closable: false)
        // Under the title, not after the trips: with twenty trips the end of the list is far
        // below the sheet's 42 %, and the list is how people found their countries before.
        if let onCountryList {
            Button(action: onCountryList) {
                // At the accessibility sizes the symbol above the words: "Län-der" broke beside it (A144, D-68).
                Label("Alle Länder als Liste", systemImage: "list.bullet").font(.body.weight(.semibold))
                    .labelStyle(WholeWordsLabelStyle())
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .accessibilityIdentifier("worldmap.countryList")
        }
    }

    @ViewBuilder private var homeList: some View {
        let trips = data.trips
        if trips.isEmpty && data.loaded {
            ContentUnavailableView("Noch keine Reisen", systemImage: "map",
                                   description: Text("Sobald Albumist Reisen in deinen Fotos findet, stehen sie hier und auf der Karte."))
        }
        LazyVStack(spacing: Theme.Spacing.s) {
            ForEach(trips) { tripRow($0) }
        }
    }

    @ViewBuilder private func country(_ key: String) -> some View {
        let trips = data.trips(inCountry: key)
        let name = WorldMapText.countryName(key)
        let photos = data.summary?.countries.first { $0.code == key }?.photoCount ?? trips.reduce(0) { $0 + ($1.geometry.countryPhotos[key] ?? 0) }
        let photoCount = String(localized: "\(photos) \(photos.formatted()) Fotos")
        header(name, [String(localized: "\(trips.count) Reisen"), photoCount].joined(separator: " · "), closable: true)
        mainButton("Alle Fotos ansehen", systemImage: "photo.on.rectangle", identifier: "worldmap.country.photos") {
            countryPhotos = CountryCode(id: key)
        }
    }

    @ViewBuilder private func countryList(_ key: String) -> some View {
        ForEach(data.trips(inCountry: key)) { tripRow($0) }
    }

    @ViewBuilder private func tripView(_ trip: MapTrip) -> some View {
        let film = data.film(trip)
        // The time once: not again under a name that says it (second check 2.12.2026, M3, as in the list, S-37).
        header(trip.title, WorldMapText.rowDetail(trip), closable: true)
        switch film.kind {
        case .film:
            playButton(trip, locked: purchases.filmBadge(data.freeFilm(trip)).isLocked)
        case .photoStory:
            mainButton("Fotos ansehen", systemImage: "photo.on.rectangle", identifier: "worldmap.story") {
                openStory(trip, places: Array(trip.geometry.places.indices))
            }
        case .nothing:
            // Only screenshots, documents or signs: the grid below shows them, nothing plays (Z721).
            EmptyView()
        }
    }

    @ViewBuilder private func tripList(_ trip: MapTrip) -> some View {
        let film = data.film(trip)
        let photos = data.photos(trip)
        switch film.kind {
        case .film:
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                ForEach(Array(film.stations.enumerated()), id: \.offset) { _, station in
                    stationRow(trip, station)
                }
            }
            .padding(.vertical, Theme.Spacing.xs)
        case .photoStory:
            whyAStory(trip)
        case .nothing:
            EmptyView()
        }
        grid(photos.preview, all: photos.all)
    }

    private func stationRow(_ trip: MapTrip, _ station: TripFilmStation) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            Circle().fill(Color.orange).frame(width: 12, height: 12)
                .overlay(Circle().stroke(Color.orange.opacity(0.3), lineWidth: 6))
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: WorldMapText.placeName(trip, station.mainPlaceIndex)).font(.body)
                if let others = FilmTexts.others(trip, station) {
                    Text(verbatim: others).font(.footnote).foregroundStyle(.noteText)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func placeView(_ trip: MapTrip, _ index: Int) -> some View {
        let photos = data.photos(trip)
        let own = photos.photos(ofPlaces: [index])
        let count = trip.geometry.places.indices.contains(index) ? trip.geometry.places[index].photoCount : own.count
        // A place without a name is called by the trip's name, which may say the time already, also in other words.
        let name = WorldMapText.placeName(trip, index)
        let photoCount = String(localized: "\(count) \(count.formatted()) Fotos")
        let subtitle = trip.geometry.nameSaysWhen(name) ? photoCount
            : WorldMapText.rowDetail(title: name, when: WorldMapText.when(trip.geometry), photos: photoCount)
        header(name, subtitle, closable: true)
        // A place with nothing but papers has no story either (Z721).
        if !photos.story(ofPlaces: [index]).isEmpty {
            mainButton("Fotos ansehen", systemImage: "photo.on.rectangle", identifier: "worldmap.story") {
                openStory(trip, places: [index])
            }
        }
    }

    /// Opens the story once it is known what it leaves out (`WorldMapData.story`, a second at most), unless the user went on meanwhile.
    private func openStory(_ trip: MapTrip, places: [Int]) {
        guard !openingStory else { return }
        openingStory = true
        let asked = selection
        Task {
            defer { openingStory = false }
            let ready = await data.story(trip, places: places)
            if selection == asked, viewing == nil, countryPhotos == nil { story = ready }
        }
    }

    @ViewBuilder private func placeList(_ trip: MapTrip, _ index: Int) -> some View {
        let photos = data.photos(trip)
        let own = photos.photos(ofPlaces: [index])
        if trip.geometry.places.count > 1 {
            Button {
                onTap(.showTrip(trip.id))
            } label: {
                Text("Zur ganzen Reise „\(trip.title)“").font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .accessibilityIdentifier("worldmap.place.trip")
        }
        grid(photos.shown(ofPlaces: [index]), all: own)
    }
}

private extension WorldMapSheet {
    var edgeHeight: PresentationDetent { .height(Self.edgeHeight(titleLine: titleLine)) }

    /// The sheet's low height: 42 %, 55 % at the accessibility text sizes (S-38).
    var lowHeight: PresentationDetent { .fraction(CGFloat(Self.lowShare(accessibility: typeSize.isAccessibilitySize))) }

    /// The sheet's height as the system moves it: at its edge, low or full (`stand`), as the text size has them now.
    var height: Binding<PresentationDetent> {
        Binding(get: { stand == .full ? .large : stand == .edge ? edgeHeight : lowHeight },
                set: { stand = $0 == .large ? .full : $0 == edgeHeight ? .edge : .low })
    }
}
