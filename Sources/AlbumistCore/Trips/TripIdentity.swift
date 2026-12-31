import Foundation

/// What Albumist remembers about a trip from one analysis to the next, so the trip keeps its
/// identity when its photos change a little: an older photo imported later, the first photo
/// deleted, a day added at the end. Decisions, "do not create again" and the link to the album
/// Albumist made are all bound to the trip's id; a new id would bring a deleted trip album back.
public struct TripIdentity: Hashable, Sendable, Codable {
    public var id: AlbumistID
    public var members: [AssetID]
    /// The photos the user did not want („Nicht jetzt“, or the album deleted in Photos); nil: they did not say so.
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

    /// The remembered trips with the photos of those the user did not want („Nicht jetzt“, or the album deleted in Photos). What they
    /// did not want are the photos the word names (`UserOverride.photos`), those of the suggestion or album they saw, not those the
    /// trip has by now: a run stores the trips long before their suggestions, and an album does not grow with its trip. A trip that
    /// grew under that id is cut back to them.
    /// - Parameter albums: the suggestions whose album is still there: album and trip stay together, whatever was said.
    public static func withWhatTheUserDeclined(_ known: [TripIdentity], _ overrides: [UserOverride], albums: Set<AlbumistID>) -> [TripIdentity] {
        var words: [AlbumistID: [UserOverride]] = [:]
        for override in overrides where override.decision == .rejectProposal || override.decision == .doNotRecreateAlbum {
            if case .source(let id) = override.scope, !albums.contains(id) { words[id, default: []].append(override) }
        }
        guard !words.isEmpty else { return known.map { $0.declined(in: []) } }
        let said = OverrideSet(overrides)
        let declined = known.map { trip in
            guard let words = words[trip.id] else { return trip.declined(in: []) }
            // The word of an older build names no photos: those the trip had then.
            guard words.contains(where: { $0.photos != nil }) else { return trip.declined(in: [trip.id]) }
            var trip = trip
            var photos = words.reduce(into: Set<AssetID>()) { $0.formUnion($1.photos ?? trip.declined ?? trip.members) }
            // Taken out of the suggestion before, so not in its album: they did not want those either.
            photos.formUnion(trip.members.filter { !said.mayAdd($0, toSource: trip.id) })
            trip.declined = photos.sorted()
            return trip
        }
        let unwanted = declinedPhotos(declined)
        return declined.map { trip in
            guard let photos = trip.declined.map(Set.init), !isMostly(unwanted, trip.members) else { return trip }
            var trip = trip
            trip.members = trip.members.filter(photos.contains)
            return trip
        }
    }

    /// Whether one of `known` that is a trip now (`current`) has grown far beyond what the user did not want of it: they said so while
    /// the run that found the other photos still worked. It gets an id of its own when the trips are detected again.
    public static func isBeyondWhatTheUserDeclined(_ known: [TripIdentity], current: Set<AlbumistID>, _ overrides: [UserOverride],
                                                   albums: Set<AlbumistID>) -> Bool {
        zip(known, withWhatTheUserDeclined(known, overrides, albums: albums)).contains { current.contains($0.id) && $0.members.count != $1.members.count }
    }

    /// What the user said of a trip they did not want, for its other parts when it falls apart because of other photos: one taken at
    /// home on a day between came later from another device (BEFUNDE Z703). One part keeps the id (`carryOver`), and only that one
    /// stayed away; the others were suggested, though the user had turned down each of their photos. They are „Nicht jetzt“ too, said
    /// of the photos they have of it (`UserOverride.partOf`).
    ///
    /// Only for a trip that is mostly photos the user did not want and saw last in a trip they did not want. One that was on screen
    /// itself is as they left it: open, or taken back.
    /// - Parameters:
    ///   - trips: as they are found now, with the ids of `carryOver`; not those the user split, merged or chose since: that is
    ///     another wish, and they are suggested as before.
    ///   - shown: the suggestions the user saw last.
    /// - Returns: the words to store, with them that of the whole trip where an older build named no photos in it: taking a part back
    ///   leaves the others of it (`UserOverride.takingBackNotNow`).
    public static func otherPartsDeclined(_ trips: [Trip], shown: [AlbumProposal], known: [TripIdentity], _ overrides: [UserOverride],
                                          albums: Set<AlbumistID>) -> [UserOverride] {
        var declined: [AlbumistID: Set<AssetID>] = [:], words: [AlbumistID: UserOverride] = [:]
        for trip in withWhatTheUserDeclined(known, overrides, albums: albums) { declined[trip.id] = trip.declined.map(Set.init) }
        guard !declined.isEmpty else { return [] }
        for word in overrides where word.decision == .rejectProposal || word.decision == .doNotRecreateAlbum {
            if case .source(let id) = word.scope, words[id] == nil { words[id] = word }
        }
        let all = declined.values.reduce(into: Set<AssetID>()) { $0.formUnion($1) }
        let seenIn = Self.seenIn(shown.filter { $0.kind == .trip && declined[$0.id] != nil }, all), onScreen = Set(shown.map(\.id))
        return trips.flatMap { trip -> [UserOverride] in
            guard words[trip.id] == nil, !albums.contains(trip.id), !onScreen.contains(trip.id) else { return [] }
            var parts: [AlbumistID: Int] = [:]
            for photo in trip.geotaggedAssetIDs { if let of = seenIn[photo] { parts[of, default: 0] += 1 } }
            guard parts.values.reduce(0, +) * 2 >= trip.geotaggedAssetIDs.count,
                  let of = parts.max(by: { $0.value == $1.value ? $1.key.rawValue < $0.key.rawValue : $0.value < $1.value })?.key,
                  var word = words[of] else { return [] }
            // „Nicht jetzt“ also where the album was deleted: this part never had one, and can be taken back.
            let part = UserOverride(scope: .source(trip.id), decision: .rejectProposal, ruleID: word.ruleID, createdAt: word.createdAt,
                                    photos: trip.allAssetIDs.filter(all.contains).sorted(), partOf: word.id)
            guard word.photos == nil else { return [part] }
            word.photos = declined[of]?.sorted()
            return [word, part]
        }
    }

    private static func seenIn(_ trips: [AlbumProposal], _ photos: Set<AssetID>) -> [AssetID: AlbumistID] {
        trips.reduce(into: [:]) { seenIn, trip in
            for photo in trip.assetIDs where photos.contains(photo) { seenIn[photo] = trip.id }
        }
    }

    private static func declinedPhotos(_ known: [TripIdentity]) -> Set<AssetID> {
        known.reduce(into: []) { $0.formUnion($1.declined ?? []) }
    }

    /// Whether what the user did not want is at least half of a trip. Six photos of an excursion do not speak for the holiday of 366
    /// whose other photos came later, which the user never saw (BEFUNDE Z648). Measured with all they did not want: two such trips
    /// that became one are still not wanted.
    private static func isMostly(_ declined: Set<AssetID>, _ trip: [AssetID]) -> Bool {
        trip.count(where: declined.contains) * 2 >= trip.count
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
    /// - Parameters:
    ///   - albums: the suggestions with an album. Such a trip keeps its id before one the user did not want takes the photos.
    ///   - homeFoundAnotherWay: `trips` were found with another rule about the home than `previous` (`HomeRule`). A trip the user did not want
    ///     then gives its id only to one with at least half of its photos: the holidays inside a wrong long trip were never shown. And one with
    ///     an album only to a trip that is at least half its photos: a wrong long trip around it is not what the album lacks.
    public static func carryOver(_ trips: [Trip], from previous: [TripIdentity], albums: Set<AlbumistID> = [], homeFoundAnotherWay: Bool = false) -> [Trip] {
        guard !previous.isEmpty, !trips.isEmpty else { return trips }
        var result = trips
        var carried = Set<Int>()
        var usedPrevious = Set<Int>()
        for pair in pairs(trips, previous, albums, whole: homeFoundAnotherWay) where !carried.contains(pair.current) && !usedPrevious.contains(pair.previous) {
            carried.insert(pair.current)
            usedPrevious.insert(pair.previous)
            result[pair.current].id = previous[pair.previous].id
        }
        // A trip that kept its own id must not collide with an id carried over to another one
        // (after a split the first photo can end up in the smaller part).
        // Nor with that of a trip the user did not want, which is this one's when both begin with the same photo. Nor then with that of one with
        // an album that no trip got (`homeFoundAnotherWay`).
        var taken = Set(carried.map { result[$0].id })
        taken.formUnion(previous.filter { $0.declined != nil || homeFoundAnotherWay && albums.contains($0.id) }.map(\.id))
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

    /// `late`: with a trip the user did not want, for photos a trip with an album has too.
    private struct Pair { var late = false; var overlap: Int; var current: Int; var previous: Int }

    /// The detected trips (`current`) with the remembered ones they share enough photos with, the ones to be paired first in front.
    /// - Parameter whole: `homeFoundAnotherWay`. What two trips share is half of the unwanted one, and half of the trip that gets an album's id.
    private static func pairs(_ trips: [Trip], _ previous: [TripIdentity], _ albums: Set<AlbumistID>, whole: Bool) -> [Pair] {
        var holders: [AssetID: [Int]] = [:]
        for (index, identity) in previous.enumerated() {
            for asset in Set(identity.members) { holders[asset, default: []].append(index) }
        }
        var pairs: [Pair] = []
        let declined = declinedPhotos(previous)
        let isUnwanted = previous.map { $0.declined != nil }, hasAlbum = previous.map { $0.declined == nil && albums.contains($0.id) }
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
            var counts: [Int: Int] = [:], late: [Int: Int] = [:]
            for indices in held {
                guard !declined.isEmpty, indices.contains(where: { hasAlbum[$0] }) else {
                    if let p = indices.min(by: isMoreAlike) { counts[p, default: 0] += 1 }
                    continue
                }
                if let p = indices.filter({ !isUnwanted[$0] }).min(by: isMoreAlike) { counts[p, default: 0] += 1 }
                if let p = indices.filter({ isUnwanted[$0] }).min(by: isMoreAlike) { late[p, default: 0] += 1 }
            }
            let unwanted = !declined.isEmpty && isMostly(declined, trip.geotaggedAssetIDs)
            for (counts, late) in [(counts, false), (late, true)] {
                for (p, shared) in counts where unwanted || !isUnwanted[p] {
                    let all = previous[p].members.count, now = trip.geotaggedAssetIDs.count
                    let smaller = !whole ? min(now, all) : isUnwanted[p] ? all : hasAlbum[p] ? now : min(now, all)
                    if shared * 2 >= smaller { pairs.append(Pair(late: late, overlap: shared, current: c, previous: p)) }
                }
            }
        }
        return pairs.sorted { a, b in
            if a.late != b.late { return b.late }
            if a.overlap != b.overlap { return a.overlap > b.overlap }
            if a.current != b.current { return a.current < b.current }
            return a.previous < b.previous
        }
    }
}
