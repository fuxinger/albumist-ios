#if ALBUMIST_OWNER
import Foundation

/// The very first opening of the new start page (A299, parts I to V of the draft): the thread pulls photos out of the dark, year after year,
/// finds a place again, and comes to rest in the newest trip. Which photos, in which order; the page shows them.
struct VoyageTale: Hashable, Sendable {
    /// A photo that may be shown.
    struct Photo: Hashable, Sendable {
        /// Which one, and its trip: 0 is the oldest.
        var id: String
        var trip: Int
        /// Its day, counted through (`LocalTime.day`), and where it was taken, in degrees (nil: not known, or one is there often).
        var day: Int
        var spot: SIMD2<Double>?
        /// How good it is, 0 to 1.
        var worth: Double
        /// 1 to 12.
        var month: Int
        var year = 0
    }

    enum Part: Hashable, Sendable {
        /// It comes, stays and goes; the first of all stays longest.
        case calm(Photo)
        /// One after the other, always quicker, then slower again towards the end.
        case quick([Photo])
        /// Two photos one goes to and fro between: the same place years later, or two memories that have nothing but the thread in common.
        case again(Photo, Photo, isSamePlace: Bool)
        /// The newest trip's own photo: it grows until it is the start page.
        case arrival(Photo)
    }

    let parts: [Part]

    /// A place seen again: so near, and so long after.
    static let near = 0.6
    static let apart = 300
    /// Whoever comes to a place more often than this lives with it: that is no return.
    static let often = 5
    static let calm = 2
    static let quick = 8
    static let late = 5

    /// - Parameters:
    ///   - photos: the good ones of all trips, in any order; screens and papers are left out before.
    ///   - last: the one the start page shows for the newest trip.
    /// nil: there is nothing to tell yet, the start page comes at once.
    init?(from photos: [Photo], last: Photo?) {
        guard let last else { return nil }
        // The newest trip may bring one back to a place, but itself it comes last.
        let good = photos.filter { $0.trip <= last.trip && $0.worth > 0 && $0.id != last.id }
        // Of each trip its best photo stands for it.
        var best: [Int: Photo] = [:]
        for photo in good where photo.trip < last.trip && Self.better(photo, best[photo.trip]) { best[photo.trip] = photo }
        let trips = best.keys.sorted()
        guard trips.count > 1 else {
            parts = trips.compactMap { best[$0].map(Part.calm) } + [.arrival(last)]
            return
        }
        let again = Self.again(good), pair = again ?? Self.unlike(trips.compactMap { best[$0] })
        guard let pair else {
            parts = trips.compactMap { best[$0].map(Part.calm) } + [.arrival(last)]
            return
        }
        // Between the two the years pass: two photos one has time for, then quicker.
        let between = trips.filter { $0 > pair.old.trip && $0 < pair.new.trip }.compactMap { best[$0] }
        let calm = Self.spread(between, most: Self.calm, from: 0, until: 0.45), left = between.filter { !calm.contains($0) && $0.trip > calm.last?.trip ?? -1 }
        let quick = Self.spread(left, most: Self.quick), late = Self.spread(trips.filter { $0 > pair.new.trip }.compactMap { best[$0] }, most: Self.late)
        var parts = [Part.calm(pair.old)] + calm.map(Part.calm)
        if quick.count > 1 { parts.append(.quick(quick)) } else { parts += quick.map(Part.calm) }
        parts.append(.again(pair.old, pair.new, isSamePlace: again != nil))
        if late.count > 1 { parts.append(.quick(late)) } else { parts += late.map(Part.calm) }
        self.parts = parts + [.arrival(last)]
    }

    /// Every photo it needs, in the order it needs them.
    var photos: [Photo] {
        var seen: Set<String> = []
        return parts.flatMap { part -> [Photo] in
            switch part {
            case .calm(let photo), .arrival(let photo): [photo]
            case .quick(let photos): photos
            case .again(let old, let new, _): [old, new]
            }
        }.filter { seen.insert($0.id).inserted }
    }

    /// The same photos in the order they are asked for: what the tale cannot do without comes first, in case time runs out. That is the one it
    /// arrives at, and the two of the place found again.
    var asBrought: [Photo] {
        let first = parts.reversed().flatMap { part -> [Photo] in
            switch part {
            case .arrival(let photo): [photo]
            case .again(let old, let new, _): [old, new]
            case .calm, .quick: []
            }
        }
        var seen: Set<String> = []
        return (first + photos).filter { seen.insert($0.id).inserted }
    }

    /// The same without the photos that did not come (iCloud, offline): never a gap in the dark.
    func without(_ missing: Set<String>) -> VoyageTale? {
        guard !missing.isEmpty else { return self }
        let left = parts.compactMap { part -> Part? in
            switch part {
            case .calm(let photo): return missing.contains(photo.id) ? nil : part
            case .arrival(let photo): return missing.contains(photo.id) ? nil : part
            case .quick(let photos):
                let there = photos.filter { !missing.contains($0.id) }
                return there.count > 1 ? .quick(there) : there.first.map(Part.calm)
            case .again(let old, let new, _):
                // One alone is no return: it was seen already, or it is one more photo.
                if missing.contains(new.id) { return nil }
                return missing.contains(old.id) ? .calm(new) : part
            }
        }
        // Without the last one there is nowhere to arrive.
        guard case .arrival? = left.last else { return nil }
        return VoyageTale(parts: left)
    }

    /// With Reduce Motion: no hurry through the years.
    var calmed: VoyageTale {
        VoyageTale(parts: parts.filter { if case .quick = $0 { false } else { true } })
    }

    private init(parts: [Part]) { self.parts = parts }

    private struct Pair {
        var old: Photo
        var new: Photo
        var worth: Double
    }

    private struct Cell: Hashable {
        var trip: Int
        var north: Int
        var east: Int
    }

    private static func better(_ photo: Photo, _ other: Photo?) -> Bool {
        guard let other else { return true }
        return (photo.worth, other.id) > (other.worth, photo.id)
    }

    /// The most beautiful return: the same place on two trips, long after.
    private static func again(_ photos: [Photo]) -> Pair? {
        // Of each trip only the best one within some 400 metres: thousands of photos of one trip are a few hundred places.
        var kept: [Cell: Photo] = [:]
        for photo in photos {
            guard let spot = photo.spot, spot.x.isFinite, spot.y.isFinite, abs(spot.x) <= 90, abs(spot.y) <= 180 else { continue }
            let cell = Cell(trip: photo.trip, north: Int((spot.x / 0.004).rounded(.down)), east: Int((spot.y / 0.004).rounded(.down)))
            if better(photo, kept[cell]) { kept[cell] = photo }
        }
        // From south to north: only those on nearly the same latitude can be near.
        let placed = kept.values.sorted { ($0.spot?.x ?? 0, $0.day, $0.id) < ($1.spot?.x ?? 0, $1.day, $1.id) }, band = near / 111.2 * 1.01
        var found: Pair?, first = 0, end = 0
        for old in placed {
            let north = old.spot?.x ?? 0
            while first < placed.count, (placed[first].spot?.x ?? 0) < north - band { first += 1 }
            while end < placed.count, (placed[end].spot?.x ?? 0) <= north + band { end += 1 }
            let here = placed[first..<end].filter { distance(old, $0) <= near }
            guard here.count > 1, Set(here.map(\.trip)).count <= often else { continue }
            for new in here where new.trip > old.trip && new.day - old.day >= apart {
                // Many years between count a little, the photos themselves more.
                let worth = min(old.worth, new.worth) + (old.worth + new.worth) / 4 + min(Double(new.day - old.day) / 365, 10) * 0.02
                let isSame = worth == found?.worth, isEarlier = found.map { (old.id, new.id) < ($0.old.id, $0.new.id) } ?? true
                if worth > found?.worth ?? -.infinity || isSame && isEarlier { found = Pair(old: old, new: new, worth: worth) }
            }
        }
        return found
    }

    /// Never at the same place twice: two memories from different times of the year, the better the further apart.
    private static func unlike(_ photos: [Photo]) -> Pair? {
        var found: Pair?
        for (index, old) in photos.enumerated() {
            for new in photos[(index + 1)...] {
                let months = abs(old.month - new.month), season = Double(min(months, 12 - months)) / 6
                let worth = min(old.worth, new.worth) + season * 0.3 + Double(new.trip - old.trip) / Double(max(photos.count, 1)) * 0.3
                if worth > found?.worth ?? -.infinity { found = Pair(old: old, new: new, worth: worth) }
            }
        }
        return found
    }

    /// Up to `most` of them, the best of equal stretches, in their order.
    private static func spread(_ photos: [Photo], most: Int, from: Double = 0, until: Double = 1) -> [Photo] {
        let first = Int(Double(photos.count) * from), end = max(Int((Double(photos.count) * until).rounded(.up)), first)
        let part = Array(photos[first..<min(end, photos.count)])
        guard part.count > most else { return part }
        return (0..<most).compactMap { index in
            part[index * part.count / most..<(index + 1) * part.count / most].max { !better($0, $1) }
        }
    }

    /// In kilometres.
    private static func distance(_ one: Photo, _ other: Photo) -> Double {
        guard let a = one.spot, let b = other.spot else { return .infinity }
        let north = (b.x - a.x) * 111.2, east = (b.y - a.y) * 111.2 * cos((a.x + b.x) / 2 * .pi / 180)
        return hypot(north, east)
    }
}
#endif
