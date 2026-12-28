import Foundation

/// What Albumist remembers about a trip from one analysis to the next, so the trip keeps its
/// identity when its photos change a little: an older photo imported later, the first photo
/// deleted, a day added at the end. Decisions, "do not create again" and the link to the album
/// Albumist made are all bound to the trip's id; a new id would bring a deleted trip album back.
public struct TripIdentity: Hashable, Sendable, Codable {
    public var id: AlbumistID
    public var members: [AssetID]
    /// The photos it had when the user did not want it („Nicht jetzt“, or its album deleted in Photos); nil: the user did not say so.
    public var declined: [AssetID]?

    public init(id: AlbumistID, members: [AssetID]) {
        self.id = id
        self.members = members
    }

    public init(_ trip: Trip) {
        self.init(id: trip.id, members: trip.geotaggedAssetIDs)
    }

    /// With the photos the user did not want, for the trips in `ids`: those it has now, unless they are known from before. Not in
    /// `ids` any more: the user thought better of it.
    public func declined(in ids: Set<AlbumistID>) -> TripIdentity {
        var identity = self
        identity.declined = ids.contains(id) ? declined ?? members : nil
        return identity
    }

    /// Whether what the user said of the trip is also said of `trip`: what they did not want is at least half of it. Six photos of an
    /// excursion do not speak for the holiday of 366 whose other photos came later, which the user never saw (BEFUNDE Z648).
    private func speaks(for trip: Trip) -> Bool {
        guard let declined = declined.map(Set.init) else { return true }
        return trip.geotaggedAssetIDs.count(where: declined.contains) * 2 >= trip.geotaggedAssetIDs.count
    }

    /// Gives each newly detected trip the id of the remembered trip it mostly is. A pair
    /// counts when they share at least half of the smaller one's photos; the biggest overlaps
    /// are paired first, each remembered trip is used once (after a split, the bigger part
    /// keeps the id). Trips without a match keep their own id, made unique if needed.
    ///
    /// Two remembered trips can share photos: a trip that became part of another one stays
    /// remembered with its photos (`AnalysisPipeline.mergedIdentities`). Those photos count for
    /// the one more like the detected trip (the larger share of the photos of both together;
    /// equal: the earlier one, the trips of the last analysis come first). So a trip that did
    /// not change is most like itself and keeps its id at every analysis, and two trips that
    /// come apart again get back the ids they had. Until 21.12.2026 they counted for the last
    /// one remembered: with more than half of the trip's photos it took the id, the next
    /// analysis gave it back, and the trip lost its album and decisions (B12, Z326).
    ///
    /// One the user did not want (`declined`) gives its id only to a trip that is mostly those photos. Another one is a new
    /// trip, with an id of its own, so it is suggested; what the user said stays with the photos it was said of.
    public static func carryOver(_ trips: [Trip], from previous: [TripIdentity]) -> [Trip] {
        guard !previous.isEmpty, !trips.isEmpty else { return trips }
        var holders: [AssetID: [Int]] = [:]
        for (index, identity) in previous.enumerated() {
            for asset in Set(identity.members) { holders[asset, default: []].append(index) }
        }
        struct Pair { var overlap: Int; var current: Int; var previous: Int }
        var pairs: [Pair] = []
        for (c, trip) in trips.enumerated() {
            let held = trip.geotaggedAssetIDs.compactMap { holders[$0] }
            var shared: [Int: Int] = [:]
            for index in held.joined() { shared[index, default: 0] += 1 }
            /// Whether remembered trip `a` is more like this trip than `b`: shared photos of all photos of both.
            func isMoreAlike(_ a: Int, _ b: Int) -> Bool {
                func all(_ p: Int) -> Int { trip.geotaggedAssetIDs.count + previous[p].members.count - shared[p, default: 0] }
                let one = shared[a, default: 0] * all(b), other = shared[b, default: 0] * all(a)
                return one == other ? a < b : one > other
            }
            var counts: [Int: Int] = [:]
            for indices in held {
                if let p = indices.min(by: isMoreAlike) { counts[p, default: 0] += 1 }
            }
            for (p, shared) in counts {
                let smaller = min(trip.geotaggedAssetIDs.count, previous[p].members.count)
                if shared * 2 >= smaller, previous[p].speaks(for: trip) { pairs.append(Pair(overlap: shared, current: c, previous: p)) }
            }
        }
        pairs.sort { a, b in
            if a.overlap != b.overlap { return a.overlap > b.overlap }
            if a.current != b.current { return a.current < b.current }
            return a.previous < b.previous
        }
        var result = trips
        var carried = Set<Int>()
        var usedPrevious = Set<Int>()
        for pair in pairs where !carried.contains(pair.current) && !usedPrevious.contains(pair.previous) {
            carried.insert(pair.current)
            usedPrevious.insert(pair.previous)
            result[pair.current].id = previous[pair.previous].id
        }
        // A trip that kept its own id must not collide with an id carried over to another one
        // (after a split the first photo can end up in the smaller part).
        // Nor with that of a trip the user did not want, which is this one's when both begin with the same photo.
        var taken = Set(carried.map { result[$0].id }).union(previous.filter { $0.declined != nil }.map(\.id))
        for index in result.indices where !carried.contains(index) {
            var id = result[index].id
            var salt = 1
            while taken.contains(id) {
                id = .stable("trip", result[index].geotaggedAssetIDs.first?.rawValue ?? "", String(salt))
                salt += 1
            }
            result[index].id = id
            taken.insert(id)
        }
        return result
    }
}
