import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Whole lives with the day the app is opened: the last day of a holiday, the first photo at home, a week and weeks later (BEFUNDE Z466,
/// Z465, Z497, Z498). The expected trips and home were written on 24.12.2026 by an agent that saw neither the code nor its results, from
/// Fuchs' decisions and the rules alone (E30-51): `Fixtures/TripsOnTheWay/expected-v1.json`, 34 lives, 141 days.
@Suite("Trips on the way home, expected cases (Z466)")
struct TripsOnTheWayCasesTests {
    struct File: Decodable { let places: [String: [Double]], cases: [Life] }
    struct Life: Decodable { let id: String, stays: [Stay], looks: [Look] }
    struct Stay: Decodable { let place, from, to: String, every, photos, hour: Int, home: Bool }
    /// What is there on the day `until`: the trips by the numbers of their stays, and the home. `accepted`: right would be this, but
    /// E30-91 R10 takes another answer. `conflict`: Fuchs' decision asks for the last trip at once, our rule that nothing is guessed
    /// about a library that begins at that place shows it after the return (docs/KNOWN_LIMITATIONS.md).
    struct Look: Decodable { let until: String, trips: [[Int]], home, confirmed, conflict: String?, accepted: Bool? }
    /// A photo with the number of its stay and the day it stands for in the file.
    struct Photo { let asset: AssetSnapshot, stay: Int, day: String }

    /// Days that are not as expected yet, with their finding and the clocks. Once fixed, the test turns red here ("known issue was not
    /// recorded"): the fix takes the entry out.
    static let open: [String: (finding: String, clocks: [Int])] = [
        // The last trip, in a town of an earlier holiday, comes only with the first photo at home (Z466, docs/KNOWN_LIMITATIONS.md).
        "Z466-01 2025-09-16": ("Z466", clocks), "Z466-01 2025-09-17": ("Z466", clocks), "Z466-07 2025-08-27": ("Z466", clocks),
        "Z466-07 2025-09-02": ("Z466", clocks), "Z466-07 2025-09-03": ("Z466", clocks), "Z466-08 2025-06-21": ("Z466", clocks),
        "Z466-09 2025-04-23": ("Z466", clocks), "Z466-10 2025-09-06": ("Z466", clocks), "Z466-13 2025-08-23": ("Z466", clocks),
        "Z466-13 2025-08-24": ("Z466", clocks), "Z466-14 2025-06-08": ("Z466", [11]), "Z466-14 2025-07-06": ("Z466", [0, 5, 17]),
        "Z466-14 2025-07-07": ("Z466", [0, 5, 17]), "Z466-17 2025-08-27": ("Z466", [11]), "Z466-17 2025-08-28": ("Z466", [11]),
        // A holiday in the town the user moved to later is gone once they live there.
        "Z466-10 2025-10-02": ("Z283", clocks), "Z466-10 2025-11-22": ("Z283", clocks),
        // The old town is still called home after a move.
        "Z466-13 2025-06-14": ("Z534", clocks), "Z497-05 2025-08-12": ("Z534", clocks), "Z497-05 2025-09-06": ("Z534", clocks),
        "Z497-05 2025-09-13": ("Z534", clocks), "Z497-06 2025-07-15": ("Z534", clocks),
    ]
    /// Hours added to every photo: where midnight falls must not decide.
    static let clocks = [0, 5, 11, 17]

    static func file() throws -> File {
        let folder = try #require(Bundle.module.resourceURL).appendingPathComponent("Fixtures/TripsOnTheWay", isDirectory: true)
        return try JSONDecoder().decode(File.self, from: Data(contentsOf: folder.appendingPathComponent("expected-v1.json")))
    }

    /// The photos of a life with the number of their stay, in time order. On a day of a stay away there are none at home.
    static func photos(_ life: Life, places: [String: GeoCoordinate], clock: Int) -> [Photo] {
        let days = life.stays.map { stay in
            stride(from: Fixture.date(stay.from), through: Fixture.date(stay.to), by: Double(stay.every) * 86_400).map(RandomLibraryTests.iso)
        }
        let away = life.stays.filter { !$0.home }
        var made: [Photo] = []
        var lib = LibraryBuilder()
        for (number, stay) in life.stays.enumerated() {
            for day in days[number] where !stay.home || !away.contains(where: { $0.from <= day && day <= $0.to }) {
                for photo in 0..<stay.photos {
                    let date = Fixture.date(day).addingTimeInterval(Double(stay.hour + clock) * 3_600 + Double(photo) * 1_500)
                    _ = lib.photo(at: date, places[stay.place]!)
                    made.append(Photo(asset: lib.assets.last!, stay: number, day: day))
                }
            }
        }
        return made.sorted { ($0.asset.creationDate!, $0.asset.id) < ($1.asset.creationDate!, $1.asset.id) }
    }

    @Test(arguments: clocks)
    func everyTripIsThereWhenItShouldBe(clock: Int) throws {
        let file = try Self.file()
        let places = file.places.mapValues { GeoCoordinate(latitude: $0[0], longitude: $0[1]) }
        var binding = 0
        for life in file.cases {
            let photos = Self.photos(life, places: places, clock: clock)
            for look in life.looks where look.accepted != true {
                binding += 1
                let wrong = Self.wrong(look, of: life, in: photos.filter { $0.day <= look.until }, places: places), name = "\(life.id) \(look.until)"
                if let known = Self.open[name], known.clocks.contains(clock) {
                    withKnownIssue("\(known.finding), open") { #expect(wrong == nil, "\(name)") }
                } else {
                    #expect(wrong == nil, "\(name), \(clock) hours later")
                }
            }
        }
        #expect(file.cases.count == 34 && binding == 135)
    }

    /// What is not as expected on that day, nil when all is.
    static func wrong(_ look: Look, of life: Life, in photos: [Photo], places: [String: GeoCoordinate]) -> String? {
        let home = look.confirmed.map { HomeSettings(mode: .confirmed, confirmed: HomePlace(center: places[$0]!, components: nil)) } ?? HomeSettings()
        let found = TripDetector(calendar: Fixture.calendar).analyse(in: photos.map(\.asset), home: home)
        let trips = Set(found.trips.map { Set($0.geotaggedAssetIDs) })
        func photosOf(_ stays: [Int]) -> Set<AssetID> { Set(photos.filter { stays.contains($0.stay) }.map(\.asset.id)) }
        guard Set(look.trips.map(photosOf)) == trips else {
            let stays = found.trips.map { trip in Set(photos.filter { trip.geotaggedAssetIDs.contains($0.asset.id) }.map(\.stay)).sorted() }
            return "trips of the stays \(stays) instead of \(look.trips)"
        }
        guard look.confirmed == nil, let place = look.home else { return nil }
        let nearest = found.detectedHome.flatMap { home in
            places.min { GeoMath.distance($0.value, home.center) < GeoMath.distance($1.value, home.center) }?.key
        }
        return nearest == place ? nil : "home \(nearest ?? "none") instead of \(place)"
    }

    // MARK: The rarest lives

    /// Lives the campaigns found among thousands, where home by the photos alone is not enough: the library begins four weeks before a
    /// journey of six (Z465), few photos at home and a holiday in the town next to the one before (Z497), three days at home between two
    /// holidays in one town (Z498). A known limit (docs/KNOWN_LIMITATIONS.md); once home is confirmed, every photo of the trips is in a
    /// trip and none of everyday life, wherever midnight falls.
    @Test(arguments: [LibraryKindTests.Case(kind: .long, seed: 1278), .init(kind: .sparse, seed: 4978), .init(kind: .sparse, seed: 4882),
                      .init(kind: .sparse, seed: 4622)])
    func theRarestLivesAreRightWithTheHomeConfirmed(one: LibraryKindTests.Case) {
        let scene = LibraryKindTests.scene(one.kind, seed: one.seed), library = scene.library
        let located = Set(library.assets.filter { $0.usableLocation != nil && $0.creationDate != nil && !$0.isScreenshotLike }.map(\.id))
        let travelled = Set(library.trips.flatMap(\.photos)).intersection(located), everyday = located.subtracting(travelled).subtracting(scene.unsettled)
        let confirmed = HomeSettings(mode: .confirmed, confirmed: HomePlace(center: scene.home.place, components: scene.home.components))
        func wrong(_ home: HomeSettings) -> [Int] {
            [0, 1, 11, 19, 23].map { hours in
                let assets = library.assets.map { asset in
                    var asset = asset
                    asset.creationDate = asset.creationDate?.addingTimeInterval(Double(hours) * 3_600)
                    return asset
                }
                let found = TripDetector(calendar: Fixture.calendar).analyse(in: assets, home: home).trips
                let trips = found.reduce(into: Set<AssetID>()) { $0.formUnion($1.geotaggedAssetIDs) }
                return travelled.subtracting(trips).count + everyday.intersection(trips).count
            }
        }
        #expect(wrong(confirmed).allSatisfy { $0 == 0 })
        withKnownIssue("Z465, Z497, Z498, open") { #expect(wrong(HomeSettings()).allSatisfy { $0 == 0 }) }
    }
}
