import Foundation

/// The night's part of the self-check (A157, N1 and N2): the trip detection on copies of the library changed in ways that
/// must not matter gives the same trips. The rules F2 and F13 of A148, one version for the tests (`LibraryRuleTests`) and
/// the iPhone. Everything happens in memory; nothing is stored and no photo is touched.
///
/// Trips are compared by their photos with a place away from home; names, ids, kinds and the photos at the airport near
/// home (airports do not turn with the world) do not count.
public struct SelfCheckDetection: Sendable {
    public typealias Trips = Set<Set<AssetID>>

    public var assets: [AssetSnapshot]
    public var configuration: TripDetector.Configuration
    /// The clock the trips are detected on, that of the home.
    public var calendar: Calendar
    public var corrections: TripCorrections
    public var answers: RecurringPlaceAnswers
    public var home: HomeSettings

    public init(assets: [AssetSnapshot], configuration: TripDetector.Configuration = .init(), calendar: Calendar,
                corrections: TripCorrections = .init(), answers: RecurringPlaceAnswers = .init(), home: HomeSettings = .init()) {
        self.assets = assets
        self.configuration = configuration
        self.calendar = calendar
        self.corrections = corrections
        self.answers = answers
        self.home = home
    }

    /// The trips as they are, and the home the detection finds: what the changed copies are compared with.
    public struct Baseline: Sendable {
        public var trips: Trips
        public var detectedHome: DetectedHome?
        /// The photos at home (`TripAnalysis.atHome`).
        public var atHome: Set<AssetID> = []
    }

    public func baseline(stoppingWhen stop: () -> Bool = { false }) throws -> Baseline {
        let analysis = try analysis(stoppingWhen: stop)
        return Baseline(trips: Self.trips(analysis), detectedHome: analysis.detectedHome, atHome: analysis.atHome)
    }

    private func analysis(stoppingWhen stop: () -> Bool) throws -> TripAnalysis {
        try TripDetector(configuration: configuration, calendar: calendar)
            .analyse(in: assets, corrections: corrections, places: answers, home: home, stoppingWhen: stop)
    }

    private static func trips(_ analysis: TripAnalysis) -> Trips { Set(analysis.trips.map { Set($0.geotaggedAssetIDs) }) }

    // MARK: The changes

    /// A change that must not matter.
    public enum Change: Hashable, Sendable {
        /// Every photo taken this many hours later (F2): where midnight falls must not decide whether there is a trip.
        case hoursLater(Int)
        case world(World)
        /// The photos in another order (F13 c), shuffled by `seed`.
        case order(seed: UInt64)
        /// Every photo there twice (F13 b), the copy with an id of its own.
        case everyPhotoTwice

        public var kind: SelfCheckKind {
            switch self {
            case .hoursLater: .tripsChangeWithMidnight
            case .world: .tripsChangeInAnotherWorld
            case .order: .tripsChangeWithTheOrder
            case .everyPhotoTwice: .tripsChangeWithEveryPhotoTwice
            }
        }
    }

    /// The world mirrored or turned with every distance the same (F13 a): home south of the equator, in America, across the
    /// date line.
    public enum World: String, Hashable, Sendable, CaseIterable {
        case mirroredAtTheEquator = "mirrored at the equator"
        case mirroredAtTheZeroMeridian = "mirrored at the zero meridian"
        case turnedEast = "turned 170° east"
        case turnedWest = "turned 95° west"

        public func moving(_ place: GeoCoordinate) -> GeoCoordinate {
            switch self {
            case .mirroredAtTheEquator: GeoCoordinate(latitude: -place.latitude, longitude: place.longitude)
            case .mirroredAtTheZeroMeridian: GeoCoordinate(latitude: place.latitude, longitude: -place.longitude)
            case .turnedEast: GeoCoordinate(latitude: place.latitude, longitude: Self.wrapped(place.longitude + 170))
            case .turnedWest: GeoCoordinate(latitude: place.latitude, longitude: Self.wrapped(place.longitude - 95))
            }
        }

        /// A longitude back into -180…180.
        static func wrapped(_ longitude: Double) -> Double {
            longitude > 180 ? longitude - 360 : (longitude < -180 ? longitude + 360 : longitude)
        }
    }

    /// The hours of F2 besides one hour (Central Europe against UTC), one of them each time.
    public static let hours = [2, 5, 7, 11, 17, 23]

    /// The changes of one night, `number` being any number that is another one each night: one hour always, and by turns
    /// each of the other hours and worlds.
    public static func changes(ofNight number: Int) -> [Change] {
        let night = abs(number % 1_000_000)
        return [.hoursLater(1), .hoursLater(hours[night % hours.count]), .world(World.allCases[night % World.allCases.count]),
                .order(seed: UInt64(night)), .everyPhotoTwice]
    }

    private static func copy(_ id: AssetID) -> AssetID { AssetID(id.rawValue + "-copy") }

    /// This library after `change`, with what the user said moved along.
    public func changed(by change: Change) -> SelfCheckDetection {
        var other = self
        switch change {
        case .hoursLater(let hours): other.move(by: TimeInterval(hours) * 3_600)
        case .world(let world): other.move(to: world)
        case .order(let seed):
            var random = SelfCheckRandom(state: seed)
            other.assets.shuffle(using: &random)
        case .everyPhotoTwice:
            other.assets += assets.map { asset in
                var asset = asset
                asset.id = Self.copy(asset.id)
                return asset
            }
            other.corrections.excludedAssets.formUnion(corrections.excludedAssets.map(Self.copy))
        }
        return other
    }

    private mutating func move(by shift: TimeInterval) {
        for i in assets.indices { assets[i].creationDate? += shift }
        corrections.forcedBreaks = corrections.forcedBreaks.map { $0 + shift }
        corrections.forcedJoins = corrections.forcedJoins.map { DateInterval(start: $0.start + shift, end: $0.end + shift) }
        home.confirmedFrom? += shift
        for i in home.former.indices {
            home.former[i].from? += shift
            home.former[i].until += shift
        }
    }

    private mutating func move(to world: World) {
        for i in assets.indices { assets[i].location = assets[i].location.map(world.moving) }
        home.confirmed = home.confirmed.map { Self.moved($0, to: world) }
        for i in home.former.indices { home.former[i].place = Self.moved(home.former[i].place, to: world) }
        for i in answers.places.indices { answers.places[i].center = world.moving(answers.places[i].center) }
    }

    private static func moved(_ place: HomePlace, to world: World) -> HomePlace {
        var place = place
        place.center = world.moving(place.center)
        return place
    }

    // MARK: What differs

    /// What `change` does to the trips.
    public struct Difference: Hashable, Sendable {
        /// Trips there are only without the change, and only with it; trips at the limit of the day count left out.
        public var gone: Trips
        public var new: Trips
        /// How many trips there are before and after.
        public var before: Int
        public var after: Int
        /// Changed trips left out because another place is home after the change (`homeMayChange`).
        public var byHome = 0

        public var isEmpty: Bool { gone.isEmpty && new.isEmpty }
        /// A trip cut in two or two joined count once, by the side that has more of them.
        public var count: Int { max(gone.count, new.count) }

        /// Counts the trips apart that changed because `homes` are at home on one side only: those with such a photo, and
        /// those their photos are in on the other side. Two days in a second home are a trip or none, and what is left of
        /// them on a day of its own may be too few photos for one; a photo there between two holidays parts them or not.
        /// `others`: trips that are no difference themselves and may hold both a photo of `homes` and one of a changed trip.
        mutating func leaveOut(movedBy homes: Set<AssetID>, beside others: Trips = []) {
            var photos = homes, others = others
            let all = (gone.count, new.count)
            while true {
                let moved = gone.union(new).union(others).filter { !$0.isDisjoint(with: photos) }
                if moved.isEmpty { break }
                gone.subtract(moved)
                new.subtract(moved)
                others.subtract(moved)
                for trip in moved { photos.formUnion(trip) }
            }
            byHome = max(all.0 - gone.count, all.1 - new.count)
        }
    }

    /// There is no telling whether the change moved a trip (`difference`).
    public struct NothingToCompare: Error {}

    /// The trips that `change` moves although it must not. `ignoring`: photos of which nobody can say whether they are on a
    /// trip (the tests' second home); a trip of only such photos may come and go. `onTrips`: the photos known to be on trips,
    /// where someone knows (the tests); only they may be at the limit of the day count (`dayLimit`), else every photo of the
    /// trips that change.
    ///
    /// `homeMayChange`: the trips that change because photos are at home on one side only are counted apart
    /// (`Difference.leaveOut`). Two days every other weekend in a second home are two days or one of it, as midnight falls,
    /// and enough of them make it the place the user lives (`HabitualArea`); so may more photos there. The tests know the
    /// home; on the iPhone nobody but the user does (measured on the kinds of E30-101: every trip that moved with midnight
    /// or with every photo twice in a library without a fault moved by this, always with a second home). With it, trips
    /// that moved with a turned world are `NothingToCompare` where the home is at an airport: without the photos there the user
    /// lives nowhere, or where a holiday was (home in the middle of Salzburg, 3 km from its airport: Singapore), and what
    /// excuses a trip far from home no longer does.
    public func difference(after change: Change, from baseline: Baseline, ignoring: Set<AssetID> = [], onTrips: Set<AssetID>? = nil,
                           homeMayChange: Bool = false, stoppingWhen stop: () -> Bool = { false }) throws -> Difference {
        var side = self, before = baseline, homeIsLost = false
        if case .world(let world) = change {
            // The airports do not turn with the world, and a photo at one is judged otherwise (E30-91 R4): without those there
            // are here and there.
            side.assets.removeAll { asset in
                asset.location.map { Airports.airport(at: $0) != nil || Airports.airport(at: world.moving($0)) != nil } ?? false
            }
            if side.assets.count != assets.count {
                before = try side.baseline(stoppingWhen: stop)
                homeIsLost = homeMayChange && before.atHome != baseline.atHome.intersection(side.assets.map(\.id))
            }
        }
        let analysis = try side.changed(by: change).analysis(stoppingWhen: stop)
        let after = Self.trips(analysis)
        var found = side.compared(after, after: change, from: before, ignoring: ignoring, onTrips: onTrips)
        if homeMayChange {
            let twice = change == .everyPhotoTwice, home = twice ? Self.withCopies(before.atHome) : before.atHome
            // With every photo twice only the trips that are gone count (`compared`), and the ones there now connect them.
            found.leaveOut(movedBy: home.symmetricDifference(analysis.atHome), beside: twice ? after : [])
        }
        if homeIsLost && !found.isEmpty { throw NothingToCompare() }
        return found
    }

    private static func withCopies(_ photos: Set<AssetID>) -> Set<AssetID> { photos.union(photos.map(copy)) }

    private func compared(_ after: Trips, after change: Change, from baseline: Baseline, ignoring: Set<AssetID>, onTrips: Set<AssetID>?) -> Difference {
        if case .everyPhotoTwice = change {
            // Every trip holds both copies of its photos.
            let wanted = Set(baseline.trips.filter { !$0.isSubset(of: ignoring) }.map(Self.withCopies))
            return Difference(gone: wanted.subtracting(after), new: [], before: baseline.trips.count, after: after.count)
        }
        let settled = { (trips: Trips) in Set(trips.map { $0.subtracting(ignoring) }.filter { !$0.isEmpty }) }
        let old = settled(baseline.trips), new = settled(after)
        var gone = old.subtracting(new), added = new.subtracting(old)
        if !gone.isEmpty || !added.isEmpty {
            let limit = dayLimit(movedBy: change, detectedHome: baseline.detectedHome, onTrips: onTrips.map { [$0] } ?? gone.union(added))
            gone = gone.filter { $0.isDisjoint(with: limit) }
            added = added.filter { $0.isDisjoint(with: limit) }
        }
        return Difference(gone: gone, new: added, before: old.count, after: new.count)
    }

    /// The photos of the pairs that Fuchs' day count splits on one clock and keeps together on the other: two photos one
    /// after the other, both more than `farAwayMeters` from home and at least `farApartMeters` apart, with three whole days
    /// without a photo between them before the change and four after it, or the other way round
    /// (`TripDetector.photoFreeDays`): two places far away and far apart stay one trip „solange höchstens drei Tage ohne
    /// Foto dazwischen liegen“ (E30-69 (2), Z290). The rule counts days, by the sun over the photo, so moving midnight or
    /// the world may move such a pair across its limit; a changed trip without one is a finding. Without a home every place
    /// is far away, as for the detection.
    func dayLimit(movedBy change: Change, detectedHome: DetectedHome?, onTrips trips: Trips) -> Set<AssetID> {
        let shift: TimeInterval, move: (GeoCoordinate) -> GeoCoordinate
        switch change {
        case .hoursLater(let hours): (shift, move) = (TimeInterval(hours) * 3_600, { $0 })
        case .world(let world): (shift, move) = (0, world.moving)
        case .order, .everyPhotoTwice: return []
        }
        let onTrips = trips.reduce(into: Set<AssetID>()) { $0.formUnion($1) }
        func isFar(_ place: GeoCoordinate, at date: Date) -> Bool {
            let center: GeoCoordinate? = switch home.home(at: date) {
            case .chosen(let home): home.center
            case .none: nil
            case .detected: detectedHome?.center
            }
            return center.map { GeoMath.distance(place, $0) > configuration.farAwayMeters } ?? true
        }
        let located = assets.filter { $0.creationDate != nil && $0.location != nil }
            .sorted { ($0.creationDate ?? .distantPast, $0.id) < ($1.creationDate ?? .distantPast, $1.id) }
        var limit = Set<AssetID>()
        for (a, b) in zip(located, located.dropFirst()) {
            guard onTrips.contains(a.id), onTrips.contains(b.id), let aDate = a.creationDate, let bDate = b.creationDate,
                  let aPlace = a.location, let bPlace = b.location, isFar(aPlace, at: aDate), isFar(bPlace, at: bDate),
                  GeoMath.distance(aPlace, bPlace) >= configuration.farApartMeters else { continue }
            let days = TripDetector.photoFreeDays(from: aDate, at: aPlace, to: bDate, at: bPlace)
            let moved = TripDetector.photoFreeDays(from: aDate + shift, at: move(aPlace), to: bDate + shift, at: move(bPlace))
            if (days <= configuration.maxPhotoFreeDays) != (moved <= configuration.maxPhotoFreeDays) { limit.formUnion([a.id, b.id]) }
        }
        return limit
    }
}

/// A small random generator with a seed (SplitMix64), so a night's order can be made again.
struct SelfCheckRandom: RandomNumberGenerator, Sendable {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
