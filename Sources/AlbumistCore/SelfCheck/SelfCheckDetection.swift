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

    /// The trips as they are: what the changed copies are compared with.
    public struct Baseline: Sendable {
        public var trips: Trips
        /// The photos at home (`TripAnalysis.atHome`).
        public var atHome: Set<AssetID> = []
    }

    public func baseline(stoppingWhen stop: () -> Bool = { false }) throws -> Baseline {
        let analysis = try analysis(stoppingWhen: stop)
        return Baseline(trips: Self.trips(analysis), atHome: analysis.atHome)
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
        func moved(_ time: DateInterval) -> DateInterval {
            DateInterval(start: time.start + shift, end: time.end == .distantFuture ? time.end : time.end + shift)
        }
        for i in answers.regular.indices {
            (answers.regular[i].times, answers.regular[i].trips) = (answers.regular[i].times.map(moved), answers.regular[i].trips.map(moved))
        }
    }

    private mutating func move(to world: World) {
        for i in assets.indices { assets[i].location = assets[i].location.map(world.moving) }
        home.confirmed = home.confirmed.map { Self.moved($0, to: world) }
        for i in home.former.indices { home.former[i].place = Self.moved(home.former[i].place, to: world) }
        for i in answers.places.indices { answers.places[i].center = world.moving(answers.places[i].center) }
        for i in answers.regular.indices { answers.regular[i].center = world.moving(answers.regular[i].center) }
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
        /// The trips at the limit of the day count, left out of `gone` and `new`.
        var atTheDayLimit: Trips = []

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
    /// and more of them than at home make it the place the user lives (`HabitualArea`); so may more photos there. The tests know the
    /// home; on the iPhone nobody but the user does (measured on the kinds of E30-101: every trip that moved with midnight
    /// or with every photo twice in a library without a fault moved by this, always with a second home). With it, trips
    /// that moved with a turned world are `NothingToCompare` where the home is at an airport: without the photos there the user
    /// lives nowhere, or where a holiday was (home in the middle of Salzburg, 3 km from its airport: Singapore), and what
    /// excuses a trip far from home no longer does. So are those of someone who said „Kein Zuhause“: a place they lived at for
    /// months counts as home all the same (`HabitualArea.lived`), and no photo is told to be there.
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
            var moved = home.symmetricDifference(analysis.atHome)
            // No photo keeps another day in a turned world, so there a photo at home on both sides says enough.
            if !found.isEmpty, change.kind != .tripsChangeInAnotherWorld {
                let others = side.photosWithAnotherHome(after: change)
                moved.formUnion(twice ? Self.withCopies(others) : others)
            }
            // With every photo twice only the trips that are gone count (`compared`), and the ones there now connect them.
            found.leaveOut(movedBy: moved, beside: found.atTheDayLimit.union(twice ? after : []))
        }
        // No photo is at home then, so nothing shows whether the photos at the airports held the place lived at.
        let livesNowhere = homeMayChange && home.currentMode == .none && change.kind == .tripsChangeInAnotherWorld
        if (homeIsLost || livesNowhere) && !found.isEmpty { throw NothingToCompare() }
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
        let changed = gone.union(added)
        if !gone.isEmpty || !added.isEmpty {
            let limit = dayLimit(movedBy: change, onTrips: onTrips.map { [$0] } ?? changed)
            gone = gone.filter { $0.isDisjoint(with: limit) }
            added = added.filter { $0.isDisjoint(with: limit) }
        }
        return Difference(gone: gone, new: added, before: old.count, after: new.count, atTheDayLimit: changed.subtracting(gone).subtracting(added))
    }

    /// The photos of the pairs that Fuchs' day count splits on one clock and keeps together on the other: two photos one
    /// after the other, both more than `farAwayMeters` from home and at least `farApartMeters` apart, with three whole days
    /// without a photo between them before the change and four after it, or the other way round
    /// (`TripDetector.photoFreeDays`): two places far away and far apart stay one trip „solange höchstens drei Tage ohne
    /// Foto dazwischen liegen“ (E30-69 (2), Z290). The rule counts days, by the sun over the photo, so moving midnight or
    /// the world may move such a pair across its limit; a changed trip without one is a finding. Without a home every place
    /// is far away, as for the detection.
    ///
    /// „Home“ is the one of the photo's date, as for the detection: someone who moved from Hamburg to Munich was far from home
    /// in Munich before (sparse random timelines, 23.12.2026: 480 km from the old home, 6 km from the new one).
    func dayLimit(movedBy change: Change, onTrips trips: Trips) -> Set<AssetID> {
        let shift: TimeInterval, move: (GeoCoordinate) -> GeoCoordinate
        switch change {
        case .hoursLater(let hours): (shift, move) = (TimeInterval(hours) * 3_600, { $0 })
        case .world(let world): (shift, move) = (0, world.moving)
        case .order, .everyPhotoTwice: return []
        }
        let onTrips = trips.reduce(into: Set<AssetID>()) { $0.formUnion($1) }
        let photos = located, homes = homes(photos)
        func isFar(_ place: GeoCoordinate, at date: Date) -> Bool { homes.distanceToHome(place, at: date) > configuration.farAwayMeters }
        let located = photos.map { (id: $0.id, date: $0.creationDate!, place: $0.usableLocation!) }
        let detector = TripDetector(configuration: configuration, calendar: calendar)
        var limit = Set<AssetID>(), last: Int?
        for (index, b) in located.enumerated() where onTrips.contains(b.id) {
            // One at the airport of home may be of a trip too (E30-91 R4), but is no end of the pair; it counts as `between`.
            if homes.distanceToHome(b.place, at: b.date) <= configuration.homeRadiusMeters, Airports.airport(at: b.place) != nil { continue }
            defer { last = index }
            guard let last, case let a = located[last], isFar(a.place, at: a.date), isFar(b.place, at: b.date),
                  GeoMath.distance(a.place, b.place) >= configuration.farApartMeters else { continue }
            let days = TripDetector.photoFreeDays(from: a.date, at: a.place, to: b.date, at: b.place)
            let moved = TripDetector.photoFreeDays(from: a.date + shift, at: move(a.place), to: b.date + shift, at: move(b.place))
            guard (days <= configuration.maxPhotoFreeDays) != (moved <= configuration.maxPhotoFreeDays) else { continue }
            // Photos at the airport of home between two flights end no trip, so the days still count across them; any other
            // photo there ends it whatever the day, and excuses nothing.
            let between = located[(last + 1)..<index].map { (date: $0.date, coordinate: $0.place) }
            if detector.cameHome(after: a.date, from: a.place, photos: between, before: b.date, at: b.place, resuming: false, anyPhotoEndsIt: true) { continue }
            limit.formUnion([a.id, b.id])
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
