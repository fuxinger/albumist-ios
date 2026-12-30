import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
@testable import AlbumistSunWidget

extension SunWidgetSpot {
    var morning: Place { way[0] }
    var noon: Place { way[Self.parts / 2] }
}

/// The sun widget's pictures (A254, E30-203), on drawn photos whose sky and houses are known to the point.
@Suite("Sun widget: the sun finds its place in a photo and lights it")
struct SunWidgetPictureTests {
    typealias Scene = FilmCutoutTests.Scene
    /// A town under a wide sky, as a photo across.
    static let town = Scene(width: 900, height: 600, tower: 0.42, roof: 0.55, wide: 0.08, towers: [0.45])
    static let sky = SunWidgetSky(town.pixels(300))
    static let spots = sky.map { sky in Dictionary(uniqueKeysWithValues: SunWidgetSpot.Size.allCases.map { ($0, SunWidgetSpot(sky: sky, size: $0)) }) }

    /// The town in one size: the part the widget shows, a point per point, and its land.
    struct Prepared {
        let size: SunWidgetSpot.Size, spot: SunWidgetSpot, photo: FilmPixels, land: FilmPlane

        init?(_ size: SunWidgetSpot.Size) {
            guard let sky, let spot = spots?[size] ?? nil else { return nil }
            let whole = town.pixels(900), columns = Int(size.points.width.rounded()), rows = Int(size.points.height.rounded())
            var bytes = [UInt8](repeating: 255, count: columns * rows * 4)
            for v in 0..<rows {
                for u in 0..<columns {
                    let x = Int((spot.x + spot.width * (Double(u) + 0.5) / Double(columns)) * Double(whole.width))
                    let y = Int((spot.y + spot.height * (Double(v) + 0.5) / Double(rows)) * Double(whole.height))
                    for channel in 0..<3 { bytes[(v * columns + u) * 4 + channel] = whole.bytes[(y * whole.width + x) * 4 + channel] }
                }
            }
            guard let photo = FilmPixels(width: columns, height: rows, bytes: bytes) else { return nil }
            (self.size, self.spot, self.photo, land) = (size, spot, photo, sky.matte(photo, spot: spot))
        }

        func picture(_ look: SunWidgetLight.Look, _ place: SunWidgetSpot.Place, others: [SunWidgetSpot.Place] = []) -> SunWidgetPicture? {
            let moon = look == .night ? FilmPlane(width: 8, height: 8, values: Array(repeating: 0.9, count: 64)) : nil
            return SunWidgetPicture(photo: photo, land: land, size: size, moment: .init(look, at: place, others: others), moon: moon)
        }
    }
    static let medium = Prepared(.medium), small = Prepared(.small)

    /// How bright a layer is at a point of the picture, 0 to 255, and how much it covers.
    static func shown(_ layer: SunWidgetPicture.Layer, _ x: Double, _ y: Double) -> (bright: Int, alpha: Int) {
        let u = Int(x) - layer.x, v = Int(y) - layer.y
        guard u >= 0, v >= 0, u < layer.width, v < layer.height else { return (0, 0) }
        let at = (v * layer.width + u) * 4
        return ((Int(layer.bytes[at]) + Int(layer.bytes[at + 1]) + Int(layer.bytes[at + 2])) / 3, Int(layer.bytes[at + 3]))
    }

    @Test("The sun goes from the left over the middle to the right, high at noon, and nothing ever stands before the date",
          arguments: SunWidgetSpot.Size.allCases)
    func way(_ size: SunWidgetSpot.Size) throws {
        let spots = try #require(Self.spots), spot = try #require(spots[size] ?? nil), radius = size.radius
        #expect(spot.way.count == SunWidgetSpot.parts + 1)
        #expect(spot.morning.x < spot.noon.x && spot.noon.x < spot.evening.x)
        #expect(spot.noon.y < spot.morning.y && spot.noon.y < spot.evening.y)
        for place in spot.way {
            #expect(place.x - radius >= 0 && place.x + radius <= size.points.width && place.y - radius >= 0)
            #expect(place.y <= size.lowest + 2, "The sun shines behind the words.")
            var before = 0, count = 0
            for v in stride(from: -0.6, through: 0.48, by: 0.06) {
                for u in stride(from: -0.64, through: 0.64, by: 0.08) {
                    let x = spot.x + spot.width * (place.x + u * radius) / size.points.width
                    count += 1
                    before += Self.town.isHouse(x, spot.y + spot.height * (place.y + v * radius) / size.points.height) ? 1 : 0
                }
            }
            #expect(Double(before) / Double(count) < 0.05, "Something stands before the date at \(place).")
        }
    }

    @Test("The words lie on land", arguments: SunWidgetSpot.Size.allCases)
    func words(_ size: SunWidgetSpot.Size) throws {
        let spots = try #require(Self.spots), spot = try #require(spots[size] ?? nil)
        var land = 0, count = 0
        for v in stride(from: size.words, to: 1, by: 0.02) {
            for u in stride(from: 0.01, to: 1, by: 0.02) {
                count += 1
                land += Self.town.isHouse(spot.x + spot.width * u, spot.y + spot.height * v) ? 1 : 0
            }
        }
        #expect(Double(land) / Double(count) > 0.7)
    }

    @Test("A photo without room for the sun has none", arguments: [
        Scene(width: 900, height: 600, walled: true), Scene(width: 900, height: 600, tower: 2, roof: 2),
        Scene(width: 900, height: 600, tower: 0.05, roof: 0.12),
    ])
    func noRoom(_ scene: Scene) {
        let sky = SunWidgetSky(scene.pixels(300))
        for size in SunWidgetSpot.Size.allCases { #expect(sky.flatMap { SunWidgetSpot(sky: $0, size: size) } == nil) }
    }

    @Test("A tiny, a black or an endlessly wide photo ends in nothing, never in a crash")
    func odd() {
        for (width, height, tone) in [(1, 1, UInt8(0)), (2, 300, 255), (300, 2, 128), (300, 200, 0), (300, 200, 255)] {
            guard let photo = FilmPixels(width: width, height: height, bytes: Array(repeating: tone, count: width * height * 4)) else { continue }
            let sky = SunWidgetSky(photo)
            for size in SunWidgetSpot.Size.allCases { #expect(sky.flatMap { SunWidgetSpot(sky: $0, size: size) } == nil) }
        }
    }

    @Test("The sun is brighter than its sky, the land stands before it, and what covers is never brighter than it may be")
    func layers() throws {
        let town = try #require(Self.medium), place = town.spot.noon, away = 1.7 * town.size.radius
        for look in SunWidgetLight.Look.allCases {
            let picture = try #require(town.picture(look, place))
            #expect((picture.back.width, picture.back.height) == (town.photo.width, town.photo.height))
            let sun = Self.shown(picture.sun, place.x, place.y - 10)
            let beside = min(Self.shown(picture.back, place.x - away, place.y - 10).bright, Self.shown(picture.back, place.x + away, place.y - 10).bright)
            #expect(sun.alpha == 255 && sun.bright > beside + 20, "\(look): \(sun) beside \(beside)")
            #expect(Self.shown(picture.back, 5, 160).alpha == 255)
            for layer in [picture.back, picture.sun, picture.front] {
                #expect(layer.bytes.count == layer.width * layer.height * 4)
                var over = 0
                for at in layer.bytes.indices where layer.bytes[at] > layer.bytes[at | 3] { over += 1 }
                #expect(over == 0, "\(look): a color stronger than its opacity.")
            }
        }
    }

    @Test("Before the sinking sun stands the land, before the sky nothing, on its whole way")
    func front() throws {
        let town = try #require(Self.medium), sunk = town.spot.sunk(behind: town.land)
        #expect(sunk.x == town.spot.evening.x && sunk.y > town.spot.evening.y)
        #expect(sunk.hidden > 0.4 && sunk.hidden < 0.6)
        // By day too: the noon's cloud belongs to the sun, as before it stands the date.
        for look in [SunWidgetLight.Look.day, .dusk] {
            let front = try #require(town.picture(look, town.spot.noon, others: [sunk])).front
            #expect(front.x <= Int(town.spot.noon.x - 43) && front.x + front.width >= Int(sunk.x + 43) && front.y + front.height >= Int(sunk.y + 43))
            for v in stride(from: front.y, to: front.y + front.height, by: 3) {
                for u in stride(from: front.x, to: front.x + front.width, by: 3) {
                    let share = town.land.values[v * town.land.width + u], alpha = Self.shown(front, Double(u), Double(v)).alpha
                    #expect(abs(Float(alpha) / 255 - share) < 0.01)
                }
            }
        }
    }

    @Test("The day is bright, the evening warm, the night dark and blue")
    func looks() throws {
        let town = try #require(Self.medium)
        func mean(_ look: SunWidgetLight.Look) throws -> SIMD3<Double> {
            let layer = try #require(town.picture(look, town.spot.noon)).back
            var sum = SIMD3<Double>()
            for at in stride(from: 0, to: layer.bytes.count, by: 4) {
                sum += SIMD3(Double(layer.bytes[at]), Double(layer.bytes[at + 1]), Double(layer.bytes[at + 2]))
            }
            let count = Double(layer.width * layer.height)
            return sum / SIMD3(repeating: count)
        }
        let day = try mean(.day), dusk = try mean(.dusk), night = try mean(.night)
        #expect(day.y > dusk.y && dusk.y > night.y * 1.5)
        #expect(dusk.x / dusk.z > day.x / day.z * 1.2, "The evening is not warmer than the day.")
        #expect(night.z > night.x && night.y < 70)
    }

    @Test("White words can be read at the bottom at every time of day: 3 to 1 at the very least", arguments: SunWidgetLight.Look.allCases)
    func readable(_ look: SunWidgetLight.Look) throws {
        let town = try #require(Self.medium), layer = try #require(town.picture(look, town.spot.evening)).back
        let rows = 125..<152, light = rows.flatMap { v in
            (20..<300).map { u -> Float in
                let at = (v * layer.width + u) * 4
                return SunWidgetLight.luminance(SIMD3(Float(layer.bytes[at]), Float(layer.bytes[at + 1]), Float(layer.bytes[at + 2])) / 255)
            }
        }.sorted()
        #expect(1.05 / (light[light.count * 95 / 100] + 0.05) > 3)
    }

    @Test("On the finished moon the date reads 5 to 1 in every phase, on its dark side too", arguments: Array(stride(from: 0.0, to: 29.5, by: 2.1)))
    func moon(_ age: Double) throws {
        let small = try #require(Self.small), radius = small.size.radius, across = Int((radius * 2).rounded()), place = small.spot.noon
        let map = FilmPlane(width: 8, height: 4, values: Array(repeating: 0.5, count: 32)), ink = SunWidgetMoon.ink(age: age, points: across)
        let face = SunWidgetMoon.face(map: map, age: age, points: across)
        let layer = try #require(SunWidgetPicture(photo: small.photo, land: small.land, size: small.size, moment: .init(.night, at: place), moon: face)).sun
        // The two colours of the widget's words on the moon.
        let light = SunWidgetLight.luminance(SIMD3(0.86, 0.89, 0.96)), dark = SunWidgetLight.luminance(SIMD3(0.05, 0.08, 0.18))
        var weak = 0, count = 0
        for v in stride(from: -0.62, through: 0.5, by: 0.04) {
            for u in stride(from: -0.6, through: 0.6, by: 0.04) {
                let share = ink.value(Float((u + 1) * radius - 0.5), Float((v + 1) * radius - 0.5))
                let x = Int(place.x + u * radius) - layer.x, y = Int(place.y + v * radius) - layer.y, at = (y * layer.width + x) * 4
                let ground = SunWidgetLight.luminance(SIMD3(Float(layer.bytes[at]), Float(layer.bytes[at + 1]), Float(layer.bytes[at + 2])) / 255)
                let written = share * dark + (1 - share) * light
                count += 1
                if (max(ground, written) + 0.05) / (min(ground, written) + 0.05) < 5 { weak += 1 }
            }
        }
        #expect(Double(weak) / Double(count) < 0.15, "\(weak) of \(count) points")
    }

    @Test("A speck that hangs in the sky by itself does not cover the sun")
    func speck() throws {
        let town = try #require(Self.small), sky = try #require(Self.sky)
        var bytes = town.photo.bytes
        let place = town.spot.noon
        for v in 0..<4 {
            for u in 0..<4 {
                let at = ((Int(place.y) + v) * town.photo.width + Int(place.x) + u) * 4
                (bytes[at], bytes[at + 1], bytes[at + 2]) = (30, 30, 30)
            }
        }
        let photo = try #require(FilmPixels(width: town.photo.width, height: town.photo.height, bytes: bytes)), land = sky.matte(photo, spot: town.spot)
        #expect(land.values[(Int(place.y) + 2) * land.width + Int(place.x) + 2] == 0)
    }

    @Test("Two looks mixed lie between the two")
    func mixed() throws {
        let town = try #require(Self.small), noon = town.spot.noon
        func blue(_ moment: SunWidgetPicture.Moment) throws -> Int {
            let layer = try #require(SunWidgetPicture(photo: town.photo, land: town.land, size: .small, moment: moment)).back
            return stride(from: 2, to: layer.bytes.count, by: 4).reduce(0) { $0 + Int(layer.bytes[$1]) }
        }
        let dawn = try blue(.init(.dawn, at: noon)), half = try blue(.init(.dawn, to: .day, share: 0.5, at: noon)), day = try blue(.init(.day, at: noon))
        #expect(min(dawn, day) < half && half < max(dawn, day))
    }
}
