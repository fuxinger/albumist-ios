import Foundation
import Testing
import MetalKit
import UIKit
import AlbumistCore
import AlbumistMap
import AlbumistWorldMap
@testable import Albumist

/// The earth of the globe (E30-111) as Metal draws it, read back from memory: the user's countries have their colours, the others are
/// paper, and in the dark appearance only the user's have their lights on. Where it stands and moves is `EarthTests` on Linux.
@MainActor
@Suite("The globe's earth", .serialized)
struct EarthPictureTests {
    static let size = CGSize(width: 402, height: 874)

    private struct Failed: Error { let message: String }

    /// The globe over the made-up travel life, at rest, with every colour there already.
    private static func open() async throws -> (model: EarthModel, renderer: EarthRenderer) {
        let content = PassportFixture.earth(), geography = EarthGeography.make(map: try WorldMapResource.load(), story: content.story)
        let name = "EarthPictureTests", defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        let seen = EarthSeen(defaults: defaults)
        seen.add(content.story.visits.map(\.code))
        let model = EarthModel(seen: seen), renderer = EarthRenderer(model: model)
        model.layout(EarthFrame(width: size.width, height: size.height, top: 112, bottom: 612), sizes: .large)
        model.show(content, geography: geography)
        renderer.load()
        for _ in 0..<300 where !model.isReady && model.problem == nil { try await Task.sleep(for: .milliseconds(100)) }
        if let problem = model.problem { throw Failed(message: problem) }
        #expect(model.isReady, "the pictures of the earth did not load within 30 s")
        rest(model)
        return (model, renderer)
    }

    /// The earth is drawn only while something moves (second check, M5): then the view rests, and it draws again when asked. Without the
    /// earth in sight a warning of the iPhone about its memory drops the pictures, and they come again with it.
    @Test func itDrawsOnlyWhileSomethingMovesAndGivesItsMemoryBack() async throws {
        let (model, renderer) = try await Self.open()
        // Without a size there is nothing to draw into: here only when it draws counts.
        let view = MTKView(frame: .zero)
        renderer.attach(to: view)
        func rests() async throws -> Bool {
            for _ in 0..<3_000 {
                if view.isPaused { return true }
                renderer.draw(in: view)
                try await Task.sleep(for: .milliseconds(5))
            }
            return false
        }
        renderer.needsPicture()
        #expect(!view.isPaused)
        #expect(try await rests(), "it draws for ever")
        model.select(try #require(model.trips.last).id)
        #expect(!view.isPaused, "a chosen trip asks for no picture")
        #expect(try await rests() && !model.motion.isMoving)

        func warn() async throws {
            NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
            try await Task.sleep(for: .milliseconds(50))
        }
        for _ in 0..<300 where renderer.pictureForTesting(size: Self.size, scale: 1) == nil { try await Task.sleep(for: .milliseconds(100)) }
        #expect(renderer.pictureForTesting(size: Self.size, scale: 1) != nil)
        model.isCovered = true
        try await warn()
        #expect(renderer.pictureForTesting(size: Self.size, scale: 1) == nil, "covered it keeps 170 MB")
        model.isCovered = false
        for _ in 0..<300 where renderer.pictureForTesting(size: Self.size, scale: 1) == nil { try await Task.sleep(for: .milliseconds(100)) }
        #expect(renderer.pictureForTesting(size: Self.size, scale: 1) != nil && model.problem == nil)
        renderer.stop()
        #expect(view.isPaused)
    }

    /// Moves the earth on until nothing moves, a minute at most.
    private static func rest(_ model: EarthModel) {
        for _ in 0..<3_600 where !model.advance(by: 1.0 / 60) { return }
    }

    private struct Picture {
        let bytes: [UInt8]
        let width: Int
        let height: Int

        init?(_ image: CGImage?) {
            guard let image else { return nil }
            (width, height) = (image.width, image.height)
            var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
            guard let context = CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            self.bytes = bytes
        }

        /// How bright the picture is round a point of the screen, 0 to 1.
        func brightness(at point: EarthView.Point, scale: Double, reach: Int = 4) -> Double {
            let column = Int(point.x * scale), row = Int(point.y * scale)
            var sum = 0.0, count = 0.0
            for y in max(0, row - reach)...min(height - 1, row + reach) {
                for x in max(0, column - reach)...min(width - 1, column + reach) {
                    let at = (y * width + x) * 4
                    sum += (Double(bytes[at]) + Double(bytes[at + 1]) + Double(bytes[at + 2])) / 765
                    count += 1
                }
            }
            return count > 0 ? sum / count : 0
        }

        /// Red, green and blue (x, y, z) at a point of the screen, 0 to 1.
        func colour(at point: EarthView.Point, scale: Double) -> SIMD3<Double> {
            let at = (min(height - 1, max(0, Int(point.y * scale))) * width + min(width - 1, max(0, Int(point.x * scale)))) * 4
            return SIMD3(Double(bytes[at]), Double(bytes[at + 1]), Double(bytes[at + 2])) / 255
        }
    }

    private static func picture(_ name: String, _ model: EarthModel, _ renderer: EarthRenderer) throws -> Picture {
        let image = try #require(renderer.pictureForTesting(size: size, scale: 2), "\(name): the earth was not drawn")
        AtlasRenderingTests.emit("earth-\(name)", UIImage(cgImage: image).jpegData(compressionQuality: 0.7))
        return try #require(Picture(image))
    }

    @Test func theUsersCountriesHaveTheirColoursAndLights() async throws {
        let began = Date(), (model, renderer) = try await Self.open()
        print("EARTH_FACT open \(Int(Date().timeIntervalSince(began) * 1_000)) ms")
        // Inland, each well inside its country: visited are Italy and France, not visited are Spain and Poland.
        let umbria = GeoCoordinate(latitude: 43.0, longitude: 12.5), auvergne = GeoCoordinate(latitude: 46.2, longitude: 2.6)
        let castile = GeoCoordinate(latitude: 40.2, longitude: -3.9), poland = GeoCoordinate(latitude: 52.0, longitude: 19.4)
        for (name, middle, radius) in [("home", GeoCoordinate(latitude: 46, longitude: 8), 1.24), ("near", umbria, 1.72), ("closest", umbria, 2.75)] {
            model.motion.jump(to: .init(middle: middle, radius: radius * Self.size.width))
            _ = model.advance(by: 0)
            func place(_ picture: Picture, _ place: GeoCoordinate) -> Double { picture.brightness(at: model.view.point(of: place).point, scale: 2) }
            renderer.isDark = false
            let day = try Self.picture("\(name)-light", model, renderer)
            renderer.isDark = true
            let night = try Self.picture("\(name)-dark", model, renderer)
            if name == "closest" {
                // Rolled out as flat as Apple's map (E30-133): the round earth has England where the North Sea is now, and the sea where Pomerania is.
                #expect(model.view.flat == 1)
                // Paper is a little yellower than the sea (0.04 more green than blue): the mean of the ground round the place.
                func warmth(_ latitude: Double, _ longitude: Double) -> Double {
                    let at = model.view.point(of: GeoCoordinate(latitude: latitude, longitude: longitude)).point
                    let ground = [-4.0, 0, 4].flatMap { x in [-4.0, 0, 4].map { day.colour(at: .init(x: at.x + x, y: at.y + $0), scale: 2) } }
                    return ground.map { $0.y - $0.z }.reduce(0, +) / Double(ground.count)
                }
                let sea = warmth(53.85, 1.37), land = warmth(54.1, 17.96)
                print("EARTH_FACT flat sea \(sea) land \(land)")
                #expect(land > sea + 0.02, "the picture is not as flat as its places: \(sea) \(land)")
            }
            guard name == "home" else { continue }
            let (visited, paper) = (max(place(day, umbria), place(day, auvergne)), min(place(day, castile), place(day, poland)))
            print("EARTH_FACT light visited \(visited) paper \(paper)")
            // A small island is one pixel among sea in the satellite's picture: Denmark's Bornholm was a black dot (first Mac pictures).
            let bornholm = day.colour(at: model.view.point(of: GeoCoordinate(latitude: 55.13, longitude: 14.92)).point, scale: 2)
            print("EARTH_FACT light Bornholm \(bornholm)")
            #expect(bornholm.y > bornholm.z + 0.08, "Bornholm has the colour of the sea: \(bornholm)")
            #expect(paper > visited + 0.12, "a country without a trip is not paper (\(paper)), or a visited one has no colour (\(visited))")
            let paris = place(night, GeoCoordinate(latitude: 48.86, longitude: 2.35)), madrid = place(night, GeoCoordinate(latitude: 40.42, longitude: -3.70))
            print("EARTH_FACT dark Paris \(paris) Madrid \(madrid)")
            #expect(paris > madrid + 0.12, "the lights of Paris (\(paris)) are not on, or those of Madrid (\(madrid)) are")
        }
    }

    /// „2011 bis heute“: from paper to all colours, in a time of its own, and the cards come back.
    @Test func theStoryStartsOnPaperAndEndsWithEveryColour() async throws {
        let (model, renderer) = try await Self.open()
        let all = model.colours.codes
        #expect(!all.isEmpty && model.telling == nil)
        model.tellStory()
        var seconds = 0.0, shots = Set<Int>()
        while model.telling != nil, seconds < 60 {
            _ = model.advance(by: 1.0 / 30)
            seconds += 1.0 / 30
            let shot = Int(seconds / 4)
            if shots.count < 4, shots.insert(shot).inserted { _ = try Self.picture("story-\(shots.count)", model, renderer) }
        }
        print("EARTH_FACT story \(String(format: "%.1f", seconds)) s for \(model.content.story.visits.count) countries")
        #expect(model.telling == nil, "the story did not end within a minute")
        Self.rest(model)
        #expect(model.colours.codes == all, "after the story other countries have their colour than before")
    }

    /// The small earth of the start page's tile (A197): the visited countries are coloured, the others are not, nothing stands around it, and
    /// the pictures it is drawn with are much smaller than the globe's.
    @Test func theTilesEarthIsDrawnOnce() async throws {
        let umbria = GeoCoordinate(latitude: 43.0, longitude: 12.5), poland = GeoCoordinate(latitude: 52.0, longitude: 19.4)
        for (isDark, highContrast) in [(false, false), (true, false), (false, true), (true, true)] {
            let order = EarthStill.Order(middle: GeoCoordinate(latitude: 46, longitude: 8), countries: ["FR", "IT"], isDark: isDark,
                                         highContrast: highContrast, radius: 64, scale: 3)
            let drawn = try await EarthStill.drawn(order).get(), name = "tile-\(isDark ? "dark" : "light")\(highContrast ? "-contrast" : "")"
            print("EARTH_FACT \(name) \(drawn.milliseconds) ms, \(drawn.megabytes) MB")
            AtlasRenderingTests.emit("earth-\(name)", UIImage(cgImage: drawn.image).jpegData(compressionQuality: 0.8))
            let picture = try #require(Picture(drawn.image)), side = 2 * (order.radius + EarthStill.margin)
            #expect(picture.width == 390 && picture.height == 390 && drawn.megabytes < 40)
            #expect(picture.bytes[3] == 0, "\(name): something stands around the earth")
            let earth = EarthView(middle: order.middle, radius: order.radius, centre: EarthView.Point(x: side / 2, y: side / 2))
            let visited = picture.colour(at: earth.point(of: umbria).point, scale: 3), other = picture.colour(at: earth.point(of: poland).point, scale: 3)
            let apart = max(abs(visited.x - other.x), abs(visited.y - other.y), abs(visited.z - other.z))
            print("EARTH_FACT \(name) visited \(visited) other \(other)")
            #expect(apart > 0.08, "\(name): a visited country looks like the others")
        }
    }

    /// The smaller pictures have the colours of the whole ones: a desert is sand and a forest green. Out of the tile the countries were violet for
    /// half a second until the whole pictures came (Mac run 51514843320).
    @Test func theSmallerDayHasItsColours() async throws {
        let box = EarthDevice(device: try #require(MTLCreateSystemDefaultDevice()))
        let day = try await EarthImages.loaded(box, width: EarthStill.width).get().day
        #expect(day.width == EarthStill.width && day.mipmapLevelCount > 1)
        func colour(_ latitude: Double, _ longitude: Double) -> SIMD3<Double> {
            var bytes = [UInt8](repeating: 0, count: 4)
            let column = Int((longitude + 180) / 360 * Double(day.width)), row = Int((90 - latitude) / 180 * Double(day.height))
            day.getBytes(&bytes, bytesPerRow: 4, from: MTLRegionMake2D(column, row, 1, 1), mipmapLevel: 0)
            return SIMD3(Double(bytes[0]), Double(bytes[1]), Double(bytes[2])) / 255
        }
        let sahara = colour(23, 3), amazon = colour(-5, -65)
        print("EARTH_FACT smaller day: Sahara \(sahara) Amazon \(amazon)")
        #expect(sahara.x > sahara.y && sahara.y > sahara.z + 0.1, "the desert is not sand: \(sahara)")
        #expect(amazon.y > amazon.x && amazon.y > amazon.z, "the forest is not green: \(amazon)")
    }

    /// How long one picture takes here; on an iPhone the diagnostics say it.
    @Test func aPictureIsDrawnInTime() async throws {
        let (model, renderer) = try await Self.open()
        model.motion.jump(to: .init(middle: GeoCoordinate(latitude: 46, longitude: 8), radius: 1.72 * Self.size.width))
        let began = Date(), pictures = 20
        for _ in 0..<pictures { #expect(renderer.pictureForTesting(size: Self.size, scale: 3) != nil) }
        print("EARTH_FACT \(Int(Date().timeIntervalSince(began) * 1_000) / pictures) ms a picture at 1206 x 2622, read back from memory")
    }
}
