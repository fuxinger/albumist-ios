import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A148: rules for the trip detection alone (F2 and F13 of the Fable round), each on a variant with known trips.
/// One detection takes about 16 ms (Fable round 1, „Kosten“), so every seed checks a few.
extension LibraryRuleTests {
    /// The trips of the detection as sets of their photos with a place; names, ids and kinds do not count.
    static func trips(_ assets: [AssetSnapshot]) -> Set<Set<AssetID>> {
        Set(TripDetector(calendar: Fixture.calendar).analyse(in: assets).trips.map { Set($0.geotaggedAssetIDs) })
    }

    /// What differs between two detections, in numbers of photos.
    static func compare(_ before: Set<Set<AssetID>>, _ after: Set<Set<AssetID>>) -> String {
        let gone = before.subtracting(after).map(\.count).sorted(), new = after.subtracting(before).map(\.count).sorted()
        return "\(before.count) trips before, \(after.count) after; with \(gone) photos only before, with \(new) only after"
    }

    /// What F2 and F13 d say of a real photo timeline (`WorldExportTests`) when the trips differ because the home the
    /// detection finds is another one: no word about the trips. The home rests on days and shares (a quarter of the photo
    /// days around a date, three weeks from the first to the last, one point for a day), and most real timelines have few
    /// photos: where midnight falls, or which photo stands for a day, can move it. The report names the rule
    /// (`WorldExportTests.RuleReport.homeMoved`). The made-up libraries know their home and never get here; nor does F13 a: in
    /// a turned world every photo keeps its day, so a home that moves there is a fault (second check of package 4, M6).
    static let homeMoved = "the home the detection finds moved"

    /// Whether both detections find the same photos at home.
    static func sameHome(_ one: [AssetSnapshot], _ other: [AssetSnapshot]) -> Bool {
        let detector = TripDetector(calendar: Fixture.calendar)
        return detector.analyse(in: one).atHome == detector.analyse(in: other).atHome
    }

    // MARK: F2 midnight moves

    /// The same photos some hours later give the same trips (F2): where midnight falls must not decide whether there is a
    /// trip. Always one hour (Central Europe against UTC) and one of 2, 5, 7, 11, 17 or 23 hours for the seed. Whole days
    /// (R-M4) never move midnight. Fable found seed 188395 so (Z231, fixed with Z255): one hour later two trips were gone.
    /// Only Fuchs' day count may change them, on a pair at its limit (`dayBoundary`); the stays in a second home (`unsettled`)
    /// may be trips on one clock and none on the other, on their own or with the trip before or after them. `real`: a real
    /// timeline, one hour later only, the hour between two clocks (`homeMoved`).
    static func hoursLater(_ library: Library, seed: Int, unsettled: Set<AssetID> = [], real: Bool = false) -> String? {
        var random = LibraryPropertyTests.random(seed, 0xA148_F002)
        let settled = { (trips: Set<Set<AssetID>>) in Set(trips.map { $0.subtracting(unsettled) }.filter { !$0.isEmpty }) }
        let before = settled(trips(library.assets))
        for hours in real ? [1] : [1, [2, 5, 7, 11, 17, 23].randomElement(using: &random) ?? 2] {
            let shift = TimeInterval(hours) * 3_600
            let assets = library.assets.map { asset in
                var asset = asset
                asset.creationDate = asset.creationDate?.addingTimeInterval(shift)
                return asset
            }
            let later = settled(trips(assets))
            guard later != before else { continue }
            if real, !sameHome(library.assets, assets) { return homeMoved }
            let boundary = dayBoundary(library, shift: shift, unsettled: unsettled)
            if before.symmetricDifference(later).allSatisfy({ !$0.isDisjoint(with: boundary) }) { continue }
            return "\(hours) hours later: " + compare(before, later)
        }
        return nil
    }

    /// The photos of the pairs that Fuchs' day count splits on one clock and keeps together on the other: two photos one
    /// after the other on the planned trips (or `unsettled`: a second home far away), both more than `farAwayMeters` from
    /// the home the detection finds and at least `farApartMeters` apart, with three whole days without a photo between them
    /// before the shift and four after it, or the other way round (`TripDetector.photoFreeDays`): two places far away and
    /// far apart stay one trip „solange höchstens drei Tage ohne Foto dazwischen liegen“ (E30-69 (2), Z290). The rule
    /// counts days, so moving midnight may move such a pair across its limit; a changed trip without one is still F2.
    /// Without a home every place is far away, as for the detection. A photo at an airport on no planned trip (`unsettled`
    /// or not) lies on the way and is passed over, as the detection does: Geneva, the airport of home and Kyoto in the
    /// evening (first campaign of the new kinds, 22.12.2026: backToBack 1201). `move`: the photos somewhere else instead (`turnedWorld`), where the sun gives
    /// other days.
    static func dayBoundary(_ library: Library, shift: TimeInterval = 0, unsettled: Set<AssetID> = [],
                            move: (GeoCoordinate) -> GeoCoordinate = { $0 }) -> Set<AssetID> {
        let configuration = TripDetector.Configuration(), planned = Set(library.trips.flatMap(\.photos))
        let onTrips = planned.union(unsettled)
        let home = TripDetector(calendar: Fixture.calendar).detectedHome(in: library.assets)?.center
        let farAway = { (place: GeoCoordinate) in home.map { GeoMath.distance(place, $0) > configuration.farAwayMeters } ?? true }
        let onTheWay = { (asset: AssetSnapshot) in !planned.contains(asset.id) && asset.location.flatMap { Airports.airport(at: $0) } != nil }
        let located = library.assets.filter { $0.creationDate != nil && $0.location != nil && !onTheWay($0) }
            .sorted { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }
        var boundary = Set<AssetID>()
        for (a, b) in zip(located, located.dropFirst()) {
            guard let aDate = a.creationDate, let bDate = b.creationDate, let aPlace = a.location, let bPlace = b.location,
                  onTrips.contains(a.id), onTrips.contains(b.id), farAway(aPlace), farAway(bPlace),
                  GeoMath.distance(aPlace, bPlace) >= configuration.farApartMeters else { continue }
            let days = TripDetector.photoFreeDays(from: aDate, at: aPlace, to: bDate, at: bPlace)
            let moved = TripDetector.photoFreeDays(from: aDate + shift, at: move(aPlace), to: bDate + shift, at: move(bPlace))
            if (days <= 3) != (moved <= 3) { boundary.formUnion([a.id, b.id]) }
        }
        return boundary
    }

    /// A photo of `onlyTheDayLimitMayMoveATrip`: when (UTC), where, and whether it is on the planned trip.
    struct DayShot {
        let at: String
        let place: GeoCoordinate
        var onTrip = true
    }

    /// `dayBoundary` lets only the limit of the day count pass, home in Munich: Florence and Rome (230 km) with three days
    /// without a photo between them, four an hour later; not two hours later (three on both clocks), not Rome and L'Aquila
    /// (90 km), not Innsbruck (100 km from home) and Rome, not with a photo between them, not with one off the trip; but with
    /// one at the airport of home between them.
    @Test func onlyTheDayLimitMayMoveATrip() {
        func boundary(_ shots: [DayShot], hours: Double) -> Int {
            var builder = LibraryBuilder()
            builder.daily(from: "2025-02-01", to: "2025-04-25", at: Fixture.Places.munichHome)
            let ids = shots.map { builder.photo(at: Fixture.date($0.at), $0.place, jitterMeters: 0) }
            let trip = RandomLibraryTests.PlannedTrip(start: Fixture.date(shots[0].at), days: 5, destination: shots[0].place,
                                                      photos: zip(ids, shots).filter(\.1.onTrip).map(\.0))
            return Self.dayBoundary(Library(assets: builder.assets, trips: [trip], albums: [], description: "the day limit"),
                                    shift: hours * 3_600).count
        }
        let florence = DayShot(at: "2025-05-01 21:30", place: Fixture.Places.florence)
        let rome = DayShot(at: "2025-05-05 22:30", place: Fixture.Places.rome)
        let laquila = GeoCoordinate(latitude: 42.350, longitude: 13.400), innsbruck = GeoCoordinate(latitude: 47.269, longitude: 11.404)
        #expect(boundary([florence, rome], hours: 1) == 2)
        #expect(boundary([florence, rome], hours: 2) == 0)
        #expect(boundary([DayShot(at: florence.at, place: Fixture.Places.rome), DayShot(at: rome.at, place: laquila)], hours: 1) == 0)
        #expect(boundary([DayShot(at: florence.at, place: innsbruck), rome], hours: 1) == 0)
        #expect(boundary([florence, DayShot(at: "2025-05-03 12:00", place: Fixture.Places.florence), rome], hours: 1) == 0)
        #expect(boundary([florence, DayShot(at: rome.at, place: rome.place, onTrip: false)], hours: 1) == 0)
        func between(_ place: GeoCoordinate) -> [DayShot] { [florence, DayShot(at: "2025-05-05 12:00", place: place, onTrip: false), rome] }
        #expect(boundary(between(DecidedCasesTests.munichAirport), hours: 1) == 2)
        #expect(boundary(between(Fixture.Places.munichHome), hours: 1) == 0)
    }

    // MARK: F13 another world, another library

    /// The world mirrored or turned, every distance the same, gives the same trips (F13 a). Home then lies south of the
    /// equator, in America or across the date line, which the libraries here never have. One of four for each seed. The days
    /// go by the sun over the photo, so, as in F2, only a pair at the limit of Fuchs' day count may change (`dayBoundary`).
    /// `real`: a real timeline, first without its photos at an airport, here or where they come to lie: the airports, which
    /// the detection knows, do not turn with the world. The made-up libraries leave theirs out themselves.
    static func turnedWorld(_ library: Library, seed: Int, unsettled: Set<AssetID> = [], real: Bool = false) -> String? {
        var random = LibraryPropertyTests.random(seed, 0xA148_F13A)
        let variants: [(name: String, move: (GeoCoordinate) -> GeoCoordinate)] = [
            ("mirrored at the equator", { GeoCoordinate(latitude: -$0.latitude, longitude: $0.longitude) }),
            ("mirrored at the zero meridian", { GeoCoordinate(latitude: $0.latitude, longitude: -$0.longitude) }),
            ("turned 170° east", { GeoCoordinate(latitude: $0.latitude, longitude: wrapped($0.longitude + 170)) }),
            ("turned 95° west", { GeoCoordinate(latitude: $0.latitude, longitude: wrapped($0.longitude - 95)) }),
        ]
        let variant = variants[Int.random(in: 0..<variants.count, using: &random)]
        var library = library
        if real {
            library.assets.removeAll { asset in
                asset.location.map { Airports.airport(at: $0) != nil || Airports.airport(at: variant.move($0)) != nil } ?? false
            }
        }
        let moved = library.assets.map { asset in
            var asset = asset
            asset.location = asset.location.map(variant.move)
            return asset
        }
        let before = trips(library.assets), after = trips(moved)
        guard before != after else { return nil }
        let boundary = dayBoundary(library, unsettled: unsettled, move: variant.move)
        let isTheDayCount = before.symmetricDifference(after).allSatisfy { !$0.isDisjoint(with: boundary) }
        return isTheDayCount ? nil : variant.name + ": " + compare(before, after)
    }

    /// The airports do not turn with the world: a photo at the airport of home between Florence and Rome is a change of
    /// planes, and where that place is no airport a day at home, which ends the trip. On a real timeline (`real`) the rule
    /// looks at the other photos alone.
    @Test func theAirportsDoNotTurnWithTheWorld() {
        var builder = LibraryBuilder()
        builder.daily(from: "2025-02-01", to: "2025-04-25", at: Fixture.Places.munichHome)
        builder.daily(from: "2025-05-01", to: "2025-05-03", at: Fixture.Places.florence)
        builder.photo(at: Fixture.date("2025-05-03 17:00"), DecidedCasesTests.munichAirport, jitterMeters: 0)
        builder.photo(at: Fixture.date("2025-05-03 21:00"), Fixture.Places.rome, jitterMeters: 0)
        builder.daily(from: "2025-05-04", to: "2025-05-07", at: Fixture.Places.rome)
        let library = Library(assets: builder.assets, trips: [], albums: [], description: "a change of planes at home")
        #expect(Self.trips(library.assets).count == 1)
        for seed in 1...12 {
            let strict = Self.turnedWorld(library, seed: seed)
            #expect(strict?.contains("1 trips before, 2 after") == true, "seed \(seed): \(strict ?? "nothing")")
            #expect(Self.turnedWorld(library, seed: seed, real: true) == nil, "seed \(seed)")
        }
    }

    /// A longitude back into -180…180.
    static func wrapped(_ longitude: Double) -> Double {
        longitude > 180 ? longitude - 360 : (longitude < -180 ? longitude + 360 : longitude)
    }

    /// Another library made from this one, with the trips known beforehand (F13 b to d), one for each seed: one trip less
    /// leaves the other trips as they are; a photo from home on every day without a photo with a place takes no photo out
    /// of the trips and brings no everyday photo in; every photo twice puts both copies into the same trip.
    static func otherLibrary(_ library: Library, seed: Int, unsettled: Set<AssetID> = [],
                             home: ((Date) -> GeoCoordinate?)? = nil) -> String? {
        var random = LibraryPropertyTests.random(seed, 0xA148_F13B)
        switch Int.random(in: 0..<3, using: &random) {
        case 0: return oneTripLess(library, random: &random, unsettled: unsettled)
        case 1: return moreAtHome(library, unsettled: unsettled, home: home)
        default: return everyPhotoTwice(library, unsettled: unsettled)
        }
    }

    /// One trip of the library taken away: every trip of the detection that had none of its photos stays as it was.
    static func oneTripLess(_ library: Library, random: inout RandomLibraryTests.Seeded, unsettled: Set<AssetID> = []) -> String? {
        guard let gone = library.trips.randomElement(using: &random) else { return nil }
        let removed = Set(gone.photos)
        let before = trips(library.assets), after = trips(library.assets.filter { !removed.contains($0.id) })
        let changed = before.filter { $0.isDisjoint(with: removed) && !$0.isSubset(of: unsettled) }.subtracting(after)
        guard !changed.isEmpty else { return nil }
        return "without the trip from \(RandomLibraryTests.iso(gone.start)), \(changed.count) trips without its photos changed: "
            + compare(before, after)
    }

    /// A photo from home at six in the evening on every day without a photo with a place, between the first and the last
    /// everyday photo: no photo leaves the trips, and no everyday photo joins them. `home`: where home is at a moment, nil
    /// while nobody can be there (a trip with days without a photo, a second home). The stays in a second home (`unsettled`)
    /// may be trips or everyday life, before and after.
    static func moreAtHome(_ library: Library, unsettled: Set<AssetID> = [], home: ((Date) -> GeoCoordinate?)? = nil) -> String? {
        let travelled = Set(library.trips.flatMap(\.photos)).union(unsettled)
        let everyday = library.assets.filter { $0.usableLocation != nil && !$0.isScreenshotLike && !travelled.contains($0.id) }
        let days = everyday.compactMap(\.creationDate)
        guard let place = everyday.first?.usableLocation, let first = days.min(), let last = days.max() else { return nil }
        let calendar = Fixture.calendar
        let busy = Set(library.assets.filter { $0.usableLocation != nil }.compactMap { $0.creationDate.map(calendar.startOfDay(for:)) })
        var extra: [AssetSnapshot] = []
        var day = calendar.startOfDay(for: first)
        while day <= last {
            let evening = day.addingTimeInterval(18 * 3_600)
            if !busy.contains(day), let place = home.map({ $0(evening) }) ?? place {
                extra.append(AssetSnapshot(id: AssetID("a148-home-\(extra.count)"), kind: .image, subtypes: [],
                                           creationDate: evening, location: place, pixelWidth: 4_032,
                                           pixelHeight: 3_024, originalFilename: nil))
            }
            day = day.addingTimeInterval(86_400)
        }
        let before = trips(library.assets).reduce(into: Set<AssetID>()) { $0.formUnion($1) }
        let after = trips(library.assets + extra).reduce(into: Set<AssetID>()) { $0.formUnion($1) }
        let lost = before.subtracting(after).subtracting(unsettled), joined = after.subtracting(before).subtracting(travelled)
        guard !lost.isEmpty || !joined.isEmpty else { return nil }
        return "with a photo from home on \(extra.count) more days, \(lost.count) photos left the trips and \(joined.count) "
            + "everyday photos joined them"
    }

    /// The photos in another order give the same trips (F13 c, R-M2 for the detection alone). The analysis sorts the
    /// photos before the detection, so only here a detection that needs sorted photos shows (mutation probe 2, M07).
    static func anyOrder(_ library: Library, seed: Int) -> String? {
        var random = LibraryPropertyTests.random(seed, 0xA148_F13C)
        let before = trips(library.assets), mixed = trips(library.assets.shuffled(using: &random))
        return mixed == before ? nil : "the photos in another order: " + compare(before, mixed)
    }

    /// Every photo twice, the copy with an id of its own: each trip holds both copies of its photos. Not asked of the
    /// stays in a second home (`unsettled`): one right at the limit of the usual area can fall on its other side. `real`:
    /// where the copies move the home, it says so (`homeMoved`; the point of a day is taken from fifteen of its photos).
    static func everyPhotoTwice(_ library: Library, unsettled: Set<AssetID> = [], real: Bool = false) -> String? {
        let copy = { (id: AssetID) in AssetID(id.rawValue + "-copy") }
        let twice = library.assets + library.assets.map { asset in
            var asset = asset
            asset.id = copy(asset.id)
            return asset
        }
        let wanted = Set(trips(library.assets).filter { !$0.isSubset(of: unsettled) }.map { $0.union($0.map(copy)) })
        let missing = wanted.subtracting(trips(twice))
        if real, !missing.isEmpty {
            let detector = TripDetector(calendar: Fixture.calendar), home = detector.analyse(in: library.assets).atHome
            if detector.analyse(in: twice).atHome != home.union(home.map(copy)) { return homeMoved }
        }
        return missing.isEmpty ? nil : "every photo twice: \(missing.count) of \(wanted.count) trips without both copies of their photos"
    }
}
