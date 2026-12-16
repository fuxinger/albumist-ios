import Foundation
import Testing
import AlbumistCore
import AlbumistTestSupport

/// The offline map gives all photos of one 100 m cell the same answer, whichever of them is looked up first (Z229).
///
/// Seed 175182 of the random libraries: the map's answer was kept per 100 m cell, from the photo looked up first. In the
/// first run that was a photo sure of its region; the next run, for the same photos still waiting for their towns, looked
/// up first the photo nearest the middle of the photos in its online cell, which lies within the border margin. 45 photos
/// of a trip lost their region, the trip was named after its country, and the album of the two trips to that region was
/// gone.
@Suite("Place resolution: one map answer per cell (Z229)")
struct PlaceCellTests {
    /// The latitude step of the 100 m cells (`GeoCell`) and the cell the photos lie in.
    static let step = 100 / GeoMath.metersPerDegreeLatitude
    static let cell = (11.0 / step).rounded(.down)
    /// The border between the made-up country's two regions: the map's border margin (1,500 m) south of it runs through
    /// the cell, 30 % up from its southern edge. A photo below that line is sure of its region, one above is not.
    static let border = (cell + 0.3) * step + 1_500 / GeoMath.metersPerDegreeLatitude

    static func photo(_ id: String, at share: Double) -> PlaceResolutionService.Request {
        .init(assetID: AssetID(id), coordinate: GeoCoordinate(latitude: (cell + share) * step, longitude: -29), priority: 10)
    }

    /// One photo sure of its region first, two closer to the border after it (they are nearer the photos' middle).
    static let photos = [photo("sure", at: 0.1), photo("near-1", at: 0.9), photo("near-2", at: 0.9)]

    /// A map ("SWM1", as `OfflineWorldMap` reads it) of one made-up country in the open sea (latitude 10 to 12,
    /// longitude -30 to -28) with a region south and one north of `border`. No real place.
    static func map() throws -> OfflineWorldMap {
        let scale = 10_000_000.0
        func scaled(_ degrees: Double) -> Int { Int((degrees * scale).rounded()) }
        var map = MapBytes()
        let names = ["XT", "Testland", "XT-S", "Südregion", "XT-N", "Nordregion"]
        map.int(1, bytes: 2); map.int(0, bytes: 2); map.int(Int(scale), bytes: 4); map.int(names.count, bytes: 4)
        for name in names { map.int(name.utf8.count, bytes: 2); map.bytes += Array(name.utf8) }
        map.int(3, bytes: 4)
        var offsets: [Int] = []
        for (index, lats) in [[10, 12], [10, border], [border, 12]].enumerated() {
            let box = [scaled(lats[0]), scaled(-30), scaled(lats[1]), scaled(-28)]
            // The country first (level 0, no parent), then its regions (level 1, parent 0); one ring each, its box.
            map.int(min(index, 1), bytes: 1); map.int(0, bytes: 3); map.int(min(index, 1) - 1, bytes: 4)
            for name in [2 * index, 2 * index + 1, 2 * index + 1] { map.int(name, bytes: 4) }
            for value in box { map.int(value, bytes: 4) }
            map.int(index, bytes: 4); map.int(1, bytes: 4)
            offsets.append(map.points.count)
            var last = [0, 0]
            for corner in [[box[0], box[1]], [box[0], box[3]], [box[2], box[3]], [box[2], box[1]]] {
                map.point(corner[0] - last[0]); map.point(corner[1] - last[1])
                last = corner
            }
        }
        map.int(offsets.count, bytes: 4)
        for offset in offsets { map.int(offset, bytes: 4); map.int(4, bytes: 4) }
        map.int(map.points.count, bytes: 4)
        return try OfflineWorldMap(data: Data(map.bytes + map.points))
    }

    func service(_ map: OfflineWorldMap, cache: MemoryPlaceCache = MemoryPlaceCache()) -> PlaceResolutionService {
        PlaceResolutionService(map: map, geocoder: FakeGeocoder(), cache: cache,
                               policy: PlaceResolutionPolicy(deepestLevel: .locality, onlineAllowed: true, language: .german),
                               throttle: .apple, time: ManualTime().source)
    }

    /// The photos straddle the line: the first sure of its region on its own, the others not, all in one cell.
    @Test func thePhotosStraddleTheBorderMargin() throws {
        let map = try Self.map()
        let cells = Set(Self.photos.map { GeoCell($0.coordinate, sizeMeters: 100) })
        #expect(cells.count == 1)
        #expect(Self.photos.map { map.lookup($0.coordinate).regionIsCertain } == [true, false, false])
        #expect(map.lookup(Self.photos[0].coordinate).region?.nameDE == "Südregion")
    }

    /// Z229: the photos got country and region from the map in the first run and wait for their towns (the lookup's
    /// country was not theirs), so the next run asks for them again, as `AnalysisPipeline.resolvePlaces` does. Their
    /// regions must stay as they are.
    @Test func aSecondRunGivesThePhotosOfACellTheSameRegion() async throws {
        let map = try Self.map()
        let cache = MemoryPlaceCache()
        let first = ResultCollector()
        _ = try await service(map, cache: cache).resolve(Self.photos) { await first.add($0) }
        let stored = await first.places
        #expect(stored.count == 3 && stored.values.allSatisfy { $0.precisionMeters == nil && $0.components.isoCountryCode == "XT" })
        let again = Self.photos.map { photo in
            PlaceResolutionService.Request(assetID: photo.assetID, coordinate: photo.coordinate, priority: photo.priority,
                                           hasTown: false, hasCountry: stored[photo.assetID] != nil)
        }
        let second = ResultCollector()
        _ = try await service(map, cache: cache).resolve(again) { await second.add($0) }
        let after = stored.merging(await second.places) { $1 }
        let regions = { (places: [AssetID: ResolvedPlace]) in places.mapValues { $0.components.administrativeArea ?? "none" } }
        #expect(regions(after) == regions(stored), "first run \(regions(stored)), second \(regions(after))")
    }

    /// Which photo of a cell comes first decides nothing: the same photos in the other order get the same places.
    @Test func theOrderOfThePhotosDecidesNothing() async throws {
        let map = try Self.map()
        let forward = ResultCollector(), backward = ResultCollector()
        _ = try await service(map).resolve(Self.photos) { await forward.add($0) }
        _ = try await service(map).resolve(Self.photos.reversed()) { await backward.add($0) }
        let one = await forward.places.mapValues(\.components), other = await backward.places.mapValues(\.components)
        #expect(one.count == 3)
        #expect(one == other, "in order \(one.mapValues { $0.administrativeArea ?? "none" }), reversed \(other.mapValues { $0.administrativeArea ?? "none" })")
    }

    /// The rule itself: the middle of the cell decides. The test cell's middle lies in the border margin, so none of its
    /// photos gets a region from the map, not even the one sure of it on its own; a cell wholly south of the margin keeps
    /// „Südregion“ in both runs and in either order (Fable round 1, K1).
    @Test func theMiddleOfTheCellDecides() async throws {
        let map = try Self.map()
        let regions = { (places: [AssetID: ResolvedPlace]) in places.mapValues { $0.components.administrativeArea ?? "none" } }
        let inTheMargin = ResultCollector()
        _ = try await service(map).resolve(Self.photos) { await inTheMargin.add($0) }
        let marginPlaces = await inTheMargin.places
        #expect(marginPlaces.count == 3 && Set(regions(marginPlaces).values) == ["none"])

        let south = [Self.photo("south-1", at: -1.9), Self.photo("south-2", at: -1.5), Self.photo("south-3", at: -1.1)]
        #expect(Set(south.map { GeoCell($0.coordinate, sizeMeters: 100) }).count == 1)
        #expect(south.allSatisfy { map.lookup($0.coordinate).regionIsCertain })
        let cache = MemoryPlaceCache()
        let first = ResultCollector(), backward = ResultCollector()
        _ = try await service(map, cache: cache).resolve(south) { await first.add($0) }
        _ = try await service(map).resolve(south.reversed()) { await backward.add($0) }
        let stored = await first.places
        let again = south.map { photo in
            PlaceResolutionService.Request(assetID: photo.assetID, coordinate: photo.coordinate, priority: photo.priority,
                                           hasTown: false, hasCountry: stored[photo.assetID] != nil)
        }
        let second = ResultCollector()
        _ = try await service(map, cache: cache).resolve(again) { await second.add($0) }
        let afterSecond = stored.merging(await second.places) { $1 }
        let reversed = await backward.places
        let southRegion = Dictionary(uniqueKeysWithValues: south.map { ($0.assetID, "Südregion") })
        #expect(regions(stored) == southRegion)
        #expect(regions(afterSecond) == southRegion)
        #expect(regions(reversed) == southRegion)
    }
}

/// The middle of a cell lies in that cell, at most half its diagonal from every point of it, also at the poles, at the
/// date line and at zero, so every photo of a cell gets the map's answer for a point of its own cell (Z229, Fable round
/// 1, M1).
@Suite("Map cells: the middle of a cell lies in it")
struct GeoCellCenterTests {
    /// Fixed edge points, exact multiples of both steps, and a fixed pseudo-random sample of the whole globe.
    static func points(sizeMeters: Double) -> [GeoCoordinate] {
        let latStep = sizeMeters / GeoMath.metersPerDegreeLatitude
        let latitudes = [-90, -89.999_5, -45.123_456, -1e-9, 0, 1e-9, 11, 47.376_9, 89.999_5, 90, 37 * latStep, -37 * latStep]
        let longitudes = [-180, -179.999_99, -1e-9, 0, 1e-9, 8.541_7, 179.999_99, 180]
        var points = latitudes.flatMap { latitude in longitudes.map { GeoCoordinate(latitude: latitude, longitude: $0) } }
        for band in [-80_000, -3, 0, 2, 52_000] where abs(Double(band) * latStep) < 90 {
            let bandLat = (Double(band) + 0.5) * latStep
            let lonStep = latStep / max(cos(bandLat * .pi / 180), 0.01)
            for step in [-7, -1, 0, 1, 7] {
                points.append(GeoCoordinate(latitude: Double(band) * latStep, longitude: Double(step) * lonStep))
            }
        }
        var state: UInt64 = 175_182
        func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(UInt64(1) << 53)
        }
        for _ in 0..<2_000 { points.append(GeoCoordinate(latitude: next() * 180 - 90, longitude: next() * 360 - 180)) }
        return points
    }

    @Test(arguments: [100.0, 5_000.0])
    func theMiddleLiesInItsCell(sizeMeters: Double) {
        for point in Self.points(sizeMeters: sizeMeters) {
            let cell = GeoCell(point, sizeMeters: sizeMeters)
            #expect(GeoCell(cell.center, sizeMeters: sizeMeters) == cell, "\(point.latitude), \(point.longitude)")
            #expect(GeoMath.distance(point, cell.center) <= 0.71 * sizeMeters, "\(point.latitude), \(point.longitude)")
        }
    }
}

/// The bytes of a made-up map, as `OfflineWorldMap` reads them: numbers little-endian, the points of the rings as
/// zigzag varints, each the step from the point before.
private struct MapBytes {
    var bytes = Array("SWM1".utf8)
    var points: [UInt8] = []

    mutating func int(_ value: Int, bytes count: Int) {
        for i in 0..<count { bytes.append(UInt8(truncatingIfNeeded: value >> (8 * i))) }
    }

    mutating func point(_ value: Int) {
        var n = UInt64(bitPattern: Int64(value) << 1 ^ Int64(value) >> 63)
        while n >= 0x80 {
            points.append(UInt8(n & 0x7F) | 0x80)
            n >>= 7
        }
        points.append(UInt8(n))
    }
}
