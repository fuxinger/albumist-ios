import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Thousands of photos that share one second, because a tool gave all of them the same time (BEFUNDE Z801).
@Suite("Copies among many photos of one second")
struct SameShotOneSecondTests {
    static func photo(_ index: Int, _ latitude: Double, _ longitude: Double, seconds: Double = 0, width: Int = 4_032) -> AssetSnapshot {
        var library = LibraryBuilder()
        library.photo(at: Fixture.date("2024-06-03 12:00").addingTimeInterval(seconds), GeoCoordinate(latitude: latitude, longitude: longitude))
        var photo = library.assets[0]
        photo.id = AssetID("p\(index)")
        (photo.pixelWidth, photo.pixelHeight) = (width, width * 3 / 4)
        return photo
    }

    /// `SameShot.copies` as it was until 30.12.2026, word for word: what counts as one shot decides which trips become albums, so the faster
    /// way must find the very same copies.
    static func before(_ photos: [AssetSnapshot]) -> [AssetID: AssetID] {
        var first: [Int: Int] = [:], others: [Int: [Int]] = [:]
        var copies: [AssetID: AssetID] = [:], number: [AssetID: Int] = [:]
        for (index, photo) in photos.enumerated() where photo.usableLocation != nil {
            guard let second = photo.creationDate.map(SameShot.second(of:)) else { continue }
            guard let before = first[second] else {
                first[second] = index
                continue
            }
            let one = ([before] + (others[second] ?? [])).lazy.map { photos[$0] }.first { SameShot.isSame($0, photo) }
            if let one {
                copies[photo.id] = one.id
                if SameShot.isFullSecond(photo.creationDate ?? .distantPast) { number[one.id, default: 1] += 1 }
            } else { others[second, default: []].append(index) }
        }
        return number.values.contains { $0 > SameShot.mostInAFullSecond }
            ? copies.filter { number[$0.value, default: 1] <= SameShot.mostInAFullSecond } : copies
    }

    /// Places a few hundredths of an arc second apart, around the edges of the squares the photos are looked up by, on both sides of zero.
    @Test(arguments: 1...20) func theSameAsComparingAll(_ seed: UInt64) {
        var random = SeededRandom(seed: seed)
        let photos = (0..<400).map { index in
            let north = Double(Int.random(in: -14...14, using: &random)) * 0.000_005, east = Double(Int.random(in: -3...3, using: &random)) * 0.000_005
            let seconds = Double(Int.random(in: 0...2, using: &random)) * 0.5
            return Self.photo(index, seed.isMultiple(of: 2) ? north : 48.137_1 + north, 11.575_4 + east, seconds: seconds,
                              width: Bool.random(using: &random) ? 4_032 : 2_016)
        }
        let copies = SameShot.copies(in: photos)
        #expect(copies == Self.before(photos) && !copies.isEmpty)
    }

    /// Each compared with all before it, 30,000 take more than two minutes instead of a few seconds.
    @Test(.timeLimit(.minutes(1))) func thousandsAtPlacesOfTheirOwn() {
        let one = Self.photo(0, 40, 10)
        var photos = (0..<30_000).map { index in
            var photo = one
            photo.id = AssetID("p\(index)")
            photo.location = GeoCoordinate(latitude: 40 + Double(index % 200) * 0.01, longitude: 10 + Double(index / 200) * 0.01)
            return photo
        }
        photos[29_999].location = photos[7].location
        #expect(SameShot.copies(in: photos) == ["p29999": "p7"])
    }
}
