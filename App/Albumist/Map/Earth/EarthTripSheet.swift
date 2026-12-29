import SwiftUI
import AlbumistCore
import AlbumistMap

/// A trip's card on the globe, unfolded (E30-133, Fuchs 23.12.2026: „Wenn man unten auf das Album klickt sollte es sich nach oben
/// ausklappen“): its photo and words as on the card, its film, its places and all its photos, with the earth in sight above it. It is the
/// system's sheet: pulled up it fills the screen, pulled down it folds up again.
struct EarthTripSheet: View {
    var trip: EarthContent.Trip
    var card: PassportTrip?
    /// The trip's page; nil for a trip put aside („Nicht jetzt“), which has none.
    var onPage: (@MainActor () -> Void)?
    /// Apple's map at a trip without a page; nil too with „Orte online genauer bestimmen“ off.
    var onMap: (@MainActor () -> Void)?
    /// The place whose photo on the map was tapped, into `TripGeometry.places`.
    var chosen: Int?
    /// The photos of one place alone are shown (its main one there), or all of them again.
    var onPlace: @MainActor (Int?) -> Void = { _ in }
    var onClose: @MainActor () -> Void
    /// The film or a photo covers the globe, or is gone again.
    var onCover: (Bool) -> Void
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var photos: [AssetID] = []
    /// The place whose photos alone are shown, by its order on the trip.
    @State private var place: Int?
    @State private var viewing: PhotoViewer.Start?
    /// Its film, through the gate of the free films (`TripPageFilm`).
    @State private var playing: AlbumistID?

    private var title: String { card?.title ?? trip.title }
    private var line: String { EarthWords.line(card, of: trip) }

    var body: some View {
        let places = places
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Group {
                    head
                    buttons
                }
                .padding(.horizontal, Theme.Spacing.l)
                if places.count > 1 {
                    chips(places)
                } else if let only = places.first, !title.localizedStandardContains(only.name) {
                    Label { Text(verbatim: only.name) } icon: { Image(systemName: "mappin.and.ellipse") }
                        .font(.subheadline)
                        .foregroundStyle(.noteText)
                        .padding(.horizontal, Theme.Spacing.l)
                }
                if !(card?.hidesPreview ?? false) { grid(shown(places)) }
            }
            .padding(.top, 20)
            .padding(.bottom, Theme.Spacing.xl)
        }
        .modifier(TripPageFilm(playing: $playing, onCover: onCover))
        .fullScreenCover(item: $viewing) { start in
            PhotoViewer(ids: start.ids, current: start.id, showsInfo: true)
        }
        .onChange(of: viewing != nil) { _, shows in onCover(shows) }
        .onAppear { photos = allPhotos }
        .onChange(of: chosen, initial: true) { _, chosen in
            // A trip to one place has no choice, and shows all its photos.
            if let chosen, places.count > 1 { place = places.firstIndex { $0.indices.contains(chosen) } }
        }
    }

    // MARK: Its head

    /// The card as it was, now with its way back; at the accessibility sizes the words stand under the photo, where all of them have room.
    private var head: some View {
        let large = typeSize.isAccessibilitySize, shape = RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            EarthTripCover(trip: trip, card: card, aspectRatio: 2.4, showsWords: !large)
                .clipShape(shape)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(title), \(line)"))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("world.sheet.title")
                .overlay(alignment: .topTrailing) { close }
            if large {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title).font(.title2.bold())
                    Text(verbatim: line).font(.subheadline).foregroundStyle(.noteText)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            }
        }
    }

    private var close: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Color.white)
                .frame(minWidth: 32, minHeight: 32)
                .background(Theme.OnPhoto.circle, in: Circle())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(Theme.Spacing.xs)
        .accessibilityLabel(Text("Schließen"))
        .accessibilityIdentifier("world.sheet.close")
    }

    /// The film first where the trip plays one, beside it the way on; alone it is the filled one.
    @ViewBuilder
    private var buttons: some View {
        if model.travel.plays(trip.id) {
            if onPage != nil || onMap != nil {
                TripBarLayout(spacing: Theme.Spacing.s) {
                    wayOn.buttonStyle(SecondaryButtonStyle())
                    film
                }
                .environment(\.sideBySideButtons, true)
            } else {
                film
            }
        } else {
            wayOn.buttonStyle(PrimaryButtonStyle())
        }
    }

    private var film: some View {
        // The whole name, which tells two trips to one place apart, as the film buttons of the passport say it.
        let locked = purchases.filmBadge(model.travel.freeFilm(trip.id)).isLocked, title = card?.fullTitle ?? trip.title
        return Button { playing = trip.id } label: {
            Label { Text("Film abspielen") } icon: { FilmPlayGlyph(locked: locked) }
        }
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityLabel(locked ? Text("\(title) als Film abspielen, mit der Vollversion") : Text("\(title) als Film abspielen"))
        .accessibilityInputLabels([Text("Film abspielen")])
        .accessibilityIdentifier("world.sheet.play")
    }

    @ViewBuilder
    private var wayOn: some View {
        if let onPage {
            Button("Ganze Reise", action: onPage)
                .accessibilityHint(Text("Öffnet die Seite der Reise"))
                .accessibilityIdentifier("world.sheet.page")
        } else if let onMap {
            Button("Karte öffnen", action: onMap)
                .accessibilityIdentifier("world.sheet.map")
        }
    }

    // MARK: Its places

    /// A place of the trip as its film counts it: „3 Orte“ are these three.
    struct Place {
        var name: String
        /// Into `TripGeometry.places`, as `indices`.
        var main: Int
        var indices: [Int]
    }

    /// None before the map's data is there, or without it: then the line on the card names no number of places either.
    private var places: [Place] {
        guard let map = model.travel.map?.trip(trip.id) else { return [] }
        return (model.travel.places[trip.id] ?? []).map {
            .init(name: WorldMapText.placeName(map, $0.mainPlaceIndex), main: $0.mainPlaceIndex, indices: $0.placeIndices)
        }
    }

    /// The places in the trip's order; a tap shows the photos of one alone.
    private func chips(_ places: [Place]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Spacing.s) {
                chip(Text("Alle"), isOn: place == nil) { show(nil, of: places) }
                ForEach(places.indices, id: \.self) { index in
                    chip(Text(verbatim: places[index].name), isOn: place == index) { show(place == index ? nil : index, of: places) }
                }
            }
            .padding(.horizontal, Theme.Spacing.l)
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Nach Ort filtern"))
        .accessibilityIdentifier("world.sheet.places")
    }

    private func show(_ index: Int?, of places: [Place]) {
        place = index
        onPlace(index.map { places[$0].main })
    }

    private func chip(_ name: Text, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            name.font(.subheadline.weight(isOn ? .semibold : .regular)).lineLimit(1)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(isOn ? Theme.onFill : Color.primary)
                .background(isOn ? Theme.fill : Color(uiColor: .tertiarySystemFill), in: Capsule())
                .minimumHitTarget()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Its photos

    /// All of them, oldest first: those of its page, for a trip without one those the map has of it.
    private var allPhotos: [AssetID] {
        if let proposal = model.proposals.first(where: { $0.id == trip.id }) { return model.members(of: proposal) }
        // Without what the user took out of it, as it is counted.
        let photos = Set(model.facts.lazy.filter { $0.tripID == trip.id }.map(\.asset.id)).subtracting(model.removedFromProposals[trip.id] ?? [])
        return PreviewPicker.chronological(photos, dates: model.creationDates)
    }

    private func shown(_ places: [Place]) -> [AssetID] {
        guard let place, places.indices.contains(place), let map = model.travel.map, let known = map.trip(trip.id) else { return photos }
        let own = Set(map.photos(known).photos(ofPlaces: places[place].indices))
        return photos.filter(own.contains)
    }

    private func grid(_ ids: [AssetID]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
            ForEach(ids, id: \.self) { id in
                Button { viewing = PhotoViewer.Start(id: id, ids: ids) } label: {
                    // The square comes from the column, the photo fills it.
                    Color.clear.aspectRatio(1, contentMode: .fit)
                        .overlay { AssetThumbnail(id: id, side: 134) }
                        .clipped()
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(AssetThumbnail.spokenDate(model.creationDates[id], facts: model.factsByID[id])))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("world.sheet.photos")
    }
}
