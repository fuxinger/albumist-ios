import Foundation
import Testing
@testable import AlbumistOwnWorld

/// What a photo's file says about its camera, and how the landscape's heights are read (A272).
struct LandingPhotoTests {
    private static func photo(_ change: (inout [String: Any], inout [String: Any], inout [String: Any]) -> Void = { _, _, _ in }) -> LandingPhoto {
        var gps: [String: Any] = ["Latitude": 16.5, "LatitudeRef": "S", "Longitude": 151.74, "LongitudeRef": "W", "Altitude": 12.5, "AltitudeRef": 0,
                                  "ImgDirection": 231.5, "ImgDirectionRef": "T", "HPositioningError": 4.7]
        var exif: [String: Any] = ["FocalLenIn35mmFilm": 26, "LensModel": "iPhone 18 Pro back triple camera 6.7mm f/1.78",
                                   "PixelXDimension": 4_032, "PixelYDimension": 3_024]
        var apple: [String: Any] = ["8": [-0.99, 0.02, 0.11]]
        change(&gps, &exif, &apple)
        return LandingPhoto(properties: ["{GPS}": gps, "{Exif}": exif, "{MakerApple}": apple], width: 4_032, height: 3_024)
    }

    @Test func theFileSaysWhereAndHowThePhotoWasTaken() throws {
        let photo = Self.photo()
        #expect(photo.latitude == -16.5 && photo.longitude == -151.74 && photo.altitude == 12.5)
        #expect(photo.compass == 231.5 && photo.accuracy == 4.7 && photo.lens == 26)
        let camera = try #require(photo.camera)
        #expect(abs(camera.pitch - 6.34) < 0.05 && abs(camera.roll + 1.16) < 0.05)
        // The long side of a 26 mm photo shows 69 degrees.
        #expect(abs(2 * atan(0.5 / camera.focal) * 180 / .pi - 67.4) < 0.2)
    }

    @Test func whatCannotBeTrustedStaysEmpty() {
        #expect(Self.photo { gps, _, _ in gps["ImgDirectionRef"] = "M" }.compass == nil)
        #expect(Self.photo { gps, _, _ in gps["HPositioningError"] = 0 }.accuracy == nil)
        #expect(Self.photo { gps, _, _ in gps["AltitudeRef"] = 1 }.altitude == -12.5)
        #expect(Self.photo { gps, _, _ in gps["Latitude"] = Double.nan }.latitude == nil)
        #expect(Self.photo { _, _, apple in apple["8"] = nil }.camera == nil)
        #expect(Self.photo { _, exif, _ in exif["FocalLenIn35mmFilm"] = 0 }.camera == nil)
        #expect(Self.photo { _, exif, _ in exif["LensModel"] = "iPhone 18 Pro front camera 2.71mm f/1.9" }.camera == nil)
        // Cropped to the same shape: the lens no longer says how much the photo shows.
        #expect(Self.photo { _, exif, _ in (exif["PixelXDimension"], exif["PixelYDimension"]) = (8_064, 6_048) }.camera == nil)
        #expect(LandingPhoto(properties: [:], width: 4_032, height: 3_024).camera == nil)
        // A square is cut out of the sensor's picture.
        #expect(LandingPhoto(properties: ["{Exif}": ["FocalLenIn35mmFilm": 26, "PixelXDimension": 3_024, "PixelYDimension": 3_024],
                                          "{MakerApple}": ["8": [0, -1, 0]]], width: 3_024, height: 3_024).camera == nil)
    }

    @Test("Whether it was night says the satellites' clock and the sun's place", arguments: [
        ("2026:12:30", "12:00:00", false), ("2026:12:30", "23:30:10.5", true), ("2026:06:21", "19:40:00", false),
        ("2026:02:30", "23:00:00", false), ("", "", false)
    ])
    func night(day: String, time: String, isNight: Bool) {
        let photo = Self.photo { gps, _, _ in
            (gps["Latitude"], gps["LatitudeRef"], gps["Longitude"], gps["LongitudeRef"]) = (46.0, "N", 8.0, "E")
            (gps["DateStamp"], gps["TimeStamp"]) = (day, time)
        }
        #expect(photo.isNight == isNight, "\(String(describing: photo.taken))")
        #expect(Self.photo { gps, _, _ in gps["DateStamp"] = nil }.isNight == false)
    }

    @Test("However the phone was held, the same view is the same camera", arguments: [(-1.0, 0.0), (1, 0), (0, -1), (0, 1)])
    func held(right: Double, top: Double) throws {
        // Looking 10 degrees up, the world leaning 3 degrees to the right.
        let pitch = 10 * Double.pi / 180, roll = 3 * Double.pi / 180, tall = top != 0
        let up = cos(pitch) * cos(roll), aside = cos(pitch) * sin(roll)
        let gravity = tall ? [top * aside, top * up, sin(pitch)] : [right * up, -right * aside, sin(pitch)]
        let camera = try #require(LandingCamera(gravity: gravity, lens: 26, tall: tall))
        #expect(abs(camera.pitch - 10) < 1e-9 && abs(camera.roll + 3) < 1e-9, "\(camera)")
        // The horizon lies below the photo's middle, and higher on its left: up leans to the right.
        let middle = camera.look(x: 0, y: 0), left = camera.look(x: -0.3, y: 0.13), other = camera.look(x: 0.3, y: 0.13)
        #expect(abs(middle.up - 10) < 1e-9 && abs(middle.aside) < 1e-9)
        #expect(left.up < other.up)
    }

    // MARK: The landscape

    /// Numbers of the page itself (`ortLokal` and `nordRichtung` in `kamera.js`), north and south of the equator.
    @Test func aPlaceLiesWhereThePageHasIt() throws {
        let north = try JSONDecoder().decode(LandingFrame.self, from: Data("""
        {"ort": {"name": "A", "lon0": 9, "sued": 0, "x": 400510, "y": 5095410, "h": 1540.0}, "ringe": [[2560, 1450, 1.25], [0, 0, 10], [0, 0, 20]],
         "zst": 0.125, "zoff": -1600.0, "flug": [[1, 2]]}
        """.utf8))
        let south = try JSONDecoder().decode(LandingFrame.self, from: Data("""
        {"ort": {"lon0": -153, "sued": 1, "x": 633940, "y": 8174790}, "ringe": [[0, 0, 40]], "zst": 0.125, "zoff": 0.0, "meer": [4096, 0.02]}
        """.utf8))
        for (frame, latitude, longitude, east, up, turn) in [
            (north, 46.0, 7.75, 2_699.86425, -602.95754, 0.899245), (north, 45.95, 7.6, -9_012.50082, -5_964.97396, 1.006325),
            (south, -16.5, -151.74, 538.17840, 546.10250, 0.357912), (south, -16.4, -151.9, -16_480.15974, 11_709.64796, 0.310610)
        ] {
            let place = frame.metres(latitude: latitude, longitude: longitude)
            #expect(abs(place.x - east) < 1e-3 && abs(place.y - up) < 1e-3)
            #expect(abs(frame.north(latitude: latitude, longitude: longitude) - turn) < 1e-4)
        }
        #expect(north.needed == [1, 2] && LandingFrame.file(2) == "h2.webp")
        // Inland every number is a height above the page's own zero; at the sea the ground below it does not count.
        #expect(try #require(north.code).height(red: 1, green: 0) == 256 * 0.125 - 60)
        let code = try #require(south.code)
        #expect(code.height(red: 0, green: 9) == 0 && code.height(red: 16, green: 0) == 0 && code.height(red: 16, green: 80) == 10)
    }

    @Test func theLandscapesMapsBecomeThreeLayers() throws {
        let code = try #require(LandingGround.Code(step: 0.125, zero: 0, sea: [4_096, 0.02]))
        func ring(_ count: Int, _ step: Double) throws -> LandingGround.Layer {
            // The eastern half is land, 8 m high, the western half sea.
            let rgba = (0..<(count * count)).flatMap { at -> [UInt8] in at % count >= count / 2 ? [16, 64, 0, 255] : [3, 0, 255, 255] }
            return try #require(rgba.withUnsafeBufferPointer { code.layer(rgba: $0, count: count, step: step, middle: .zero) })
        }
        let ground = try #require(LandingGround(rings: [ring(900, 160), ring(2_000, 40), ring(1_800, 20), ring(600, 10)]))
        #expect(ground.near.step == 20 && ground.middle.step == 120 && ground.wide.step == 320 && ground.shore.step == 10)
        #expect(ground.near.height(SIMD2(500, 0)) == 8 && ground.near.height(SIMD2(-500, 0)) == 0)
        #expect(ground.middle.height(SIMD2(9_000, -9_000)) == 8 && ground.wide.height(SIMD2(60_000, 5_000)) == 8 && ground.wide.height(SIMD2(-60_000, 0)) == 0)
        #expect(ground.shore.isWater(SIMD2(-15, 40)) && !ground.shore.isWater(SIMD2(15, 40)))
        #expect(ground.holds(.zero) && !ground.holds(SIMD2(12_000, 0)))
        #expect(LandingGround(rings: [try ring(600, 10)]) == nil)
        #expect(code.layer(rgba: UnsafeBufferPointer(start: nil, count: 0), count: 4, step: 1, middle: .zero) == nil)
    }

    @Test func theNineReferencePlacesAreWhole() {
        let places = LandingReferences.nine.places
        #expect(places.count == 9)
        #expect(places.map(\.skylines.count).reduce(0, +) == 12)
        #expect(places.allSatisfy { $0.skylines.allSatisfy { $0.isRight && !$0.shore.isEmpty && $0.up.allSatisfy { (-10...60).contains($0) } } })
        // Broken, none is left, and no photo with water is ever sure.
        #expect(LandingReferences(text: String(LandingReferences.text.prefix(9_000))).places.isEmpty)
        #expect(LandingWater.value(LandingWater.Answer(cost: 0.1), elsewhere: [], compass: nil) == -.infinity)
    }
}
