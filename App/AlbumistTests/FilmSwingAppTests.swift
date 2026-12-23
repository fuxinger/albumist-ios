import CoreGraphics
import Metal
import Testing
import UIKit
@testable import Albumist
@testable import AlbumistMap

/// The photo's swing where only Apple's side can tell: the shader draws what the core worked out (`FilmSwingTests` on Linux), and the
/// depth model lies in the app and answers. Taking a whole photo apart is left to the Mac proof: built for tests it takes minutes.
@Suite("Trip film: the photo's swing in the app")
struct FilmSwingAppTests {
    private static let width = 150, height = 210, house = 45..<105, roof = 60

    private static func isHouse(_ x: Int, _ y: Int) -> Bool { house.contains(x) && y >= roof }

    private struct Scene {
        let photo: FilmPixels
        let image: UIImage
        let depth: [Float]
    }

    /// A red house before a blue sky.
    private static func scene() throws -> Scene {
        var bytes: [UInt8] = [], depth: [Float] = []
        for y in 0..<height {
            for x in 0..<width {
                bytes += isHouse(x, y) ? [204, 76, 51, 255] : [90, 140, 230, 255]
                depth.append(isHouse(x, y) ? 0.9 : 0.05)
            }
        }
        let form = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        let data = try #require(CGDataProvider(data: Data(bytes) as CFData)), colors = FilmCutoutPictures.colors
        let image = try #require(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: colors,
                                         bitmapInfo: form, provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
        return Scene(photo: try #require(FilmPixels(width: width, height: height, bytes: bytes)), image: UIImage(cgImage: image), depth: depth)
    }

    /// The photo with the camera at `pose`, as large as it is: blue, green, red, opacity.
    private static func drawn(_ textures: FilmSwingTextures, _ swing: FilmSwing, _ pose: FilmSwing.Pose) throws -> [UInt8] {
        let pipeline = try #require(FilmSwingPipeline.shared)
        let form = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        form.usage = [.renderTarget, .shaderRead]
        let target = try #require(pipeline.device.makeTexture(descriptor: form)), buffer = try #require(pipeline.queue.makeCommandBuffer())
        let lines = swing.lines(pose, photo: PhotoPair.Rect(x: 0, y: 0, width: Double(width), height: Double(height)), size: (Double(width), Double(height)))
        pipeline.draw(textures, FilmSwingUniforms(lines: lines, more: .zero), whole: target, subject: nil, with: buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        #expect(buffer.error == nil)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return bytes
    }

    /// Where the house's middle is, in points from the left, over the rows of its upper half; how red a point is tells its share.
    private static func middle(_ bytes: [UInt8]) -> Double {
        var sum = 0.0, all = 0.0
        for y in roof + 20..<roof + 80 {
            for x in 0..<width {
                let at = (y * width + x) * 4, red = min(max((Double(bytes[at + 2]) - 90) / 114, 0), 1)
                sum += red * (Double(x) + 0.5)
                all += red
            }
        }
        return sum / max(all, 1)
    }

    @Test("Before it swings the photo is the photo; then the house goes aside before the sky, as far as the core says")
    func theShaderDrawsWhatTheCoreWorkedOut() throws {
        let scene = try Self.scene(), photo = scene.photo, depth = scene.depth, pipeline = try #require(FilmSwingPipeline.shared, "The shader does not compile")
        let layers = try #require(FilmSwingLayers(photo: photo, depth: depth)), swing = FilmSwing(width: Self.width, height: Self.height, depth: depth)
        let textures = try #require(FilmSwingTextures(layers, photo: scene.image, on: pipeline.device))
        let still = try Self.drawn(textures, swing, swing.pose(0, strength: 0))
        var off = 0
        for index in 0..<Self.width * Self.height {
            for (mine, theirs) in [(2, 0), (1, 1), (0, 2)] { off += abs(Int(still[index * 4 + mine]) - Int(photo.bytes[index * 4 + theirs])) }
        }
        #expect(Double(off) / Double(Self.width * Self.height * 3) < 1.5, "\(off)")
        for time in [0, FilmSwing.seconds] {
            let pose = swing.pose(time), wanted = swing.goes(0.9, at: pose) * Double(Self.width)
            let went = try Self.middle(Self.drawn(textures, swing, pose)) - Self.middle(still)
            print("FILM_SWING_APP time \(time) wanted \(wanted) went \(went)")
            #expect(abs(wanted) > 1 && abs(went - wanted) < 0.35 * abs(wanted), "\(time): \(went) instead of \(wanted)")
        }
    }

    /// In the background iOS refuses to make them (`FilmSmallerSizes`): the photo then goes without, and is still the photo.
    @Test("A photo has its smaller sizes; without them it is the same photo in one size")
    func smallerSizes() throws {
        let pipeline = try #require(FilmSwingPipeline.shared)
        let form = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 8, height: 8, mipmapped: true)
        let grey = [UInt8](repeating: 128, count: 8 * 8 * 4), photo = try #require(pipeline.device.makeTexture(descriptor: form))
        photo.replace(region: MTLRegionMake2D(0, 0, 8, 8), mipmapLevel: 0, withBytes: grey, bytesPerRow: 32)
        let made = try #require(pipeline.queue.withSmallerSizes(photo)), alone = try #require(photo.withoutSmallerSizes)
        #expect(pipeline.queue.isAnswering && made.mipmapLevelCount == 4 && alone.mipmapLevelCount == 1 && alone.width == 8)
        for (texture, level) in [(made, 2), (alone, 0)] {
            let side = 8 >> level
            var bytes = [UInt8](repeating: 0, count: side * side * 4)
            texture.getBytes(&bytes, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: level)
            #expect(bytes.allSatisfy { abs(Int($0) - 128) <= 1 }, "level \(level): \(bytes.prefix(4))")
        }
    }

    @Test("The depth model lies in the app and tells the sky from the roofs before it")
    func theModelAnswers() async throws {
        let place = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("FilmProof/siena.jpg").path
        let bundled = Bundle(for: FilmProofTests.self).path(forResource: "siena", ofType: "jpg")
        let photo = try #require(UIImage(contentsOfFile: place) ?? bundled.flatMap(UIImage.init(contentsOfFile:)))
        let (small, raw) = try #require(await FilmSwingMaker.shared.depth(of: photo), "No model in the app, or no answer")
        await FilmSwingMaker.shared.rest()
        let near = FilmDepthWindows.stretched(raw), row = small.width * small.height / 10
        #expect(near.count == small.width * small.height)
        let sky = near.prefix(row).reduce(0, +) / Float(row), roofs = near.suffix(row).reduce(0, +) / Float(row)
        print("FILM_SWING_APP sky \(sky) roofs \(roofs)")
        #expect(roofs - sky > 0.4, "sky \(sky), roofs \(roofs)")
    }
}
