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

    /// What F2 and F13 d say of a real photo timeline (`WorldExportTests`) when the trips differ because the home the
    /// detection finds is another one: no word about the trips. The home rests on days and shares (a quarter of the photo
    /// days around a date, three weeks from the first to the last, one point for a day), and most real timelines have few
    /// photos: where midnight falls, or which photo stands for a day, can move it. The report names the rule
    /// (`WorldExportTests.RuleReport.homeMoved`). The made-up libraries know their home and never get here; nor does F13 a: in
    /// a turned world every photo keeps its day, so a home that moves there is a fault (second check of package 4, M6).
    static let homeMoved = "the home the detection finds moved"

    /// Whether other photos are at home after the change; with every photo twice both copies are to be there.
    static func homeMoves(_ detection: SelfCheckDetection, after change: SelfCheckDetection.Change) throws -> Bool {
        var home = try detection.baseline().atHome
        if change == .everyPhotoTwice { home.formUnion(home.map { AssetID($0.rawValue + "-copy") }) }
        return try detection.changed(by: change).baseline().atHome != home
    }

    // MARK: F2 midnight moves

    /// The same photos some hours later give the same trips (F2): where midnight falls must not decide whether there is a
    /// trip. Always one hour (Central Europe against UTC) and one of 2, 5, 7, 11, 17 or 23 hours for the seed. Whole days
    /// (R-M4) never move midnight. Fable found seed 188395 so (Z231, fixed with Z255): one hour later two trips were gone.
    /// Only Fuchs' day count may change them, on a pair at its limit (`SelfCheckDetection.dayLimit`), and only on the planned
    /// trips; the stays in a second home (`unsettled`) may be trips on one clock and none on the other, on their own or with
    /// the trip before or after them. `real`: a real timeline, one hour later only, the hour between two clocks (`homeMoved`).
    static func hoursLater(_ library: Library, seed: Int, unsettled: Set<AssetID> = [], real: Bool = false) throws -> String? {
        var random = LibraryPropertyTests.random(seed, 0xA148_F002)
        let detection = detection(library), before = try detection.baseline()
        for hours in real ? [1] : [1, SelfCheckDetection.hours.randomElement(using: &random) ?? 2] {
            let change = SelfCheckDetection.Change.hoursLater(hours)
            let difference = try detection.difference(after: change, from: before, ignoring: unsettled,
                                                      onTrips: Set(library.trips.flatMap(\.photos)).union(unsettled))
            guard !difference.isEmpty else { continue }
            return try real && homeMoves(detection, after: change) ? homeMoved : "\(hours) hours later: " + compare(difference)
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
    /// (90 km), not Innsbruck (100 km from home) and Rome, not with a photo between them, not with one off the trip; but with
    /// one at the airport of home less than ten hours before Rome, a change of planes: ten and a half end the trip on any clock
    /// (`TripDetector.cameHome`).
    @Test func onlyTheDayLimitMayMoveATrip() throws {
        func boundary(_ shots: [DayShot], hours: Int) throws -> Int {
            var builder = LibraryBuilder()
            builder.daily(from: "2025-02-01", to: "2025-04-25", at: Fixture.Places.munichHome)
            let ids = shots.map { builder.photo(at: Fixture.date($0.at), $0.place, jitterMeters: 0) }
            let detection = SelfCheckDetection(assets: builder.assets, calendar: Fixture.calendar)
            return detection.dayLimit(movedBy: .hoursLater(hours),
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
        func between(_ place: GeoCoordinate, at hour: String) -> [DayShot] {
            [florence, DayShot(at: "2025-05-05 \(hour)", place: place, onTrip: false), rome]
        }
        #expect(try boundary(between(DecidedCasesTests.munichAirport, at: "14:00"), hours: 1) == 2)
        // The same photo as one of the trip after it (backToBack 5846).
        #expect(try boundary([florence, DayShot(at: "2025-05-05 14:00", place: DecidedCasesTests.munichAirport), rome], hours: 1) == 2)
        #expect(try boundary([florence, DayShot(at: "2025-05-05 12:00", place: DecidedCasesTests.munichAirport), rome], hours: 1) == 0)
        // At an airport 115 km from home it is a photo on the way as anywhere, and the pair is none.
        let salzburgAirport = GeoCoordinate(latitude: 47.794, longitude: 13.004)
        #expect(Airports.airport(at: salzburgAirport) != nil)
        #expect(try boundary([florence, DayShot(at: "2025-05-05 14:00", place: salzburgAirport), rome], hours: 1) == 0)
        #expect(try boundary(between(DecidedCasesTests.munichAirport, at: "12:00"), hours: 1) == 0)
        #expect(try boundary(between(Fixture.Places.munichHome, at: "14:00"), hours: 1) == 0)
    }

    // MARK: F13 another world, another library

    /// The world mirrored or turned, every distance the same, gives the same trips (F13 a). Home then lies south of the
    /// equator, in America or across the date line, which the libraries here never have. One of four for each seed. The days
    /// go by the sun over the photo, so, as in F2, only a pair at the limit of Fuchs' day count may change. The photos at an
    /// airport, here or where they come to lie, are left out: the airports, which the detection knows, do not turn with the world.
    static func turnedWorld(_ library: Library, seed: Int, unsettled: Set<AssetID> = []) throws -> String? {
        let world = world(seed: seed), detection = detection(library)
        let difference = try detection.difference(after: .world(world), from: detection.baseline(),
                                                  onTrips: Set(library.trips.flatMap(\.photos)).union(unsettled))
        return difference.isEmpty ? nil : world.rawValue + ": " + compare(difference)
    }

    private static func world(seed: Int) -> SelfCheckDetection.World {
        var random = LibraryPropertyTests.random(seed, 0xA148_F13A)
        let worlds = SelfCheckDetection.World.allCases
        return worlds[Int.random(in: 0..<worlds.count, using: &random)]
    }

    /// The airports do not turn with the world: a photo at the airport of home between Florence and Rome is a change of
    /// planes, and where that place is no airport a day at home, which ends the trip. The rule looks at the other photos alone.
    @Test func theAirportsDoNotTurnWithTheWorld() throws {
        var builder = LibraryBuilder()
        builder.daily(from: "2025-02-01", to: "2025-04-25", at: Fixture.Places.munichHome)
        builder.daily(from: "2025-05-01", to: "2025-05-03", at: Fixture.Places.florence)
        builder.photo(at: Fixture.date("2025-05-03 17:00"), DecidedCasesTests.munichAirport, jitterMeters: 0)
        builder.photo(at: Fixture.date("2025-05-03 21:00"), Fixture.Places.rome, jitterMeters: 0)
        builder.daily(from: "2025-05-04", to: "2025-05-07", at: Fixture.Places.rome)
        let library = Library(assets: builder.assets, trips: [], albums: [], description: "a change of planes at home")
        #expect(Self.trips(library.assets).count == 1)
        for seed in 1...12 {
            let turned = Self.detection(library).changed(by: .world(Self.world(seed: seed)))
            #expect(Self.trips(turned.assets).count == 2, "seed \(seed)")
            #expect(try Self.turnedWorld(library, seed: seed) == nil, "seed \(seed)")
        }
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
        // A stay in the second home may be a trip or everyday life, also as part of the trip next to it (twoHomes 5405).
        func settled(_ assets: [AssetSnapshot]) -> Set<Set<AssetID>> { Set(trips(assets).map { $0.subtracting(unsettled) }.filter { !$0.isEmpty }) }
        let before = settled(library.assets), after = settled(library.assets.filter { !removed.contains($0.id) })
        let changed = before.filter { $0.isDisjoint(with: removed) }.subtracting(after)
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
    /// stays in a second home (`unsettled`): one right at the limit of the usual area can fall on its other side. `real`:
    /// where the copies move the home, it says so (`homeMoved`; the point of a day is taken from fifteen of its photos).
    static func everyPhotoTwice(_ library: Library, unsettled: Set<AssetID> = [], real: Bool = false) throws -> String? {
        let detection = detection(library)
        let difference = try detection.difference(after: .everyPhotoTwice, from: detection.baseline(), ignoring: unsettled)
        if difference.isEmpty { return nil }
        if real, try homeMoves(detection, after: .everyPhotoTwice) { return homeMoved }
        return "every photo twice: \(difference.gone.count) of \(difference.before) trips without both copies of their photos"
    }
}
