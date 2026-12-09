import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// What a trip film needs from the map's data, worked out once when it starts (`WorldMapView.play`, `StartTravel.film`).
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
    /// The trip as the free films count it (`FilmStart`, E30-21); nil in the Mac proof and the screen images.
    let free: FreeFilm?

    init(trip: MapTrip, film: TripFilm, photos: TripPhotos, free: FreeFilm? = nil) {
        self.free = free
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
        free = nil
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

/// A trip's film as the free films count it (E30-21): the trip with all its photos in time order and the analysis'
/// trips (`WorldMapData.freeFilm`). Every film of the app carries it; the Mac proof's film and the screen images count
/// nothing and carry none.
struct FreeFilm {
    let trip: FilmTrip
    let trips: FilmTrips
}

/// The one gate every way a film starts goes through (audit 9.12.2026, KAUF-06): the start page's big trip, a trip's
/// "▶" on the shelf, "Nochmal" after a film, and the map's trip with its "Nochmal". It waits until both counts and the
/// purchase are read (`Purchases.ready()`, KAUF-02, B11), then asks `FilmGate.decide`: the film plays (a trip played
/// for the first time without the unlock takes its free film only after about ten seconds of playing, E30-28 (1),
/// `TripFlightView`), the purchase sheet with the reason "Film", or, with the purchase still not read, a message.
/// Never the purchase sheet while the purchase is unknown, and never a free film taken for it (B6).
enum FilmStart {
    enum Outcome {
        case play(FilmRequest)
        case unlock(FilmRequest)
        case wait
    }

    @MainActor
    static func decide(_ request: FilmRequest, purchases: Purchases) async -> Outcome {
        guard let free = request.free else { return .play(request) }
        await purchases.ready()
        switch purchases.filmDecision(free.trip, in: free.trips) {
        case .play: return .play(request)
        case .unlock: return .unlock(request)
        case .waitForPurchase: return .wait
        }
    }
}

/// What a screen that starts films keeps of the gate (`FilmStart`): the start page (`StartTravel.films`), its film for
/// "Nochmal" (`StartFilm`) and the map. A tap is decided once, also while it waits for the purchase read; the purchase
/// sheet of a film that found the free films played, and that film once bought; the note while the purchase is still
/// not read. Kept by the screen, shown by `filmGate(_:play:)`.
@MainActor @Observable
final class FilmStarter {
    /// A tap on a film is being decided: a second tap does nothing.
    private(set) var starting = false
    /// The free films are played: the purchase sheet for this film.
    var unlock: FilmRequest?
    /// Bought in that sheet: the film plays once the sheet has gone.
    var afterUnlock: FilmRequest?
    /// The purchase is still not read: a short note, never the purchase sheet.
    var waitNote = false

    /// Starts `request` through the gate; `play` plays what it lets play.
    func start(_ request: FilmRequest, purchases: Purchases, play: @escaping @MainActor (FilmRequest) -> Void) {
        guard !starting else { return }
        starting = true
        Task {
            defer { starting = false }
            switch await FilmStart.decide(request, purchases: purchases) {
            case .play(let request): play(request)
            case .unlock(let request): unlock = request
            case .wait: waitNote = true
            }
        }
    }
}

extension View {
    /// The gate's purchase sheet (reason "Film") and note of a screen that starts films (`FilmStarter`): bought, `play`
    /// plays the film as tapped once the sheet has gone. On the screen itself, so a film over the whole screen shows
    /// them in it, not under it.
    func filmGate(_ starter: FilmStarter, play: @escaping @MainActor (FilmRequest) -> Void) -> some View {
        modifier(FilmGateSheets(starter: starter, play: play))
    }
}

private struct FilmGateSheets: ViewModifier {
    var starter: FilmStarter
    var play: @MainActor (FilmRequest) -> Void

    func body(content: Content) -> some View {
        @Bindable var starter = starter
        content
            .sheet(item: $starter.unlock, onDismiss: playBought) { request in
                UnlockSheet(reason: .film) { starter.afterUnlock = request }
                    .sheetSize(.short)
            }
            .alert(AppMessage.purchaseNotRead.title, isPresented: $starter.waitNote) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(AppMessage.purchaseNotRead.text)
            }
    }

    /// Bought in the sheet: the film plays as tapped.
    private func playBought() {
        guard let request = starter.afterUnlock else { return }
        starter.afterUnlock = nil
        play(request)
    }
}

extension Purchases {
    /// The free films on a trip's "Film abspielen" (`FilmGate.badge`): the lock and the line under the big trip's button;
    /// nothing without the trip as the free films count it (no map, no film). `offer`: the film offer's big trip.
    func filmBadge(_ free: FreeFilm?, offer: Bool = false) -> FilmBadge {
        guard let free else { return .nothing }
        return FilmGate.badge(free.trip, in: free.trips, ledger: films, device: device, purchase: purchaseState, offer: offer)
    }

    /// The film offer may show (A92): it is never locked, so with no free film left on this iPhone it waits for the
    /// unlock (`FilmGate.mayOffer`).
    var mayOfferFilm: Bool { FilmGate.mayOffer(ledger: films, device: device, purchase: purchaseState) }
}

extension FilmBadge {
    /// The line under the big trip's "Film abspielen" (draft 1 of A95).
    var line: Text? {
        switch self {
        case .nothing: nil
        case .firstFilmsFree: Text("Die ersten \(FreeFilmLedger.limit) Filme sind kostenlos.")
        case .freeLeft(let left): Text("Kostenlos: noch \(left) Reisen als Film")
        case .locked: Text("Jede weitere Reise als Film gibt es mit der Vollversion.")
        }
    }
}

/// What the ten seconds of a free film go by (`TripFlightView`): whether the film plays now (from the tap on, the title
/// card too; not paused, the app on screen) and whether it reached its end.
struct FilmWatching: Hashable {
    var playing: Bool
    var finished: Bool
}
