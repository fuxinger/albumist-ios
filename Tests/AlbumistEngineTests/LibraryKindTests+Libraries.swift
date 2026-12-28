import Foundation
import Testing
import AlbumistCore
import AlbumistTestSupport

/// How the libraries of `LibraryKindTests` are made. Every photo is taken at a time of day on the clock of its place, a
/// trip's photos spread over the town and the places next to it, and nobody is at home and away at once: photos from home
/// keep the time the journey takes (`LibraryRuleTests.travelTime`) and two hours from every trip.
extension LibraryKindTests {
    /// What `RandomLibraryTests` never builds: there every trip of 2024 and 2025 stays at one point and everyday photos
    /// are taken at six in the evening (test review of 21.12.2026, `sortly-review/testplan-2026-12-21/BERICHT.md`).
    enum Kind: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// Trips of 3 to 11 days to one town, homes all over the world.
        case clock
        /// Round trips through 2 to 5 towns.
        case route
        /// Weeks away, with up to two days in a row without a photo.
        case long
        /// Photos at home only every 3 to 9 weeks.
        case sparse
        /// Eight years, every summer in the same town.
        case years
        /// A new home in the middle.
        case move
        /// A new home for two to four months: too short for a quarter of all everyday photos (BEFUNDE Z731).
        case justMoved
        /// Two trips with one to three days between them.
        case backToBack
        /// Many weekends in a few towns.
        case weekends
        /// Photos of somebody far away while the user takes photos at home (E30-76).
        case foreign
        /// A second camera with a wrong clock.
        case wrongClock
        /// Bursts, and trips of a few shots (E30-58, R2).
        case bursts
        /// Two homes at the same time, every weekend or every other one at the second.
        case twoHomes

        var testDescription: String { rawValue }
    }

    /// A library with what is true about it.
    struct Scene {
        var library: LibraryRuleTests.Library
        let kind: Kind
        let seed: Int
        let home: Town
        /// The new home and its first day (`move`, `justMoved`).
        var moved: (home: Town, day: Date)?
        /// The second home (`twoHomes`).
        var second: Town?
        /// Photos nobody can say of whether they are the user's trips: sent ones, a second home, a camera a year off.
        var unsettled = Set<AssetID>()
        /// Photos of somebody far away, visit by visit: they stay suggested as trips (E30-76).
        var foreign: [Set<AssetID>] = []
        /// Photos at the airport near home before and after the trips (`airportPhotos`).
        var atTheAirport: [AirportPhoto] = []
        /// Days with a flight there and back (`airportDays`).
        var airportDays: [AirportDay] = []
        /// When and where the user was away, and the days the library covers.
        var away: [Away] = []
        var days: ClosedRange<Date> = .distantPast ... .distantPast

        /// Where the user could take a photo at home then, nil while away or on the way.
        func homePlace(at date: Date) -> GeoCoordinate? {
            let place = moved.map { date >= $0.day ? $0.home.place : home.place } ?? home.place
            return days.contains(date) && LibraryKindTests.isPossible(at: place, date, away: away) ? place : nil
        }
    }

    /// Whether the user can have been at a place then: on no trip, with the time for the journey and two hours more.
    static func isPossible(at place: GeoCoordinate, _ date: Date, away: [Away]) -> Bool {
        away.allSatisfy { stay in
            let journey = LibraryRuleTests.travelTime(place, stay.place) + 2 * 3_600
            return date.addingTimeInterval(journey) < stay.first || date > stay.last.addingTimeInterval(journey)
        }
    }

    /// When and where the user was away: the first and the last photo there.
    struct Away {
        var first: Date
        var last: Date
        var place: GeoCoordinate
    }

    /// One planned trip: its first day and the destination of each day, nil for a day without a photo.
    struct Plan {
        var start: Int
        var days: [Destination?]
        /// How many shots it has in all; nil: 3 to 14 every day.
        var shots: Int?

        var end: Int { start + days.count }
        var first: Destination? { days.compactMap { $0 }.first }
    }

    static func scene(_ kind: Kind, seed: Int) -> Scene {
        var maker = Maker(kind: kind, seed: seed)
        return maker.scene(seed: seed)
    }

    /// Makes one library.
    struct Maker {
        let kind: Kind
        var random: RandomLibraryTests.Seeded
        var photos = LibraryBuilder()
        var bursts: [AssetID: String] = [:]
        let home: Town
        /// The new home (`move`, `justMoved`) or the second one (`twoHomes`).
        let other: Town
        let totalDays: Int
        /// The first day of the library; the last one is always the same.
        let firstDay: Date
        var moveDay = Int.max
        /// When and where the user was away, for the photos from home.
        var away: [Away] = []
        /// Photos left out again: at home on a day the user was away after all (`airportDays`).
        var left = Set<AssetID>()

        init(kind: Kind, seed: Int) {
            self.kind = kind
            let salt = kind.rawValue.utf8.reduce(UInt64(7)) { $0 &* 31 &+ UInt64($1) }
            random = RandomLibraryTests.Seeded(state: UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 ^ salt)
            let homes = LibraryKindTests.hometowns + LibraryKindTests.destinations.map(\.city)
            let home = homes.randomElement(using: &random) ?? LibraryKindTests.hometowns[0]
            self.home = home
            // A second home within reach of a weekend where there is one; a new home far enough to be another town.
            let near = homes.filter { (100_000...1_500_000).contains($0.distance(to: home)) }
            other = near.randomElement(using: &random) ?? homes.first { $0.distance(to: home) > 100_000 } ?? home
            totalDays = kind == .years ? 8 * 365 : 2 * 365
            firstDay = Fixture.date("2026-06-01").addingTimeInterval(-Double(totalDays) * 86_400)
            if kind == .move { moveDay = totalDays / 2 + Int.random(in: -60...60, using: &random) }
            if kind == .justMoved { moveDay = totalDays - Int.random(in: 60...120, using: &random) }
        }

        mutating func number(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &random) }
        mutating func chance(_ share: Double) -> Bool { Double.random(in: 0..<1, using: &random) < share }
        func homeTown(on day: Int) -> Town { day >= moveDay ? other : home }

        /// A time of day in a town, in whole seconds.
        mutating func moment(_ day: Int, _ hours: ClosedRange<Double>, _ town: Town) -> Date {
            let clock = firstDay.addingTimeInterval((Double(day) * 24 + Double.random(in: hours, using: &random)) * 3_600)
            let zone = town.timeZone
            let guess = clock.addingTimeInterval(-Double(zone.secondsFromGMT(for: clock)))
            let instant = clock.addingTimeInterval(-Double(zone.secondsFromGMT(for: guess)))
            return Date(timeIntervalSince1970: instant.timeIntervalSince1970.rounded())
        }

        /// The destinations far from every home the library has.
        func far(from day: Int) -> [Destination] {
            LibraryKindTests.destinations.filter { destination in
                let homes = [.move, .justMoved, .twoHomes].contains(kind) ? [home, other] : [home]
                return homes.allSatisfy { $0.distance(to: destination.city) > 400_000 }
            }
        }

        mutating func scene(seed: Int) -> Scene {
            let plans = plannedTrips()
            var trips = plans.compactMap { taken($0) }
            var scene = Scene(library: .init(assets: [], trips: [], albums: [], description: ""), kind: kind, seed: seed, home: home)
            if kind == .wrongClock { wrongClock(plans, &trips, &scene) }
            if kind == .foreign { foreignVisits(plans, &scene) }
            if kind == .twoHomes { secondHome(plans, &scene) }
            everyday(plans)
            for _ in 0..<number(0...20) {
                _ = photos.photo(at: firstDay.addingTimeInterval(Double(number(0...totalDays)) * 86_400), nil, subtypes: .screenshot)
            }
            if moveDay != .max { scene.moved = (other, firstDay.addingTimeInterval(Double(moveDay) * 86_400)) }
            airportPhotos(trips, &scene)
            airportDays(plans, &scene)
            scene.library.assets = photos.assets.filter { !left.contains($0.id) }.map { asset in
                var asset = asset
                asset.burstIdentifier = bursts[asset.id]
                if asset.burstIdentifier != nil { asset.subtypes.insert(.burst) }
                return asset
            }.sorted { ($0.creationDate ?? .distantPast, $0.id.rawValue) < ($1.creationDate ?? .distantPast, $1.id.rawValue) }
            scene.library.trips = trips
            scene.away = away
            scene.days = firstDay...firstDay.addingTimeInterval(Double(totalDays) * 86_400)
            scene.library.description = "\(kind.rawValue) seed \(seed): \(scene.library.assets.count) photos, \(trips.count) trips, "
                + "home \(home.name)" + (moveDay == .max ? "" : ", from day \(moveDay) \(other.name)")
                + (scene.airportDays.isEmpty ? "" : ", \(scene.airportDays.count) days there and back by plane")
            return scene
        }

        // MARK: Trips

        mutating func plannedTrips() -> [Plan] {
            let places = far(from: 0)
            guard let summer = places.randomElement(using: &random) else { return [] }
            let favourites = Array(places.shuffled(using: &random).prefix(number(3...6)))
            var plans: [Plan] = []
            var day = number(20...60)
            while day < totalDays - 70 {
                let next = plan(summer: summer, favourites: favourites, among: places, after: plans.last, from: day)
                plans.append(next)
                day = next.end + number(pause(after: plans.count))
            }
            return plans
        }

        /// The next trip of this kind of library.
        mutating func plan(summer: Destination, favourites: [Destination], among places: [Destination], after last: Plan?,
                           from day: Int) -> Plan {
            let place = places.randomElement(using: &random) ?? summer
            return switch kind {
            case .clock, .sparse, .move, .justMoved, .foreign, .twoHomes: stay(place, 3...11, from: day)
            case .wrongClock: stay(place, 4...11, from: day)
            case .bursts: chance(0.5) ? stay(place, 1...3, from: day, shots: number(3...7)) : stay(place, 3...8, from: day)
            case .backToBack: stay(far(from: last, among: places) ?? place, 3...11, from: day)
            case .weekends: stay(favourites.randomElement(using: &random) ?? place, 2...3, from: day)
            case .years: stay(day % 365 < 90 ? summer : place, 4...14, from: day)
            case .route: roundTrip(from: place, among: places, start: day)
            case .long: longTrip(from: place, among: places, start: day)
            }
        }

        /// The days at home after this many trips.
        func pause(after trips: Int) -> ClosedRange<Int> {
            switch kind {
            case .weekends: 11...30
            case .backToBack: trips.isMultiple(of: 2) ? 60...150 : 1...3
            case .sparse: 50...140
            case .long: 90...200
            case .years: 60...200
            default: 35...160
            }
        }

        mutating func stay(_ place: Destination, _ days: ClosedRange<Int>, from day: Int, shots: Int? = nil) -> Plan {
            Plan(start: day, days: Array(repeating: place, count: number(days)), shots: shots)
        }

        /// Not the same place twice in a row: two stays there with a short time at home between are one trip until a whole
        /// day at home was possible (E30-91, R17).
        mutating func far(from last: Plan?, among places: [Destination]) -> Destination? {
            guard let last = last?.first else { return nil }
            return places.filter { $0.city.distance(to: last.city) > 400_000 }.randomElement(using: &random)
        }

        /// The next towns, each within 2,500 km of the one before. Home never lies on the way: with a night between them these
        /// are two trips (`TripDetector.wentHomeUnseen`), as most people take no photo on the evening they come back.
        mutating func stops(_ count: Int, from place: Destination, among places: [Destination]) -> [Destination] {
            var stops = [place]
            while stops.count < count, let last = stops.last {
                let next = places.filter { place in
                    let direct = place.city.distance(to: last.city)
                    return !stops.contains(place) && direct < 2_500_000 && last.city.distance(to: home) + home.distance(to: place.city) > direct + 300_000
                }
                guard let stop = next.randomElement(using: &random) else { break }
                stops.append(stop)
            }
            return stops
        }

        mutating func roundTrip(from place: Destination, among places: [Destination], start: Int) -> Plan {
            let stops = stops(number(2...5), from: place, among: places)
            var days: [Destination?] = []
            for stop in stops { days += Array(repeating: stop, count: number(1...4)) }
            if days.count < 2 { days.append(stops[0]) }
            return Plan(start: start, days: days)
        }

        mutating func longTrip(from place: Destination, among places: [Destination], start: Int) -> Plan {
            var days: [Destination?] = []
            for stop in stops(number(1...4), from: place, among: places) { days += Array(repeating: stop, count: number(6...20)) }
            // Up to two days in a row without a photo, never one of the first or last two.
            var index = 2
            while index < days.count - 4 {
                if chance(0.15) {
                    days[index] = nil
                    if chance(0.5) { days[index + 1] = nil }
                    index += 2
                }
                index += 1
            }
            return Plan(start: start, days: days)
        }

        /// The photos of a trip: the first evening, whole days, the last morning. Some have no place. Part of a day is spent
        /// in one of the places next to the town.
        mutating func taken(_ plan: Plan) -> RandomLibraryTests.PlannedTrip? {
            guard let destination = plan.first else { return nil }
            var ids: [AssetID] = [], dates: [Date] = []
            var left = plan.shots
            for (offset, place) in plan.days.enumerated() {
                guard let place else { continue }
                let isLast = offset == plan.days.count - 1
                let hours: ClosedRange<Double> = switch (offset, isLast) {
                case (0, true): 9...21
                case (0, false): 19...22.5
                case (_, true): 6...10
                default: 7...23.5
                }
                let count = left.map { isLast ? $0 : min($0, number(1...3)) } ?? number(3...14)
                left = left.map { $0 - count }
                let excursion = place.neighbors.randomElement(using: &random), share = chance(0.6) ? 0 : Double.random(in: 0.1...0.5, using: &random)
                for _ in 0..<count {
                    let isOut = chance(share)
                    let town = isOut ? excursion ?? place.city : place.city
                    let date = moment(plan.start + offset, hours, town)
                    let isPlaced = plan.shots != nil || !chance(0.08)
                    ids += shot(at: date, isPlaced ? town.place : nil, meters: isOut ? 1_500 : 5_000)
                    dates.append(date)
                }
            }
            guard let first = dates.min(), let last = dates.max() else { return nil }
            away.append(Away(first: first, last: last, place: destination.city.place))
            if let final = plan.days.last??.city.place, final != destination.city.place { away.append(Away(first: first, last: last, place: final)) }
            let start = firstDay.addingTimeInterval(Double(plan.start) * 86_400)
            return .init(start: start, days: plan.days.count, destination: destination.city.place, photos: ids)
        }

        /// One photo, or a burst of one (`bursts`).
        mutating func shot(at date: Date, _ place: GeoCoordinate?, meters: Double) -> [AssetID] {
            let first = photos.photo(at: date, place, jitterMeters: meters)
            guard kind == .bursts, chance(0.3) else { return [first] }
            let position = photos.assets.last?.location
            let more = (0..<number(2...14)).map { photos.photo(at: date.addingTimeInterval(Double($0 / 8)), position, jitterMeters: 0) }
            for id in [first] + more { bursts[id] = "burst-\(first.rawValue)" }
            return [first] + more
        }

        // MARK: Everyday life

        /// Photos at home, within a few steps of it, on most days at any time of day and now and then at night.
        mutating func everyday(_ plans: [Plan]) {
            let share = kind == .sparse ? 1 : (kind == .foreign ? 0.95 : Double.random(in: 0.35...0.9, using: &random))
            var block = 0, wait = number(1...20)
            for day in 0..<totalDays {
                if kind == .sparse {
                    if block == 0 {
                        wait -= 1
                        guard wait <= 0 else { continue }
                        block = number(1...4)
                        wait = number(18...60)
                    }
                    block -= 1
                }
                guard chance(share) else { continue }
                let town = homeTown(on: day)
                for _ in 0..<number(1...4) {
                    let date = moment(day, chance(0.03) ? 0.1...3.9 : 7...21, town)
                    if LibraryKindTests.isPossible(at: town.place, date, away: away) { _ = shot(at: date, town.place, meters: 90) }
                }
            }
        }
    }
}
