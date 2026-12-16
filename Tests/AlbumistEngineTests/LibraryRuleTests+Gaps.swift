import Foundation
import AlbumistCore
import AlbumistTestSupport

/// A148: rules for what the random libraries never meet on their own, found by the mutation probe on the Oracle server
/// (run 49739491102, 16.12.2026: the random suites caught 3 of 9 mutants). Their trips always have far more than five
/// photos with a place, so a trip from four photos (M01) or one only from six (M02) stayed green; and no library has a
/// confirmed home, so an analysis that passes over it (M06) stayed green. Each rule adds the missing case to a random
/// library and keeps to what the app does today: the trip detection needs five photos with a place
/// (`TripDetector.Configuration.minPhotos`), and the home the user confirmed is home from the day it holds.
extension LibraryRuleTests {
    // MARK: F14 five photos far away

    /// Four photos with a place on one quiet day, 500 km from home and far from every other photo, make no trip and
    /// change none; a fifth one an hour later makes exactly one more trip of these five (F14). Quiet means no photo of
    /// a trip within four days. The day and the direction are the seed's.
    static func fiveShots(_ library: Library, seed: Int) -> String? {
        var random = LibraryPropertyTests.random(seed, 0xA148_F014)
        guard let (day, place) = quietDayFarAway(library, random: &random) else { return nil }
        let shots = (0..<5).map { index in
            AssetSnapshot(id: AssetID("a148-f14-\(index)"), kind: .image, subtypes: [],
                          creationDate: day.addingTimeInterval(TimeInterval(8 + index) * 3_600), location: place, pixelWidth: 4_032,
                          pixelHeight: 3_024, originalFilename: nil)
        }
        let when = "on \(RandomLibraryTests.iso(day)) 500 km from home"
        let before = trips(library.assets), four = trips(library.assets + shots.prefix(4))
        if four != before { return "4 photos \(when): " + compare(before, four) }
        let wanted = before.union([Set(shots.map(\.id))]), five = trips(library.assets + shots)
        return five == wanted ? nil : "5 photos \(when), wanted first, found second: " + compare(wanted, five)
    }

    /// A day without a photo of a trip four days before or after, and a place 500 km from home that lies more than
    /// 150 km from every photo of the library; nil when the library has no photo from home or no such place.
    static func quietDayFarAway(_ library: Library, random: inout RandomLibraryTests.Seeded) -> (Date, GeoCoordinate)? {
        let calendar = Fixture.calendar
        let travelled = Set(library.trips.flatMap(\.photos))
        let located = library.assets.filter { $0.usableLocation != nil && !$0.isScreenshotLike }
        guard let home = located.first(where: { !travelled.contains($0.id) })?.usableLocation else { return nil }
        let tripDays = Set(library.assets.filter { travelled.contains($0.id) }.compactMap { $0.creationDate.map(calendar.startOfDay(for:)) })
        let quiet = (0..<1_000).map { RandomLibraryTests.day("2023-06-15", plus: $0) }.filter { day in
            !(-4...4).contains { tripDays.contains(day.addingTimeInterval(TimeInterval($0) * 86_400)) }
        }
        guard let day = quiet.randomElement(using: &random) else { return nil }
        let start = Double(Int.random(in: 0..<12, using: &random) * 30)
        for turn in stride(from: 0.0, to: 360, by: 30) {
            let place = RandomLibraryTests.offset(home, km: 500, bearing: (start + turn).truncatingRemainder(dividingBy: 360))
            if located.allSatisfy({ GeoMath.distance($0.usableLocation ?? place, place) > 150_000 }) { return (day, place) }
        }
        return nil
    }

    // MARK: F15 a confirmed home

    /// The destination of one trip confirmed as home from the first day of the library: every photo with a place
    /// within 20 km of it is at home and in no trip (F15). The home radius is 30 km
    /// (`TripDetector.Configuration.homeRadiusMeters`), so 20 km leaves room. One trip for each seed.
    static func confirmedHome(_ library: Library, seed: Int) -> String? {
        var random = LibraryPropertyTests.random(seed, 0xA148_F015)
        let located = library.assets.filter { $0.usableLocation != nil && !$0.isScreenshotLike }
        guard let trip = library.trips.randomElement(using: &random),
              let first = located.compactMap(\.creationDate).min() else { return nil }
        let home = HomeSettings(mode: .confirmed, confirmed: HomePlace(center: trip.destination, components: nil),
                                confirmedFrom: Fixture.calendar.startOfDay(for: first))
        let analysis = TripDetector(calendar: Fixture.calendar).analyse(in: library.assets, home: home)
        let near = Set(located.filter { GeoMath.distance($0.usableLocation ?? trip.destination, trip.destination) <= 20_000 }.map(\.id))
        let inTrips = near.intersection(analysis.trips.flatMap(\.geotaggedAssetIDs))
        let away = near.subtracting(analysis.atHome)
        guard !inTrips.isEmpty || !away.isEmpty else { return nil }
        return "home confirmed at the destination of the trip from \(RandomLibraryTests.iso(trip.start)): of \(near.count) photos "
            + "within 20 km, \(away.count) are not at home and \(inTrips.count) are in a trip"
    }
}
