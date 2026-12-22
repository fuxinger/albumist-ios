import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A148: rules for the trip detection alone (F2 and F13 of the Fable round), each on a variant with known trips.
/// One detection takes about 16 ms (Fable round 1, „Kosten“), so every seed checks a few.
extension LibraryRuleTests {
    /// The rules on a changed copy of the library are those of the self-check on the iPhone (A157, `SelfCheckDetection`).
    static func detection(_ library: Library) -> SelfCheckDetection {
        SelfCheckDetection(assets: library.assets, calendar: Fixture.calendar)
    }

    /// The trips of the detection as sets of their photos with a place; names, ids and kinds do not count.
    static func trips(_ assets: [AssetSnapshot]) -> Set<Set<AssetID>> {
        Set(TripDetector(calendar: Fixture.calendar).analyse(in: assets).trips.map { Set($0.geotaggedAssetIDs) })
    }

    /// What differs between two detections, in numbers of photos.
    static func compare(_ before: Set<Set<AssetID>>, _ after: Set<Set<AssetID>>) -> String {
        compare(.init(gone: before.subtracting(after), new: after.subtracting(before), before: before.count, after: after.count))
    }

    static func compare(_ difference: SelfCheckDetection.Difference) -> String {
        "\(difference.before) trips before, \(difference.after) after; with \(difference.gone.map(\.count).sorted()) photos only before, "
            + "with \(difference.new.map(\.count).sorted()) only after"
    }

    // MARK: F2 midnight moves

    /// The same photos some hours later give the same trips (F2): where midnight falls must not decide whether there is a
    /// trip. Always one hour (Central Europe against UTC) and one of 2, 5, 7, 11, 17 or 23 hours for the seed. Whole days
    /// (R-M4) never move midnight. Fable found seed 188395 so (Z231, fixed with Z255): one hour later two trips were gone.
    /// Only Fuchs' day count may change them, on a pair at its limit (`SelfCheckDetection.dayLimit`), and only on the planned
    /// trips; the stays in a second home (`unsettled`) may be trips on one clock and none on the other, on their own or with
    /// the trip before or after them.
    static func hoursLater(_ library: Library, seed: Int, unsettled: Set<AssetID> = []) throws -> String? {
        var random = LibraryPropertyTests.random(seed, 0xA148_F002)
        let detection = detection(library), before = try detection.baseline()
        for hours in [1, SelfCheckDetection.hours.randomElement(using: &random) ?? 2] {
            let difference = try detection.difference(after: .hoursLater(hours), from: before, ignoring: unsettled,
                                                      onTrips: Set(library.trips.flatMap(\.photos)).union(unsettled))
            if !difference.isEmpty { return "\(hours) hours later: " + compare(difference) }
        }
        return nil
    }

    /// A photo of `onlyTheDayLimitMayMoveATrip`: when (UTC), where, and whether it is on the planned trip.
    struct DayShot {
        let at: String
        let place: GeoCoordinate
        var onTrip = true
    }

    /// `SelfCheckDetection.dayLimit` lets only the limit of the day count pass, home in Munich: Florence and Rome (230 km) with three days
    /// without a photo between them, four an hour later; not two hours later (three on both clocks), not Rome and L'Aquila
    /// (90 km), not Innsbruck (100 km from home) and Rome, not with a photo between them, not with one off the trip.
    @Test func onlyTheDayLimitMayMoveATrip() throws {
        func boundary(_ shots: [DayShot], hours: Int) throws -> Int {
            var builder = LibraryBuilder()
            builder.daily(from: "2025-02-01", to: "2025-04-25", at: Fixture.Places.munichHome)
            let ids = shots.map { builder.photo(at: Fixture.date($0.at), $0.place, jitterMeters: 0) }
            let detection = SelfCheckDetection(assets: builder.assets, calendar: Fixture.calendar)
            return detection.dayLimit(movedBy: .hoursLater(hours), detectedHome: try detection.baseline().detectedHome,
                                      onTrips: [Set(zip(ids, shots).filter(\.1.onTrip).map(\.0))]).count
        }
        let florence = DayShot(at: "2025-05-01 21:30", place: Fixture.Places.florence)
        let rome = DayShot(at: "2025-05-05 22:30", place: Fixture.Places.rome)
        let laquila = GeoCoordinate(latitude: 42.350, longitude: 13.400), innsbruck = GeoCoordinate(latitude: 47.269, longitude: 11.404)
        #expect(try boundary([florence, rome], hours: 1) == 2)
        #expect(try boundary([florence, rome], hours: 2) == 0)
        #expect(try boundary([DayShot(at: florence.at, place: Fixture.Places.rome), DayShot(at: rome.at, place: laquila)], hours: 1) == 0)
        #expect(try boundary([DayShot(at: florence.at, place: innsbruck), rome], hours: 1) == 0)
        #expect(try boundary([florence, DayShot(at: "2025-05-03 12:00", place: Fixture.Places.florence), rome], hours: 1) == 0)
        #expect(try boundary([florence, DayShot(at: rome.at, place: rome.place, onTrip: false)], hours: 1) == 0)
    }

    // MARK: F13 another world, another library

    /// The world mirrored or turned, every distance the same, gives the same trips (F13 a). Home then lies south of the
    /// equator, in America or across the date line, which the libraries here never have. One of four for each seed. The days
    /// go by the sun over the photo, so, as in F2, only a pair at the limit of Fuchs' day count may change.
    static func turnedWorld(_ library: Library, seed: Int, unsettled: Set<AssetID> = []) throws -> String? {
        var random = LibraryPropertyTests.random(seed, 0xA148_F13A)
        let worlds = SelfCheckDetection.World.allCases, world = worlds[Int.random(in: 0..<worlds.count, using: &random)]
        let detection = detection(library)
        let difference = try detection.difference(after: .world(world), from: detection.baseline(),
                                                  onTrips: Set(library.trips.flatMap(\.photos)).union(unsettled))
        return difference.isEmpty ? nil : world.rawValue + ": " + compare(difference)
    }

    /// Another library made from this one, with the trips known beforehand (F13 b to d), one for each seed: one trip less
    /// leaves the other trips as they are; a photo from home on every day without a photo with a place takes no photo out
    /// of the trips and brings no everyday photo in; every photo twice puts both copies into the same trip.
    static func otherLibrary(_ library: Library, seed: Int, unsettled: Set<AssetID> = [],
                             home: ((Date) -> GeoCoordinate?)? = nil) throws -> String? {
        var random = LibraryPropertyTests.random(seed, 0xA148_F13B)
        switch Int.random(in: 0..<3, using: &random) {
        case 0: return oneTripLess(library, random: &random, unsettled: unsettled)
        case 1: return moreAtHome(library, unsettled: unsettled, home: home)
        default: return try everyPhotoTwice(library, unsettled: unsettled)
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
    static func anyOrder(_ library: Library, seed: Int) throws -> String? {
        var random = LibraryPropertyTests.random(seed, 0xA148_F13C)
        let detection = detection(library)
        let difference = try detection.difference(after: .order(seed: random.next()), from: detection.baseline())
        return difference.isEmpty ? nil : "the photos in another order: " + compare(difference)
    }

    /// Every photo twice, the copy with an id of its own: each trip holds both copies of its photos. Not asked of the
    /// stays in a second home (`unsettled`): one right at the limit of the usual area can fall on its other side.
    static func everyPhotoTwice(_ library: Library, unsettled: Set<AssetID> = []) throws -> String? {
        let detection = detection(library)
        let difference = try detection.difference(after: .everyPhotoTwice, from: detection.baseline(), ignoring: unsettled)
        return difference.isEmpty ? nil : "every photo twice: \(difference.gone.count) of \(difference.before) trips without both copies of their photos"
    }
}
