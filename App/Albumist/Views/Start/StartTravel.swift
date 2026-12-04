import SwiftUI
import AlbumistCore
import AlbumistMap

/// What the start page "Reisen" knows of the trips beyond their suggestions (draft 1 of A95 with the film offer A92,
/// Fuchs 4.12.2026): which trip plays as a film, how many favourites each has, and the map's data to play them, the
/// same as the map's (`WorldMapData`). Worked out off the main thread once the first analysis went through, again
/// when the analysis made its suggestions anew and when the switch for the map changes, never in a body. With "Orte online genauer bestimmen"
/// off there is no map and no film ("Nur Länder und Regionen"): every trip counts as one without a film.
@MainActor @Observable
final class StartTravel {
    /// What a load is made for: the suggestions as the analysis made them last (`ProposalSnapshot.generatedAt`, new
    /// after each analysis and recount), not every change of the facts while an analysis runs.
    struct Key: Hashable {
        var suggestions: Date?
        /// "Orte online genauer bestimmen".
        var online: Bool
        var analysedOnce: Bool
    }

    /// The map's data, for the films; nil with the switch off and before the first load.
    private(set) var map: WorldMapData?
    /// Per trip: its favourites and whether it plays as a film (`StartPage.Input.tripFacts`); nil until worked out.
    private(set) var facts: [AlbumistID: StartPage.TripFacts]?
    @ObservationIgnored private var loadedFor: Key?

    func load(_ model: AppModel, for key: Key) async {
        // No big trip and no film before the first analysis went through (draft 1: "noch ohne Film").
        guard key.analysedOnce, key != loadedFor else { return }
        let trips = model.proposals.filter { $0.kind.area == .trips }.map(\.id)
        let allFacts = model.facts
        var data: WorldMapData?
        if key.online {
            let made = WorldMapData()
            await made.load(model)
            data = made
        }
        guard !Task.isCancelled else { return }
        let mapTrips = data?.summary?.trips ?? []
        // About linear in the photos and the trips' route points: off the main thread.
        let worked = await Task.detached(priority: .userInitiated) { () -> [AlbumistID: StartPage.TripFacts] in
            let wanted = Set(trips)
            var favourites: [AlbumistID: Int] = [:]
            for fact in allFacts where fact.asset.isFavorite {
                if let trip = fact.tripID, wanted.contains(trip) { favourites[trip, default: 0] += 1 }
            }
            var films: [AlbumistID: Bool] = [:]
            for trip in mapTrips where wanted.contains(trip.id) && films[trip.id] == nil {
                films[trip.id] = TripFilm(geometry: trip.geometry).kind == .film
            }
            var facts: [AlbumistID: StartPage.TripFacts] = [:]
            for id in trips where facts[id] == nil {
                facts[id] = StartPage.TripFacts(favorites: favourites[id] ?? 0, playsAsFilm: films[id] ?? false)
            }
            return facts
        }.value
        guard !Task.isCancelled else { return }
        map = data
        facts = worked
        loadedFor = key
        // The offer begins the first time a trip plays as a film (`FilmOffer`).
        FilmOfferStore.shared.begin(possible: worked.values.contains { $0.playsAsFilm })
    }

    /// The film of a trip, as the map plays it; nil when it plays no film (no map, or all at one place).
    func film(_ id: AlbumistID) -> FilmRequest? {
        guard let map, let trip = map.trip(id) else { return nil }
        let film = map.film(trip)
        guard film.kind == .film else { return nil }
        return FilmRequest(trip: trip, film: film, photos: map.photos(trip))
    }

    /// The trip plays as a film.
    func plays(_ id: AlbumistID) -> Bool { facts?[id]?.playsAsFilm ?? false }

    /// "Juni 2026 · 9 Tage · 5 Orte" under the big trip's name: the time only when the name does not say it already
    /// (S-37), the days and places as the film counts them (`FilmFacts`); without the map the days of its photos and
    /// its photos.
    func line(for proposal: AlbumProposal, title: String) -> String {
        if let map, let trip = map.trip(proposal.id) {
            let facts = FilmFacts(trip: trip, film: map.film(trip))
            var parts = [String]()
            let when = WorldMapText.when(trip.geometry)
            if !title.localizedStandardContains(when) { parts.append(when) }
            if facts.days > 0 { parts.append(String(localized: "\(facts.days) Tage")) }
            if facts.places > 1 { parts.append(String(localized: "\(facts.places) \(facts.places.formatted()) Orte")) }
            return Counted.join(parts)
        }
        return TravelText.line(title: title, range: proposal.dateRange, photos: proposal.assetIDs.count)
    }
}

/// The words of a trip without the map: "September 2026 · 8 Tage · 19 Fotos".
enum TravelText {
    static func line(title: String, range: DateInterval?, photos: Int) -> String {
        var parts = [String]()
        if let range {
            let end = range.end.addingTimeInterval(-1) > range.start ? range.end.addingTimeInterval(-1) : range.start
            let start = range.start.formatted(.dateTime.month(.wide).year())
            let last = end.formatted(.dateTime.month(.wide).year())
            let when = start == last ? start : "\(range.start.formatted(.dateTime.month(.wide))) – \(last)"
            if !title.localizedStandardContains(start) && !title.localizedStandardContains(last) { parts.append(when) }
            let calendar = Calendar.current
            let days = (calendar.dateComponents([.day], from: calendar.startOfDay(for: range.start),
                                                to: calendar.startOfDay(for: end)).day ?? 0) + 1
            if days > 0 { parts.append(String(localized: "\(days) Tage")) }
        }
        if photos > 0 { parts.append(String(localized: "\(photos) \(photos.formatted()) Fotos")) }
        return Counted.join(parts)
    }
}

// MARK: - The film

/// A trip's film from the start page over the whole screen (A92), as the map plays it: "Nochmal" plays the trip as it
/// is now again, or closes when it plays no film any more (a new analysis meanwhile).
struct StartFilm: View {
    @State var request: FilmRequest
    var again: (AlbumistID) -> FilmRequest?
    var onClose: () -> Void

    var body: some View {
        TripFlightView(request: request, onClose: onClose) {
            if let id = request.tripID, let next = again(id) { request = next } else { onClose() }
        }
        .id(request.id)
    }
}

// MARK: - "Deine Welt"

/// "Deine Welt" on top of the page (draft 1): the tile of the map with the user's countries and its numbers, opening
/// Apple's map (A43); with "Orte online genauer bestimmen" off it is the travel atlas, as before. The passport's tile
/// beside it comes with A93 (paused). Before the first trip abroad a calm line says what will come here.
struct StartWorldTile: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var outlines: [AtlasOutlines.Country] = []
    var onOpen: () -> Void

    var body: some View {
        let atlas = model.travelAtlas()
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            StartSectionHeader(title: Text("Deine Welt"))
            if atlas.countryCodes.isEmpty {
                Label {
                    Text("Die Karte füllt sich mit deiner ersten Reise.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "globe")
                }
                .font(.subheadline)
                .foregroundStyle(.noteText)
                .padding(Theme.Spacing.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("startPage.world.empty")
            } else {
                tile(atlas)
            }
        }
        .task { outlines = await AtlasOutlines.shared.load(from: model.worldMap) }
    }

    private func tile(_ atlas: TravelAtlas) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous)
        let numbers = Counted.join([String(localized: "\(atlas.tripCount) Reisen"), String(localized: "\(atlas.countryCodes.count) Länder"),
                                    String(localized: "\(atlas.cityCount) Städte")])
        return Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 0) {
                AtlasMap(outlines: outlines, highlighted: atlas.countryCodes)
                    .padding(Theme.Spacing.m)
                    .frame(maxWidth: .infinity)
                    .background(Theme.accent.opacity(0.06))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Theme.Spacing.xs) {
                        (opensMap ? Text("Karte") : Text("Reise-Atlas"))
                            .font(.headline)
                            .foregroundStyle(Color.primary)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    Text(verbatim: numbers)
                        .font(.subheadline)
                        .foregroundStyle(.noteText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(Theme.Spacing.l)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.card)
            .clipShape(shape)
            .contentShape(shape)
            .overlay {
                if contrast == .increased {
                    shape.strokeBorder(Color(uiColor: .separator), lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(opensMap ? Text("Karte, \(numbers)") : Text("Reise-Atlas, \(numbers)"))
        .accessibilityHint(opensMap ? Text("Öffnet die Karte") : Text("Öffnet den Reise-Atlas"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("startPage.atlas")
    }

    /// With "Orte online genauer bestimmen" off the tile opens the travel atlas instead (`OverviewView.openMap`).
    private var opensMap: Bool { model.settings.privacy.allowOnlineGeocoding }
}

// MARK: - The big trip

/// The big trip (draft 1): its photo across the page with its name, its time and "Film abspielen" on a dark veil, the
/// only place of the page with words on a photo (a moment to show, CLAUDE.md, "Maßstab"); at the accessibility text
/// sizes the words go under a wide strip of the photo. Above the name why it is here: the film offer ("Deine Reise mit
/// den meisten Lieblingsfotos") or "Neueste Reise". The photo opens the trip, "Film abspielen" plays today's film;
/// without a film (the map off, or all at one place) there is no button, the album is on the shelf below.
struct TravelHeroCard: View {
    var hero: TravelHero
    var proposal: AlbumProposal
    var title: String
    var line: String
    var covers: [AssetID]
    var hidesPreview: Bool
    var plays: Bool
    var onOpen: () -> Void
    var onPlay: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous)
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) {
                    photo(aspectRatio: 2)
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        badgeLabel
                        texts(onPhoto: false)
                        if plays { playButton(onPhoto: false) }
                    }
                    .padding(Theme.Spacing.l)
                }
                .background(Theme.card)
            } else {
                photo(aspectRatio: 1.05)
                    .overlay { veil.allowsHitTesting(false) }
                    .overlay(alignment: .topLeading) {
                        badgeLabel.padding(Theme.Spacing.m)
                    }
                    .overlay(alignment: .bottomLeading) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                            texts(onPhoto: true)
                            if plays { playButton(onPhoto: true) }
                        }
                        .padding(Theme.Spacing.l)
                    }
            }
        }
        .clipShape(shape)
        .overlay {
            if contrast == .increased {
                shape.strokeBorder(Color(uiColor: .separator), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("startPage.hero")
    }

    /// The photo is the button that opens the trip, behind the words (they let touches through to it).
    private func photo(aspectRatio: CGFloat) -> some View {
        Button(action: onOpen) {
            CoverPhoto(ids: covers, aspectRatio: aspectRatio, cornerRadius: 0, hidesPreview: hidesPreview,
                       placeholderSymbol: OrganizationArea.trips.symbol)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: Counted.join([title, line], separator: ", ")))
        .accessibilityValue(badge)
        .accessibilityHint(Text("Öffnet die Reise"))
        .accessibilityIdentifier("startPage.hero.open")
    }

    /// A dark veil from the middle down, so the white words keep their contrast on any photo (at least 4.5:1 where the
    /// small words stand, Apple's audit in the contrast run); darker with Increase Contrast.
    private var veil: some View {
        let strong = contrast == .increased
        return LinearGradient(stops: [.init(color: .black.opacity(0), location: 0.28),
                                      .init(color: .black.opacity(strong ? 0.82 : 0.68), location: 0.62),
                                      .init(color: .black.opacity(strong ? 0.9 : 0.8), location: 1)],
                              startPoint: .top, endPoint: .bottom)
    }

    private var badge: Text {
        switch hero.reason {
        case .mostFavorites: Text("Deine Reise mit den meisten Lieblingsfotos")
        case .mostPhotos: Text("Deine Reise mit den meisten Fotos")
        case .newest: Text("Neueste Reise")
        }
    }

    private var badgeLabel: some View {
        badge
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.black)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.white.opacity(0.9), in: Capsule())
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(true)
    }

    private func texts(onPhoto: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title)
                .font(.title.weight(.bold))
                .lineLimit(onPhoto ? 2 : nil)
                .minimumScaleFactor(onPhoto ? 0.8 : 1)
                .fixedSize(horizontal: false, vertical: true)
            if !line.isEmpty {
                Text(verbatim: line)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(onPhoto ? Color.white : Color.primary)
        .accessibilityHidden(true)
    }

    /// "Film abspielen": white on the photo, tinted under it.
    @ViewBuilder
    private func playButton(onPhoto: Bool) -> some View {
        if onPhoto {
            Button(action: onPlay) {
                Label("Film abspielen", systemImage: "play.fill")
                    .font(.headline)
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, Theme.Spacing.l)
                    .frame(minHeight: 46)
                    .background(Color.white, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .modifier(PlayButtonLabels(title: title))
        } else {
            // Tinted as the cards' buttons: at most one filled button per page (design rule 3), and what needs the
            // user first keeps it.
            Button(action: onPlay) {
                Label("Film abspielen", systemImage: "play.fill")
            }
            .buttonStyle(CardActionButtonStyle())
            .environment(\.cardActionFillsWidth, true)
            .modifier(PlayButtonLabels(title: title))
        }
    }
}

/// What VoiceOver and Voice Control know "Film abspielen" by: the trip's name, and the visible words.
private struct PlayButtonLabels: ViewModifier {
    var title: String

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(Text("\(title) als Film abspielen"))
            .accessibilityInputLabels([Text("Film abspielen"), Text("\(title) als Film abspielen")])
            .accessibilityIdentifier("startPage.hero.play")
    }
}

/// "▶" on a trip's photo on the shelf: plays its film at once (draft 1, critique 1: the photo opens the trip, the small
/// button plays). 44 points to tap, drawn smaller; dark glass so it shows on any photo.
struct TripPlayButton: View {
    var title: String
    var action: () -> Void
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 34

    var body: some View {
        Button(action: action) {
            Image(systemName: "play.fill")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Color.white)
                .frame(width: min(side, 48), height: min(side, 48))
                .background(Color.black.opacity(0.62), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityLabel(Text("\(title) als Film abspielen"))
        .accessibilityInputLabels([Text("Abspielen"), Text("\(title) als Film abspielen")])
        .accessibilityIdentifier("startPage.trip.play")
    }
}

/// Under the shelf with the map off: where the map and the films are (draft 1), until it is hidden.
struct StartOfflineNote: View {
    var onHide: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            Text("Karte und Reise-Filme gibt es mit „Orte online genauer bestimmen“ (Einstellungen › Datenschutz).")
                .font(.footnote)
                .foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: onHide) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.noteText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Hinweis ausblenden"))
            .accessibilityIdentifier("startPage.offlineNote.hide")
        }
        .padding(.leading, Theme.Spacing.l)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("startPage.offlineNote")
    }
}
