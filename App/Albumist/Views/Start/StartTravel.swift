import SwiftUI
import AlbumistCore
import AlbumistMap

/// What the start page "Reisen" and a trip's page know of the trips beyond their suggestions (draft 1 of A95 with the film
/// offer A92, Fuchs 4.12.2026; one for both, `AppModel.travel`): which trip plays as a film, how many favourites each has, and the map's data to play them, the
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
        var home: Homes
        /// The photos taken out of each trip (`AppModel.removedFromProposals`): the map and the films have them no more, and again
        /// after „Rückgängig“ (Z350).
        var takenOut: [AlbumistID: Set<AssetID>] = [:]
        /// The same as the one count knows it (`AppModel.countedWithout`): a moment later, the countries of the map follow.
        var countedWithout: [AlbumistID: Set<AssetID>] = [:]
        /// The countries answered with yes as the one count knows them (`AppModel.countedAnswers`): the film counts them as the passport
        /// does (Z789).
        var answered: Set<String> = []
    }

    /// The home a map is drawn for: near it the map draws no photo, and no film lands (`film`). While none is set in "Dein
    /// Zuhause" it is the one Albumist found, and a new analysis may move that without any change in the settings.
    struct Homes: Hashable {
        var set: HomeSettings
        var found: GeoCoordinate?
        var since: Date?

        init(set: HomeSettings, found: DetectedHome?) {
            self.set = set
            self.found = found?.center
            since = found?.since
        }
    }

    /// The map's data, for the films; nil with the switch off and before the first load.
    private(set) var map: WorldMapData?
    /// Per trip: its favourites and whether it plays as a film (`StartPage.Input.tripFacts`); nil until worked out.
    private(set) var facts: [AlbumistID: StartPage.TripFacts]?
    /// Per trip on the map the places its film counts (`FilmJourney.countedPlaces`); empty until worked out.
    private(set) var places: [AlbumistID: [TripFilmStation]] = [:]
    /// The page's taps on a film, through the gate of the free films (`FilmStarter`).
    let films = FilmStarter()
    @ObservationIgnored private var loadedFor: Key?
    /// The load that runs, shared by the start page and a trip's page (`AppModel.travel`).
    @ObservationIgnored private var running: (key: Key, task: Task<Void, Never>)?

    /// Loads once per key, whoever asks: a page that goes meanwhile does not end the load the other one waits for.
    func load(_ model: AppModel, for key: Key) async {
        if !key.online { dropMap() }
        // No big trip and no film before the first analysis went through (draft 1: "noch ohne Film").
        guard key.analysedOnce, key != loadedFor else { return }
        if let running, running.key == key { return await running.task.value }
        running?.task.cancel()
        let task = Task { await work(model, for: key) }
        running = (key, task)
        await task.value
        // This load, not one for the same key begun since (online, offline, online, offline in quick succession): that one was no
        // longer ended by the next, and an old state could follow a newer one (Z392).
        if running?.task == task { running = nil }
    }

    /// The switch off takes the map away at once, also while no load may run (before a new analysis went through), and one on its way
    /// brings none any more: a film shows Apple's map (second check of the globe, 22.12.2026, S2). With the switch on again it is loaded
    /// anew.
    private func dropMap() {
        if running?.key.online == true {
            running?.task.cancel()
            running = nil
        }
        guard map != nil else { return }
        (map, places, loadedFor) = (nil, [:], nil)
        facts = facts?.mapValues { StartPage.TripFacts(favorites: $0.favorites, playsAsFilm: false) }
    }

    private func work(_ model: AppModel, for key: Key) async {
        let trips = model.proposals.filter { $0.kind.area == .trips }.map(\.id)
        let allFacts = model.facts
        var data: WorldMapData?
        if key.online {
            let made = WorldMapData()
            await made.load(model)
            data = made
        }
        guard !Task.isCancelled else { return }
        let mapTrips = data?.summary?.trips ?? [], ownFacts = data?.factsByTrip ?? [:]
        // About linear in the photos and the trips' route points: off the main thread.
        let worked = await Task.detached(priority: .userInitiated) { () -> ([AlbumistID: StartPage.TripFacts], [AlbumistID: [TripFilmStation]]) in
            let wanted = Set(trips)
            var favourites: [AlbumistID: Int] = [:]
            for fact in allFacts where fact.asset.isFavorite {
                if let trip = MapSummary.trip(of: fact, takenOut: key.takenOut), wanted.contains(trip) { favourites[trip, default: 0] += 1 }
            }
            var films: [AlbumistID: Bool] = [:], places: [AlbumistID: [TripFilmStation]] = [:]
            for trip in mapTrips where wanted.contains(trip.id) && films[trip.id] == nil {
                films[trip.id] = TripFilm(geometry: trip.geometry, ownFacts: ownFacts[trip.id] ?? []).kind == .film
                places[trip.id] = FilmJourney.countedPlaces(geometry: trip.geometry, ownFacts: ownFacts[trip.id] ?? [], choices: FilmPictures.choices)
            }
            var facts: [AlbumistID: StartPage.TripFacts] = [:]
            for id in trips where facts[id] == nil {
                facts[id] = StartPage.TripFacts(favorites: favourites[id] ?? 0, playsAsFilm: films[id] ?? false)
            }
            return (facts, places)
        }.value
        guard !Task.isCancelled else { return }
        map = data
        (facts, places) = worked
        loadedFor = key
    }

    #if DEBUG
    /// AlbumistTests only: which trips play, as a load gives it, without the map and its films: the screen images draw "Film
    /// abspielen" with it. No load for `key` comes after it.
    func setFactsForTesting(_ facts: [AlbumistID: StartPage.TripFacts], for key: Key) {
        self.facts = facts
        loadedFor = key
    }
    #endif

    /// The film of a trip, as the map plays it; nil when it plays no film (no map, or all at one place). It plays only
    /// through the gate of the free films (`FilmStart`). `home`: as it is now; right after a change the map still draws the
    /// photos near the new one, and the film could land there (Z377): then none until the map is made anew.
    func film(_ id: AlbumistID, home: Homes) -> FilmRequest? {
        guard let map, loadedFor?.home == home, let trip = map.trip(id) else { return nil }
        let film = map.film(trip)
        guard film.kind == .film else { return nil }
        // E30-94 (Fuchs 18.12.2026: „Neuer Film wird Standard“): the new film on the satellite map, for everyone, through
        // the one gate.
        return FilmRequest(journey: trip, photos: map.lookedPhotos(trip), map: .satellite, free: map.freeFilm(trip),
                           homes: map.summary?.homes(of: trip), book: map.book(trip))
    }

    /// The film for a tap on "Film abspielen": right after the home changed, photos were taken out of a trip or a country was answered with
    /// yes the map is made anew first, so the tap plays the film a moment later instead of doing nothing, and never one with a photo just taken out. What the
    /// film leaves out is looked for first (`WorldMapData.leaveOutAlike`).
    func film(_ id: AlbumistID, in model: AppModel) async -> FilmRequest? {
        let key = model.startTravelKey
        if loadedFor?.home != key.home || loadedFor?.takenOut != key.takenOut || loadedFor?.answered != key.answered { await load(model, for: key) }
        map?.name(as: model.tripNames)
        if let map, let trip = map.trip(id), map.film(trip).kind == .film { await map.leaveOutAlike(trip) }
        return film(id, home: model.homes)
    }

    /// The trip as the free films count it (the start page's counter and lock); nil without the map.
    func freeFilm(_ id: AlbumistID) -> FreeFilm? {
        guard let map, let trip = map.trip(id) else { return nil }
        return map.freeFilm(trip)
    }

    /// The trips that play as a film, worked out for `key`; nil until then.
    func films(for key: Key) -> Set<AlbumistID>? {
        guard loadedFor == key, let facts else { return nil }
        return Set(facts.filter { $0.value.playsAsFilm }.keys)
    }

    /// The trip plays as a film.
    func plays(_ id: AlbumistID) -> Bool { facts?[id]?.playsAsFilm ?? false }
}

// MARK: - The film

/// A trip's film from the start page over the whole screen (A92), as the map plays it: "Nochmal" plays the trip as it
/// is now again, through the gate of the free films (`FilmStarter`): a trip that took its free film plays again for
/// good; one that found none left when it counted shows the purchase sheet in the film. It closes when the trip plays
/// no film any more (a new analysis meanwhile). It flies over Apple's map: with "Orte online genauer bestimmen" turned off while a
/// tap still waited for the App Store, it closes before the map is there (second check of the globe, round 2, M2).
struct StartFilm: View {
    @State var request: FilmRequest
    var again: (AlbumistID) -> FilmRequest?
    var onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @State private var films = FilmStarter()

    var body: some View {
        let isAllowed = model.settings.privacy.allowOnlineGeocoding
        ZStack {
            if isAllowed {
                TripFlightView(request: request, onClose: onClose, onAgain: playAgain)
                    .id(request.id)
            }
        }
        .task(id: isAllowed) { if !isAllowed { onClose() } }
        .closesForArrival(close: onClose)
        .filmGate(films) { request = $0 }
    }

    private func playAgain() {
        guard let id = request.tripID, var next = again(id) else { return onClose() }
        // It still ends on the start page's stage if it began there (A204).
        next.stage = request.stage
        films.start(next, purchases: purchases) { request = $0 }
    }
}

// MARK: - "▶" on a trip of the shelf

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
            Image(systemName: "play.fill")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Color.white)
                .frame(width: min(side, 48), height: min(side, 48))
                .background(Theme.OnPhoto.circle, in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
                // The lock at the play symbol's edge, not in its place (A159 point 10).
                .overlay(alignment: .bottomTrailing) { if locked { FilmLockBadge() } }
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
