import Foundation
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// `a137-result/1` (`producer: swift`, no constraints): trips are the visible trip suggestions with their first and
/// last day on the photos' own clocks; town albums the suggested albums of a town (`placeCollection` at the town level),
/// keyed by the library's own town name; month albums by the month most of their photos fall in; questions as
/// `shownQuestions`. What the app does not say here is `null`, never guessed.
extension WorldExportTests.Observed {
    func base(fixture: String) -> [String: Any] {
        let byID = Dictionary(facts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let trips = proposals.filter { $0.kind == .trip }.map { trip -> [String: Any] in
            let days = trip.assetIDs.map { byID[$0].flatMap(day) }
            let known = days.compactMap { $0 }
            let complete = known.count == days.count && !known.isEmpty
            return ["members": ids(trip.assetIDs), "start": complete ? known.min()! : NSNull(), "end": complete ? known.max()! : NSNull()]
        }
        let albums = townAlbums(), towns = albums.towns
        let months = monthAlbums(byID)
        return [
            "schema": "a137-result/1", "data_class": "synthetic", "producer": "swift", "fixture_sha256": fixture,
            "trips": trips,
            "city_albums": towns.keys.sorted().map { ["key": $0, "members": ids(towns[$0]!)] },
            "month_albums": months.keys.sorted().map { ["key": $0, "members": ids(months[$0]!)] },
            "questions": questionsJSON(), "counts": counts(trips: trips.count, towns: towns.count, months: months.count),
            "constraints": [Any](), "unknowns": unknowns(unnamedTowns: albums.unnamed, mergedTowns: albums.merged),
        ]
    }

    /// Town albums by the library's town name: the last part of the album's town key is the name the geocoder gave,
    /// as the app spells keys (`PlaceKey.normalize`).
    func townAlbums() -> WorldExportTests.TownAlbums {
        var names: [String: String] = [:]
        for city in Set(library.assets.compactMap { $0.location?.city }) { names[PlaceKey.normalize(city)] = city }
        var towns: [String: Set<AssetID>] = [:]
        var unnamed = 0, merged = 0
        for p in proposals {
            guard case .placeCollection(.locality) = p.kind else { continue }
            let found = p.placeKeys.lazy.filter { $0.level == .locality }
                .compactMap { $0.path.split(separator: "/").last.flatMap { names[String($0)] } }.first
            guard let town = found else { unnamed += 1; continue }
            if towns[town] != nil { merged += 1 }
            towns[town, default: []].formUnion(p.assetIDs)
        }
        return WorldExportTests.TownAlbums(towns: towns, unnamed: unnamed, merged: merged)
    }

    func monthAlbums(_ byID: [AssetID: AssetFacts]) -> [String: Set<AssetID>] {
        var months: [String: Set<AssetID>] = [:]
        for p in proposals {
            guard case .chronology(.month) = p.kind else { continue }
            let keys = p.assetIDs.compactMap { byID[$0].flatMap(day) }.map { String($0.prefix(7)) }
            let counted = Dictionary(grouping: keys, by: { $0 })
            if let key = counted.max(by: { ($0.value.count, $1.key) < ($1.value.count, $0.key) })?.key {
                months[key, default: []].formUnion(p.assetIDs)
            }
        }
        return months
    }

    func counts(trips: Int, towns: Int, months: Int) -> [String: Any] {
        let excluded = overridden(.excludeFromAnalysis)
        return [
            "assets": facts.count, "photos": facts.filter { $0.asset.kind == .image }.count,
            "videos": facts.filter { $0.asset.kind == .video }.count,
            "scoped_assets": facts.filter { scope.includes($0, calendar: Fixture.calendar) }.count,
            "excluded": excluded.count, "ignored": overridden(.ignoreAsset).subtracting(excluded).count,
            "ring_total": NSNull(), "ring_sorted": NSNull(), "ring_unsorted": NSNull(),
            "trip_count": trips, "city_album_count": towns, "month_album_count": months, "original_changes": NSNull(),
        ]
    }

    var scope: OrganizationScope { library.settings.scopeYear.map(OrganizationScope.year) ?? .all }

    func overridden(_ decision: UserOverride.Decision) -> Set<AssetID> {
        Set(overrides.compactMap { o -> AssetID? in
            guard o.decision == decision, case .asset(let id) = o.scope else { return nil }
            return id
        })
    }

    func unknowns(unnamedTowns: Int, mergedTowns: Int) -> [String] {
        var result = [
            "SWIFT_RING_COUNTS_NOT_COLLECTED_IN_V1", "SWIFT_ORIGINAL_CHANGES_NOT_MEASURED_ANALYSIS_ONLY",
            "SWIFT_TRIPS_ARE_VISIBLE_SUGGESTIONS_ONLY", "SWIFT_TOWN_KEYS_FROM_LIBRARY_NAMES", "SWIFT_DAYS_ON_THE_APPS_PLACE_CLOCKS",
        ]
        if unnamedTowns > 0 { result.append("SWIFT_TOWN_ALBUMS_WITHOUT_TOWN_KEY_\(unnamedTowns)") }
        if mergedTowns > 0 { result.append("SWIFT_TOWN_ALBUMS_SAME_KEY_MERGED_\(mergedTowns)") }
        return result.sorted()
    }
}

extension WorldExportTests {
    /// The app's town albums by the library's town name, and how many had no town key or shared one.
    struct TownAlbums {
        var towns: [String: Set<AssetID>]
        var unnamed: Int
        var merged: Int
    }
}
