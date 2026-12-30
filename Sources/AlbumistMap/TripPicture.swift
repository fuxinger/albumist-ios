import Foundation
import AlbumistCore

// One trip as a picture to share (A68, draft of 23.12.2026, Fuchs "So bauen", E30-135): the photo, the name, the numbers, and the way
// as a line between towns, or for a trip to one town the outline of its country. No picture of an online map is in it.
//
// Privacy by construction, as for the other pictures to share (`MapShareBuilder.swift`): nothing within `MapShare.nearHomeMeters` of
// any home is in it, no trip to such a place has a picture at all, and the only names are towns, never a sight or a hotel.

/// What the picture of one trip shows.
public struct TripPicture: Hashable, Sendable {
    /// A place on the way, drawn as one dot.
    public struct Stop: Hashable, Sendable {
        /// Its town; nil when none is known: a dot without a name.
        public var town: String?
        public var coordinate: GeoCoordinate

        public init(town: String?, coordinate: GeoCoordinate) {
            self.town = town
            self.coordinate = coordinate
        }
    }

    public enum Way: Hashable, Sendable {
        /// The stops, and the order they were visited in (indices, never one twice in a row).
        case route(stops: [Stop], order: [Int])
        /// All of the trip within `oneTownMeters`: a dot in the outline of its country.
        case town(Stop, country: String)
        /// No place to draw.
        case none
    }

    /// Why a trip has no picture.
    public enum Refusal: Error, Hashable, Sendable {
        /// It went to a place near a home.
        case nearHome
        /// The map does not know where it went, so nobody can say that it was not near a home.
        case placeUnknown
    }

    /// Places this close together are one town with its surroundings, not a route.
    public static let oneTownMeters = 30_000.0

    /// The countries of the trip as the app counts them (`MapTrip.countries`), never a disputed area.
    public var countries: [String]
    public var way: Way
    /// The trip's own checked photos from places the picture may show, the best first and every place in turn.
    public var photos: [AssetID]

    public init(countries: [String], way: Way, photos: [AssetID]) {
        self.countries = countries
        self.way = way
        self.photos = photos
    }

    /// The places the picture says ("6 Orte"): exactly the dots of its route; nil for a trip to one town and one without a place.
    public var placeCount: Int? {
        if case .route(let stops, _) = way { return stops.count }
        return nil
    }
}

extension MapShare {
    /// The picture of a trip, or why there is none. `counted`: the places the app counts for it (`FilmJourney.countedPlaces`), so that the
    /// picture shows the same ones; without them, every place of the trip.
    public static func picture(of tripID: AlbumistID, in summary: MapSummary, counted: [TripFilmStation]? = nil) -> Result<TripPicture, TripPicture.Refusal> {
        guard let trip = summary.trips.filter({ $0.id == tripID }).min(by: MapArcs.leads), trip.geometry.destination.isPlausible else {
            return .failure(.placeUnknown)
        }
        let homes = ShareBuilding.homes(of: summary)
        guard ShareBuilding.mayShow(trip.geometry.destination, homes: homes) else { return .failure(.nearHome) }
        let geometry = trip.geometry
        let main = [geometry.mainCountryKey].compactMap { $0 }
        let known = trip.countries.flatMap { $0.isEmpty ? nil : $0 } ?? main
        return .success(TripPicture(countries: known.filter { !$0.hasPrefix(ShareBuilding.disputedPrefix) },
                                    way: TripPictureWay(geometry: geometry, counted: counted, homes: homes).way,
                                    photos: ShareBuilding.tripPhotos(trip, homes: homes).map(\.asset)))
    }

    /// Which photos of a trip its picture may take when the user looks through all of them: never a screenshot, a video, a paper, an
    /// identity card or one nobody has looked at yet (`PreviewRank`), and none taken at home or near one. One without a place may be
    /// taken: nobody can say more about it than the user sees, and the finished file holds nothing about any photo.
    public static func photosToTake(_ photos: [AssetFacts], in summary: MapSummary) -> [AssetFacts] {
        let homes = ShareBuilding.homes(of: summary)
        return photos.filter { photo in
            guard photo.asset.kind == .image, !photo.asset.isScreenshotLike, !photo.atHome else { return false }
            switch PreviewRank(photo) {
            case .photo, .unfit, .forwarded: break
            case .unknown, .document, .sensitive: return false
            }
            guard let place = photo.asset.usableLocation else { return true }
            return ShareBuilding.mayShow(place, homes: homes)
        }
    }
}

/// The dots of a trip's picture and the way between them.
struct TripPictureWay {
    let way: TripPicture.Way

    init(geometry: TripGeometry, counted: [TripFilmStation]?, homes: [GeoCoordinate]) {
        let towns = Towns(geometry: geometry, counted: counted, homes: homes)
        let places = geometry.places
        var stops: [TripPicture.Stop] = [], mains: [Int] = [], order: [Int] = [], known: [Int: Int] = [:]
        for index in towns.visits {
            let head = towns.groups.head(of: index)
            if known[head] == nil {
                let main = towns.main(of: head) ?? index
                known[head] = stops.count
                mains.append(main)
                stops.append(TripPicture.Stop(town: towns.name(of: head, main: main), coordinate: places[main].coordinate))
            }
            if let stop = known[head], order.last != stop { order.append(stop) }
        }
        way = Self.way(stops, order) {
            let photos = mains.map { towns.photos(of: towns.groups.head(of: $0)) }
            let best = stops.indices.max { (photos[$0], $1) < (photos[$1], $0) } ?? 0
            guard let country = places[mains[best]].countryKey, !country.hasPrefix(ShareBuilding.disputedPrefix) else { return .none }
            return .town(stops[best], country: country)
        }
    }

    /// The line between the stops, or `town` when they all lie in one town.
    private static func way(_ stops: [TripPicture.Stop], _ order: [Int], town: () -> TripPicture.Way) -> TripPicture.Way {
        if stops.isEmpty { return .none }
        return spread(stops) > TripPicture.oneTownMeters ? .route(stops: stops, order: order) : town()
    }

    /// The largest distance between two of the stops.
    private static func spread(_ stops: [TripPicture.Stop]) -> Double {
        var largest = 0.0
        for (n, a) in stops.enumerated() { for b in stops.dropFirst(n + 1) { largest = max(largest, GeoMath.distance(a.coordinate, b.coordinate)) } }
        return largest
    }

    /// The places a picture may show, one dot per town.
    private struct Towns {
        let places: [TripPlace]
        private(set) var groups: Groups
        /// The way as it was gone: into `places`.
        private(set) var visits: [Int] = []
        /// By the head of each group.
        private var members: [Int: [Int]] = [:], leads: [Int: Int] = [:]

        init(geometry: TripGeometry, counted: [TripFilmStation]?, homes: [GeoCoordinate]) {
            places = geometry.places
            groups = Groups(geometry.places.count)
            var kept = Set(places.indices.filter { ShareBuilding.mayShow(geometry.places[$0].coordinate, homes: homes) })
            let counted = counted ?? []
            if !counted.isEmpty { kept.formIntersection(counted.flatMap(\.placeIndices)) }
            for station in counted {
                let own = station.placeIndices.filter { places.indices.contains($0) }
                for member in own.dropFirst() { groups.join(own[0], member) }
            }
            let sorted = kept.sorted()
            joinSameTowns(sorted)
            for station in counted.reversed() where kept.contains(station.mainPlaceIndex) {
                leads[groups.head(of: station.mainPlaceIndex)] = station.mainPlaceIndex
            }
            for index in sorted { members[groups.head(of: index), default: []].append(index) }
            visits = Self.visits(geometry, kept: sorted)
        }

        /// The place a town's dot stands for: the one the app names it after, otherwise the one with the most photos.
        func main(of head: Int) -> Int? { leads[head] ?? byPhotos(head).first }

        func name(of head: Int, main: Int) -> String? { places[main].town ?? byPhotos(head).lazy.compactMap { places[$0].town }.first }

        func photos(of head: Int) -> Int { (members[head] ?? []).reduce(0) { $0 + places[$1].photoCount } }

        private func byPhotos(_ head: Int) -> [Int] {
            (members[head] ?? []).sorted { (places[$0].photoCount, $1) > (places[$1].photoCount, $0) }
        }

        /// Two parts of a city a film counts apart would be two dots with one name.
        private mutating func joinSameTowns(_ sorted: [Int]) {
            for (n, a) in sorted.enumerated() {
                guard let town = places[a].town else { continue }
                for b in sorted.dropFirst(n + 1) where places[b].town == town && places[b].countryKey == places[a].countryKey {
                    if GeoMath.distance(places[a].coordinate, places[b].coordinate) <= TripPicture.oneTownMeters { groups.join(a, b) }
                }
            }
        }

        /// A place the route leaves out comes after the route's visits of its first day (as `TripFilm.stations`).
        private static func visits(_ geometry: TripGeometry, kept: [Int]) -> [Int] {
            let shown = Set(kept)
            var visits = geometry.route.filter { shown.contains($0.placeIndex) }.map { (day: $0.day, place: $0.placeIndex) }
            let routed = Set(visits.map(\.place))
            visits += kept.filter { !routed.contains($0) }.map { (day: geometry.places[$0].days.min() ?? geometry.lastDay, place: $0) }
            return visits.enumerated().sorted { ($0.element.day, $0.offset) < ($1.element.day, $1.offset) }.map(\.element.place)
        }
    }

    /// Places that are one dot (union-find).
    private struct Groups {
        private var parent: [Int]

        init(_ count: Int) { parent = Array(0..<count) }

        func head(of index: Int) -> Int {
            var index = index
            while parent[index] != index { index = parent[index] }
            return index
        }

        mutating func join(_ a: Int, _ b: Int) {
            let x = head(of: a), y = head(of: b)
            parent[max(x, y)] = min(x, y)
        }
    }
}
