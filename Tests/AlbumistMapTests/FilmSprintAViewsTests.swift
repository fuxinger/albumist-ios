import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

struct FilmSprintAViewsTests {
    // MARK: - A6 (CityDayFilm Reduce Motion & Diagnostic Parts)

    @Test
    func cityDayFilmWithCalmDisablesMotionAndReportsDiagnosticParts() throws {
        let zone = try #require(TimeZone(secondsFromGMT: 3_600))
        let base = Date(timeIntervalSince1970: 1_558_162_800) // 2019-05-18 07:00 UTC (08:00 local)
        let photos: [CityDayFilm.Photo] = [
            CityDayFilm.Photo(taken: base, zone: zone,
                              location: GeoCoordinate(latitude: 38.7110, longitude: -9.1360), rank: 1),
            CityDayFilm.Photo(taken: base.addingTimeInterval(3_600), zone: zone,
                              location: GeoCoordinate(latitude: 38.7145, longitude: -9.1405), rank: 2),
            CityDayFilm.Photo(taken: base.addingTimeInterval(18_000), zone: zone,
                              location: GeoCoordinate(latitude: 38.7090, longitude: -9.1425), rank: 0),
            CityDayFilm.Photo(taken: base.addingTimeInterval(43_200), zone: zone,
                              location: GeoCoordinate(latitude: 38.7165, longitude: -9.1310), rank: 3),
        ]

        let lively = try #require(CityDayFilm(photos: photos, calm: false))
        #expect(!lively.calm)
        #expect(lively.mapStart != lively.region)
        #expect(lively.change == 0.4)

        let calm = lively.withCalm(true)
        #expect(calm.calm)
        #expect(calm.scenes == lively.scenes)
        #expect(calm.mapStart == calm.region)
        #expect(calm.change == 0.8)

        var sample = 0.0
        while sample <= calm.length {
            let frame = calm.frame(at: sample)
            for layer in frame.photos {
                #expect(layer.rise == 0)
            }
            if frame.map > 0 {
                #expect(frame.mapSettled == 1)
            }
            if frame.page > 0 {
                #expect(frame.pageSettled == 1)
            }
            sample += 0.25
        }

        #expect(calm.part(at: 1.0) == .intro)
        #expect(calm.part(at: 4.0) == .flight)
        #expect(calm.part(at: 8.0) == .photo)
        #expect(calm.part(at: calm.length) == .ending)
    }

    // MARK: - A9 (Two-Tier Coarse Anchor Support Grid)

    @Test
    func anchorIndicesKeepEndpointsAllViasAndInterpolateCleanly() throws {
        let florence = GeoCoordinate(latitude: 43.7696, longitude: 11.2558)
        let lucca = GeoCoordinate(latitude: 43.8429, longitude: 10.5027)
        let pisa = GeoCoordinate(latitude: 43.7228, longitude: 10.4017)
        let siena = GeoCoordinate(latitude: 43.3188, longitude: 11.3308)

        let route = FilmRoute([florence, siena], vias: [[lucca, pisa]])
        let leg = try #require(route.legs.first)
        let denseSamples = stride(from: 0.0, through: 1.0, by: 0.02).map { (look: $0, distance: 2_000.0) }
        let shares = FilmLight.supports(through: leg, samples: denseSamples)

        #expect(shares.count > 30)

        let anchors = FilmLight.anchorIndices(shares: shares, viaShares: leg.viaShares, maxAnchors: 8)
        #expect(anchors.contains(0))
        #expect(anchors.contains(shares.count - 1))
        #expect(anchors.count <= 8 + leg.viaShares.count)

        for via in leg.viaShares {
            #expect(anchors.contains { abs(shares[$0] - via) <= 1e-4 })
        }

        let sparseMeasured: [FilmLight.Lift?] = shares.indices.map { index in
            anchors.contains(index) ? FilmLight.Lift(x: shares[index] * 12.0, y: -shares[index] * 8.0) : nil
        }
        let interpolated = FilmLight.lifted(sparseMeasured, shares: shares)
        #expect(interpolated.count == shares.count)
        for (index, lift) in interpolated.enumerated() {
            #expect(abs(lift.x - shares[index] * 12.0) < 1e-6)
            #expect(abs(lift.y + shares[index] * 8.0) < 1e-6)
        }
    }
}
