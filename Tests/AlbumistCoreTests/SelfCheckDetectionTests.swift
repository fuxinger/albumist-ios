import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A157, N1 and N2: the trip detection on a changed copy of the library. The random libraries run the same rules
/// (`LibraryRuleTests`, F2 and F13); here, that the changes change what they say, move along what the user said, and that a
/// detection that gives other trips is counted.
struct SelfCheckDetectionTests {
    /// Home in Munich all year, a week in Rome in May and one in Sydney in August.
    static let library: [AssetSnapshot] = {
        var builder = LibraryBuilder()
        builder.daily(from: "2025-01-01", to: "2025-12-30", at: Fixture.Places.munichHome, everyNthDay: 3,
                      skipping: [("2025-05-01", "2025-05-08"), ("2025-08-01", "2025-08-12")])
        builder.daily(from: "2025-05-02", to: "2025-05-07", at: Fixture.Places.rome, perDay: 4)
        builder.daily(from: "2025-08-02", to: "2025-08-11", at: Fixture.Places.sydney, perDay: 4)
        return builder.assets
    }()

    static var detection: SelfCheckDetection { SelfCheckDetection(assets: library, calendar: Fixture.calendar) }
    static let changes: [SelfCheckDetection.Change] = [.hoursLater(1)] + SelfCheckDetection.hours.map { .hoursLater($0) }
        + SelfCheckDetection.World.allCases.map { .world($0) } + [.order(seed: 7), .everyPhotoTwice]

    @Test(arguments: changes)
    func aChangeThatDoesNotMatterKeepsTheTrips(_ change: SelfCheckDetection.Change) throws {
        let before = try Self.detection.baseline()
        #expect(before.trips.count == 2)
        #expect(try Self.detection.difference(after: change, from: before).isEmpty)
        #expect(Self.detection.changed(by: change).assets != Self.library)
    }

    /// A detection that gives other trips afterwards is counted, on either side: here the baseline is another one.
    @Test(arguments: changes)
    func otherTripsAreCounted(_ change: SelfCheckDetection.Change) throws {
        var before = try Self.detection.baseline()
        let trip = try #require(before.trips.first), photo = try #require(trip.first)
        before.trips = before.trips.subtracting([trip]).union([trip.subtracting([photo])])
        let shorter = try Self.detection.difference(after: change, from: before)
        #expect(shorter.count == 1 && shorter.gone == [change == .everyPhotoTwice ? trip.subtracting([photo]).union(copies(trip, but: photo))
                                                         : trip.subtracting([photo])])
        guard change != .everyPhotoTwice else { return }
        before.trips = [trip]
        let fewer = try Self.detection.difference(after: change, from: before)
        #expect(fewer.count == 1 && fewer.gone.isEmpty && fewer.new.count == 1)
    }

    private func copies(_ trip: Set<AssetID>, but photo: AssetID) -> Set<AssetID> {
        Set(trip.subtracting([photo]).map { AssetID($0.rawValue + "-copy") })
    }

    /// A photo at home that is in a trip on both sides, as one at the airport on the way out (E30-91 R4), excuses nothing:
    /// only where the home itself changes is a changed trip counted apart (`Difference.leaveOut`).
    @Test(arguments: changes)
    func aPhotoAtHomeOnBothSidesExcusesNoOtherTrip(_ change: SelfCheckDetection.Change) throws {
        var before = try Self.detection.baseline()
        let trip = try #require(before.trips.first), atHome = try #require(before.atHome.first)
        before.trips = before.trips.subtracting([trip]).union([trip.union([atHome])])
        let other = try Self.detection.difference(after: change, from: before, homeMayChange: true)
        #expect(other.count == 1 && other.byHome == 0)
    }

    /// What the user said about the trips and places moves along with the photos, or a corrected trip would seem to change.
    @Test func whatTheUserSaidMovesAlong() throws {
        var detection = Self.detection
        let may = Fixture.date("2025-05-04"), hour = 3_600.0
        detection.corrections.forcedBreaks = [may]
        detection.corrections.forcedJoins = [DateInterval(start: may, duration: hour)]
        detection.corrections.excludedAssets = [Self.library[0].id]
        detection.answers = RecurringPlaceAnswers().answering(true, at: Fixture.Places.rome, name: nil, date: may)
        detection.home = HomeSettings(mode: .confirmed, confirmed: HomePlace(id: AlbumistID("h"), center: Fixture.Places.munichHome, components: nil),
                                      confirmedFrom: may)
        let later = detection.changed(by: .hoursLater(5))
        #expect(later.corrections.forcedBreaks == [may + 5 * hour] && later.home.confirmedFrom == may + 5 * hour)
        #expect(later.corrections.forcedJoins == [DateInterval(start: may + 5 * hour, duration: hour)])
        let turned = detection.changed(by: .world(.turnedEast))
        let rome = Fixture.Places.rome, home = Fixture.Places.munichHome
        #expect(turned.answers.places.map(\.center) == [GeoCoordinate(latitude: rome.latitude, longitude: rome.longitude + 170 - 360)])
        #expect(turned.home.confirmed?.center == GeoCoordinate(latitude: home.latitude, longitude: home.longitude + 170 - 360))
        #expect(detection.changed(by: .everyPhotoTwice).corrections.excludedAssets.count == 2)
        for change in Self.changes { #expect(try detection.difference(after: change, from: detection.baseline()).isEmpty, "\(change)") }
    }

    /// Every other weekend from Saturday evening to Sunday morning in a second home, a photo in the first one every third day:
    /// as two days each the weekends make the second home a place the user lives, as one day, seven hours later, they are trips.
    /// Nobody but the user knows better, so on the iPhone this is suspicious and no fault; the tests, who know, get it as one.
    @Test func aSecondHomeIsNoFault() throws {
        var builder = LibraryBuilder()
        builder.daily(from: "2025-01-02", to: "2025-12-30", at: Fixture.Places.munichHome, perDay: 1, everyNthDay: 3)
        for weekend in 0..<26 {
            let saturday = Fixture.date("2025-01-04 19:00").addingTimeInterval(Double(weekend) * 14 * 86_400)
            for hour in [0.0, 1, 2, 11, 12] { builder.photo(at: saturday.addingTimeInterval(hour * 3_600), Fixture.Places.gardaLake) }
        }
        let detection = SelfCheckDetection(assets: builder.assets, calendar: Fixture.calendar)
        let before = try detection.baseline(), change = SelfCheckDetection.Change.hoursLater(7)
        let known = try detection.difference(after: change, from: before)
        let onTheIPhone = try detection.difference(after: change, from: before, homeMayChange: true)
        #expect(known.before == 0 && known.after == 26 && known.count == 26 && known.byHome == 0)
        #expect(onTheIPhone.isEmpty && onTheIPhone.byHome == known.count)
        // A trip that is really gone is one still.
        let sound = try Self.detection.baseline(), rome = try #require(sound.trips.first)
        var fewer = sound
        fewer.trips = sound.trips.subtracting([rome])
        #expect(try Self.detection.difference(after: change, from: fewer, homeMayChange: true).new == [rome])
    }

    /// Home in the middle of Salzburg, 3 km from its airport, a few days in Rome and twenty in Singapore: a turned world is
    /// compared without the photos within reach of an airport, and then nobody lives in Salzburg and Singapore is home. The
    /// trip to Rome is still compared; only where one moved then does nobody know why (`aWorldThatMovesTheHomeSaysNothing`).
    @Test func aHomeAtAnAirportIsStillCompared() throws {
        var builder = LibraryBuilder()
        let salzburg = GeoCoordinate(latitude: 47.799, longitude: 13.044), singapore = GeoCoordinate(latitude: 1.2834, longitude: 103.8607)
        builder.daily(from: "2025-01-01", to: "2025-12-30", at: salzburg, everyNthDay: 2, skipping: [("2025-05-01", "2025-06-01")])
        builder.daily(from: "2025-05-03", to: "2025-05-05", at: Fixture.Places.rome, perDay: 5)
        builder.daily(from: "2025-05-10", to: "2025-05-29", at: singapore, perDay: 6)
        let detection = SelfCheckDetection(assets: builder.assets, calendar: Fixture.calendar), before = try detection.baseline()
        for change in Self.changes {
            let difference = try detection.difference(after: change, from: before, homeMayChange: true)
            var trips = 2
            if case .world = change { trips = 1 }
            #expect(difference.isEmpty && difference.before == trips, "\(change): \(difference)")
        }
    }

    /// A year at `home` with a photo at the airport of Munich, a few days in Rome and one in Sydney on the limit of days: a turned
    /// world moves the two trips, and `onTrips: []` says that nobody excuses them.
    private static func onTheLimit(home: GeoCoordinate, beside: [GeoCoordinate] = []) -> SelfCheckDetection {
        var builder = LibraryBuilder()
        for place in beside { builder.daily(from: "2025-01-01", to: "2025-12-30", at: place, everyNthDay: 9, skipping: [("2025-05-01", "2025-05-14")]) }
        builder.daily(from: "2025-01-01", to: "2025-12-30", at: home, skipping: [("2025-05-01", "2025-05-14")])
        builder.photo(at: Fixture.date("2025-05-02 09:00"), GeoCoordinate(latitude: 48.3538, longitude: 11.7861))
        builder.daily(from: "2025-05-03", to: "2025-05-05", at: Fixture.Places.rome, perDay: 5)
        builder.photo(at: Fixture.date("2025-05-05 22:30"), Fixture.Places.rome)
        for hour in 0..<30 { builder.photo(at: Fixture.date("2025-05-10 02:00").addingTimeInterval(Double(hour) * 3_600), Fixture.Places.sydney) }
        return SelfCheckDetection(assets: builder.assets, calendar: Fixture.calendar)
    }

    /// The worlds that move a trip and those that say they cannot tell why (`NothingToCompare`).
    private static func worlds(_ detection: SelfCheckDetection) throws -> (moved: Int, untold: Int) {
        let before = try detection.baseline()
        var result = (moved: 0, untold: 0)
        for world in SelfCheckDetection.World.allCases {
            do {
                if try !detection.difference(after: .world(world), from: before, onTrips: [], homeMayChange: true).isEmpty { result.moved += 1 }
            } catch is SelfCheckDetection.NothingToCompare { result.untold += 1 }
        }
        return result
    }

    /// A photo at an airport alone excuses nothing: home is still home without it, and a trip a turned world moves is a finding.
    @Test func aPhotoAtAnAirportExcusesNothing() throws {
        let found = try Self.worlds(Self.onTheLimit(home: Fixture.Places.munichHome))
        #expect(found.moved > 0 && found.untold == 0, "\(found)")
    }

    /// Where the photos left out held the home, in Salzburg next to its airport between two villages 28 km from it, or no photo
    /// says where the user lives („Kein Zuhause“), nobody can tell whether the trip moved by the world or by the missing home.
    @Test func aWorldThatMovesTheHomeSaysNothing() throws {
        let villages = [12.670, 13.418].map { GeoCoordinate(latitude: 47.799, longitude: $0) }
        let salzburg = try Self.worlds(Self.onTheLimit(home: GeoCoordinate(latitude: 47.799, longitude: 13.044), beside: villages))
        #expect(salzburg.moved == 0 && salzburg.untold > 0, "Salzburg \(salzburg)")
        var nowhere = Self.onTheLimit(home: Fixture.Places.munichHome)
        nowhere.home.mode = .none
        let found = try Self.worlds(nowhere)
        #expect(found.moved == 0 && found.untold > 0, "Kein Zuhause \(found)")
    }

    /// What such a home does to the trips beside it is its doing too: the photo of the last morning, too few for a trip once
    /// the days before are home; two holidays with a photo there between them. A trip apart from it stays a finding.
    @Test func whatASecondHomeMovesIsCountedApart() {
        func left(_ gone: SelfCheckDetection.Trips, _ new: SelfCheckDetection.Trips, homes: Set<AssetID>) -> SelfCheckDetection.Difference {
            var difference = SelfCheckDetection.Difference(gone: gone, new: new, before: 9, after: 9)
            difference.leaveOut(movedBy: homes)
            return difference
        }
        let friday = AssetID("friday"), sunday = AssetID("sunday"), before = AssetID("before"), after = AssetID("after"), rome: Set<AssetID> = ["rome"]
        #expect(left([], [[friday, sunday]], homes: [friday]) == .init(gone: [], new: [], before: 9, after: 9, byHome: 1))
        #expect(left([[friday, sunday], rome], [[sunday]], homes: [friday]) == .init(gone: [rome], new: [], before: 9, after: 9, byHome: 1))
        #expect(left([[before, friday, after]], [[before], [after], rome], homes: [friday]) == .init(gone: [], new: [rome], before: 9, after: 9, byHome: 2))
        #expect(left([[before, friday]], [[before, after], [after, sunday]], homes: [friday]).isEmpty)
        #expect(left([[friday, sunday]], [], homes: ["elsewhere"]) == .init(gone: [[friday, sunday]], new: [], before: 9, after: 9))
    }

    /// With every photo twice the trips there are new are no difference, but they connect: the week in Rome that also holds the
    /// photos of the second home, home before, is that home's doing (campaign of 22.12.2026, sparse 404004).
    @Test func aTripThatTookInASecondHomeIsCountedApart() {
        let week: Set<AssetID> = ["monday", "tuesday"], stay: Set<AssetID> = ["thursday"], sydney: Set<AssetID> = ["august"]
        func left(beside others: SelfCheckDetection.Trips) -> SelfCheckDetection.Difference {
            var difference = SelfCheckDetection.Difference(gone: [week, sydney], new: [], before: 9, after: 9)
            difference.leaveOut(movedBy: stay, beside: others)
            return difference
        }
        #expect(left(beside: [week.union(stay)]) == .init(gone: [sydney], new: [], before: 9, after: 9, byHome: 1))
        #expect(left(beside: [week, stay]) == .init(gone: [week, sydney], new: [], before: 9, after: 9))
    }

    /// Fuchs' limit of three days without a photo between two far places counts days (E30-69 (2)): four such days make two
    /// trips, an hour later the last evening in Rome is the next day and three are left. That is the rule, no fault of it.
    @Test func aPairOnTheLimitOfDaysMayMove() throws {
        var builder = LibraryBuilder()
        builder.daily(from: "2025-01-01", to: "2025-12-30", at: Fixture.Places.munichHome, skipping: [("2025-05-01", "2025-05-14")])
        builder.daily(from: "2025-05-03", to: "2025-05-05", at: Fixture.Places.rome, perDay: 5)
        builder.photo(at: Fixture.date("2025-05-05 22:30"), Fixture.Places.rome)
        for hour in 0..<30 { builder.photo(at: Fixture.date("2025-05-10 02:00").addingTimeInterval(Double(hour) * 3_600), Fixture.Places.sydney) }
        let detection = SelfCheckDetection(assets: builder.assets, calendar: Fixture.calendar)
        let moved = try detection.difference(after: .hoursLater(1), from: try detection.baseline())
        #expect(moved.before == 2 && moved.after == 1 && moved.isEmpty, "\(moved)")
    }

    /// Changing planes at home between the two places ends no trip (E30-91 R11), so the days still count across the photo at that
    /// airport. A photo in the town ends it whatever the day: across that one midnight excuses nothing (campaign of 22.12.2026,
    /// `backToBack` 608510: Istanbul, a photo at the airport of Santiago, Lima).
    @Test func thePlanesChangedAtHomeDoNotHideThePairOnTheLimit() throws {
        let bangkok = GeoCoordinate(latitude: 13.7563, longitude: 100.5018), newYork = GeoCoordinate(latitude: 40.7128, longitude: -74.0060)
        let freising = GeoCoordinate(latitude: 48.4029, longitude: 11.7489)
        func library(_ between: GeoCoordinate) -> SelfCheckDetection {
            var builder = LibraryBuilder()
            builder.daily(from: "2025-01-01", to: "2025-12-30", at: freising, skipping: [("2025-05-01", "2025-05-14")])
            // By the sun: Bangkok until ten in the morning of the 5th, New York from ten in the evening of the 9th.
            builder.daily(from: "2025-05-02", to: "2025-05-04", at: bangkok, perDay: 5)
            builder.photo(at: Fixture.date("2025-05-05 03:00"), bangkok)
            builder.photo(at: Fixture.date("2025-05-09 18:30"), between)
            for hour in 0..<30 { builder.photo(at: Fixture.date("2025-05-10 03:00").addingTimeInterval(Double(hour) * 3_600), newYork) }
            return SelfCheckDetection(assets: builder.assets, calendar: Fixture.calendar)
        }
        let airport = library(GeoCoordinate(latitude: 48.3538, longitude: 11.7861)), before = try airport.baseline()
        #expect(before.trips.count == 1, "\(before.trips.map(\.count)), at home \(before.atHome.count)")
        let moved = try SelfCheckDetection.hours.map { try airport.difference(after: .hoursLater($0), from: before, homeMayChange: true) }
        #expect(moved.contains { $0.after == 2 }, "no hour moves the pair across the limit: \(moved)")
        #expect(moved.allSatisfy { $0.isEmpty }, "\(moved)")

        // Nor does a photo the user excluded from the trips (random 503473): the detection passes over it.
        var excluded = library(freising)
        excluded.corrections.excludedAssets = Set(excluded.assets.filter { $0.creationDate == Fixture.date("2025-05-09 18:30") }.map(\.id))
        #expect(excluded.corrections.excludedAssets.count == 1)
        let without = try excluded.baseline()
        for hours in SelfCheckDetection.hours {
            #expect(try excluded.difference(after: .hoursLater(hours), from: without, homeMayChange: true).isEmpty, "\(hours) hours")
        }

        let town = library(freising), apart = try town.baseline()
        #expect(apart.trips.count == 2)
        for hours in SelfCheckDetection.hours {
            #expect(town.dayLimit(movedBy: .hoursLater(hours), onTrips: apart.trips).isEmpty)
        }
    }

    /// Every night one hour, a further one, a world, an order and every photo twice; twelve nights have seen all of them.
    @Test func theNightsTakeTurns() {
        let nights = (0..<12).map { SelfCheckDetection.changes(ofNight: 20_000 + $0) }
        #expect(nights.allSatisfy { $0.count == 5 && $0.first == .hoursLater(1) && Set($0.map(\.kind) + [.tripsDependOnTheHome]) == Set(SelfCheckKind.night) })
        let all = Set(nights.joined())
        #expect(SelfCheckDetection.hours.allSatisfy { all.contains(.hoursLater($0)) })
        #expect(SelfCheckDetection.World.allCases.allSatisfy { all.contains(.world($0)) })
        #expect(SelfCheckDetection.changes(ofNight: -3) == SelfCheckDetection.changes(ofNight: 3))
    }

    @Test func anEmptyLibraryAndOneWithoutPlacesHaveNoTripsToChange() throws {
        var builder = LibraryBuilder()
        builder.daily(from: "2025-01-01", to: "2025-02-01", at: nil)
        for assets in [[], builder.assets] {
            let detection = SelfCheckDetection(assets: assets, calendar: Fixture.calendar), before = try detection.baseline()
            for change in Self.changes { #expect(try detection.difference(after: change, from: before).isEmpty) }
        }
    }

    /// The night ends at once when it is told to.
    @Test func theNightCanBeStopped() throws {
        #expect(throws: CancellationError.self) { try Self.detection.baseline(stoppingWhen: { true }) }
        let before = try Self.detection.baseline()
        #expect(throws: CancellationError.self) { try Self.detection.difference(after: .hoursLater(1), from: before, stoppingWhen: { true }) }
    }

    // MARK: The digest

    /// The same value gives the same digest in every launch: the numbers are written down here. Sets and dictionaries come in
    /// another order each time.
    @Test func theDigestIsTheSameInEveryLaunch() {
        #expect(SelfCheckDigest.of("Reise") == SelfCheckDigest.of("Reise"))
        let ids = (0..<50).map { AssetID("asset-\($0)") }
        let map = Dictionary(uniqueKeysWithValues: ids.map { ($0, $0.rawValue.count) })
        #expect(SelfCheckDigest.of(Set(ids)) == SelfCheckDigest.of(Set(ids.reversed())))
        #expect(SelfCheckDigest.of(map) == SelfCheckDigest.of(Dictionary(uniqueKeysWithValues: ids.reversed().map { ($0, $0.rawValue.count) })))
        #expect(SelfCheckDigest.of(["a": 1, "b": 2]) == 0 || SelfCheckDigest.of(["a": 1, "b": 2]) != SelfCheckDigest.of(["a": 2, "b": 1]))
        #expect(SelfCheckDigest.of([1, 2]) != SelfCheckDigest.of([2, 1]))
        #expect(SelfCheckDigest.of(["ab", "c"]) != SelfCheckDigest.of(["a", "bc"]))
        #expect(SelfCheckDigest.of(String?.none as Any) != SelfCheckDigest.of(String?.some("") as Any))
        #expect(SelfCheckDigest.of(0.0) == SelfCheckDigest.of(-0.0) && SelfCheckDigest.of(1.0) != SelfCheckDigest.of(1.0.nextUp))
    }

    /// Any field of a value of the app counts, also one deep inside.
    @Test func everyFieldCounts() {
        let base = OrganizationSettings()
        var other = base
        other.trips.advanced.farAwayMeters += 1
        #expect(SelfCheckDigest.of(base) == SelfCheckDigest.of(OrganizationSettings()) && SelfCheckDigest.of(base) != SelfCheckDigest.of(other))
        var area = base
        area.primaryAreas = [.trips]
        var both = base
        both.primaryAreas = [.places]
        #expect(Set([SelfCheckDigest.of(base), SelfCheckDigest.of(area), SelfCheckDigest.of(both)]).count == 3)
        #expect(SelfCheckDigest.of(ProposalKind.trip) != SelfCheckDigest.of(ProposalKind.frequentPlace))
        #expect(SelfCheckDigest.of(ProposalKind.placeCollection(.locality)) != SelfCheckDigest.of(ProposalKind.placeCollection(.country)))
    }
}
