import Foundation
import AlbumistCore

/// The photos of one trip on the map for laypeople: all of them in time order, and per place of
/// the trip (`TripGeometry.places`) those taken nearest to it. A station of the film
/// (`TripFilmStation`) shows the photos of all its places. Photos without a location belong to
/// the trip but to no place; photos without a date come last.
public struct TripPhotos: Hashable, Sendable {
    public var all: [AssetID]
    /// Index = place index.
    public var byPlace: [[AssetID]]
    /// What the map shows of the trip where it picks a few (the trip's thumbnail, a station's
    /// photos in the film, the first tiles of a grid), best first (`showingOrder`): ordinary photos
    /// before photos not looked at yet and before screenshots and harmless documents; favourites
    /// first within each, then the most beautiful. Sensitive documents (`PreviewRank.sensitive`)
    /// are not in it, as in every other preview of the app (Fuchs' iPhone 30.11.2026: the film showed the first three photos
    /// by time, whatever they were). Opening a photo still shows all of the trip's photos (`all`).
    public var preview: [AssetID]
    /// What the trip film and its photo story show by themselves (`best`, `PhotoStoryView`), best first like `preview` but
    /// never a screenshot or a document, harmless or not (Fuchs 4.12.2026, E30-42: "Erkannte Bildschirmfotos und Dokumente
    /// grundsätzlich nicht automatisch im Film zeigen", A70): ordinary photos, then photos the image analysis has not looked
    /// at yet (`filmRanks`), so a trip found before the analysis reached its photos still shows them. A stop with none of
    /// them shows no photo (`FilmPictures.missing`); the trip's sheet still shows them all (`preview`, `all`).
    ///
    /// Nor an unfit photo (`PreviewRank.unfit`, E30-117: blurred, black, a snap of nothing): those are in `unfit`.
    public var film: [AssetID]
    /// The photos the film would show were they not unfit, the least bad first. A stop with nothing else shows the best of
    /// them (`showsUnfitAlone`).
    public var unfit: [AssetID]
    /// Photos that show almost the same as a better one of the trip taken a moment before or after (`AlikePhotos`): the film
    /// and the photo story leave them out. Empty until they were looked for, right before the film starts.
    public var alike: Set<AssetID> = []
    /// What the new film's direction needs of each photo (`FilmDirection`, `PhotoPair.choose`): when it was taken, what
    /// the analysis saw in it, its shape, favourite and beauty. Only from what is on the iPhone, only in its memory, and
    /// only for the new film (`collect(geometry:ownFacts:looks:)`); empty for today's film.
    public var looks: [AssetID: PhotoPair.Look]
    /// Where the photos the map draws were taken (`locations(of:drawn:)`): the new film's exact landings and its line
    /// between two stops. Empty (`collect`): it lands at its stops' places.
    public var locations: [AssetID: GeoCoordinate]

    /// What a stop shows that has only unfit photos: true the best of them, so that no stop is empty, false none (Fuchs was
    /// asked on 23.12.2026, E30-117: his own word is „nie“).
    public static let showsUnfitAlone = true

    public init(all: [AssetID], byPlace: [[AssetID]], preview: [AssetID]? = nil, film: [AssetID]? = nil, unfit: [AssetID] = [],
                looks: [AssetID: PhotoPair.Look] = [:], locations: [AssetID: GeoCoordinate] = [:]) {
        self.all = all
        self.byPlace = byPlace
        self.preview = preview ?? all
        self.film = film ?? preview ?? all
        self.unfit = unfit
        self.looks = looks
        self.locations = locations
    }

    /// `facts` may be the whole library; only the trip's own photos (`AssetFacts.tripID`) count.
    public static func collect(geometry: TripGeometry, facts: [AssetFacts], looks: Bool = false) -> TripPhotos {
        let own = facts.filter { $0.tripID == geometry.id }
        return collect(geometry: geometry, ownFacts: own, looks: looks)
    }

    /// `ownFacts`: the trip's photos only (say, grouped once for all trips). `looks`: with each photo's look, for the new
    /// film (E30-42); today's film needs none.
    public static func collect(geometry: TripGeometry, ownFacts: [AssetFacts], looks withLooks: Bool = false) -> TripPhotos {
        let sorted = ownFacts.sorted(by: takenFirst)
        var byPlace = Array(repeating: [AssetID](), count: geometry.places.count)
        // Nearest by the straight line between two points of the ball: the same place as along the ground, without a sine per
        // pair. The first tap on a film waits for this on the main thread (Z376: 1.25 s for 50,000 photos at 299 places).
        let places = geometry.places.enumerated().filter { $0.element.coordinate.isPlausible }
            .map { (index: $0.offset, at: TripGeometryBuilder.UnitVector($0.element.coordinate)) }
        // A photo at home (at the airport there, `Trip.homeAirport`) is at none of the trip's places.
        for fact in sorted where !fact.atHome {
            guard let location = fact.asset.location, location.isPlausible else { continue }
            let at = TripGeometryBuilder.UnitVector(location)
            var nearest: Int?, shortest = Double.infinity
            for place in places {
                let far = place.at.chordSquared(to: at)
                if far < shortest { (nearest, shortest) = (place.index, far) }
            }
            if let nearest { byPlace[nearest].append(fact.asset.id) }
        }
        let away = sorted.filter { !$0.atHome }
        return TripPhotos(all: sorted.map(\.asset.id), byPlace: byPlace, preview: showingOrder(sorted),
                          film: showingOrder(away, rankOrder: filmOrder), unfit: showingOrder(away) { $0 == .unfit ? 0 : nil },
                          looks: withLooks ? looks(ofSorted: sorted) : [:])
    }

    /// Where each of `ownFacts` was taken, in one linear pass: only photos the map draws (`drawn`), none out of a plane
    /// window and none near today's home. For the new film's exact landings (`FilmJourney.leadCoordinates`) and its line
    /// along coasts and passes (`FilmJourney.routeWaypoints`).
    public static func locations(of ownFacts: [AssetFacts], drawn: DrawnPhotos) -> [AssetID: GeoCoordinate] {
        var map: [AssetID: GeoCoordinate] = [:]
        map.reserveCapacity(ownFacts.count)
        for fact in ownFacts {
            if let location = drawn.location(of: fact) { map[fact.asset.id] = location }
        }
        return map
    }

    /// What the new film's direction needs of each of `ownFacts` (`looks`), in one pass and without placing the photos
    /// again: the new film adds it to the photos the trip's sheet has already placed (`WorldMapData.lookedPhotos`), the
    /// same as `collect(geometry:ownFacts:looks: true)` gives. Second check of #120, round 2 (12.12.2026, M1): placing
    /// them again at the tap compared each photo with every place, about 3 s on the main thread (Linux, debug) for a trip
    /// of 50,000 photos at 300 places.
    public static func looks(of ownFacts: [AssetFacts]) -> [AssetID: PhotoPair.Look] {
        looks(ofSorted: ownFacts.sorted(by: takenFirst))
    }

    /// The `most` best photos the film may show by itself (`film`) and what is known of each, without looking for their places: for the
    /// travel album, which asks this of every trip. `alike`: what the film of this trip leaves out (`TripPhotos.alike`), given only for the
    /// trip the film is of: that one shows its best unfit photo when it has no other, as its film does (`showsUnfitAlone`).
    static func filmPhotos(_ ownFacts: [AssetFacts], most: Int, alike: Set<AssetID>? = nil) -> (photos: [AssetID], looks: [AssetID: PhotoPair.Look]) {
        let sorted = ownFacts.sorted(by: takenFirst).filter { !$0.atHome }
        var photos = Array(showingOrder(sorted, rankOrder: filmOrder).lazy.filter { !(alike?.contains($0) ?? false) }.prefix(most))
        if photos.isEmpty, alike != nil, showsUnfitAlone { photos = Array(showingOrder(sorted) { $0 == .unfit ? 0 : nil }.prefix(1)) }
        let wanted = Set(photos)
        return (photos, looks(ofSorted: sorted.filter { wanted.contains($0.asset.id) }))
    }

    /// The order of a trip's photos: taken first, then by their id (`collect`).
    static func takenFirst(_ a: AssetFacts, _ b: AssetFacts) -> Bool {
        let (da, db) = (a.asset.creationDate ?? .distantFuture, b.asset.creationDate ?? .distantFuture)
        return da != db ? da < db : a.asset.id.rawValue < b.asset.id.rawValue
    }

    private static func looks(ofSorted sorted: [AssetFacts]) -> [AssetID: PhotoPair.Look] {
        var looks: [AssetID: PhotoPair.Look] = [:]
        looks.reserveCapacity(sorted.count)
        for fact in sorted {
            let width = Double(fact.asset.pixelWidth), height = Double(fact.asset.pixelHeight)
            looks[fact.asset.id] = PhotoPair.Look(taken: fact.asset.creationDate, keywords: fact.keywords,
                                                  aspect: width > 0 && height > 0 ? width / height : 1,
                                                  favorite: fact.asset.isFavorite, beauty: fact.aestheticsScore,
                                                  moves: fact.asset.kind == .video || fact.asset.subtypes.contains(.livePhoto))
        }
        return looks
    }

    /// The ranks the film takes its photos from, best first (A70, `film`): unfit photos, screenshots, documents and sensitive
    /// documents never.
    static let filmRanks: [PreviewRank] = [.photo, .unknown]

    /// Where a rank comes among those the film shows (`filmRanks`), best first; `nil`: never in the film.
    static func filmOrder(_ rank: PreviewRank) -> Int? {
        filmRanks.firstIndex(of: rank)
    }

    /// The film's stations for the rule of two photos (`PhotoPair.Station`): each one's photo count, stay, and the looks of
    /// `best` (its best photos as the film asks for them, best first).
    public func pairStations(places: [[Int]], best: [[AssetID]]) -> [PhotoPair.Station] {
        zip(places, best).map { indices, ids in
            let own = photos(ofPlaces: indices)
            let dates = own.compactMap { looks[$0]?.taken }
            let stay = dates.max().map { last in dates.min().map { last.timeIntervalSince($0) } ?? 0 } ?? 0
            return PhotoPair.Station(photos: own.count, stay: stay, looks: ids.map { looks[$0] })
        }
    }

    /// `facts` in time order, best to show first; sensitive documents left out: by `PreviewRank`
    /// (a picture Vision calls a utility one is a document there), favourites first,
    /// then the most beautiful (`AssetFacts.aestheticsScore`, unknown counts as 0, the middle).
    /// Ties keep time order. `rankOrder` says which ranks come and in which order (`nil`: left out); the film leaves
    /// screenshots and documents out too (`filmOrder`).
    static func showingOrder(_ facts: [AssetFacts], rankOrder: (PreviewRank) -> Int? = PreviewRank.shownOrder) -> [AssetID] {
        struct Ranked { var rank: Int, favorite: Bool, score: Double, index: Int, id: AssetID }
        var ranked: [Ranked] = []
        for (index, fact) in facts.enumerated() {
            guard let rank = rankOrder(PreviewRank(fact)) else { continue }
            ranked.append(Ranked(rank: rank, favorite: fact.asset.isFavorite, score: fact.aestheticsScore ?? 0, index: index, id: fact.asset.id))
        }
        ranked.sort { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            if a.favorite != b.favorite { return a.favorite }
            if a.score != b.score { return a.score > b.score }
            return a.index < b.index
        }
        return ranked.map(\.id)
    }

    /// The best `limit` photos of these places for the film (`film`: never a screenshot or a document): none that shows the
    /// same as a better one (`alike`); where there is nothing else, the best unfit one.
    public func best(ofPlaces indices: [Int], limit: Int) -> [AssetID] {
        let wanted = Set(indices.filter { byPlace.indices.contains($0) }.flatMap { byPlace[$0] })
        let own = film.lazy.filter { wanted.contains($0) }
        let best = Array(own.filter { !alike.contains($0) }.prefix(limit))
        guard best.isEmpty, limit > 0 else { return best }
        return (own.first ?? (Self.showsUnfitAlone ? unfit.first { wanted.contains($0) } : nil)).map { [$0] } ?? []
    }

    /// The photos the story of these places shows one after another (`PhotoStoryView`), in the order they were taken; `nil`: of
    /// the whole trip, also those at none of its places. It moves on by itself like the film, so it shows what the film may.
    public func story(ofPlaces indices: [Int]?) -> [AssetID] {
        let own = indices.map(photos(ofPlaces:)) ?? all, shown = Set(film)
        let story = own.filter { shown.contains($0) && !alike.contains($0) }
        guard story.isEmpty else { return story }
        let wanted = Set(own)
        return (film.first { wanted.contains($0) } ?? (Self.showsUnfitAlone ? unfit.first { wanted.contains($0) } : nil)).map { [$0] } ?? []
    }

    /// Every photo of each of `stations` (each a list of places) but screenshots and documents, best first, the unfit ones last.
    /// In one pass over the trip's photos for all of them (the new film's every place, `FilmJourney`; second check of #120, S3:
    /// a pass a place took hundreds of places times the 50,000 photos of a long trip).
    public func taken(ofStations stations: [[Int]]) -> [[AssetID]] {
        // The stations each place is in (a place the trip came back to is in two), each once.
        var holding = Array(repeating: [Int](), count: byPlace.count)
        for (station, places) in stations.enumerated() {
            for place in places where byPlace.indices.contains(place) && holding[place].last != station { holding[place].append(station) }
        }
        // The stations each photo is in, each once.
        var owners: [AssetID: [Int]] = [:]
        for (place, ids) in byPlace.enumerated() where !holding[place].isEmpty {
            for id in ids {
                var known = owners[id] ?? []
                for station in holding[place] where !known.contains(station) { known.append(station) }
                owners[id] = known
            }
        }
        var taken = Array(repeating: [AssetID](), count: stations.count)
        for id in film + unfit {
            for station in owners[id] ?? [] { taken[station].append(id) }
        }
        return taken
    }

    /// The trip's photos to show of these places, best first (`preview`); all places: the whole trip.
    public func shown(ofPlaces indices: [Int]?) -> [AssetID] {
        guard let indices else { return preview }
        let wanted = Set(indices.filter { byPlace.indices.contains($0) }.flatMap { byPlace[$0] })
        return preview.filter { wanted.contains($0) }
    }

    /// The photos of these places, in time order (the order of `all`).
    public func photos(ofPlaces indices: [Int]) -> [AssetID] {
        let wanted = Set(indices.filter { byPlace.indices.contains($0) }.flatMap { byPlace[$0] })
        return all.filter { wanted.contains($0) }
    }
}
