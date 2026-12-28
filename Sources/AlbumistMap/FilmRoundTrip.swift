import Foundation
import AlbumistCore

/// Pure planning helpers for visit-window separation on round trips, global asset deduplication, centripetal
/// Catmull-Rom route smoothing through photo coordinates, sustained-stay country counting, and safe preload windows.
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

    /// Safe, platform-independent active photo preload window (`B1`, `M1`, `O1`): keeps the current and next stop,
    /// plus the next landing across a passed side-place in `.journey`, without ever forming an invalid range at the
    /// final stop or on a single-stop trip.
    public static func keptStops(
        closedTimes: [Double],
        passing: Set<Int>,
        at time: Double,
        edition: FilmEdition,
        lineupPhotos: Bool,
        keepsMapInFinale: Bool = false
    ) -> [Int] {
        let count = closedTimes.count
        guard count > 0 else { return [] }
        let next = closedTimes.firstIndex { time < $0 } ?? count
        if next >= count {
            return lineupPhotos && !keepsMapInFinale ? [count - 1] : []
        }
        var kept = [next]
        if next + 1 < count {
            kept.append(next + 1)
        }
        if edition == .journey, next + 1 < count {
            if let nextLanding = ((next + 1)..<count).first(where: { !passing.contains($0) }),
               !kept.contains(nextLanding) {
                kept.append(nextLanding)
            }
        }
        return kept
    }

    /// Builds stations in chronological visit order while preserving each visit's date window and actual visit day,
    /// collapsing intermediate base-hotel returns when a hub place is visited 3+ times across >= 3 distinct places (`O5`).
    public static func visitStations(of geometry: TripGeometry) -> [StationVisit] {
        let radius = TripFilm.stationRadius(of: geometry)
        guard !geometry.route.isEmpty else {
            return TripFilm.journeyStations(of: geometry).map { StationVisit(station: $0, window: nil) }
        }
        let merged = sameNameMerged(grouped(rawVisits(of: geometry), of: geometry, radius: radius), of: geometry, radius: radius)
        return collapseHubReturns(merged.map { stationVisit($0, of: geometry) })
    }

    /// One stay at one place, as the trip's route has it.
    private struct RawVisit {
        var place: Int
        var order: Int
        var day: LocalDay
        var arrival: Date
        var departure: Date
    }

    /// Every stay in the order of the visits, a place directly after itself only once; places without a stay by their day.
    private static func rawVisits(of geometry: TripGeometry) -> [RawVisit] {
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
        return deduped
    }

    /// Stays that follow each other within `radius` of their middle are one station.
    private static func grouped(_ visits: [RawVisit], of geometry: TripGeometry, radius: Double) -> [[RawVisit]] {
        var groups: [[RawVisit]] = []
        for item in visits {
            let coord = geometry.places[item.place].coordinate
            if let last = groups.last,
               let middle = GeoMath.centroid(uniqueOrder(last.map(\.place)).map { geometry.places[$0].coordinate }),
               GeoMath.distance(middle, coord) < radius {
                groups[groups.count - 1].append(item)
            } else {
                groups.append([item])
            }
        }
        return groups
    }

    /// Neighbouring stations of the same name are one.
    private static func sameNameMerged(_ groups: [[RawVisit]], of geometry: TripGeometry, radius: Double) -> [[RawVisit]] {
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
        return merged
    }

    private static func stationVisit(_ visits: [RawVisit], of geometry: TripGeometry) -> StationVisit {
        let indices = uniqueOrder(visits.map(\.place))
        let places = indices.map { geometry.places[$0] }
        let main = indices.enumerated().max { a, b in
            let pa = geometry.places[a.element].photoCount, pb = geometry.places[b.element].photoCount
            return pa != pb ? pa < pb : a.offset > b.offset
        }?.element ?? indices[0]
        let middle = GeoMath.centroid(places.map(\.coordinate)) ?? places[0].coordinate
        let visitDay = visits.map(\.day).min() ?? places.compactMap { $0.days.min() }.min()
        let lo = visits.map(\.arrival).min(), hi = visits.map(\.departure).max()
        let window: ClosedRange<Date>? = (lo != nil && hi != nil) ? min(lo!, hi!)...max(lo!, hi!) : nil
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

    /// Collapses intermediate overnight returns to a base-hotel hub (`A -> B -> A -> C -> A`, >= 3 visits to `A` across
    /// >= 3 distinct main places) so the first and final stays represent `A` without repeating `A` after every day trip (`O5`).
    private static func collapseHubReturns(_ visits: [StationVisit]) -> [StationVisit] {
        let distinctMains = Set(visits.map(\.station.mainPlaceIndex))
        guard distinctMains.count >= 3, visits.count >= 5 else { return visits }
        var positionsByMain: [Int: [Int]] = [:]
        for (idx, v) in visits.enumerated() {
            positionsByMain[v.station.mainPlaceIndex, default: []].append(idx)
        }
        var dropped: Set<Int> = []
        for (_, indices) in positionsByMain where indices.count >= 3 {
            for mid in indices.dropFirst().dropLast() where mid > 0 && mid < visits.count - 1 {
                dropped.insert(mid)
            }
        }
        guard !dropped.isEmpty else { return visits }
        var out: [StationVisit] = []
        for (idx, v) in visits.enumerated() where !dropped.contains(idx) {
            if let prev = out.last, prev.station.mainPlaceIndex == v.station.mainPlaceIndex { continue }
            out.append(v)
        }
        return out.count >= 2 ? out : visits
    }

    /// Filters each revisited station's photos to its own visit time window so Day 9 does not repeat Day 1's photos.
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
    /// `unfit`: photos a stop shows only because it has no other (`TripPhotos.showsUnfitAlone`): the opening and the finale show
    /// others while the trip has any.
    public static func castUniquePhotos(
        stops: [Int],
        passing: Set<Int>,
        highlight: Int?,
        shown: [[AssetID]],
        looks: [AssetID: PhotoPair.Look],
        choices: Int,
        finaleStops: [Int],
        unfit: Set<AssetID> = []
    ) -> (bestByStop: [[AssetID]], fanByStop: [[AssetID]], coldOpenTrio: [AssetID], finaleByStop: [Int: AssetID]) {
        let everyOne = uniqueOrder(shown.flatMap { $0 }), fit = everyOne.filter { !unfit.contains($0) }
        let allUnique = fit.isEmpty ? everyOne : fit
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
        if trio.count < 2, allUnique.count >= 4 {
            let leadSet = Set(bestByStop.compactMap(\.first))
            for id in rankedGlobal where trio.count < min(3, allUnique.count - 1) && !trio.contains(id) && !leadSet.contains(id) {
                if let look = looks[id], !look.favorite, (look.beauty ?? 0.1) < FilmDirection.goodFrom { continue }
                trio.append(id)
            }
        }

        var finaleByStop: [Int: AssetID] = [:]
        var finaleUsed: Set<AssetID> = []
        let strictUnused = allUnique.count >= 25
        for stopIdx in finaleStops where stops.indices.contains(stopIdx) {
            let placeIdx = stops[stopIdx]
            let pool = shown.indices.contains(placeIdx) ? shown[placeIdx].filter { fit.isEmpty || !unfit.contains($0) } : []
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

    /// Counts countries with a confirmed stay (`K2`, `K3`): normalizes ISO codes via `MapCountries.isoCode` and requires
    /// either a confirmed `TripPlace` (`>= minimumPhotosPerPlace`) or `>= 2` photos spanning `>= minimumCountryStaySeconds`.
    public static func sustainedCountryCount(geometry: TripGeometry) -> Int {
        func normalize(_ raw: String?) -> String? {
            if let iso = MapCountries.isoCode(raw) { return iso }
            if let raw, raw.hasPrefix(MapCountries.disputedPrefix), raw.count > MapCountries.disputedPrefix.count {
                return raw
            }
            return nil
        }

        var confirmed = Set<String>()
        for place in geometry.places where place.photoCount >= TripGeometry.minimumPhotosPerPlace {
            if let code = normalize(place.countryKey) {
                confirmed.insert(code)
            }
        }

        var earliest: [String: Date] = [:]
        var latest: [String: Date] = [:]
        var dayPlacePhotos: [String: Int] = [:]
        for dp in geometry.dayPlaces where geometry.places.indices.contains(dp.placeIndex) {
            guard let code = normalize(geometry.places[dp.placeIndex].countryKey) else { continue }
            dayPlacePhotos[code, default: 0] += dp.photoCount
            earliest[code] = min(earliest[code] ?? dp.firstPhoto, dp.firstPhoto)
            latest[code] = max(latest[code] ?? dp.lastPhoto, dp.lastPhoto)
        }
        for (code, count) in dayPlacePhotos where count >= 2 {
            if let lo = earliest[code], let hi = latest[code], hi.timeIntervalSince(lo) >= minimumCountryStaySeconds {
                confirmed.insert(code)
            }
        }

        if confirmed.isEmpty {
            var tallied: [String: Int] = [:]
            for (rawKey, count) in geometry.countryPhotos {
                if let code = normalize(rawKey) { tallied[code, default: 0] += count }
            }
            for (code, count) in tallied where count >= TripGeometry.minimumPhotosPerPlace {
                confirmed.insert(code)
            }
        }
        let fallbackMin = normalize(geometry.mainCountryKey) == nil ? 0 : 1
        return max(confirmed.count, fallbackMin)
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
