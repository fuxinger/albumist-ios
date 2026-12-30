#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistMap

/// Whether the iPhone recognises the rooms of a home, so that Albumist could know by itself where the user is at home (A274, E30-229; Fuchs
/// 30.12.2026: „Kann auch als Selbsttests mit auf die App“). A few photos taken inside, at home, at a place that is often been to and on trips,
/// are compared by Apple's prints, the whole picture and parts of it. The place is found by its visits (`regular`), no answer is needed. It only
/// counts, for the report: no rule of the app uses it, and no picture, print, place, time or single photo is in it.
struct OwnerRooms: Sendable {
    enum Kind: String, CaseIterable, Sendable { case home, often, trip }

    /// One photo taken inside.
    struct Shot: Equatable, Sendable {
        var photo: AssetID
        var kind: Kind
        /// Which of the places of its kind: always 0 at home, on trips the trip.
        var place: Int
        var day: Int
        /// Home by the week, the places often been to by the visit, a trip is one.
        var visit: Int
    }

    /// So many photos of each kind, at most `perTrip` of one trip.
    static let most = 70, perTrip = 2
    /// Two photos of one place are „again“ from so many days apart on.
    static let apart = 5
    static let near = 15_000.0
    /// Steps of the distances counted, and the limits the visits are joined by.
    static let step = 0.1, steps = 15, limits = [0.5, 0.6, 0.7, 0.8, 0.9]

    /// What Vision says of a room, and what stands against one.
    static let inside: Set<String> = [
        "interior_room", "sofa", "bed", "bedding", "pillow", "bedroom", "kitchen", "kitchen_sink", "kitchen_countertop", "kitchen_oven", "living_room",
        "dining_room", "bathroom", "bath", "armchair", "bookshelf", "curtain", "cushion", "lamp", "television", "refrigerator", "oven", "microwave",
        "carpet", "rug", "desk", "computer_monitor", "cabinet", "drawer", "dresser", "fireplace", "furniture", "chair", "table", "high_chair", "crib",
        "houseplant", "stove", "washing_machine", "coffee_table", "nightstand", "blanket", "swivel_chair", "blinds", "closet", "mirror"
    ]
    static let against: Set<String> = [
        "outdoor", "sky", "blue_sky", "cloudy", "land", "grass", "street", "road", "water", "ocean", "mountain", "beach", "people_crowd", "crowd",
        "stage", "concert", "restaurant", "interior_shop", "museum", "bar"
    ]

    /// How much a photo looks like taken in a room, by the labels the analysis kept.
    static func room(_ labels: [LabelScore]) -> Double {
        func top(_ words: Set<String>) -> Double { labels.lazy.filter { words.contains($0.identifier) }.map(\.confidence).max() ?? 0 }
        return top(inside) - top(against)
    }
    static let leastRoom = 0.2

    /// A place this far from home, with so many visits, is one he comes back to.
    static let away = 30_000.0, leastVisits = 10

    /// The place far from home he comes back to most often, found without a question: a visit begins with the first photo there after one from
    /// elsewhere or after a pause of `apart` days.
    static func regular(_ facts: [AssetFacts], home: GeoCoordinate?) -> GeoCoordinate? {
        guard let home else { return nil }
        let placed = facts.compactMap { fact in
            fact.asset.creationDate.flatMap { time in fact.asset.location.map { (time: time, at: $0) } }
        }.sorted { $0.time < $1.time }
        var cells: [GeoCoordinate: Set<Int>] = [:]   // days by cells of about five kilometres
        for photo in placed where GeoMath.distance(home, photo.at) >= away {
            let cell = GeoCoordinate(latitude: (photo.at.latitude * 20).rounded() / 20, longitude: (photo.at.longitude * 12).rounded() / 12)
            cells[cell, default: []].insert(Int((photo.time.timeIntervalSince1970 / 86_400).rounded(.down)))
        }
        func visits(_ place: GeoCoordinate) -> Int {
            var count = 0, last: Date?
            for photo in placed {
                guard GeoMath.distance(place, photo.at) <= near else { last = nil; continue }
                if last.map({ photo.time.timeIntervalSince($0) >= Double(apart) * 86_400 }) ?? true { count += 1 }
                last = photo.time
            }
            return count
        }
        let busiest = cells.filter { $0.value.count >= leastVisits }
            .sorted { ($1.value.count, $0.key.latitude, $0.key.longitude) < ($0.value.count, $1.key.latitude, $1.key.longitude) }
        let found = busiest.prefix(12).map { (at: $0.key, visits: visits($0.key)) }.filter { $0.visits >= leastVisits }
        return found.max { $0.visits < $1.visits }?.at
    }

    /// `rooms`: `room(_:)` of each photo. `often`: the places he is often at. The visits take turns, the best photo of each first.
    static func chosen(_ facts: [AssetFacts], rooms: [AssetID: Double], trips: [Trip], home: GeoCoordinate?, often: [GeoCoordinate]) -> [Shot] {
        let trip = Dictionary(trips.enumerated().flatMap { index, trip in trip.allAssetIDs.map { ($0, index) } }, uniquingKeysWith: { first, _ in first })
        var shots: [Shot] = []
        for fact in facts where (rooms[fact.id] ?? 0) >= leastRoom && fact.asset.kind == .image && !fact.asset.isScreenshotLike && !fact.isForwarded {
            guard let time = fact.asset.creationDate, let location = fact.asset.location else { continue }
            let day = Int((time.timeIntervalSince1970 / 86_400).rounded(.down))
            if let home, GeoMath.distance(home, location) <= near {
                shots.append(.init(photo: fact.id, kind: .home, place: 0, day: day, visit: day / 7))
            } else if let place = often.firstIndex(where: { GeoMath.distance($0, location) <= near }) {
                shots.append(.init(photo: fact.id, kind: .often, place: place, day: day, visit: 0))
            } else if let index = trip[fact.id] {
                shots.append(.init(photo: fact.id, kind: .trip, place: index, day: day, visit: index))
            }
        }
        // A visit ends where no photo of the place comes for `apart` days.
        shots.sort { ($0.kind.rawValue, $0.place, $0.day, $0.photo) < ($1.kind.rawValue, $1.place, $1.day, $1.photo) }
        for index in shots.indices.dropFirst() where shots[index].kind == .often {
            let before = shots[index - 1]
            let goesOn = before.kind == .often && before.place == shots[index].place && shots[index].day - before.day < apart
            shots[index].visit = before.kind == .often ? before.visit + (goesOn ? 0 : 1) : 0
        }
        return Kind.allCases.flatMap { kind in turns(shots.filter { $0.kind == kind }, rooms: rooms, each: kind == .trip ? perTrip : most) }
    }

    private static func turns(_ shots: [Shot], rooms: [AssetID: Double], each: Int) -> [Shot] {
        let visits = Dictionary(grouping: shots) { $0.visit }.mapValues { $0.sorted { (rooms[$0.photo] ?? 0, $1.photo) > (rooms[$1.photo] ?? 0, $0.photo) } }
        var taken: [Shot] = []
        // Evenly over the years where there are more visits than photos to take.
        let order = visits.keys.sorted(), stride = max(1, Double(order.count) / Double(most))
        let chosen = (0..<min(order.count, most)).map { order[Int(Double($0) * stride)] }
        for round in 0..<each {
            for visit in chosen {
                guard taken.count < most else { return taken }
                if let shot = visits[visit]?.dropFirst(round).first { taken.append(shot) }
            }
        }
        return taken
    }

    // MARK: Comparing

    /// How far apart the photos of one sort of pairs are: the whole pictures, and the two parts most alike.
    struct Tally: Equatable, Sendable {
        var whole = [Int](repeating: 0, count: OwnerRooms.steps)
        var parts = [Int](repeating: 0, count: OwnerRooms.steps)

        mutating func add(_ whole: Double, _ parts: Double) {
            self.whole[min(Int(whole / OwnerRooms.step), OwnerRooms.steps - 1)] += 1
            self.parts[min(Int(parts / OwnerRooms.step), OwnerRooms.steps - 1)] += 1
        }
    }

    enum Pair: String, CaseIterable, Sendable {
        case home = "home again", often = "often again", trip = "one trip, another day", between = "home and often", other = "different places"
    }

    private(set) var shots: [Shot]
    private(set) var tallies: [Pair: Tally] = [:]
    /// For each kind and limit: how many visits hang together at most by photos nearer than it; whole pictures, then parts.
    private(set) var joined: [Kind: [(whole: Int, parts: Int)]] = [:]
    /// Photos at a place often been to whose nearest one is of the same place at another time, and of those that have one.
    private(set) var nearest = (whole: 0, parts: 0, of: 0)

    /// Two visits, or two trips, and how near two photos of them are.
    private struct Edge {
        var a: Int, b: Int, whole: Double, parts: Double
    }

    /// The nearest photo of a kind of pair.
    private struct Nearest {
        var whole = 9.0, parts = 9.0
        mutating func take(_ whole: Double, _ parts: Double) {
            self.whole = min(self.whole, whole)
            self.parts = min(self.parts, parts)
        }
    }

    /// `prints`: of each photo the whole picture's first, then those of its parts; one without is left out.
    init(_ shots: [Shot], prints: [AssetID: [PhotoPrint]], stoppingWhen stop: () -> Bool = { false }) {
        self.shots = shots.filter { prints[$0.photo]?.isEmpty == false }
        let shots = self.shots, made = shots.map { prints[$0.photo] ?? [] }
        var edges: [Kind: [Edge]] = [:], same = shots.map { _ in Nearest() }, other = same
        for a in shots.indices where !stop() {
            for b in shots.indices.dropFirst(a + 1) {
                guard let pair = Self.pair(shots[a], shots[b]) else { continue }
                let whole = made[a][0].distance(to: made[b][0])
                let parts = made[a].reduce(whole) { least, one in made[b].reduce(least) { min($0, one.distance(to: $1)) } }
                tallies[pair, default: .init()].add(whole, parts)
                let isSame = pair == .home || pair == .often
                for index in [a, b] where pair != .trip {
                    if isSame { same[index].take(whole, parts) } else { other[index].take(whole, parts) }
                }
                // Visits of one place, or two trips: those that hang together by mistake.
                if isSame || (pair == .other && shots[a].kind == .trip && shots[b].kind == .trip) {
                    edges[shots[a].kind, default: []].append(Edge(a: shots[a].visit, b: shots[b].visit, whole: whole, parts: parts))
                }
            }
        }
        for index in shots.indices where shots[index].kind == .often && same[index].whole < 9 && other[index].whole < 9 {
            nearest.of += 1
            nearest.whole += same[index].whole < other[index].whole ? 1 : 0
            nearest.parts += same[index].parts < other[index].parts ? 1 : 0
        }
        joined = edges.mapValues { edges in
            Self.limits.map { limit in
                (Self.largest(edges.filter { $0.whole <= limit }.map { ($0.a, $0.b) }), Self.largest(edges.filter { $0.parts <= limit }.map { ($0.a, $0.b) }))
            }
        }
    }

    /// nil: neither one place at another time nor two places: says nothing.
    private static func pair(_ a: Shot, _ b: Shot) -> Pair? {
        guard a.kind == b.kind, a.place == b.place else {
            return a.kind != .trip && b.kind != .trip && a.kind != b.kind ? .between : .other
        }
        if a.kind == .trip { return a.day == b.day ? nil : .trip }
        return abs(a.day - b.day) >= apart && a.visit != b.visit ? (a.kind == .home ? .home : .often) : nil
    }

    /// The most visits that hang together by these links.
    static func largest(_ links: [(Int, Int)]) -> Int {
        var above: [Int: Int] = [:]
        func top(_ one: Int) -> Int {
            var one = one
            while let next = above[one], next != one { one = next }
            return one
        }
        for (a, b) in links {
            above[a] = above[a] ?? a
            above[b] = above[b] ?? b
            let (first, second) = (top(a), top(b))
            if first != second { above[first] = second }
        }
        return Dictionary(above.keys.map { (top($0), 1) }, uniquingKeysWith: +).values.max() ?? 0
    }

    // MARK: The lines

    func lines(asked: Int, seconds: Double) -> [String] {
        func row(_ counts: [Int]) -> String { counts.map(String.init).joined(separator: " ") }
        let taken = Kind.allCases.map { kind in
            let mine = shots.filter { $0.kind == kind }
            return "\(kind.rawValue) \(mine.count) in \(Set(mine.map(\.visit)).count)"
        }.joined(separator: ", ")
        let places = Set(shots.filter { $0.kind == .often }.map(\.place)).count
        let time = Int((seconds * 1_000).rounded())
        var lines = ["rooms: photos \(taken); without a print \(asked - shots.count); places often been to \(places); in \(time) ms"]
        for pair in Pair.allCases {
            guard let tally = tallies[pair] else { continue }
            lines += ["rooms \(pair.rawValue), whole by tenths: \(row(tally.whole))", "rooms \(pair.rawValue), parts by tenths: \(row(tally.parts))"]
        }
        for kind in Kind.allCases {
            guard let joined = joined[kind] else { continue }
            let counts = zip(Self.limits, joined).map { "\($0): \($1.whole)/\($1.parts)" }.joined(separator: ", ")
            lines.append("rooms \(kind.rawValue), visits joined within " + counts)
        }
        if nearest.of > 0 { lines.append("rooms often, nearest is the same place: whole \(nearest.whole), parts \(nearest.parts) of \(nearest.of)") }
        return lines
    }
}
#endif
