import Foundation
import MapKit
import Photos
import AlbumistCore
import AlbumistMap

/// What the map for laypeople (`WorldMapView`) shows in its sheet: nothing chosen (the user's
/// trips), a country, a trip or one place of a trip.
enum WorldMapSelection: Hashable {
    case home
    case country(String)
    case trip(AlbumistID)
    case place(trip: AlbumistID, placeIndex: Int)
}

/// The map's data: the summary of the user's trips and each trip's photos, made once when the
/// map opens (off the main thread), and each trip's film worked out on first use.
@MainActor @Observable
final class WorldMapData {
    /// `counted`: the photos taken out as the count knows them (`AppModel.countedWithout`); `answered`: the countries with a yes, as it knows them (Z789).
    private struct MadeWith: Equatable {
        var homes: StartTravel.Homes, takenOut: [AlbumistID: Set<AssetID>], counted: [AlbumistID: Set<AssetID>], answered: Set<String>

        @MainActor init(_ model: AppModel) {
            (homes, takenOut, counted, answered) = (model.homes, model.removedFromProposals, model.countedWithout, model.countedAnswers)
        }
    }

    private(set) var summary: MapSummary?
    /// The count the summary was made with.
    @ObservationIgnored private(set) var count: TravelCount?
    private(set) var loaded = false
    /// The home and the photos taken out of trips it was made with.
    @ObservationIgnored private var madeWith: MadeWith?
    /// The facts of each trip's photos, without those the user took out of it (`MapSummary.factsByTrip`).
    @ObservationIgnored private(set) var factsByTrip: [AlbumistID: [AssetFacts]] = [:]
    @ObservationIgnored private var films: [AlbumistID: TripFilm] = [:]
    @ObservationIgnored private var photos: [AlbumistID: TripPhotos] = [:]
    /// The same with each photo's look, for the new film only (E30-42, `FilmJourney`): kept in memory like `photos`.
    @ObservationIgnored private var looked: [AlbumistID: TripPhotos] = [:]
    /// The trips whose film was looked through for photos of the same (`leaveOutAlike`), each photo of it in time.
    @ObservationIgnored private var alikeKnown: Set<AlbumistID> = []
    /// The last trip looked through and how many of its photos had no answer in time (`AlikePhotosFinder` keeps only one trip's).
    @ObservationIgnored private var alikeMissing: (trip: AlbumistID, count: Int)?
    /// Which photos the map draws (`MapSummary.make`): the new film lands at no other photo's place (S1, 22.12.2026).
    @ObservationIgnored private var drawn: DrawnPhotos?
    @ObservationIgnored private(set) var pinsByID: [String: MapPin] = [:]
    /// The photo each trip shows on the start page and on its own page.
    @ObservationIgnored private var covers: [AlbumistID: AssetID] = [:]
    /// The trips as the free films count them (`FilmTrips.analysed`, E30-21), from the same facts.
    @ObservationIgnored private(set) var filmTrips = FilmTrips([])

    func load(_ model: AppModel) async {
        guard !loaded else { return }
        let facts = model.facts, takenOut = model.removedFromProposals, now = MadeWith(model)
        async let grouped = Task.detached(priority: .userInitiated) {
            // Each photo once, in the state the map draws (`MapSummary.make`): a film knows no other place of it. The free films
            // count a trip by all its photos, so taking some out makes no other trip of it.
            (MapSummary.factsByTrip(MapSummary.uniqueFacts(facts), takenOut: takenOut),
             FilmTrips.analysed(facts, name: PhotoFileName.read))
        }.value
        let made = await model.mapSummary()
        // Each trip with the photo it has on every other screen (`SuggestionCovers`).
        covers = await model.proposalCovers()
        (factsByTrip, filmTrips) = await grouped
        if let made { WorldMapDiagnostics.store(summary: made.work.summary, factsByTrip: factsByTrip, buildMilliseconds: made.milliseconds) }
        count = made?.count
        summary = made?.work.summary.showing(covers)
        drawn = made?.work.drawn
        pinsByID = Dictionary((summary?.pins ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        madeWith = now
        loaded = true
    }

    /// The trips' names as they are now (`TripName`): a trip renamed since the map was made begins its film with the new one.
    func name(as names: [AlbumistID: String]) {
        guard let named = summary?.named(names), named != summary else { return }
        summary = named
        pinsByID = Dictionary(named.pins.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// This map, or one made anew when the home or the photos taken out of trips changed since: only from such a one a film may start.
    func upToDate(_ model: AppModel) async -> WorldMapData {
        if madeWith == MadeWith(model) {
            name(as: model.tripNames)
            return self
        }
        let anew = WorldMapData()
        await anew.load(model)
        return anew
    }

    /// The trips, newest first.
    var trips: [MapTrip] {
        (summary?.trips ?? []).sorted { $0.geometry.start > $1.geometry.start }
    }

    func trip(_ id: AlbumistID) -> MapTrip? { summary?.trip(id) }

    func film(_ trip: MapTrip) -> TripFilm {
        if let film = films[trip.id] { return film }
        let film = TripFilm(geometry: trip.geometry, ownFacts: factsByTrip[trip.id] ?? [])
        films[trip.id] = film
        return film
    }

    /// The photo of a trip's row: the one its card shows; for a trip without a suggestion that of a place on its pins. Never a
    /// receipt or a screenshot (Z524, K4): the row shows none then, as the card does.
    func cover(_ trip: MapTrip) -> AssetID? {
        covers[trip.id] ?? trip.geometry.places.lazy.compactMap(\.coverCandidates.first).first
    }

    func photos(_ trip: MapTrip) -> TripPhotos {
        if let made = photos[trip.id] { return made }
        let made = TripPhotos.collect(geometry: trip.geometry, ownFacts: factsByTrip[trip.id] ?? [])
        photos[trip.id] = made
        return made
    }

    /// The trip's photos with what the new film's direction needs of each (`TripPhotos.looks`): only for the new film.
    /// The photos as the sheet placed them (`photos(_:)`), their looks added in one pass (second check of #120, round 2,
    /// M1: placing a big trip's photos again took seconds on the main thread at the tap).
    func lookedPhotos(_ trip: MapTrip) -> TripPhotos {
        if let made = looked[trip.id] { return made }
        var made = photos(trip)
        if let drawn { made.locations = TripPhotos.locations(of: factsByTrip[trip.id] ?? [], drawn: drawn) }
        made.looks = TripPhotos.looks(of: factsByTrip[trip.id] ?? [])
        looked[trip.id] = made
        return made
    }

    /// What the album around a trip's film tells (A185): the trip and all the others, with what is known of their photos.
    func book(_ trip: MapTrip) -> TravelBookSource? {
        guard UITestSupport.playsTravelBook else { return nil }
        func told(_ trip: MapTrip, alike: Set<AssetID>? = nil) -> TravelBookSource.Trip {
            .init(id: trip.id, title: trip.title, start: trip.geometry.start, end: trip.geometry.end, facts: factsByTrip[trip.id] ?? [], alike: alike)
        }
        return TravelBookSource(trip: told(trip, alike: lookedPhotos(trip).alike),
                                others: (summary?.trips ?? []).filter { $0.id != trip.id }.map { told($0) }, when: WorldMapText.when(trip.geometry),
                                place: trip.geometry.places.max { $0.photoCount < $1.photoCount }?.coordinate, cover: cover(trip))
    }

    /// Before the trip's film starts: from then on `lookedPhotos` leaves out what shows the same as a better photo of the film (E30-117),
    /// also when it plays again. Waits at most a second (`AlikePhotosFinder.limit`); what was not known in time is looked at the next time.
    func leaveOutAlike(_ trip: MapTrip) async {
        guard !alikeKnown.contains(trip.id) else { return }
        let photos = lookedPhotos(trip), found = await AlikePhotosFinder.inFilm(trip.id, geometry: trip.geometry, photos: photos)
        looked[trip.id]?.alike = found.leftOut
        // As many lacking as at the last tap on the same trip: they never come, such as photos only in iCloud without a preview (Z517, K4).
        // An answer that came too late as a whole says nothing about them.
        let neverCome = !found.isLate && alikeMissing?.trip == trip.id && alikeMissing?.count == found.missing
        if found.isWhole || neverCome { alikeKnown.insert(trip.id) }
        alikeMissing = found.isLate ? nil : (trip.id, found.missing)
    }

    /// The photo story of these places of a trip, without what shows the same as a better photo of it.
    func story(_ trip: MapTrip, places: [Int]) async -> WorldPhotoStory {
        var photos = lookedPhotos(trip)
        photos.alike = await AlikePhotosFinder.inStory(trip.id, places: WorldPhotoStory.isWhole(trip, places) ? nil : places, photos: photos).leftOut
        return WorldPhotoStory(trip: trip, photos: photos, places: places)
    }

    /// A trip's film as the free films count it (KAUF-06): the trip with all its photos in time order (N2) and the
    /// analysis' trips. Every film request is made with it (`FilmRequest.free`).
    func freeFilm(_ trip: MapTrip) -> FreeFilm {
        FreeFilm(trip: filmTrips.trip(trip.id) ?? FilmTrip(id: trip.id, assets: photos(trip).all), trips: filmTrips)
    }

    /// The trips of a country, newest first: those the pin and the passport count (`MapSummary.trips(inCountry:)`).
    func trips(inCountry key: String) -> [MapTrip] {
        (summary?.trips(inCountry: key) ?? []).sorted { $0.geometry.start > $1.geometry.start }
    }

    /// Where the map's pins of a country or world region stand (to zoom in on them).
    func coordinates(ofCountry key: String) -> [GeoCoordinate] {
        trips(inCountry: key).flatMap { trip in
            trip.geometry.places.filter { $0.countryKey == key || $0.countryKey == nil && trip.geometry.mainCountryKey == key }.map(\.coordinate)
        }
    }

    func coordinates(ofRegion region: WorldRegion) -> [GeoCoordinate] {
        (summary?.pins ?? []).filter { $0.level == .country && $0.region == region }.map(\.coordinate)
    }
}

/// A photo's original file name as Photos keeps it, for the sample trips' check (`FilmTrips.analysed`): read only for a
/// trip whose every photo has a sample photo's date and whose facts lack the name.
enum PhotoFileName {
    static func read(_ id: AssetID) -> String? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id.rawValue], options: nil).firstObject else { return nil }
        return PhotoKitLibrary.snapshot(asset, withResources: true).originalFilename
    }
}

/// Names and dates as the map says them.
enum WorldMapText {
    static func countryName(_ key: String) -> String {
        WorldMapPinText.countryName(key)
    }

    /// "August 2025"; a trip over two months "Juli – August 2025".
    static func when(_ geometry: TripGeometry) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = geometry.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
        let style = Date.FormatStyle(date: .omitted, time: .omitted, calendar: calendar, timeZone: calendar.timeZone)
        let end = style.month(.wide).year().format(geometry.end.addingTimeInterval(-1))
        let start = style.month(.wide).year().format(geometry.start)
        guard start != end else { return start }
        let sameYear = calendar.component(.year, from: geometry.start) == calendar.component(.year, from: geometry.end.addingTimeInterval(-1))
        return "\(sameYear ? style.month(.wide).format(geometry.start) : start) – \(end)"
    }

    /// Under a trip's name in the list: when, and how many photos; the time only when the name does not say it
    /// already (S-37: "Kyoto, Oktober 2024" stood over "Oktober 2024"), also in other words ("Juli–August 2025" over
    /// "Juli – August 2025", Fuchs' iPhone 4.12.2026; `TripGeometry.nameSaysWhen`).
    static func rowDetail(_ trip: MapTrip) -> String {
        let count = trip.geometry.photoCount
        let photos = String(localized: "\(count) \(count.formatted()) Fotos")
        return trip.geometry.nameSaysWhen(trip.title) ? photos : rowDetail(title: trip.title, when: when(trip.geometry), photos: photos)
    }

    static func rowDetail(title: String, when: String, photos: String) -> String {
        title.localizedStandardContains(when) ? photos : "\(when) · \(photos)"
    }

    static func placeName(_ trip: MapTrip, _ index: Int) -> String {
        guard trip.geometry.places.indices.contains(index), let name = trip.geometry.places[index].name, !name.isEmpty else { return trip.title }
        return name
    }
}

/// The map's camera on Apple's flat map (`MapScreen`): a rect, which MapKit shows exactly, where a region's middle
/// latitude is not the middle of what MapKit draws in Mercator. What the camera shows stands between the bar over the map
/// and the sheet under it (Fuchs' iPhone, 4.12.2026: the bar's "Deine Welt" covered a region's pin; before, the camera
/// knew only that the sheet covers about 40 % and nothing of the bar).
enum WorldMapCamera {
    /// Half a pin (a region's capsule is about 140 points wide and 44 high): how far the pins shown stay from the bar,
    /// the sheet and the screen's sides.
    static let pinMargin = (x: 70.0, y: 40.0)
    /// All trips are shown at least this wide on the ground (300 km round a single trip, as `MapPins.focus` had it).
    static let allMinimumWidthMeters = 720_000.0
    /// A world region's countries and a country's places, at least this wide (as their focus had it before: a radius of
    /// 400 and 120 km, the view 2.4 radii wide).
    static let regionMinimumWidthMeters = 960_000.0
    static let countryMinimumWidthMeters = 288_000.0
    /// A place of a trip, this wide.
    static let placeWidthMeters = 60_000.0

    static func mapRect(_ rect: MapScreen.Rect) -> MKMapRect {
        let world = MKMapSize.world
        return MKMapRect(x: rect.x * world.width, y: rect.y * world.height, width: rect.width * world.width, height: rect.height * world.height)
    }

    static func screenRect(_ rect: MKMapRect) -> MapScreen.Rect {
        let world = MKMapSize.world
        return MapScreen.Rect(x: rect.origin.x / world.width, y: rect.origin.y / world.height,
                              width: rect.size.width / world.width, height: rect.size.height / world.height)
    }
}

extension GeoCoordinate {
    var clCoordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
