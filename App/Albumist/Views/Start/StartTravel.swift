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
    /// The page's taps on a film, through the gate of the free films (`FilmStarter`).
    let films = FilmStarter()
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
    }

    /// The film of a trip, as the map plays it; nil when it plays no film (no map, or all at one place). It plays only
    /// through the gate of the free films (`FilmStart`).
    func film(_ id: AlbumistID) -> FilmRequest? {
        guard let map, let trip = map.trip(id) else { return nil }
        let film = map.film(trip)
        guard film.kind == .film else { return nil }
        // Behind Fuchs' hidden switch the new film on its map (E30-42, `FilmSwitchStore`); either way through the one gate.
        let chosen = FilmSwitchStore.shared.current
        guard chosen.edition == .journey else {
            return FilmRequest(trip: trip, film: film, photos: map.photos(trip), free: map.freeFilm(trip))
        }
        return FilmRequest(journey: trip, photos: map.lookedPhotos(trip), map: chosen.mapLook, free: map.freeFilm(trip))
    }

    /// The trip as the free films count it (the start page's counter and lock); nil without the map.
    func freeFilm(_ id: AlbumistID) -> FreeFilm? {
        guard let map, let trip = map.trip(id) else { return nil }
        return map.freeFilm(trip)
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
            if !trip.geometry.nameSaysWhen(title) && !title.localizedStandardContains(when) { parts.append(when) }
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
            let calendar = Calendar.current
            let months = NameSaysWhen.months(from: (calendar.component(.year, from: range.start), calendar.component(.month, from: range.start)),
                                             to: (calendar.component(.year, from: end), calendar.component(.month, from: end)))
            let said = NameSaysWhen.check(title, months: months) || title.localizedStandardContains(start) || title.localizedStandardContains(last)
            if !said { parts.append(when) }
            let days = LocalTime.days(from: range.start, to: end, in: calendar.timeZone) + 1
            if days > 0 { parts.append(String(localized: "\(days) Tage")) }
        }
        if photos > 0 { parts.append(String(localized: "\(photos) \(photos.formatted()) Fotos")) }
        return Counted.join(parts)
    }
}

// MARK: - The film

/// A trip's film from the start page over the whole screen (A92), as the map plays it: "Nochmal" plays the trip as it
/// is now again, through the gate of the free films (`FilmStarter`): a trip that took its free film plays again for
/// good; one that found none left when it counted shows the purchase sheet in the film. It closes when the trip plays
/// no film any more (a new analysis meanwhile).
struct StartFilm: View {
    @State var request: FilmRequest
    var again: (AlbumistID) -> FilmRequest?
    var onClose: () -> Void
    @Environment(Purchases.self) private var purchases
    @State private var films = FilmStarter()

    var body: some View {
        ZStack {
            TripFlightView(request: request, onClose: onClose, onAgain: playAgain)
                .id(request.id)
        }
        .filmGate(films) { request = $0 }
    }

    private func playAgain() {
        guard let id = request.tripID, let next = again(id) else { return onClose() }
        films.start(next, purchases: purchases) { request = $0 }
    }
}

// MARK: - The big trip

/// The big trip (draft 1): its photo across the page with its name, its time and "Film abspielen" on a dark veil, the
/// only place of the page with words on a photo (a moment to show, CLAUDE.md, "Maßstab"); at the accessibility text
/// sizes the words go under a wide strip of the photo. Above the name "Neueste Reise" when it is the newest trip; the
/// film offer says nothing of why (`reasonLine`). The photo opens the trip, "Film abspielen" plays today's film;
/// without a film (the map off, or all at one place) there is no button, the album is on the shelf below.
struct TravelHeroCard: View {
    var hero: TravelHero
    var proposal: AlbumProposal
    var title: String
    var line: String
    var covers: [AssetID]
    var hidesPreview: Bool
    var plays: Bool
    /// The trip as the free films count it (`StartTravel.freeFilm`): the lock on "Film abspielen" while its film waits
    /// for the full version, and the line under it (`Purchases.filmBadge`, draft 1); the trip itself opens as always.
    var free: FreeFilm?
    var onOpen: () -> Void
    var onPlay: () -> Void
    @Environment(Purchases.self) private var purchases
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    /// The words over the photo with their padding, measured for the veil (`TravelHeroVeil`).
    @State private var wordsHeight: CGFloat = 0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous)
        let badge = purchases.filmBadge(free, offer: hero.reason.isOffer)
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) {
                    photo(aspectRatio: 2)
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        if let reasonLine { badgeLabel(reasonLine, onPhoto: false) }
                        texts(onPhoto: false)
                        if plays {
                            playButton(onPhoto: false, locked: badge.isLocked)
                            footLine(badge, onPhoto: false)
                        }
                    }
                    .padding(Theme.Spacing.l)
                }
                .background(Theme.card)
            } else {
                photo(aspectRatio: 1.05)
                    .overlay { TravelHeroVeil(wordsHeight: wordsHeight) }
                    .overlay(alignment: .topLeading) {
                        if let reasonLine { badgeLabel(reasonLine, onPhoto: true).padding(Theme.Spacing.m) }
                    }
                    .overlay(alignment: .bottomLeading) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                            texts(onPhoto: true)
                            if plays {
                                playButton(onPhoto: true, locked: badge.isLocked)
                                footLine(badge, onPhoto: true)
                            }
                        }
                        .padding(Theme.Spacing.l)
                        .onGeometryChange(for: CGFloat.self) { GeometryCycleWatch.noteTransform("StartTravel.heroWords", $0.size.height) } action: {
                            GeometryCycleWatch.note("StartTravel.heroWords", $0)
                            wordsHeight = $0
                        }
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
        .accessibilityValue(reasonLine ?? Text(verbatim: ""))
        .accessibilityHint(Text("Öffnet die Reise"))
        .accessibilityIdentifier("startPage.hero.open")
    }

    /// "Neueste Reise" over the newest trip. The film offer has no line: why its trip was chosen (the most favourites,
    /// else the most photos) is the app's sum, which nobody needs to know (Fuchs 17.12.2026: „Warum eigentlich deine
    /// Reisen mit den meisten Lieblingsfotos? Wer soll das wissen?“; until then "Deine Reise mit den meisten
    /// Lieblingsfotos", the strip over the film that the tab bar's glass bent in the screenshots).
    private var reasonLine: Text? {
        hero.reason.isOffer ? nil : Text("Neueste Reise")
    }

    /// On the photo black on solid white (Apple's audit failed the black words through 10 % of the photo once, PR #102);
    /// under it the card's own colours, no white patch on the dark card. A rounded rectangle, not a capsule, capped at
    /// AX1 as the cards' badges: at AX5 four lines stood out of a capsule's round ends, "D" at 1.3:1 (A144, D-22).
    private func badgeLabel(_ text: Text, onPhoto: Bool) -> some View {
        text
            .font(.footnote.weight(.semibold))
            .foregroundStyle(onPhoto ? Color.black : Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(onPhoto ? Color.white : Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .fixedSize(horizontal: false, vertical: true)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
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

    /// The free films' line under the button (draft 1); on the photo white over the darkest part of the veil. What it
    /// costs in the text's own size and colour, not as a small grey footnote (A144, D-65).
    @ViewBuilder
    private func footLine(_ badge: FilmBadge, onPhoto: Bool) -> some View {
        if let line = badge.line {
            line
                .font(.subheadline)
                .foregroundStyle(onPhoto ? Color.white : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("startPage.hero.freeFilms")
        }
    }

    /// "Film abspielen": white on the photo, tinted under it; with the lock when the film waits for the full version.
    @ViewBuilder
    private func playButton(onPhoto: Bool, locked: Bool) -> some View {
        let playSymbol = locked ? "lock.fill" : "play.fill"
        if onPhoto {
            Button(action: onPlay) {
                Label("Film abspielen", systemImage: playSymbol)
                    .font(.headline)
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, Theme.Spacing.l)
                    .frame(minHeight: 46)
                    .background(Color.white, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .modifier(PlayButtonLabels(title: title, locked: locked))
        } else {
            // Tinted as the cards' buttons: at most one filled button per page (design rule 3), and what needs the
            // user first keeps it.
            Button(action: onPlay) {
                // The symbol above the words at these sizes: beside it "abspielen" broke inside (A144, D-68).
                Label("Film abspielen", systemImage: playSymbol).labelStyle(WholeWordsLabelStyle())
            }
            .buttonStyle(CardActionButtonStyle())
            .environment(\.cardActionFillsWidth, true)
            .modifier(PlayButtonLabels(title: title, locked: locked))
        }
    }
}

/// What VoiceOver and Voice Control know "Film abspielen" by: the trip's name, and the visible words; with the lock, that
/// it comes with the full version (draft 1).
private struct PlayButtonLabels: ViewModifier {
    var title: String
    var locked: Bool

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(locked ? Text("\(title) als Film abspielen, mit der Vollversion") : Text("\(title) als Film abspielen"))
            .accessibilityInputLabels([Text("Film abspielen"), Text("\(title) als Film abspielen")])
            .accessibilityIdentifier("startPage.hero.play")
    }
}

/// "▶" on a trip's photo on the shelf: plays its film at once (draft 1, critique 1: the photo opens the trip, the small
/// button plays). 44 points to tap, drawn smaller; dark glass so it shows on any photo. With the lock when the film
/// waits for the full version (`Purchases.filmBadge`).
struct TripPlayButton: View {
    var title: String
    /// The trip as the free films count it (`StartTravel.freeFilm`).
    var free: FreeFilm?
    var action: () -> Void
    @Environment(Purchases.self) private var purchases
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 34

    var body: some View {
        let locked = purchases.filmBadge(free).isLocked
        Button(action: action) {
            Image(systemName: locked ? "lock.fill" : "play.fill")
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
        .accessibilityLabel(locked ? Text("\(title) als Film abspielen, mit der Vollversion") : Text("\(title) als Film abspielen"))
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
