import Foundation
import AlbumistCore

public struct FilmJourney: Hashable, Sendable {
    public var places: [TripFilmStation]
    public var direction: FilmDirection
    public var best: [[AssetID]]
    public var pairs: [Int: PhotoPair]
    public var seconds: [Int: AssetID]
    public var coldOpenPhoto: AssetID?
    public var stopMoments: [Date?]

    public init(geometry: TripGeometry, photos: TripPhotos, choices: Int) {
        let places = TripFilm.journeyStations(of: geometry)
        let points = TripFlight.stops(of: places, geometry: geometry).map(\.coordinate)
        let shown = photos.best(ofStations: places.map(\.placeIndices))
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
        best = direction.stops.map { Array(shown[$0].prefix(choices)) }
        var pairs: [Int: PhotoPair] = [:], seconds: [Int: AssetID] = [:]
        for (stop, second) in direction.seconds {
            let looks = directed[direction.stops[stop]].looks, ids = shown[direction.stops[stop]]
            guard let first = looks.first ?? nil, looks.indices.contains(second), let other = looks[second], ids.indices.contains(second)
            else { continue }
            pairs[stop] = PhotoPair(first: first.aspect, second: other.aspect)
            seconds[stop] = ids[second]
        }
        self.pairs = pairs
        self.seconds = seconds
        coldOpenPhoto = Self.chooseColdOpenPhoto(stops: direction.stops, seconds: direction.seconds, highlight: direction.highlight,
                                                 shown: shown, looks: allLooks)
        stopMoments = direction.stops.map { place in
            Self.representativeMoment(of: allLooks[place])
        }
    }

    public var stations: [TripFilmStation] { direction.stops.map { places[$0] } }

    public func vias(geometry: TripGeometry) -> [[GeoCoordinate]] {
        let points = TripFlight.stops(of: places, geometry: geometry).map(\.coordinate)
        return direction.vias.map { $0.map { points[$0] } }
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
