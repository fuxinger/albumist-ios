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
    /// Each stop's day of the trip („Tag 3“), for the line in a time jump's veil („Zwei Tage später“, `FilmTexts.jump`).
    let days: [Int?]
    /// Each stop's best photos, best first (`TripPhotos.best`): the next when Photos no longer has one on the iPhone.
    let photos: [[AssetID]]
    /// Photos given instead of the library's (the Mac proof).
    var given: [UIImage?]?
    /// The trip as the free films count it (`FilmStart`, E30-21); nil in the Mac proof and the screen images.
    let free: FreeFilm?
    /// How each photo comes out of its place (Fable's idea 4, `PhotoBloom`): Build 58's until Fuchs picks a version.
    var bloom: PhotoBloom = .build58
    /// The stops that show two photos (Fable's idea 5, `PhotoPair`), each one's second photo, and the second photos
    /// given instead of the library's (the Mac proof), by stop.
    var pairs: [Int: PhotoPair] = [:]
    var seconds: [Int: AssetID] = [:]
    var givenSeconds: [Int: UIImage] = [:]
    /// How the film begins (`FilmOpening`): the title card until Fuchs picks Fable's beginning A (idea 7).
    var opening: FilmOpening = .titleCard
    /// How it ends (`FilmEnding`): Build 58's closing titles until Fuchs picks Fable's idea 9.
    var ending: FilmEnding = .closingTitles
    /// Fable's version 2 „Reisemagazin“ beyond its beginning: a small line in each flight (idea 8, `TripFlight.legLine`),
    /// and the high point at the stop with the most photos (idea 56, `TripFlight.highlight`). Off until Fuchs picks
    /// version 2; the Mac proof sets the high point by hand.
    var legLines = false
    var highlight: Int?
    /// And the line's glow in the tone of the photo it goes to („die Linie nimmt den Farbton des nächsten Fotos an“), and
    /// at the end the photos in a row above the closing titles, the last one bright behind them.
    var lineTones = false
    var lineupPhotos = false
    /// And at the first stop the photo stands whole over its soft tone before it fills the screen („das Foto steht erst
    /// ganz auf seinem Farbton, dann füllt es das Bild“, `TripFlight.wholeFirst`).
    var wholeFirst: Int?
    /// Fuchs 4.12.2026, 12:43: beginning A draws slower and more brightly, and the camera rides a light from the trip's
    /// name down to the first stop („Quasi auf dem Lichtblitz hin zur ersten Station“, `TripFlight.ride`). Only the Mac
    /// proof sets it until Fuchs picks it.
    var ride = false
    /// Film review 4.12.2026, probe „Streiflicht“: the side places the camera passes without landing, each with a
    /// postcard beside the line (`TripFlight.passing`, the rule `TripFlight.sidePlaces`). Only the Mac proof sets
    /// them until Fuchs picks the idea.
    var passing: Set<Int> = []
    /// Film review 4.12.2026, probe „Gesamtfilm“: the reviewers' ideas in one film (`TripFlight.combined`): it opens on
    /// the first place's photo, the light rides round the route to it, the line's tone changes only under photos, the
    /// row at the end fades in in the trip's order. Only the Mac proof sets it.
    var combined = false
    /// The stop where the trip's longest day was (`FilmFacts.busiestDay`): the combined film says „Dein längster Tag“ in
    /// its caption, at the high point only (test data in the Mac proof).
    var busiestStop: Int?
    /// The combined film's beginning (`FilmBeginning`): the short beginnings Fuchs compares (decision 3).
    var beginning: FilmBeginning = .photoAndRide
    /// Film review 4.12.2026, probe 5 („große Reise mit 30 Orten“): for each leg (by the stop it leaves) the places of the
    /// trip it runs through without a landing or a postcard (`FilmChoice.vias`): only the line and the overview show
    /// them, each with a small dot, and the paper counts them. Only the new film (`init(journey:photos:map:free:)`) and the
    /// Mac proof set them.
    var vias: [[GeoCoordinate]] = []
    /// Which film plays (E30-42): today's, exactly as main, for everyone; the new film only behind Fuchs' hidden switch
    /// (`FilmSwitchStore`, `init(journey:photos:map:free:)`) and in the Mac proof. Today's film takes none of the options
    /// above (`FilmAsk.asToday`).
    var edition: FilmEdition = .today
    /// The new film's map (`FilmMapLook`); today's film plays on the satellite map.
    var mapLook: FilmMapLook = .satellite
    /// The new film's direction (`FilmDirection`): the stop with more photos than every other place, the only one the
    /// caption may say „Hier hast du die meisten Fotos gemacht“ of. `directed`: the film was directed from the trip's
    /// own data, so each line under the high point's name is said only where it is true; the Mac proof's films set it
    /// by hand.
    var mostPhotos: Int?
    var directed = false

    /// The line in each time jump's veil (`FilmTexts.jump`), in the order of `flight.jumps`.
    func jumpWords(_ flight: TripFlight) -> [String] {
        flight.jumps.map { FilmTexts.jump(days: gap(from: $0.from, to: $0.to), meters: $0.meters) }
    }

    /// The line in each flight (`FilmTexts.leg`), by the stop the flight leaves; none without lines. The way as its line
    /// runs, through the places between the stops on a big trip (`TripFlight.legMeters(from:)`, second check of #120).
    func legWords(_ flight: TripFlight) -> [String] {
        guard flight.legLines else { return [] }
        return flight.stops.indices.dropLast().map { from in
            let day = days.indices.contains(from + 1) ? days[from + 1] : nil
            return FilmTexts.leg(days: gap(from: from, to: from + 1), day: day, meters: flight.legMeters(from: from))
        }
    }

    /// The words under each side place's postcard as VoiceOver hears them (`FilmTexts.postcard`), by stop: the place and
    /// its day.
    func postcardWords(_ flight: TripFlight) -> [String] {
        flight.stops.indices.map { stop in
            let place = captions.indices.contains(stop) ? captions[stop].place : ""
            return FilmTexts.postcard(place: place, day: days.indices.contains(stop) ? days[stop] : nil)
        }
    }

    /// ... and as the postcard shows them (`FilmTexts.postcardLines`), for each of `count` stops: the place over its day.
    func postcardLines(count: Int) -> [[String]] {
        (0..<max(count, 0)).map { stop in
            let place = captions.indices.contains(stop) ? captions[stop].place : ""
            return FilmTexts.postcardLines(place: place, day: days.indices.contains(stop) ? days[stop] : nil)
        }
    }

    /// The captions as the film shows them: at the high point the line „Hier hast du die meisten Fotos gemacht“ instead
    /// of the day (Fable's version 2, Ort 4).
    func shownCaptions(_ flight: TripFlight) -> [FilmPlayer.Caption] {
        guard let high = flight.highlight, captions.indices.contains(high) else { return captions }
        var shown = captions
        guard flight.combined else {
            shown[high].detail = FilmTexts.mostPhotos
            return shown
        }
        // The combined film (film review 4.12.2026): the line about the photos, and the longest day as a second line only
        // where it was („war hier der längste Tag: „Dein längster Tag: 87 Fotos“ als zweite Zeile“).
        let longest = busiestStop == high ? [FilmTexts.personal(facts)].compactMap { $0 } : []
        // Directed from the trip's own data (E30-42): „die meisten Fotos“ only where that place really has the most; with
        // no line true there, the place keeps its day.
        let notes = (directed && mostPhotos != high ? [] : [FilmTexts.mostPhotos]) + longest
        guard !notes.isEmpty else { return shown }
        shown[high].detail = ""
        shown[high].note = notes
        return shown
    }

    /// The days from one stop to another (`days`), nil where a stop's day is not known.
    private func gap(from: Int, to: Int) -> Int? {
        guard days.indices.contains(from), days.indices.contains(to), let first = days[from], let last = days[to] else { return nil }
        return last - first
    }

    init(trip: MapTrip, film: TripFilm, photos: TripPhotos, free: FreeFilm?) {
        self.free = free
        tripID = trip.id
        title = trip.title
        when = WorldMapText.when(trip.geometry)
        facts = FilmFacts(trip: trip, film: film)
        stops = TripFlight.stops(of: film, geometry: trip.geometry)
        home = trip.home?.coordinate
        captions = FilmTexts.captions(trip, film)
        days = film.stations.map { $0.dayNumber(in: trip.geometry) }
        self.photos = film.stations.map { photos.best(ofPlaces: $0.placeIndices, limit: FilmPictures.choices) }
    }

    #if DEBUG
    /// The Mac proof's film and the screen images' cards (`ScreenImageTests`), with photos given; not in the release build.
    init(title: String, when: String, facts: FilmFacts, stops: [TripFlight.Stop], home: GeoCoordinate?, captions: [FilmPlayer.Caption],
         given: [UIImage?], days: [Int?] = []) {
        free = nil
        tripID = nil
        self.title = title
        self.when = when
        self.facts = facts
        self.stops = stops
        self.home = home
        self.captions = captions
        self.days = days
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
