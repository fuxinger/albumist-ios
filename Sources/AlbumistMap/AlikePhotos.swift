import Dispatch
import Foundation
import AlbumistCore

/// Of photos that show almost the same, taken a moment apart (three tries of one motif), the film and the photo story show only
/// the best (Fuchs 23.12.2026, E30-117). Nothing is deleted, and the trip's album and its sheet keep them all.
///
/// Whether two photos show the same tells Apple's feature print, a photo's description in numbers that the iPhone makes itself. It is
/// made only right before the film starts and only for photos the film would show within `within` of each other, never ahead for the
/// whole library, and is kept only in memory. The limits are measured on 300 real trips (A180, 23.12.2026): at `distance` it finds
/// about half of the pairs a person calls the same and is wrong in 3 of 82; at a higher one the wrong ones grow faster.
public enum AlikePhotos {
    /// Photos taken farther apart than this are two moments, however much they look alike (the same view in the morning and at night).
    public static let within: TimeInterval = 180
    /// The feature prints of two photos of the same are at most this far apart (`PhotoPrint.distance`, as it was measured).
    public static let distance = 0.40
    /// So many photos at most are looked at for one film: about three times what a film shows.
    public static let most = 120
    /// So many of one moment's photos (a burst) are looked at once two of them showed the same.
    static let ofOneMoment = 16
    /// The film is chosen anew without the photos left out so many times at most.
    static let rounds = 8

    private typealias Dated = (id: AssetID, at: Date)

    public struct Found: Hashable, Sendable {
        /// The photos to leave out: each shows the same as a better one that stays.
        public var leftOut: Set<AssetID> = []
        /// How many photos were looked at (their print was asked for), and how many of them had none in time.
        public var asked = 0
        public var missing = 0
        /// How many pairs of one moment were compared, by how far apart they are: up to each of `steps`, and farther. Tells from a real
        /// iPhone whether its prints lie as the measured ones do.
        public private(set) var pairs = Array(repeating: 0, count: steps.count + 1)
        static let steps = [0.2, AlikePhotos.distance, 0.6, 0.8]
        /// The tap could not wait for it (`inTime`): nothing is left out this time.
        public private(set) var isLate = false

        public init() {}

        static let late: Found = {
            var found = Found()
            found.isLate = true
            return found
        }()

        /// Every photo was looked at; else it is looked at again the next time.
        public var isWhole: Bool { missing == 0 && !isLate }

        mutating func compared(_ far: Double) { pairs[Self.steps.firstIndex { far <= $0 } ?? Self.steps.count] += 1 }

        /// For the diagnostic report: counts and the time only.
        public func line(milliseconds: Int) -> String {
            guard !isLate else { return "map film photos of the same: not known in time, \(milliseconds) ms" }
            return "map film photos of the same: looked at \(asked), without a print \(missing), left out \(leftOut.count), \(milliseconds) ms, "
                + "pairs apart " + zip(Self.steps, pairs).map { "to \($0): \($1)" }.joined(separator: ", ") + ", more: \(pairs[Self.steps.count])"
        }
    }

    /// What to leave out of what `shown` shows. `pool`: all the photos it chooses from, the best first; `taken`: when each was taken (one
    /// without a date is alike none). `shown`: what is shown without the photos given to it. `prints`: the photos' prints; one that
    /// has none, or not in time, is alike none. `apart`: how far apart two prints are.
    public static func leftOut<Print: Sendable>(
        pool: [AssetID],
        taken: (AssetID) -> Date?,
        shown: (Set<AssetID>) -> [AssetID],
        prints: ([AssetID]) async -> [AssetID: Print],
        apart: (Print, Print) -> Double?
    ) async -> Found {
        var found = Found(), known: [AssetID: Print] = [:], asked: Set<AssetID> = [], moments: [Int: [Dated]] = [:]
        var place: [AssetID: Int] = [:], counted: Set<[AssetID]> = []
        place.reserveCapacity(pool.count)
        for (index, id) in pool.enumerated() where place[id] == nil { place[id] = index }

        func learn(_ ids: [AssetID]) async {
            let new = Array(ids.filter { !asked.contains($0) }.prefix(most - asked.count))
            guard !new.isEmpty else { return }
            asked.formUnion(new)
            let made = await prints(new)
            known.merge(made) { first, _ in first }
            found.missing += new.count { made[$0] == nil }
        }
        func areAlike(_ a: AssetID, _ b: AssetID) -> Bool {
            guard let first = known[a], let second = known[b], let far = apart(first, second) else { return false }
            if counted.insert([a, b]).inserted { found.compared(far) }
            return far <= distance
        }

        for _ in 0..<rounds {
            // The best first, each once; one that is shown although left out (a stop with nothing else) stays.
            var seen: Set<AssetID> = []
            let now = shown(found.leftOut)
                .filter { place[$0] != nil && !found.leftOut.contains($0) && seen.insert($0).inserted }
                .sorted { place[$0, default: 0] < place[$1, default: 0] }
                .compactMap { id in taken(id).map { (id: id, at: $0) } }
            await learn(now.filter { one in now.contains { $0.id != one.id && isOneMoment($0.at, one.at) } }.map(\.id))

            var kept: [Dated] = [], met: [Dated] = []
            for one in now {
                if let better = kept.first(where: { isOneMoment($0.at, one.at) && areAlike($0.id, one.id) }) {
                    found.leftOut.insert(one.id)
                    if !met.contains(where: { $0.id == better.id }) { met.append(better) }
                } else {
                    kept.append(one)
                }
            }
            guard !met.isEmpty else { break }
            // The rest of these moments at once, else a burst of fifty would take a round for every three of them.
            if moments.isEmpty { moments = byMoment(pool, taken: taken) }
            for better in met {
                let near = [-1, 0, 1].flatMap { moments[slot(better.at) + $0] ?? [] }.filter { one in
                    isOneMoment(one.at, better.at) && !found.leftOut.contains(one.id) && place[one.id, default: 0] > place[better.id, default: 0]
                }
                let ids = near.map(\.id).sorted { place[$0, default: 0] < place[$1, default: 0] }.prefix(ofOneMoment)
                await learn(Array(ids))
                for id in ids where !kept.contains(where: { $0.id == id }) && areAlike(better.id, id) { found.leftOut.insert(id) }
            }
        }
        found.asked = asked.count
        return found
    }

    /// What `find` found, if it is there after `limit`; else that it was late. The tap goes on then, whatever holds up `find`: it is told to
    /// stop after the tap went on and never waited for.
    ///
    /// The wait needs its caller's actor (the main one) and threads of its own, never one of Swift's shared pool: Apple's Vision holds
    /// those for up to two seconds when it loads for the first time (Mac proof 51550851381, Z537). A sleeping task wakes as late as that,
    /// and a task that waits for an answer goes on over the pool, even back to the main thread; hence the timer and `waiting`.
    nonisolated(nonsending) public static func inTime(_ limit: Duration, _ find: @escaping @Sendable () async -> Found) async -> Found {
        let answer = OneAnswer<Found, Task<Void, Never>>(fallback: .late) { $0.cancel() }
        DispatchQueue(label: "AlikePhotos.limit", qos: .userInitiated).asyncAfter(deadline: .now() + limit / .seconds(1)) { answer.cancel() }
        answer.started(Task.detached(priority: .userInitiated) { answer.finish(await find()) })
        return await withTaskExecutorPreference(waiting) { await withCheckedContinuation { _ = answer.begin($0) } }
    }

    private static let waiting = OwnThreads(label: "AlikePhotos.wait", oneAtATime: true)

    /// The pool's photos by the stretch of `within` they were taken in, the best first within each.
    private static func byMoment(_ pool: [AssetID], taken: (AssetID) -> Date?) -> [Int: [Dated]] {
        var moments: [Int: [Dated]] = [:]
        for id in pool {
            if let at = taken(id) { moments[slot(at), default: []].append((id, at)) }
        }
        return moments
    }

    private static func slot(_ date: Date) -> Int { Int((date.timeIntervalSince1970 / within).rounded(.down)) }

    static func isOneMoment(_ a: Date, _ b: Date) -> Bool {
        abs(a.timeIntervalSince(b)) <= within
    }
}

extension TripPhotos {
    /// So many of the story's first photos are looked at: about seven minutes of it.
    static let storyLooked = 120

    /// The photos the new film leaves out because it shows a better one of the same (`alike`).
    public func alikeInFilm<Print: Sendable>(
        geometry: TripGeometry, choices: Int, prints: ([AssetID]) async -> [AssetID: Print], apart: (Print, Print) -> Double?
    ) async -> AlikePhotos.Found {
        await AlikePhotos.leftOut(pool: film, taken: { looks[$0]?.taken }, shown: { left in
            var photos = self
            photos.alike = left
            return FilmJourney(geometry: geometry, photos: photos, choices: choices).shownPhotos
        }, prints: prints, apart: apart)
    }

    /// The same for the story of these places (`story`).
    public func alikeInStory<Print: Sendable>(
        ofPlaces indices: [Int]?, taken: (AssetID) -> Date?, prints: ([AssetID]) async -> [AssetID: Print], apart: (Print, Print) -> Double?
    ) async -> AlikePhotos.Found {
        await AlikePhotos.leftOut(pool: film, taken: taken, shown: { left in
            var photos = self
            photos.alike = left
            return Array(photos.story(ofPlaces: indices).prefix(Self.storyLooked))
        }, prints: prints, apart: apart)
    }
}
