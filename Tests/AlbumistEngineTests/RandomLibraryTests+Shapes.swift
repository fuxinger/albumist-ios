import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// A148 G8 (Fable's generator gaps, `sortly-review/a148-fable/regel-luecken-r1.md`: „Größe“): the random libraries hold
/// about 260 to 6,000 photos, always with places and with photos at home. These shapes of a seed's library check the
/// seven rules where the generator never goes: no photos at all, no places at all, only screenshots, places only on the
/// trips, a few photos, and more photos than the usual limits of the filters (Prüfliste: über 3.000 und 10.000; 3,200
/// in every run, campaigns set `ALBUMIST_SHAPE_LARGE_PHOTOS=10500`). Without places or with only screenshots no trip can
/// be found, so the planned trips are left out of rule 3 there and no trip suggestion may appear.
extension RandomLibraryTests {
    enum Shape: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case empty, withoutPlaces, onlyScreenshots, placesOnlyOnTrips, few, large

        var testDescription: String { rawValue }

        /// Whether the app can know home from the photos alone, so that rule 3 (every trip is found) holds. Not when
        /// no photo at home has a place, and not in a library of four weeks with a photo at home every few days: there
        /// a holiday place has as many photo days as home, and only the user's answer to „Dein Zuhause?“ (A154) tells
        /// them apart (on 8 libraries 6 and 1 of them lost trips; the same class as the three border cases of A148 part 5).
        var homeIsKnown: Bool { self != .placesOnlyOnTrips && self != .few }
    }

    /// One library per shape in every run; campaigns check more (`ALBUMIST_SHAPE_FIRST_SEED=2001 ALBUMIST_SHAPE_SEEDS=100`).
    static let shapeSeeds: [Int] = {
        let environment = ProcessInfo.processInfo.environment
        let count = environment["ALBUMIST_SHAPE_SEEDS"].flatMap(Int.init) ?? 1
        let first = environment["ALBUMIST_SHAPE_FIRST_SEED"].flatMap(Int.init) ?? 1
        return Array(first..<(first + count))
    }()

    /// At least this many photos in the large shape.
    static let largePhotos = ProcessInfo.processInfo.environment["ALBUMIST_SHAPE_LARGE_PHOTOS"].flatMap(Int.init) ?? 3_200

    /// The library of a seed in a shape.
    static func shaped(_ library: Library, _ shape: Shape, seed: Int) -> Library {
        var shaped = library
        shaped.description = "\(library.description), shape \(shape.rawValue)"
        func keep(_ ids: Set<AssetID>) {
            shaped.assets = library.assets.filter { ids.contains($0.id) }
            shaped.trips = library.trips.filter { Set($0.photos).isSubset(of: ids) }
            shaped.albums = library.albums.map { album in
                var album = album
                album.assetIDs.formIntersection(ids)
                return album
            }
        }
        switch shape {
        case .empty:
            keep([])
        case .withoutPlaces:
            shaped.assets = library.assets.map { asset in
                var asset = asset
                asset.location = nil
                return asset
            }
            shaped.trips = []
        case .onlyScreenshots:
            // As on the iPhone: a screenshot has no place.
            shaped.assets = library.assets.map { asset in
                var asset = asset
                asset.subtypes.insert(.screenshot)
                asset.location = nil
                return asset
            }
            shaped.trips = []
        case .placesOnlyOnTrips:
            let travelled = Set(library.trips.flatMap(\.photos))
            shaped.assets = library.assets.map { asset in
                var asset = asset
                if !travelled.contains(asset.id) { asset.location = nil }
                return asset
            }
        case .few:
            // Four weeks around one of the trips (a week before it): a library that has just begun.
            var random = Seeded(state: UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 ^ 0xA148_0008)
            guard let anchor = library.trips.randomElement(using: &random)?.start ?? library.assets.compactMap(\.creationDate).min() else {
                break
            }
            let from = anchor.addingTimeInterval(-7 * 86_400), to = anchor.addingTimeInterval(21 * 86_400)
            keep(Set(library.assets.filter { $0.creationDate.map { $0 >= from && $0 < to } ?? false }.map(\.id)))
        case .large:
            shaped = enlarged(library, to: largePhotos)
            shaped.description = "\(library.description), shape large (\(shaped.assets.count) photos)"
        }
        return shaped
    }

    /// Every photo again and again, 20 seconds apart (no burst: each counts as a shot of its own), until the library
    /// holds `count` photos; the trips hold the copies of their photos, the user's albums only the first ones.
    static func enlarged(_ library: Library, to count: Int) -> Library {
        guard !library.assets.isEmpty else { return library }
        let copies = max(0, (count + library.assets.count - 1) / library.assets.count - 1)
        var larger = library
        larger.assets = library.assets.flatMap { asset in
            [asset] + stride(from: 1, through: copies, by: 1).map { copy in
                var again = asset
                again.id = AssetID("\(asset.id.rawValue)-c\(copy)")
                again.creationDate = asset.creationDate?.addingTimeInterval(TimeInterval(20 * copy))
                return again
            }
        }
        larger.trips = library.trips.map { trip in
            var trip = trip
            trip.photos = trip.photos.flatMap { id in [id] + stride(from: 1, through: copies, by: 1).map { AssetID("\(id.rawValue)-c\($0)") } }
            return trip
        }
        return larger
    }

    @Test(arguments: shapeSeeds, Shape.allCases)
    func everyRuleHoldsForEveryShape(seed: Int, shape: Shape) async throws {
        let library = Self.shaped(Self.library(seed: seed), shape, seed: seed)
        let snapshot = try await everyRuleHolds(library, findsEveryTrip: shape.homeIsKnown)
        let note = Comment(rawValue: library.description)
        switch shape {
        case .empty:
            #expect(snapshot.proposals.isEmpty, note)
        case .withoutPlaces:
            #expect(snapshot.proposals.allSatisfy { $0.kind != .trip }, note)
        case .onlyScreenshots:
            #expect(snapshot.proposals.allSatisfy { $0.kind != .trip && $0.placeKeys.isEmpty }, note)
        case .placesOnlyOnTrips, .few, .large:
            break
        }
    }
}
