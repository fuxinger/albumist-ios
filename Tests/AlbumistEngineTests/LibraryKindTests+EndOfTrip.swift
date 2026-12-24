import Foundation
@testable import AlbumistCore
import AlbumistTestSupport

/// K3: the trip is there as soon as it is over. Many open the app on the way home, before the first photo there, and every
/// library of this suite went on for weeks after its last trip: nothing checked it (Z466, 23.12.2026).
extension LibraryKindTests {
    /// Cuts the library after the last photo of each planned trip of ten photos or more far from home: at least 80 % of them are
    /// in a trip (as K1). Only where nobody would take the place for home: in the four months up to then the user took photos at
    /// home on more days than everywhere else together, and the library is older than that.
    static func everyTripIsThereAtItsEnd(_ library: Library, in scene: Scene) -> String? {
        let window: TimeInterval = 120 * 86_400
        let dated = library.assets.compactMap { asset in
            asset.creationDate.flatMap { date in asset.location.map { (id: asset.id, date: date, place: $0) } }
        }.filter { !scene.unsettled.contains($0.id) }.sorted { $0.date < $1.date }
        guard let first = dated.first?.date else { return nil }
        for trip in library.trips {
            let photos = Set(trip.photos), home = scene.moved.map { trip.start >= $0.day ? $0.home.place : scene.home.place } ?? scene.home.place
            let away = dated.filter { photos.contains($0.id) && GeoMath.distance($0.place, home) > 60_000 }
            guard away.count >= 10, let start = away.first?.date, let end = away.last?.date, start.timeIntervalSince(first) > window else { continue }
            let recent = dated.filter { $0.date <= end && $0.date > start.addingTimeInterval(-window) }
            let days = Dictionary(grouping: recent) { Fixture.calendar.startOfDay(for: $0.date) }.values
            let atHome = days.filter { $0.contains { GeoMath.distance($0.place, home) < 20_000 } }.count
            guard atHome > days.count - atHome else { continue }
            let found = LibraryRuleTests.trips(library.assets.filter { ($0.creationDate ?? .distantFuture) <= end })
            let held = found.reduce(into: Set<AssetID>()) { $0.formUnion($1) }
            let kept = away.filter { held.contains($0.id) }.count
            if kept * 5 < away.count * 4 {
                return "right after the trip from \(RandomLibraryTests.iso(trip.start)) (\(trip.days) days, \(away.count) photos away) only \(kept) of "
                    + "them are in a trip; days with photos in the four months before: \(atHome) at home, \(days.count - atHome) elsewhere"
            }
        }
        return nil
    }
}
