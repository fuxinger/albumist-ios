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
    public var leadCoordinates: [GeoCoordinate?]
    public var stopMoments: [Date?]
    private var visitWindows: [ClosedRange<Date>?]

    public init(geometry: TripGeometry, photos: TripPhotos, choices: Int) {
        let stationVisits = FilmRoundTrip.visitStations(of: geometry)
        let places = stationVisits.map(\.station)
        visitWindows = stationVisits.map(\.window)
        let points = TripFlight.stops(of: places, geometry: geometry).map(\.coordinate)
        let rawShown = photos.best(ofStations: places.map(\.placeIndices))
        let shown = FilmRoundTrip.scopedPhotos(visits: stationVisits, baseShown: rawShown, looks: photos.looks)
        let allLooks = shown.map { ids in ids.map { photos.looks[$0] } }
        let directed = places.indices.map { index in
            let looks = allLooks[index]
            let dates = looks.compactMap { $0?.taken }
            let stay = dates.max().map { last in dates.min().map { last.timeIntervalSince($0) } ?? 0 } ?? 0
            return FilmDirection.Place(coordinate: points[index], looks: looks, stay: stay)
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
            finaleStops: finaleStops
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
            let firstLook = photos.looks[leadID] ?? (directed[placeIdx].looks.first ?? nil)
            let otherLook = photos.looks[secondID] ?? (directed[placeIdx].looks.indices.contains(second) ? directed[placeIdx].looks[second] : nil)
            guard let first = firstLook, let other = otherLook else { continue }
            pairs[stop] = PhotoPair(first: first.aspect, second: other.aspect)
            seconds[stop] = secondID
        }
        self.pairs = pairs
        self.seconds = seconds
        coldOpenPhoto = cast.coldOpenTrio.first ?? Self.chooseColdOpenPhoto(
            stops: direction.stops, seconds: direction.seconds, highlight: direction.highlight,
            shown: shown, looks: allLooks
        )
        leadCoordinates = best.enumerated().map { stopIdx, ids in
            ids.compactMap { photos.locations[$0] }.first { $0.isPlausible }
                ?? (direction.stops.indices.contains(stopIdx) ? points[direction.stops[stopIdx]] : nil)
        }
        stopMoments = direction.stops.map { place in
            Self.representativeMoment(of: allLooks[place])
        }
    }

    public var stations: [TripFilmStation] { direction.stops.map { places[$0] } }

    public func vias(geometry: TripGeometry) -> [[GeoCoordinate]] {
        let points = TripFlight.stops(of: places, geometry: geometry).map(\.coordinate)
        return direction.vias.map { $0.map { points[$0] } }
    }

    /// Enriches inter-stop legs with Catmull-Rom smoothed chronological photo GPS trails so coastal and mountain roads
    /// bend naturally instead of cutting straight across open water.
    public func routeWaypoints(geometry: TripGeometry, photos: TripPhotos) -> [[GeoCoordinate]] {
        let baseVias = vias(geometry: geometry)
        guard !photos.locations.isEmpty, direction.stops.count >= 2 else { return baseVias }
        let points = TripFlight.stops(of: places, geometry: geometry).map(\.coordinate)
        let filmSet = Set(photos.film)
        let ordered = photos.all.filter { filmSet.contains($0) && photos.locations[$0] != nil }
        return (0..<(direction.stops.count - 1)).map { leg in
            let pA = direction.stops[leg], pB = direction.stops[leg + 1]
            let startCoord = points[pA], endCoord = points[pB]
            let winA = visitWindows.indices.contains(pA) ? visitWindows[pA] : nil
            let winB = visitWindows.indices.contains(pB) ? visitWindows[pB] : nil
            var raw: [GeoCoordinate] = []
            if let after = winA?.upperBound, let before = winB?.lowerBound, before > after {
                for id in ordered {
                    if let t = photos.looks[id]?.taken, t >= after, t <= before, let loc = photos.locations[id] {
                        if GeoMath.distance(loc, startCoord) > 1_200, GeoMath.distance(loc, endCoord) > 1_200 {
                            raw.append(loc)
                        }
                    }
                }
            }
            if raw.isEmpty {
                raw = baseVias.indices.contains(leg) ? baseVias[leg] : []
                return raw.count >= 2 ? FilmRoundTrip.smoothedLegWaypoints(from: startCoord, to: endCoord, rawWaypoints: raw) : raw
            }
            return FilmRoundTrip.smoothedLegWaypoints(from: startCoord, to: endCoord, rawWaypoints: raw)
        }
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
