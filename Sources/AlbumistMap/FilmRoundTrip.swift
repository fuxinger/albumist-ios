import Foundation
import AlbumistCore

/// Pure planning helpers for visit-window separation on round trips, global asset deduplication, centripetal
/// Catmull-Rom route smoothing through photo coordinates, and sustained-stay country counting.
public enum FilmRoundTrip {
    public static let minimumCountryStaySeconds: TimeInterval = 45 * 60
    public static let minimumSplineSpacingMeters = 350.0
    public static let maxSplineWaypointsPerLeg = 48

    /// One chronological station visit with its own arrival/departure window and visit day, so returning to the start
    /// city on day 9 shows day-9 photos and „Tag 9“ instead of repeating day 1.
    public struct StationVisit: Hashable, Sendable {
        public var station: TripFilmStation
        public var window: ClosedRange<Date>?

        public init(station: TripFilmStation, window: ClosedRange<Date>?) {
            self.station = station
            self.window = window
        }
    }

    /// Builds stations in chronological visit order while preserving each visit's date window and actual visit day.
    public static func visitStations(of geometry: TripGeometry) -> [StationVisit] {
        let radius = TripFilm.stationRadius(of: geometry)
        guard !geometry.route.isEmpty else {
            return TripFilm.journeyStations(of: geometry).map { StationVisit(station: $0, window: nil) }
        }
        struct RawVisit {
            var place: Int
            var order: Int
            var day: LocalDay
            var arrival: Date
            var departure: Date
        }
        var raw: [RawVisit] = []
        for (order, point) in geometry.route.enumerated() where geometry.places.indices.contains(point.placeIndex) {
            let place = geometry.places[point.placeIndex]
            guard place.coordinate.isPlausible else { continue }
            let lo = min(point.arrival, point.departure), hi = max(point.arrival, point.departure)
            raw.append(RawVisit(place: point.placeIndex, order: order, day: point.day, arrival: lo, departure: hi))
        }
        let routed = Set(raw.map(\.place))
        for index in geometry.places.indices where !routed.contains(index) && geometry.places[index].coordinate.isPlausible {
            let day = geometry.places[index].days.min() ?? geometry.lastDay
            let matching = geometry.dayPlaces.filter { $0.placeIndex == index }
            let lo = matching.map(\.firstPhoto).min() ?? geometry.start
            let hi = matching.map(\.lastPhoto).max() ?? lo
            raw.append(RawVisit(place: index, order: geometry.route.count + index, day: day,
                                arrival: min(lo, hi), departure: max(lo, hi)))
        }
        raw.sort { ($0.day, $0.order) < ($1.day, $1.order) }

        var deduped: [RawVisit] = []
        for item in raw {
            if let last = deduped.last, last.place == item.place {
                deduped[deduped.count - 1].arrival = min(last.arrival, item.arrival)
                deduped[deduped.count - 1].departure = max(last.departure, item.departure)
            } else {
                deduped.append(item)
            }
        }

        var groups: [[RawVisit]] = []
        for item in deduped {
            let coord = geometry.places[item.place].coordinate
            if let last = groups.last,
               let middle = GeoMath.centroid(uniqueOrder(last.map(\.place)).map { geometry.places[$0].coordinate }),
               GeoMath.distance(middle, coord) < radius {
                groups[groups.count - 1].append(item)
            } else {
                groups.append([item])
            }
        }

        var merged: [[RawVisit]] = []
        for group in groups {
            let groupIndices = uniqueOrder(group.map(\.place))
            if let last = merged.last {
                let lastIndices = uniqueOrder(last.map(\.place))
                if let name = TripFilm.name(of: lastIndices, geometry),
                   name == TripFilm.name(of: groupIndices, geometry),
                   let a = GeoMath.centroid(lastIndices.map { geometry.places[$0].coordinate }),
                   let b = GeoMath.centroid(groupIndices.map { geometry.places[$0].coordinate }),
                   GeoMath.distance(a, b) < max(2 * radius, TripFilm.sameNameMergeMeters) {
                    merged[merged.count - 1].append(contentsOf: group)
                    continue
                }
            }
            merged.append(group)
        }

        return merged.map { visits in
            let indices = uniqueOrder(visits.map(\.place))
            let places = indices.map { geometry.places[$0] }
            let main = indices.enumerated().max { a, b in
                let pa = geometry.places[a.element].photoCount, pb = geometry.places[b.element].photoCount
                return pa != pb ? pa < pb : a.offset > b.offset
            }?.element ?? indices[0]
            let middle = GeoMath.centroid(places.map(\.coordinate)) ?? places[0].coordinate
            let visitDay = visits.map(\.day).min() ?? places.compactMap { $0.days.min() }.min()
            let lo = visits.map(\.arrival).min(), hi = visits.map(\.departure).max()
            let window: ClosedRange<Date>?
            if let lo, let hi {
                window = min(lo, hi)...max(lo, hi)
            } else {
                window = nil
            }
            let station = TripFilmStation(
                coordinate: middle,
                placeIndices: indices,
                mainPlaceIndex: main,
                photoCount: places.reduce(0) { $0 + $1.photoCount },
                firstDay: visitDay,
                spreadMeters: places.reduce(0) { max($0, GeoMath.distance(middle, $1.coordinate)) }
            )
            return StationVisit(station: station, window: window)
        }
    }

    /// Filters each revisited station's photos to its own visit time window so Day 9 never repeats Day 1's photos.
    public static func scopedPhotos(
        visits: [StationVisit],
        baseShown: [[AssetID]],
        looks: [AssetID: PhotoPair.Look]
    ) -> [[AssetID]] {
        var occurrences: [Int: Int] = [:]
        for visit in visits {
            for p in visit.station.placeIndices { occurrences[p, default: 0] += 1 }
        }
        let slack: TimeInterval = 6 * 3_600
        return visits.indices.map { idx in
            let pool = baseShown.indices.contains(idx) ? baseShown[idx] : []
            let isRevisited = visits[idx].station.placeIndices.contains { (occurrences[$0] ?? 0) > 1 }
            guard isRevisited, let window = visits[idx].window else { return pool }
            let expanded = window.lowerBound.addingTimeInterval(-slack)...window.upperBound.addingTimeInterval(slack)
            let inWindow = pool.filter { id in
                guard let taken = looks[id]?.taken else { return false }
                return expanded.contains(taken)
            }
            return inWindow.isEmpty ? pool : inWindow
        }
    }

    /// Deduplicates assets globally across stop choices, multi-photo stop fans, 3-photo opening trio, and 5 finale prints.
    public static func castUniquePhotos(
        stops: [Int],
        passing: Set<Int>,
        highlight: Int?,
        shown: [[AssetID]],
        looks: [AssetID: PhotoPair.Look],
        choices: Int,
        finaleStops: [Int]
    ) -> (bestByStop: [[AssetID]], fanByStop: [[AssetID]], coldOpenTrio: [AssetID], finaleByStop: [Int: AssetID]) {
        let allUnique = uniqueOrder(shown.flatMap { $0 })
        var used: Set<AssetID> = []
        var bestByStop: [[AssetID]] = Array(repeating: [], count: stops.count)
        var fanByStop: [[AssetID]] = Array(repeating: [], count: stops.count)

        for (stopIdx, placeIdx) in stops.enumerated() where shown.indices.contains(placeIdx) {
            let pool = shown[placeIdx]
            let fanCap = passing.contains(stopIdx) ? 1 : (highlight == stopIdx ? max(choices, 4) : max(choices, 3))
            var uniqueForStop: [AssetID] = []
            for id in pool where uniqueForStop.count < fanCap && !used.contains(id) {
                uniqueForStop.append(id)
                used.insert(id)
            }
            if uniqueForStop.isEmpty, let first = pool.first {
                uniqueForStop = [first]
                used.insert(first)
            }
            bestByStop[stopIdx] = Array(uniqueForStop.prefix(choices))
            fanByStop[stopIdx] = uniqueForStop
        }

        func trioScore(_ id: AssetID) -> Double {
            guard let look = looks[id] else { return 0 }
            let wideBonus = look.aspect >= 1.15 ? 0.22 : (look.aspect >= 0.72 ? 0.06 : -0.10)
            return (look.beauty ?? 0) + (look.favorite ? 0.55 : 0) + wideBonus
        }

        let rankedGlobal = allUnique.sorted { trioScore($0) > trioScore($1) }
        var trio: [AssetID] = []
        for id in rankedGlobal where trio.count < 3 && !used.contains(id) {
            if let look = looks[id], !look.favorite, (look.beauty ?? -.infinity) < FilmDirection.goodFrom { continue }
            trio.append(id)
            used.insert(id)
        }

        var finaleByStop: [Int: AssetID] = [:]
        var finaleUsed: Set<AssetID> = []
        let strictUnused = allUnique.count >= 25
        for stopIdx in finaleStops where stops.indices.contains(stopIdx) {
            let placeIdx = stops[stopIdx]
            let pool = shown.indices.contains(placeIdx) ? shown[placeIdx] : []
            if strictUnused, let fresh = pool.first(where: { !used.contains($0) && !finaleUsed.contains($0) }) {
                finaleByStop[stopIdx] = fresh
                used.insert(fresh)
                finaleUsed.insert(fresh)
            } else if let distinct = pool.first(where: { !finaleUsed.contains($0) && (!strictUnused || !used.contains($0)) })
                ?? pool.first(where: { !finaleUsed.contains($0) })
                ?? rankedGlobal.first(where: { !finaleUsed.contains($0) && (!strictUnused || !used.contains($0)) })
                ?? rankedGlobal.first(where: { !finaleUsed.contains($0) }) {
                finaleByStop[stopIdx] = distinct
                finaleUsed.insert(distinct)
            }
        }
        return (bestByStop, fanByStop, trio, finaleByStop)
    }

    /// Evaluates a centripetal Catmull-Rom spline (`alpha = 0.5`) across chronological photo waypoints on a leg.
    public static func smoothedLegWaypoints(
        from start: GeoCoordinate,
        to end: GeoCoordinate,
        rawWaypoints: [GeoCoordinate]
    ) -> [GeoCoordinate] {
        var anchors: [GeoCoordinate] = [start]
        for pt in rawWaypoints where pt.isPlausible {
            if let prev = anchors.last, GeoMath.distance(prev, pt) >= minimumSplineSpacingMeters {
                anchors.append(pt)
            }
        }
        if let last = anchors.last, GeoMath.distance(last, end) < minimumSplineSpacingMeters, anchors.count > 1 {
            anchors[anchors.count - 1] = end
        } else {
            anchors.append(end)
        }
        guard anchors.count >= 3 else { return Array(anchors.dropFirst().dropLast()) }

        let proj = AzimuthalEquidistantProjection(center: start)
        let pts = anchors.map { proj.project($0) }
        let segments = pts.count - 1
        let subs = max(1, min(4, maxSplineWaypointsPerLeg / max(segments, 1)))
        var out: [GeoCoordinate] = []
        for i in 0..<segments {
            let p0 = pts[max(i - 1, 0)], p1 = pts[i], p2 = pts[i + 1], p3 = pts[min(i + 2, pts.count - 1)]
            for step in 1...subs {
                if i == segments - 1 && step == subs { continue }
                let u = Double(step) / Double(subs)
                let xy = catmullRom(p0: (p0.x, p0.y), p1: (p1.x, p1.y), p2: (p2.x, p2.y), p3: (p3.x, p3.y), u: u)
                out.append(proj.unproject(x: xy.0, y: xy.1))
            }
        }
        if out.count > maxSplineWaypointsPerLeg {
            let strideStep = Double(out.count - 1) / Double(maxSplineWaypointsPerLeg - 1)
            out = (0..<maxSplineWaypointsPerLeg).map { out[min(Int((Double($0) * strideStep).rounded()), out.count - 1)] }
        }
        return out
    }

    /// Counts only countries with a genuine stay (>= 2 photos >= 45 min apart, or a confirmed `TripPlace` cluster).
    public static func sustainedCountryCount(geometry: TripGeometry) -> Int {
        let clusterCountries = Set(
            geometry.places
                .filter { $0.photoCount >= TripGeometry.minimumPhotosPerPlace }
                .compactMap(\.countryKey)
                .filter { !$0.isEmpty }
        )
        if !clusterCountries.isEmpty {
            return clusterCountries.count
        }
        let multiPhoto = geometry.countryPhotos.filter { !$0.key.isEmpty && $0.value >= 2 }
        return max(multiPhoto.count, geometry.mainCountryKey == nil ? 0 : 1)
    }

    private static func uniqueOrder<T: Hashable>(_ items: [T]) -> [T] {
        var seen: Set<T> = []
        return items.filter { seen.insert($0).inserted }
    }

    private static func catmullRom(
        p0: (Double, Double), p1: (Double, Double), p2: (Double, Double), p3: (Double, Double), u: Double
    ) -> (Double, Double) {
        func knot(_ a: (Double, Double), _ b: (Double, Double), _ prev: Double) -> Double {
            prev + max(hypot(b.0 - a.0, b.1 - a.1), 1.0).squareRoot()
        }
        let t0 = 0.0, t1 = knot(p0, p1, t0), t2 = knot(p1, p2, t1), t3 = knot(p2, p3, t2)
        let t = t1 + (t2 - t1) * min(max(u, 0), 1)
        func lerp(_ a: (Double, Double), _ b: (Double, Double), _ ta: Double, _ tb: Double) -> (Double, Double) {
            let span = max(tb - ta, 1e-6), w = (t - ta) / span
            return (a.0 + (b.0 - a.0) * w, a.1 + (b.1 - a.1) * w)
        }
        let a1 = lerp(p0, p1, t0, t1), a2 = lerp(p1, p2, t1, t2), a3 = lerp(p2, p3, t2, t3)
        let b1 = lerp(a1, a2, t0, t2), b2 = lerp(a2, a3, t1, t3)
        return lerp(b1, b2, t1, t2)
    }
}
