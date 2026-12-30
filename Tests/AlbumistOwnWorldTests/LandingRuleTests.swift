import Foundation
import Testing
@testable import AlbumistOwnWorld

/// When the film may land exactly in a photo (A272). The rules' answers on 547 real free photos are compared by hand (the package lies outside the
/// repository); here stand the cases that must never go wrong, on an invented land.
struct LandingRuleTests {
    private static let frame = LandingFrame(origin: LandingOrigin(meridian: 9, south: 0, east: 400_000, north: 5_000_000), rings: [], step: 1, zero: 0)
    private static let mountains = LandingJudge(ground: InventedLand.mountains.ground, frame: frame)
    private static let bay = LandingJudge(ground: InventedLand.bay.ground, frame: frame)

    /// A place of the invented land on the earth: the way back from its metres, by trying.
    private static func earth(_ place: SIMD2<Double>) -> (latitude: Double, longitude: Double) {
        var latitude = 45.0, longitude = 8.0
        for _ in 0..<6 {
            let off = place - frame.metres(latitude: latitude, longitude: longitude)
            latitude += off.y / 111_200
            longitude += off.x / (111_200 * cos(latitude * .pi / 180))
        }
        return (latitude, longitude)
    }

    private static let camera = LandingCamera(pitch: 6, roll: 1.5, focal: 0.75)

    /// The photo's file, as the iPhone would have written it for this camera.
    private static func photo(at place: SIMD2<Double>, compass: Double?, camera: LandingCamera = camera, accuracy: Double? = 5,
                              size: (Int, Int) = (640, 480)) -> LandingPhoto {
        let pitch = camera.pitch * .pi / 180, roll = camera.roll * .pi / 180, spot = earth(place)
        var gps: [String: Any] = ["Latitude": spot.latitude, "LatitudeRef": "N", "Longitude": spot.longitude, "LongitudeRef": "E"]
        gps["ImgDirection"] = compass
        gps["ImgDirectionRef"] = "T"
        gps["HPositioningError"] = accuracy
        // Held across: up is the phone's right side.
        let gravity = [-cos(pitch) * cos(roll), -cos(pitch) * sin(roll), sin(pitch)]
        let exif: [String: Any] = ["FocalLenIn35mmFilm": camera.focal * 43.27 * 4 / 5, "LensModel": "iPhone back camera",
                                   "PixelXDimension": size.0, "PixelYDimension": size.1]
        return LandingPhoto(properties: ["{GPS}": gps, "{Exif}": exif, "{MakerApple}": ["8": gravity]], width: size.0, height: size.1)
    }

    /// Fine enough where only the ending counts, and four times as fast.
    private static let small = (320, 240)

    private static func north(_ place: SIMD2<Double>) -> Double {
        let at = earth(place)
        return frame.north(latitude: at.latitude, longitude: at.longitude)
    }

    // MARK: Mountains

    @Test("A photo with mountains is found at its place, and what the phone said wrongly about its tilt is mended", arguments: [20.0, 290])
    func mountains(direction: Double) throws {
        let place = SIMD2(300.0, -200.0), land = InventedLand.mountains, eye = land.height(place) + 2
        let picture = land.picture(at: place, eye: eye, direction: direction, camera: Self.camera)
        var said = Self.camera
        said.pitch += 0.7
        said.roll -= 0.4
        let north = Self.north(place), photo = Self.photo(at: place, compass: direction - north + 6, camera: said)
        let verdict = Self.mountains.verdict(photo, isNight: false) { picture }
        #expect(verdict.ending == .exact, "\(verdict)")
        #expect(verdict.reason == .mountains)
        #expect(try LandingSkyline.apart(#require(verdict.direction), direction - north) < 0.4)
        #expect(try abs(#require(verdict.camera).pitch - Self.camera.pitch) < 0.4)
        #expect(try abs(#require(verdict.camera).roll - Self.camera.roll) < 0.5)
        #expect(try abs(#require(verdict.eye) - eye) < 5)
    }

    @Test("At a wrong place no photo ever lands exactly", arguments: [SIMD2(-4_200.0, 1_800), SIMD2(2_600, -4_900), SIMD2(1_900, 3_100)])
    func wrongPlace(other: SIMD2<Double>) {
        let place = SIMD2(300.0, -200.0), land = InventedLand.mountains
        for direction in [20.0, 290] {
            let picture = land.picture(at: place, eye: land.height(place) + 2, direction: direction, camera: Self.camera, size: Self.small)
            let verdict = Self.mountains.verdict(Self.photo(at: other, compass: direction, size: Self.small), isNight: false) { picture }
            #expect(verdict.ending == .soft, "\(other) \(direction) \(verdict)")
        }
    }

    @Test("The compass only bears witness: near enough is enough, and against it no photo lands exactly")
    func compass() {
        let place = SIMD2(300.0, -200.0), land = InventedLand.mountains, north = Self.north(place)
        let picture = land.picture(at: place, eye: land.height(place) + 2, direction: 20, camera: Self.camera, size: Self.small)
        let endings = [200.0, 20 - north + 30, 20 - north - 20].map { compass in
            Self.mountains.verdict(Self.photo(at: place, compass: compass, size: Self.small), isNight: false) { picture }
        }
        #expect(endings[0].ending == .soft && endings[0].direction == nil, "\(endings[0])")
        #expect(endings[1].ending == .soft && endings[1].reason == .compass, "\(endings[1])")
        #expect(endings[2].ending == .exact, "\(endings[2])")
    }

    @Test("A place that may be wrong by more than 100 m, or says nothing about it, is not landed at exactly")
    func accuracy() {
        let place = SIMD2(300.0, -200.0), land = InventedLand.mountains
        let picture = land.picture(at: place, eye: land.height(place) + 2, direction: 20, camera: Self.camera, size: Self.small)
        let endings = [100.0, 101, nil].map { accuracy in
            Self.mountains.verdict(Self.photo(at: place, compass: 20, accuracy: accuracy, size: Self.small), isNight: false) { picture }
        }
        #expect(endings.map(\.ending) == [.exact, .soft, .soft])
        #expect(endings.suffix(2).allSatisfy { $0.reason == .roughPlace })
    }

    @Test("What the file does not say ends softly, before anybody looks at the photo")
    func missing() {
        let place = SIMD2(300.0, -200.0)
        func reason(_ change: (inout LandingPhoto) -> Void, isNight: Bool = false) -> LandingVerdict.Reason? {
            var photo = Self.photo(at: place, compass: 20)
            change(&photo)
            var looked = false
            let verdict = Self.mountains.verdict(photo, isNight: isNight) {
                looked = true
                return nil
            }
            return verdict.ending == .soft && looked == (verdict.reason == .noEdge) ? verdict.reason : nil
        }
        #expect(reason { $0.latitude = nil } == .noPlace)
        #expect(reason { $0.gravity = nil } == .noCamera)
        #expect(reason { $0.gravity = [0.1, 0.2] } == .noCamera)
        #expect(reason { $0.gravity = [2.4, 0.3, 0.9] } == .noCamera)
        #expect(reason { $0.lens = nil } == .noCamera)
        #expect(reason { $0.isFront = true } == .noCamera)
        #expect(reason { $0.isWhole = false } == .noCamera)
        #expect(reason { $0.width = 480 } == .noCamera)
        #expect(reason { $0.longitude = 12 } == .outside)
        #expect(reason({ _ in }, isNight: true) == .night)
        #expect(reason { _ in } == .noEdge)
    }

    // MARK: Water

    @Test("A bay with its shore is found, and what the phone said wrongly about its tilt is mended by the far edge of the water")
    func bay() throws {
        let place = SIMD2(900.0, -350.0), land = InventedLand.bay, eye = land.height(place) + 1.8, direction = 318.0
        let camera = LandingCamera(pitch: 1, roll: -1, focal: 0.75)
        let picture = land.picture(at: place, eye: eye, direction: direction, camera: camera)
        var said = camera
        said.pitch -= 1.2
        let verdict = Self.bay.verdict(Self.photo(at: place, compass: direction, camera: said), isNight: false) { picture }
        #expect(verdict.ending == .exact, "\(verdict)")
        #expect(try LandingSkyline.apart(#require(verdict.direction), direction - Self.north(place)) < 0.5)
        #expect(try abs(#require(verdict.camera).pitch - camera.pitch) < 0.4)
    }

    @Test("The open sea fits everywhere: its horizon gives the tilt, never an exact landing")
    func openSea() throws {
        let place = SIMD2(900.0, -350.0), land = InventedLand.bay, camera = LandingCamera(pitch: -4, roll: 2, focal: 0.75)
        let picture = land.picture(at: place, eye: 1.8 + land.height(place), direction: 160, camera: camera, size: Self.small)
        var said = camera
        said.pitch += 1.5
        said.roll -= 1
        let verdict = Self.bay.verdict(Self.photo(at: place, compass: 160, camera: said, size: Self.small), isNight: false) { picture }
        #expect(verdict.ending == .partly, "\(verdict)")
        #expect(try abs(#require(verdict.direction) - 160) < 1e-6)
        #expect(try abs(#require(verdict.camera).pitch - camera.pitch) < 0.3)
        #expect(try abs(#require(verdict.camera).roll - camera.roll) < 0.3)
        // Nothing tells its direction without the compass.
        #expect(Self.bay.verdict(Self.photo(at: place, compass: nil, camera: said, size: Self.small), isNight: false) { picture }.ending == .soft)
    }

    @Test("If both rules are sure they have to agree within five degrees; the mountains alone do not outvote the water")
    func together() {
        func finding(_ isSure: Bool, _ direction: Double) -> LandingJudge.Finding {
            LandingJudge.Finding(isSure: isSure, direction: direction, camera: Self.camera, eye: 2, value: 1)
        }
        func ending(_ mountains: LandingJudge.Finding?, _ water: LandingJudge.Finding?) -> LandingVerdict.Reason {
            LandingJudge.together(mountains, water).reason
        }
        #expect(ending(finding(true, 358), finding(true, 3)) == .water)
        #expect(ending(finding(true, 358), finding(true, 4)) == .disagree)
        #expect(ending(finding(true, 10), finding(false, 14)) == .mountains)
        #expect(ending(finding(true, 10), finding(false, 16)) == .unsure)
        #expect(ending(finding(false, 10), finding(true, 90)) == .water)
        #expect(ending(finding(false, 10), finding(false, 10)) == .unsure)
        #expect(ending(finding(true, 10), nil) == .mountains)
        #expect(ending(nil, finding(true, 10)) == .water)
        #expect(ending(nil, nil) == .unsure)
    }
}
