import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// What a trip film needs from the map's data, worked out once when it starts (`WorldMapView.play`, `StartTravel.film`).
/// Directorial options are encapsulated in `FilmProfile` (`A9`) while preserving forwarding accessors for `FilmProof`.
struct FilmRequest: Identifiable {
    let id = UUID()
    var tripID: AlbumistID?
    let title: String
    let when: String
    let facts: FilmFacts
    let stops: [TripFlight.Stop]
    let home: GeoCoordinate?
    /// The homes nothing near goes to Apple (`MapSummary.homes(of:)`), for the roads: nil where one is not known, then none is asked for.
    var homes: [GeoCoordinate]?
    let captions: [FilmPlayer.Caption]
    let days: [Int?]
    let photos: [[AssetID]]
    var given: [UIImage?]?
    var givenSeconds: [Int: UIImage] = [:]
    var givenMontage: [Int: [UIImage]] = [:]
    var givenColdOpen: UIImage?
    let free: FreeFilm?
    /// What the album tells that opens and closes the film (A185); nil: today's beginning and end.
    var book: TravelBookSource?
    /// It begins with the large photo on the start page and ends there (A204); nil: from everywhere else.
    var stage: TravelBookStage?

    var edition: FilmEdition = .today
    private var journeyDraft = FilmJourneyProfile()

    var profile: FilmProfile {
        get { edition == .journey ? .journey(journeyDraft) : .today }
        set {
            switch newValue {
            case .today:
                edition = .today
            case .journey(let plan):
                edition = .journey
                journeyDraft = plan
            }
        }
    }

    func resolvedProfile(reduceMotion: Bool) -> FilmProfile {
        profile.resolved(reduceMotion: reduceMotion)
    }

    var mapLook: FilmMapLook {
        get { edition == .journey ? journeyDraft.mapLook : .satellite }
        set { journeyDraft.mapLook = newValue }
    }
    var bloom: PhotoBloom {
        get { journeyDraft.bloom }
        set { journeyDraft.bloom = newValue }
    }
    var pairs: [Int: PhotoPair] {
        get { journeyDraft.pairs }
        set { journeyDraft.pairs = newValue }
    }
    var seconds: [Int: AssetID] {
        get { journeyDraft.seconds }
        set { journeyDraft.seconds = newValue }
    }
    var coldOpenPhoto: AssetID? {
        get { journeyDraft.coldOpenPhoto }
        set { journeyDraft.coldOpenPhoto = newValue }
    }
    var solarAnchors: [FilmSolar.Anchor] {
        get { journeyDraft.solarAnchors }
        set { journeyDraft.solarAnchors = newValue }
    }
    var opening: FilmOpening {
        get { journeyDraft.opening }
        set { journeyDraft.opening = newValue }
    }
    var ending: FilmEnding {
        get { journeyDraft.ending }
        set { journeyDraft.ending = newValue }
    }
    var legLines: Bool {
        get { journeyDraft.legLines }
        set { journeyDraft.legLines = newValue }
    }
    var highlight: Int? {
        get { journeyDraft.highlight }
        set { journeyDraft.highlight = newValue }
    }
    var lineTones: Bool {
        get { journeyDraft.lineTones }
        set { journeyDraft.lineTones = newValue }
    }
    var lineupPhotos: Bool {
        get { journeyDraft.lineupPhotos }
        set { journeyDraft.lineupPhotos = newValue }
    }
    var wholeFirst: Int? {
        get { journeyDraft.wholeFirst }
        set { journeyDraft.wholeFirst = newValue }
    }
    var ride: Bool {
        get { journeyDraft.ride }
        set { journeyDraft.ride = newValue }
    }
    var passing: Set<Int> {
        get { journeyDraft.passing }
        set { journeyDraft.passing = newValue }
    }
    var combined: Bool {
        get { journeyDraft.combined }
        set { journeyDraft.combined = newValue }
    }
    var busiestStop: Int? {
        get { journeyDraft.busiestStop }
        set { journeyDraft.busiestStop = newValue }
    }
    var beginning: FilmBeginning {
        get { journeyDraft.beginning }
        set { journeyDraft.beginning = newValue }
    }
    var vias: [[GeoCoordinate]] {
        get { journeyDraft.vias }
        set { journeyDraft.vias = newValue }
    }
    var mostPhotos: Int? {
        get { journeyDraft.mostPhotos }
        set { journeyDraft.mostPhotos = newValue }
    }
    var directed: Bool {
        get { journeyDraft.directed }
        set { journeyDraft.directed = newValue }
    }

    func jumpWords(_ flight: TripFlight) -> [String] {
        flight.jumps.map { FilmTexts.jump(days: gap(from: $0.from, to: $0.to), meters: $0.meters) }
    }

    func legWords(_ flight: TripFlight) -> [String] {
        guard flight.legLines else { return [] }
        return flight.stops.indices.dropLast().map { from in
            let day = days.indices.contains(from + 1) ? days[from + 1] : nil
            return FilmTexts.leg(days: gap(from: from, to: from + 1), day: day, meters: flight.legMeters(from: from))
        }
    }

    func postcardWords(_ flight: TripFlight) -> [String] {
        flight.stops.indices.map { stop in
            let place = captions.indices.contains(stop) ? captions[stop].place : ""
            return FilmTexts.postcard(place: place, day: days.indices.contains(stop) ? days[stop] : nil)
        }
    }

    func postcardLines(count: Int) -> [[String]] {
        (0..<max(count, 0)).map { stop in
            let place = captions.indices.contains(stop) ? captions[stop].place : ""
            return FilmTexts.postcardLines(place: place, day: days.indices.contains(stop) ? days[stop] : nil)
        }
    }

    func shownCaptions(_ flight: TripFlight) -> [FilmPlayer.Caption] {
        guard let high = flight.highlight, captions.indices.contains(high) else { return captions }
        var shown = captions
        guard flight.combined else {
            shown[high].detail = FilmTexts.mostPhotos
            return shown
        }
        let longest = busiestStop == high ? [FilmTexts.personal(facts)].compactMap { $0 } : []
        let notes = (directed && mostPhotos != high ? [] : [FilmTexts.mostPhotos]) + longest
        guard !notes.isEmpty else { return shown }
        shown[high].detail = ""
        shown[high].note = notes
        return shown
    }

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
        profile = .today
    }

    init(tripID: AlbumistID?, title: String, when: String, facts: FilmFacts, stops: [TripFlight.Stop], home: GeoCoordinate?,
         captions: [FilmPlayer.Caption], days: [Int?], photos: [[AssetID]], free: FreeFilm?, profile: FilmProfile) {
        self.tripID = tripID
        self.title = title
        self.when = when
        self.facts = facts
        self.stops = stops
        self.home = home
        self.captions = captions
        self.days = days
        self.photos = photos
        self.free = free
        self.profile = profile
    }

    #if DEBUG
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
        profile = .today
    }
    #endif
}

struct FreeFilm {
    let trip: FilmTrip
    let trips: FilmTrips
}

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

@MainActor @Observable
final class FilmStarter {
    private(set) var starting = false
    var unlock: FilmRequest?
    var afterUnlock: FilmRequest?
    var waitNote = false

    func start(_ request: FilmRequest, purchases: Purchases, play: @escaping @MainActor (FilmRequest) -> Void) {
        start({ request }, purchases: purchases, play: play)
    }

    /// `ask`: the film once it is there (`StartTravel.film(_:in:)`), nil for none; another tap meanwhile does nothing. `otherwise`: none plays
    /// now, for there is none, the purchase sheet is there, or the App Store has not answered.
    func start(_ ask: @escaping @MainActor () async -> FilmRequest?, purchases: Purchases, otherwise: (@MainActor () -> Void)? = nil,
               play: @escaping @MainActor (FilmRequest) -> Void) {
        guard !starting else { return }
        starting = true
        Task {
            defer { starting = false }
            guard let request = await ask() else {
                otherwise?()
                return
            }
            switch await FilmStart.decide(request, purchases: purchases) {
            case .play(let request): return play(request)
            case .unlock(let request): unlock = request
            case .wait: waitNote = true
            }
            otherwise?()
        }
    }
}

extension View {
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
                    .sheetSize(.fitted)
            }
            .alert(AppMessage.purchaseNotRead.title, isPresented: $starter.waitNote) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(AppMessage.purchaseNotRead.text)
            }
    }

    private func playBought() {
        guard let request = starter.afterUnlock else { return }
        starter.afterUnlock = nil
        play(request)
    }
}

extension Purchases {
    func filmBadge(_ free: FreeFilm?, offer: Bool = false) -> FilmBadge {
        guard let free else { return .nothing }
        return FilmGate.badge(free.trip, in: free.trips, ledger: films, device: device, purchase: purchaseState, offer: offer)
    }

    var mayOfferFilm: Bool { FilmGate.mayOffer(ledger: films, device: device, purchase: purchaseState) }
}

extension FilmBadge {
    var line: Text? {
        switch self {
        case .nothing: nil
        case .firstFilmsFree: Text("Die ersten \(FreeFilmLedger.limit) Filme sind kostenlos.")
        case .freeLeft(let left): Text("Kostenlos: noch \(left) Reisen als Film")
        case .locked: Text("Jede weitere Reise als Film gibt es mit der Vollversion.")
        }
    }
}

struct FilmWatching: Hashable {
    var playing: Bool
    var finished: Bool
}
