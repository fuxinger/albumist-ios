import CoreImage
import Metal
import QuartzCore
import SwiftUI
import Testing
import UIKit
import AlbumistCore
@testable import Albumist
@testable import AlbumistMap

/// A large photo that answers a tilt of the iPhone (A220, E30-155), where only Apple's side can tell: its own light (HDR) goes along, on the
/// start page and in „Deine Zeitreise“, and what the effect costs. The rules of the tilt are the core's (`PhotoTiltTests` on Linux).
///
/// A simulator has no motion sensors: a hand of the test tilts it. Whether it is really brighter than white, how it feels and how evenly it
/// is drawn only the user's iPhone knows (`PhotoTiltMeasurement` in the diagnostic report). The two that play whole pages run in the Mac
/// proof only (mode film, optimized), with the free photos of the film's proof (`FilmProof/FOTOS.md`).
@Suite("A photo answers a tilt, in the app", .serialized)
struct PhotoTiltAppTests {
    // MARK: The light

    /// Four half-precise numbers a point, from the upper left.
    private struct Points {
        let width: Int
        let values: [Float]

        init(_ texture: any MTLTexture) {
            width = texture.width
            var halves = [UInt16](repeating: 0, count: texture.width * texture.height * 4)
            texture.getBytes(&halves, bytesPerRow: texture.width * 8, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
            values = halves.map { Float(Float16(bitPattern: $0)) }
        }

        subscript(_ x: Int, _ y: Int) -> SIMD3<Float> {
            let at = (y * width + x) * 4
            return SIMD3(values[at], values[at + 1], values[at + 2])
        }

        /// Where the red house's middle is, over the rows of its upper half.
        var house: Double {
            var sum = 0.0, all = 0.0
            for y in 80..<140 {
                for x in 0..<width where self[x, y].x > self[x, y].z { (sum, all) = (sum + Double(x) + 0.5, all + 1) }
            }
            return sum / max(all, 1)
        }

        func apart(from other: Points) -> Double {
            zip(values, other.values).reduce(0) { $0 + Double(abs($1.0 - $1.1)) } / Double(max(values.count, 1))
        }
    }

    /// The same photo, so many times brighter: over white, as the iPhone's camera keeps its lights.
    private static func bright(_ photo: UIImage, times: Double) throws -> UIImage {
        let linear = try #require(CGColorSpace(name: CGColorSpace.extendedLinearSRGB)), space = try #require(CGColorSpace(name: CGColorSpace.itur_2100_PQ))
        let image = CIImage(cgImage: try #require(photo.cgImage)).applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: log2(times)])
        let context = CIContext(options: [.workingFormat: CIFormat.RGBAh, .workingColorSpace: linear])
        return UIImage(cgImage: try #require(context.createCGImage(image, from: image.extent, format: .RGB10, colorSpace: space)), scale: 1, orientation: .up)
    }

    private static func drawn(_ textures: FilmSwingTextures, _ swing: FilmSwing, _ pose: FilmSwing.Pose, light: Float) throws -> Points {
        let pipeline = try #require(FilmSwingPipeline.shared, "the shader does not compile")
        let width = FilmSwingAppTests.width, height = FilmSwingAppTests.height
        let form = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: PhotoLightTexture.format, width: width, height: height, mipmapped: false)
        form.usage = [.renderTarget, .shaderRead]
        let target = try #require(pipeline.device.makeTexture(descriptor: form)), buffer = try #require(pipeline.queue.makeCommandBuffer())
        let all = PhotoPair.Rect(x: 0, y: 0, width: Double(width), height: Double(height))
        let lines = swing.lines(pose, photo: all, size: (Double(width), Double(height)))
        pipeline.draw(textures, FilmSwingUniforms(lines: lines, more: SIMD4(0, light, 0, 0)), whole: target, subject: nil, with: buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        #expect(buffer.error == nil)
        return Points(target)
    }

    @Test("The photo's own light stands where it was and is as bright, over white too")
    func theLightIsTakenAsItIs() async throws {
        let scene = try FilmSwingAppTests.scene(), pipeline = try #require(FilmSwingPipeline.shared)
        let made = await PhotoLightTexture.made(of: try Self.bright(scene.image, times: 3), level: .full, on: pipeline.device)
        let light = try #require(made), points = Points(light.texture)
        #expect(light.headroom > 1 && light.level == .full && points.width == FilmSwingAppTests.width)
        // Red 204 is 0.60 of white, so 1.81 now, and 1.53 in the screen's wider colours: 1.20 in its own steps. The sky's blue 230: 1.42.
        let house = points[75, 150], sky = points[75, 20]
        print("TILT_FACT light: house \(house), sky \(sky), headroom \(light.headroom)")
        #expect(abs(house.x - 1.20) < 0.08 && house.x > 2 * house.z, "the house: \(house)")
        #expect(abs(sky.z - 1.42) < 0.08 && sky.z > 1.2 * sky.x, "the sky, at the top: \(sky)")
        #expect(await PhotoLightTexture.made(of: scene.image, level: .full, on: pipeline.device) == nil, "an ordinary photo has no light of its own")
    }

    @Test("While it answers it is drawn in that light, point for point at rest, and its house goes as far as the core says")
    func theLightGoesAlong() async throws {
        let scene = try FilmSwingAppTests.scene(), pipeline = try #require(FilmSwingPipeline.shared)
        let layers = try #require(FilmSwingLayers(photo: scene.photo, depth: scene.depth))
        let swing = FilmSwing(width: FilmSwingAppTests.width, height: FilmSwingAppTests.height, depth: scene.depth)
        var textures = try #require(FilmSwingTextures(layers, photo: scene.image, on: pipeline.device, colors: PhotoDepth.colors))
        let light = try #require(await PhotoLightTexture.made(of: try Self.bright(scene.image, times: 3), level: .full, on: pipeline.device))
        textures.light = light
        let own = Points(light.texture), still = try Self.drawn(textures, swing, .rest, light: 1), plain = try Self.drawn(textures, swing, .rest, light: 0)
        #expect(still.apart(from: own) < 0.012, "at rest it is not the light: \(still.apart(from: own))")
        #expect((plain.values.max() ?? 2) <= 1.001, "without its light it is an ordinary photo")
        let pose = swing.pose(FilmSwing.seconds), wanted = swing.goes(0.9, at: pose) * Double(FilmSwingAppTests.width)
        let moved = try Self.drawn(textures, swing, pose, light: 1), went = moved.house - still.house
        print("TILT_FACT light: at rest \(still.apart(from: own)) apart, tilted the house went \(went) of \(wanted), its red \(moved[75, 150].x)")
        #expect(abs(wanted) > 1 && abs(went - wanted) < 0.35 * abs(wanted), "\(went) instead of \(wanted)")
        #expect(abs(moved[75, 150].x - own[75, 150].x) < 0.03, "it lost its light by the tilt")
    }

    // MARK: The pages

    /// Holds the iPhone still, or tilts it 12 degrees to the right and back in three seconds, a third of that upwards, then rests a second.
    @MainActor
    private final class Hand {
        var began: Double?

        func reading() -> PhotoTilt.Reading {
            let now = CACurrentMediaTime()
            guard let began else { return PhotoTilt.Reading(time: now) }
            let time = (now - began).truncatingRemainder(dividingBy: 4), turns = time < 3 ? 4 * Double.pi * sin(2 * Double.pi * time / 3) : 0
            return PhotoTilt.Reading(time: now, turnsUp: turns / 3, turnsRight: turns, flat: -0.6, shaken: 0.01)
        }
    }

    /// How evenly the app's pictures come.
    @MainActor
    private final class Pace: NSObject {
        private var gaps: [Double] = []
        private var last: Double?
        private var link: CADisplayLink?

        func begin() {
            (gaps, last) = ([], nil)
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        func end() -> String {
            link?.invalidate()
            let all = gaps.reduce(0, +), late = gaps.count(where: { $0 > 1 / 30.0 + 0.004 })
            return "\(Int((Double(gaps.count) / max(all, 0.001)).rounded())) a second, \(late) of \(gaps.count) late, "
                + "longest \(Int(((gaps.max() ?? 0) * 1_000).rounded())) ms"
        }

        @objc private func tick(_ link: CADisplayLink) {
            if let last { gaps.append(link.timestamp - last) }
            last = link.timestamp
        }
    }

    /// The layers in which a photo is drawn while it answers, and how bright they may be.
    @MainActor
    private static func lights(in layer: CALayer) -> [CAMetalLayer] {
        let own = (layer as? CAMetalLayer).map { $0.pixelFormat == PhotoLightTexture.format ? [$0] : [] } ?? []
        return own + (layer.sublayers ?? []).flatMap(lights)
    }

    @MainActor
    private static func said(_ layer: CAMetalLayer) -> String {
        "\(layer.preferredDynamicRange.rawValue), headroom \(layer.contentsHeadroom), \(layer.toneMapMode.rawValue), "
            + "\(Int(layer.drawableSize.width)) x \(Int(layer.drawableSize.height))"
    }

    @MainActor
    private static func until(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
        let end = CACurrentMediaTime() + seconds
        while CACurrentMediaTime() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    @MainActor
    private static func tidy() {
        PhotoTiltSensor.shared.give(nil)
        BrightCopies.shared.forgetGiven()
        PhotoLightNow.shared.useOwn()
    }

    @MainActor
    private static func photo(_ name: String, width: Double) throws -> UIImage {
        let photo = try #require(FilmProofTests.photo(named: name), "no photo \(name)"), format = UIGraphicsImageRendererFormat()
        (format.scale, format.preferredRange) = (1, .standard)
        let size = CGSize(width: width, height: (width * photo.size.height / photo.size.width).rounded())
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in photo.draw(in: CGRect(origin: .zero, size: size)) }
    }

    @Test("The start page's photo answers a hand, in its own light, and comes to rest", .enabled(if: FilmProofGate.isOn))
    @MainActor
    func theStartPage() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene), hand = Hand(), pace = Pace()
        let model = ScreenImageTests.StartState.film.model(), trip = try #require(model.proposals.first)
        let id = try #require(model.proposalCoverIDs(for: trip).first), ordinary = try Self.photo("montalcino-strasse", width: 1_860)
        let columns = Int((window.bounds.width * scene.traitCollection.displayScale).rounded())
        let pixels = TravelStageLoader.Size(columns: columns, foot: 1, words: 1).pixels
        try #require(ThumbnailCache.shared.keepCover(ordinary, screenshot: false, for: id, pixels: pixels), "not sharp enough for \(pixels)")
        BrightCopies.shared.give([id: try Self.bright(ordinary, times: 1.8)])
        PhotoLightNow.shared.give(headroom: 8)
        PhotoTiltSensor.shared.give { hand.reading() }
        window.rootViewController = UIHostingController(rootView: ScreenTabs(selected: 0) { OverviewView() }
            .environment(model).environment(Purchases.shared).environment(\.scenePhase, .active))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            Self.tidy()
        }
        let start = CACurrentMediaTime()
        #expect(await Self.until(90) { !Self.lights(in: window.layer).isEmpty }, "the photo's depth or its light did not come")
        print("TILT_FACT start page: ready after \(Int((CACurrentMediaTime() - start).rounded())) s")
        try await Task.sleep(for: .seconds(2))
        pace.begin()
        try await Task.sleep(for: .seconds(5))
        print("TILT_FACT start page, held still: \(pace.end())")
        hand.began = CACurrentMediaTime()
        pace.begin()
        try await Task.sleep(for: .seconds(12))
        print("TILT_FACT start page, tilted: \(pace.end())")
        for layer in Self.lights(in: window.layer) { print("TILT_FACT start page, layer: \(Self.said(layer))") }
        let light = try #require(Self.lights(in: window.layer).first)
        #expect(light.preferredDynamicRange == .constrainedHigh && light.contentsHeadroom > 1 && light.toneMapMode == .ifSupported, "\(Self.said(light))")
        // Another page in front: it comes to rest, and the report has its line.
        model.isOnScreen = false
        try await Task.sleep(for: .seconds(2))
        let line = WorldMapDiagnostics.lines().first { $0.hasPrefix("photo tilt, start page") }
        print("TILT_FACT \(line ?? "no line in the report")")
        #expect(line?.contains("depth for 1 ") == true && line?.contains("own light yes") == true)
    }

    /// Twice the same journey with the photos' own light, first without a hand: the difference is what the effect costs. The second year is
    /// held as by a finger, or nobody sees much of it.
    @Test("In the time journey the year's photo keeps its light and answers", .enabled(if: FilmProofGate.isOn), arguments: [false, true])
    @MainActor
    func theJourney(tilts: Bool) async throws {
        defer { Self.tidy() }
        PhotoLightNow.shared.give(headroom: 8)
        let hand = Hand(), italy = TimeJourneyProbe.italy, name = tilts ? "with the effect" : "without it"
        let years = [
            TimeJourneyProbe.Year(year: 2016, place: .init(german: "Frankreich", english: "France"), photos: ["paris", "siena", "lissabon-bica"]),
            TimeJourneyProbe.Year(year: 2018, place: italy, photos: ["montalcino-strasse", "montepulciano", "pienza", "montalcino"]),
            TimeJourneyProbe.Year(year: 2019, place: italy, photos: ["florenz", "asciano", "florenz-ponte-vecchio"]),
            TimeJourneyProbe.Year(year: 2022, place: .init(german: "Portugal", english: "Portugal"), photos: ["lissabon-morgen", "lissabon-tram"]),
            TimeJourneyProbe.Year(year: 2025, place: italy, photos: ["san-quirico-zypressen", "san-gimignano", "monticchiello"]),
        ]
        if tilts { PhotoTiltSensor.shared.give { hand.reading() } }
        var held: Double?, seen: Set<String> = [], end = "", bright = 0
        try await TimeJourneyProbe.play(isDark: true, years: years, begins: { show, images in
            let own = try images.mapValues { try Self.bright($0, times: 1.8) }
            BrightCopies.shared.give(own)
            show.tilt.staysOn = true
        }, looks: { show, window in
            let now = CACurrentMediaTime()
            if held == nil, show.shining == 1 {
                held = now
                hand.began = now
                show.hold(true)
            }
            if let since = held, now - since > 14, show.moment.clock?.isHeld == true { show.hold(false) }
            for layer in Self.lights(in: window.layer) { seen.insert(Self.said(layer)) }
            if show.moment.clock != nil { (end, bright) = ("\(show.pace.line); \(show.tilt.line)", show.pace.bright) }
        })
        print("TILT_FACT journey \(name): \(end)")
        for layer in seen.sorted() { print("TILT_FACT journey \(name), layer: \(layer)") }
        #expect(bright >= 3, "the years' photos do not shine")
        #expect(tilts ? seen.contains { $0.hasPrefix(CALayer.DynamicRange.high.rawValue) } : seen.isEmpty, "\(seen)")
    }
}
