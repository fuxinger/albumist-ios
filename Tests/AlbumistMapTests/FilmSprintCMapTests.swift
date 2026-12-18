import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

struct FilmSprintCMapTests {
    @Test
    func framingRescuesOffCenterFaceAndSwitchesWideGroupsAndPanoramasToEditorialPrint() {
        let phoneAspect = 390.0 / 844.0

        let rightFace = FilmNormalizedRect(x: 0.68, y: 0.24, width: 0.10, height: 0.16)
        let rescued = FilmPhotoFraming.plan(
            imageAspect: 1.5,
            screenAspect: phoneAspect,
            focus: (x: 0.45, y: 0.45),
            faces: [rightFace],
            edition: .journey
        )
        #expect(rescued.presentation == .fullBleed)
        #expect(rescued.rescuedFaceFromDefaultCrop)
        #expect(rescued.cropWindow.contains(rightFace.expandedForFace()))

        let leftFace = FilmNormalizedRect(x: 0.18, y: 0.26, width: 0.10, height: 0.16)
        let twoFriends = FilmPhotoFraming.plan(
            imageAspect: 1.5,
            screenAspect: phoneAspect,
            focus: (x: 0.5, y: 0.4),
            faces: [leftFace, rightFace],
            edition: .journey
        )
        #expect(twoFriends.presentation == .editorialPrint)

        let panoramaJourney = FilmPhotoFraming.plan(
            imageAspect: 1.78,
            screenAspect: phoneAspect,
            focus: (x: 0.5, y: 0.5),
            edition: .journey
        )
        let panoramaToday = FilmPhotoFraming.plan(
            imageAspect: 1.78,
            screenAspect: phoneAspect,
            focus: (x: 0.5, y: 0.5),
            edition: .today
        )
        #expect(panoramaJourney.presentation == .editorialPrint)
        #expect(panoramaToday.presentation == .fullBleed)
    }

    @Test
    func depthSynthesizerAndCameraCoupledParallaxBehaveCleanly() {
        let face = FilmNormalizedRect(x: 0.42, y: 0.22, width: 0.16, height: 0.20)
        let depth = FilmDepthSynthesizer.synthesize(width: 48, height: 80, focus: (x: 0.5, y: 0.4), faces: [face])
        #expect(depth.count == 48 * 80)

        let faceDepth = depth[25 * 48 + 24]
        let skyDepth = depth[2 * 48 + 2]
        #expect(faceDepth > 210)
        #expect(skyDepth < 80)

        var raw = (0..<(16 * 16)).map { Float($0) / 255.0 }
        raw[0] = -9_999.0
        raw[1] = .nan
        raw[255] = 9_999.0
        let normalized = FilmDepthSynthesizer.normalizeFloatMap(raw, width: 16, height: 16)
        #expect(normalized.count == 256)
        #expect(normalized[128] > 90 && normalized[128] < 170)

        let stops = [
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.7696, longitude: 11.2558)),
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.3188, longitude: 11.3308)),
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0922, longitude: 11.7812)),
        ]
        let journey = TripFlight(
            stops: stops, home: nil, lens: .phone, calm: false, bloom: .tightBeats,
            opening: .signature, ending: .lightRun, highlight: 1, lineupPhotos: true,
            ride: true, combined: true, edition: .journey
        )
        let earlyTime = journey.visits[1].open + 0.05
        let earlyFrame = journey.frame(at: earlyTime)
        #expect(!journey.photoParallax(at: earlyTime, photo: earlyFrame.photo).isActive)

        let holdTime = journey.visits[1].full + 0.4
        let holdFrame = journey.frame(at: holdTime)
        let sample = journey.photoParallax(at: holdTime, photo: holdFrame.photo)
        #expect(sample.isActive)
        #expect(sample.envelope > 0.95)

        let calmJourney = TripFlight(stops: stops, home: nil, lens: .phone, calm: true, edition: .today)
        let calmFrame = calmJourney.frame(at: calmJourney.visits[1].full + 0.4)
        #expect(calmJourney.photoParallax(at: calmJourney.visits[1].full + 0.4, photo: calmFrame.photo) == .zero)
    }

    @Test
    func cityDayLightArcTracksSunSweepsMapSpotsAndHonorsClockUncertainty() throws {
        let lisbonZone = try #require(TimeZone(secondsFromGMT: 3_600))
        let morning = Date(timeIntervalSince1970: 1_558_164_600)
        let photos = [
            CityDayFilm.Photo(taken: morning, zone: lisbonZone,
                              location: GeoCoordinate(latitude: 38.7110, longitude: -9.1360), rank: 1),
            CityDayFilm.Photo(taken: morning.addingTimeInterval(3_600), zone: lisbonZone,
                              location: GeoCoordinate(latitude: 38.7145, longitude: -9.1405), rank: 2),
            CityDayFilm.Photo(taken: morning.addingTimeInterval(18_000), zone: lisbonZone,
                              location: GeoCoordinate(latitude: 38.7090, longitude: -9.1425), rank: 0),
            CityDayFilm.Photo(taken: morning.addingTimeInterval(44_100), zone: lisbonZone,
                              location: GeoCoordinate(latitude: 38.7165, longitude: -9.1310), rank: 3),
        ]

        let film = try #require(CityDayFilm(photos: photos, calm: false))
        #expect(film.lightArc.summary.peakSolar.elevation > film.lightArc.summary.firstSolar.elevation)
        #expect(film.lightArc.summary.peakSolar.elevation > film.lightArc.summary.lastSolar.elevation)
        #expect(film.lightArc.summary.stops.count == film.shown.count)

        let openFrame = film.frame(at: 1.2)
        #expect(openFrame.light.activeClock != nil)
        #expect(openFrame.light.solar.azimuth < 140)
        #expect(!openFrame.light.photoParallax.isEmpty)

        let earlyMap = film.frame(at: 3.3)
        let settledMap = film.frame(at: 5.4)
        #expect(earlyMap.light.activeClock == nil)
        #expect(earlyMap.light.pointGlows.first ?? 0 > earlyMap.light.pointGlows.last ?? 1)
        #expect(settledMap.light.pointGlows.allSatisfy { $0 > 0.95 })

        let calm = film.withCalm(true)
        let calmOpen = calm.frame(at: 1.2)
        let calmMap = calm.frame(at: 3.3)
        #expect(calmOpen.light.photoParallax.isEmpty)
        #expect(calmMap.light.pointGlows.allSatisfy { $0 == 1.0 })

        let unzoned = photos.map { CityDayFilm.Photo(taken: $0.taken, zone: nil, location: $0.location, rank: $0.rank) }
        let unzonedFilm = try #require(CityDayFilm(photos: unzoned, calm: false))
        #expect(unzonedFilm.frame(at: 1.2).light.activeClock == nil)
    }
}
