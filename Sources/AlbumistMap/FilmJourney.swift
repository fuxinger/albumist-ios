import Foundation
import AlbumistCore

public struct FilmJourney: Hashable, Sendable {
    public var places: [TripFilmStation]
    public var direction: FilmDirection
    public var best: [[AssetID]]
    public var fanPhotos: [[AssetID]]
    public var pairs: [Int: PhotoPair]
    public var seconds: [Int: AssetID]
    public var coldOpenPhoto: AssetID?
    public var coldOpenPhotos: [AssetID]
    public var finalePhotos: [Int: AssetID]
    /// Where the film lands exactly at each stop (it asks Apple for „Umsehen“ there): where the first of the stop's best
    /// photos the map draws (`TripPhotos.locations`) was taken, at most `leadReach` from the stop; else the stop itself.
    public var leadCoordinates: [GeoCoordinate]
    /// Whether a stop's first photo shows a sight: the camera goes down close to it (`TripFlight.Stop.showsSight`).
    public var sights: [Bool]
    public var stopMoments: [Date?]
    private var visitWindows: [ClosedRange<Date>?]

    /// How far from its stop a photo may have been taken for the film to land at it: about as far as two days' photos of
    /// one place of the trip lie apart (`TripGeometry.placeRadiusMeters`). A photo farther away belongs to its nearest
    /// place however far that is (`TripPhotos.byPlace`): the film would land in another town under the stop's name.
    public static let leadReach = 2 * TripGeometry.placeRadiusMeters

    /// What the film shows of a trip's photos at each of its places (`shown`, best first), and all that were taken there but
    /// screenshots and documents, which weigh the place and are counted (`taken`).
    struct Choice {
        var visits: [FilmRoundTrip.StationVisit]
        var points: [GeoCoordinate]
        var taken: [[AssetID]]
        var shown: [[AssetID]]

        init(geometry: TripGeometry, photos: TripPhotos) {
            visits = FilmRoundTrip.visitStations(of: geometry)
            points = TripFlight.stops(of: visits.map(\.station), geometry: geometry).map(\.coordinate)
            let whole = photos.taken(ofStations: visits.map(\.station.placeIndices))
            taken = FilmRoundTrip.scopedPhotos(visits: visits, baseShown: whole, looks: photos.looks)
            let unfit = Set(photos.unfit)
            shown = zip(zip(taken, whole), points).map { photosHere, point in
                FilmLead.ordered(Self.shown(of: photosHere.0, place: photosHere.1, unfit: unfit, alike: photos.alike), at: point, photos: photos)
            }
        }

        /// Of a visit's photos (`taken`) those that are neither unfit nor the same as a better one (E30-117). Where that leaves
        /// none: one that is only the same as another stop's, else the place's photos from another visit, else the best unfit one
        /// (`TripPhotos.showsUnfitAlone`).
        static func shown(of taken: [AssetID], place: [AssetID], unfit: Set<AssetID>, alike: Set<AssetID>) -> [AssetID] {
            let fit = taken.filter { !unfit.contains($0) }, shown = fit.filter { !alike.contains($0) }
            if !shown.isEmpty { return shown }
            if let one = fit.first { return [one] }
            let other = place.filter { !unfit.contains($0) && !alike.contains($0) }
            if !other.isEmpty { return other }
            return TripPhotos.showsUnfitAlone ? Array(taken.prefix(1)) : []
        }
    }

    public init(geometry: TripGeometry, photos: TripPhotos, choices: Int) {
        let choice = Choice(geometry: geometry, photos: photos)
        let places = choice.visits.map(\.station), points = choice.points, shown = choice.shown
        visitWindows = choice.visits.map(\.window)
        let shownLooks = shown.map { ids in ids.map { photos.looks[$0] } }
        let directed = places.indices.map { index in
            let looks = choice.taken[index].map { photos.looks[$0] }
            let dates = looks.compactMap { $0?.taken }
            let stay = dates.max().map { last in dates.min().map { last.timeIntervalSince($0) } ?? 0 } ?? 0
            return FilmDirection.Place(coordinate: points[index], looks: looks, shown: shownLooks[index], stay: stay)
        }
        let days = geometry.dayCounts.map { FilmDirection.Day(photos: $0.photoCount, place: Self.onlyPlace(of: $0, in: places)) }
        let direction = FilmDirection(places: directed, days: days, choices: choices)
        self.places = places
        self.direction = direction

        let finaleStops = FilmEditorialFinale.selectPrints(
            stopCount: direction.stops.count,
            passing: direction.passing,
            highlight: direction.highlight,
            pairs: Set(direction.seconds.keys)
        )
        let cast = FilmRoundTrip.castUniquePhotos(
            stops: direction.stops,
            passing: direction.passing,
            highlight: direction.highlight,
            shown: shown,
            looks: photos.looks,
            choices: choices,
            finaleStops: finaleStops,
            unfit: Set(photos.unfit)
        )
        best = cast.bestByStop
        fanPhotos = cast.fanByStop
        coldOpenPhotos = cast.coldOpenTrio
        finalePhotos = cast.finaleByStop

        var pairs: [Int: PhotoPair] = [:], seconds: [Int: AssetID] = [:]
        for (stop, second) in direction.seconds {
            let placeIdx = direction.stops[stop]
            let stopIDs = best.indices.contains(stop) ? best[stop] : []
            guard let leadID = stopIDs.first, stopIDs.indices.contains(second) else { continue }
            let secondID = stopIDs[second]
            let firstLook = photos.looks[leadID] ?? (directed[placeIdx].shown.first ?? nil)
            let otherLook = photos.looks[secondID]
                ?? (directed[placeIdx].shown.indices.contains(second) ? directed[placeIdx].shown[second] : nil)
            guard let first = firstLook, let other = otherLook else { continue }
            pairs[stop] = PhotoPair(first: first.aspect, second: other.aspect)
            seconds[stop] = secondID
        }
        self.pairs = pairs
        self.seconds = seconds
        coldOpenPhoto = cast.coldOpenTrio.first ?? Self.chooseColdOpenPhoto(
            stops: direction.stops, seconds: direction.seconds, highlight: direction.highlight,
            shown: shown, looks: shownLooks
        )
        leadCoordinates = zip(direction.stops, best).map { place, ids in
            let stop = points[place]
            return ids.lazy.compactMap { photos.locations[$0] }.first { GeoMath.distance($0, stop) <= Self.leadReach } ?? stop
        }
        sights = zip(direction.stops, best).map { place, ids in ids.first.map { FilmLead.isSight($0, at: points[place], photos: photos) } ?? false }
        stopMoments = direction.stops.map { place in
            Self.representativeMoment(of: shownLooks[place])
        }
    }

    public var stations: [TripFilmStation] { direction.stops.map { places[$0] } }

    /// Every photo the film shows: at its stops, in its opening and at its end.
    public var shownPhotos: [AssetID] {
        best.flatMap { $0 } + fanPhotos.flatMap { $0 } + seconds.values + coldOpenPhotos + [coldOpenPhoto].compactMap { $0 } + finalePhotos.values
    }

    public func vias(geometry: TripGeometry) -> [[GeoCoordinate]] {
        let points = TripFlight.stops(of: places, geometry: geometry).map(\.coordinate)
        return direction.vias.map { $0.map { points[$0] } }
    }

    /// The line of each leg: smooth (Catmull-Rom) through where photos were taken on the way, or without one through the places the
    /// trip runs through. Only to draw: between the photos nobody took one at its points, so Apple's map is never asked for them
    /// (Z470; `seenOnTheWay`).
    public func routeWaypoints(geometry: TripGeometry, photos: TripPhotos) -> [[GeoCoordinate]] {
        let through = vias(geometry: geometry)
        guard !photos.locations.isEmpty else { return through }
        let points = TripFlight.stops(of: places, geometry: geometry).map(\.coordinate)
        return zip(photosOnTheWay(points, photos: photos), through).enumerated().map { leg, seen in
            // One place of the trip alone stays the corner it is.
            if seen.0.isEmpty, seen.1.count < 2 { return seen.1 }
            return FilmRoundTrip.smoothedLegWaypoints(from: points[direction.stops[leg]], to: points[direction.stops[leg + 1]],
                                                      rawWaypoints: seen.0.isEmpty ? seen.1 : seen.0)
        }
    }

    /// What the trip saw on the way of each leg, in its order: where the photos between its stops were taken, or without one the
    /// places it runs through. A photo of the trip was taken at each of them, so these are what Apple's map may be asked for
    /// (`FilmRoadAsk`, docs/PRIVACY.md).
    public func seenOnTheWay(geometry: TripGeometry, photos: TripPhotos) -> [[GeoCoordinate]] {
        let points = TripFlight.stops(of: places, geometry: geometry).map(\.coordinate)
        return zip(photosOnTheWay(points, photos: photos), vias(geometry: geometry)).map { $0.isEmpty ? $1 : $0 }
    }

    /// Where the photos between each stop and the next were taken, in time order, found in one pass (`O4`: `O(photos + legs)`);
    /// `points`: the places' coordinates.
    private func photosOnTheWay(_ points: [GeoCoordinate], photos: TripPhotos) -> [[GeoCoordinate]] {
        let legCount = max(direction.stops.count - 1, 0)
        guard !photos.locations.isEmpty, legCount > 0 else { return Array(repeating: [], count: legCount) }

        struct LegWindow {
            var leg: Int
            var after: Date
            var before: Date
            var startCoord: GeoCoordinate
            var endCoord: GeoCoordinate
        }
        var windows: [LegWindow] = []
        windows.reserveCapacity(legCount)
        for leg in 0..<legCount {
            let pA = direction.stops[leg], pB = direction.stops[leg + 1]
            let winA = visitWindows.indices.contains(pA) ? visitWindows[pA] : nil
            let winB = visitWindows.indices.contains(pB) ? visitWindows[pB] : nil
            if let after = winA?.upperBound, let before = winB?.lowerBound, before > after {
                windows.append(LegWindow(leg: leg, after: after, before: before, startCoord: points[pA], endCoord: points[pB]))
            }
        }

        var buckets: [[GeoCoordinate]] = Array(repeating: [], count: legCount)
        if !windows.isEmpty {
            let filmSet = Set(photos.film + photos.unfit)
            var cursor = 0
            for id in photos.all where filmSet.contains(id) {
                guard let t = photos.looks[id]?.taken, let loc = photos.locations[id] else { continue }
                while cursor < windows.count, t > windows[cursor].before {
                    cursor += 1
                }
                guard cursor < windows.count else { break }
                let w = windows[cursor]
                if t >= w.after, t <= w.before,
                   GeoMath.distance(loc, w.startCoord) > 1_200,
                   GeoMath.distance(loc, w.endCoord) > 1_200 {
                    buckets[w.leg].append(loc)
                }
            }
        }
        return buckets
    }

    public func solarAnchors(geometry: TripGeometry) -> [FilmSolar.Anchor] {
        let coordinates = TripFlight.stops(of: stations, geometry: geometry).map(\.coordinate)
        return coordinates.indices.map { index in
            FilmSolar.Anchor(coordinate: coordinates[index], taken: stopMoments.indices.contains(index) ? stopMoments[index] : nil)
        }
    }

    public static func chooseColdOpenPhoto(
        stops: [Int],
        seconds: [Int: Int],
        highlight: Int? = nil,
        shown: [[AssetID]],
        looks: [[PhotoPair.Look?]]
    ) -> AssetID? {
        guard let firstPlace = stops.first, shown.indices.contains(firstPlace), let primary = shown[firstPlace].first else {
            return nil
        }
        var reserved: Set<AssetID> = [primary]
        for (stop, place) in stops.enumerated() where shown.indices.contains(place) {
            if let lead = shown[place].first { reserved.insert(lead) }
            if let pairIndex = seconds[stop], shown[place].indices.contains(pairIndex) {
                reserved.insert(shown[place][pairIndex])
            }
        }
        let uniqueCount = Set(shown.flatMap { $0 }).count
        if uniqueCount >= 6, let highlight, stops.indices.contains(highlight) {
            let highPlace = stops[highlight]
            if highPlace != firstPlace, shown.indices.contains(highPlace) {
                for id in shown[highPlace].prefix(3) { reserved.insert(id) }
            }
        }

        func isGood(_ look: PhotoPair.Look?) -> Bool {
            guard let look else { return false }
            return look.favorite || (look.beauty ?? -.infinity) >= FilmDirection.goodFrom
        }

        if looks.indices.contains(firstPlace) {
            for idx in shown[firstPlace].indices.dropFirst() {
                let id = shown[firstPlace][idx]
                let look = looks[firstPlace].indices.contains(idx) ? looks[firstPlace][idx] : nil
                if !reserved.contains(id), isGood(look) { return id }
            }
        }

        let stopSet = Set(stops)
        var bestFallback: (id: AssetID, score: Double)?
        for place in shown.indices where !stopSet.contains(place) {
            for idx in shown[place].indices {
                let id = shown[place][idx]
                let look = looks.indices.contains(place) && looks[place].indices.contains(idx) ? looks[place][idx] : nil
                guard !reserved.contains(id), isGood(look) else { continue }
                let score = (look?.beauty ?? 0) + (look?.favorite == true ? 0.5 : 0)
                if score > (bestFallback?.score ?? -.infinity) { bestFallback = (id, score) }
            }
        }
        if let bestFallback { return bestFallback.id }

        for place in stops.dropFirst() where shown.indices.contains(place) {
            for idx in shown[place].indices.dropFirst() {
                let id = shown[place][idx]
                let look = looks.indices.contains(place) && looks[place].indices.contains(idx) ? looks[place][idx] : nil
                guard !reserved.contains(id), isGood(look) else { continue }
                let score = (look?.beauty ?? 0) + (look?.favorite == true ? 0.5 : 0)
                if score > (bestFallback?.score ?? -.infinity) { bestFallback = (id, score) }
            }
        }
        return bestFallback?.id
    }

    private static func representativeMoment(of looks: [PhotoPair.Look?]) -> Date? {
        if let lead = (looks.first ?? nil)?.taken { return lead }
        let dates = looks.compactMap { $0?.taken }.sorted()
        guard !dates.isEmpty else { return nil }
        return dates[dates.count / 2]
    }

    static func onlyPlace(of day: TripDay, in places: [TripFilmStation]) -> Int? {
        guard let index = day.placeIndex else { return nil }
        let holding = places.indices.filter { places[$0].placeIndices.contains(index) }
        return holding.count == 1 ? holding[0] : nil
    }
}
