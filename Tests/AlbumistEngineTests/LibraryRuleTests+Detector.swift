import Foundation
import AlbumistCore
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

    // MARK: F2 midnight moves

    /// The same photos some hours later give the same trips (F2): where midnight falls must not decide whether there is a
    /// trip. Always one hour (Central Europe against UTC) and one of 2, 5, 7, 11, 17 or 23 hours for the seed. Whole days
    /// (R-M4) never move midnight. Fable found seed 188395 so (Z231, fixed with Z255): one hour later two trips were gone.
    static func hoursLater(_ library: Library, seed: Int) -> String? {
        var random = LibraryPropertyTests.random(seed, 0xA148_F002)
        let before = trips(library.assets)
        for hours in [1, [2, 5, 7, 11, 17, 23].randomElement(using: &random) ?? 2] {
            let later = trips(library.assets.map { asset in
                var asset = asset
                asset.creationDate = asset.creationDate?.addingTimeInterval(TimeInterval(hours) * 3_600)
                return asset
            })
            if later != before { return "\(hours) hours later: " + compare(before, later) }
        }
        return nil
    }

    // MARK: F13 another world, another library

    /// The world mirrored or turned, every distance the same, gives the same trips (F13 a). Home then lies south of the
    /// equator, in America or across the date line, which the libraries here never have. One of four for each seed.
    static func turnedWorld(_ library: Library, seed: Int) -> String? {
        var random = LibraryPropertyTests.random(seed, 0xA148_F13A)
        let variants: [(name: String, move: (GeoCoordinate) -> GeoCoordinate)] = [
            ("mirrored at the equator", { GeoCoordinate(latitude: -$0.latitude, longitude: $0.longitude) }),
            ("mirrored at the zero meridian", { GeoCoordinate(latitude: $0.latitude, longitude: -$0.longitude) }),
            ("turned 170° east", { GeoCoordinate(latitude: $0.latitude, longitude: wrapped($0.longitude + 170)) }),
            ("turned 95° west", { GeoCoordinate(latitude: $0.latitude, longitude: wrapped($0.longitude - 95)) }),
        ]
        let variant = variants[Int.random(in: 0..<variants.count, using: &random)]
        let moved = library.assets.map { asset in
            var asset = asset
            asset.location = asset.location.map(variant.move)
            return asset
        }
        let before = trips(library.assets), after = trips(moved)
        return before == after ? nil : variant.name + ": " + compare(before, after)
    }

    /// A longitude back into -180…180.
    static func wrapped(_ longitude: Double) -> Double {
        longitude > 180 ? longitude - 360 : (longitude < -180 ? longitude + 360 : longitude)
    }

    /// Another library made from this one, with the trips known beforehand (F13 b to d), one for each seed: one trip less
    /// leaves the other trips as they are; a photo from home on every day without a photo with a place takes no photo out
    /// of the trips and brings no everyday photo in; every photo twice puts both copies into the same trip.
    static func otherLibrary(_ library: Library, seed: Int) -> String? {
        var random = LibraryPropertyTests.random(seed, 0xA148_F13B)
        switch Int.random(in: 0..<3, using: &random) {
        case 0: return oneTripLess(library, random: &random)
        case 1: return moreAtHome(library)
        default: return everyPhotoTwice(library)
        }
    }

    /// One trip of the library taken away: every trip of the detection that had none of its photos stays as it was.
    static func oneTripLess(_ library: Library, random: inout RandomLibraryTests.Seeded) -> String? {
        guard let gone = library.trips.randomElement(using: &random) else { return nil }
        let removed = Set(gone.photos)
        let before = trips(library.assets), after = trips(library.assets.filter { !removed.contains($0.id) })
        let changed = before.filter { $0.isDisjoint(with: removed) }.subtracting(after)
        guard !changed.isEmpty else { return nil }
        return "without the trip from \(RandomLibraryTests.iso(gone.start)), \(changed.count) trips without its photos changed: "
            + compare(before, after)
    }

    /// A photo from home at six in the evening on every day without a photo with a place, between the first and the last
    /// everyday photo: no photo leaves the trips, and no everyday photo joins them.
    static func moreAtHome(_ library: Library) -> String? {
        let travelled = Set(library.trips.flatMap(\.photos))
        let everyday = library.assets.filter { $0.usableLocation != nil && !$0.isScreenshotLike && !travelled.contains($0.id) }
        let days = everyday.compactMap(\.creationDate)
        guard let home = everyday.first?.usableLocation, let first = days.min(), let last = days.max() else { return nil }
        let calendar = Fixture.calendar
        let busy = Set(library.assets.filter { $0.usableLocation != nil }.compactMap { $0.creationDate.map(calendar.startOfDay(for:)) })
        var extra: [AssetSnapshot] = []
        var day = calendar.startOfDay(for: first)
        while day <= last {
            if !busy.contains(day) {
                extra.append(AssetSnapshot(id: AssetID("a148-home-\(extra.count)"), kind: .image, subtypes: [],
                                           creationDate: day.addingTimeInterval(18 * 3_600), location: home, pixelWidth: 4_032,
                                           pixelHeight: 3_024, originalFilename: nil))
            }
            day = day.addingTimeInterval(86_400)
        }
        let before = trips(library.assets).reduce(into: Set<AssetID>()) { $0.formUnion($1) }
        let after = trips(library.assets + extra).reduce(into: Set<AssetID>()) { $0.formUnion($1) }
        let lost = before.subtracting(after), joined = after.subtracting(before).subtracting(travelled)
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

    /// Every photo twice, the copy with an id of its own: each trip holds both copies of its photos.
    static func everyPhotoTwice(_ library: Library) -> String? {
        let copy = { (id: AssetID) in AssetID(id.rawValue + "-copy") }
        let twice = library.assets + library.assets.map { asset in
            var asset = asset
            asset.id = copy(asset.id)
            return asset
        }
        let wanted = Set(trips(library.assets).map { $0.union($0.map(copy)) })
        let missing = wanted.subtracting(trips(twice))
        return missing.isEmpty ? nil : "every photo twice: \(missing.count) of \(wanted.count) trips without both copies of their photos"
    }
}
