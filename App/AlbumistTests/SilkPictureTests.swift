#if ALBUMIST_OWNER
import Metal
import Testing
import UIKit
@testable import Albumist

/// The silk thread (A299) as Metal draws it: beside the draft's own picture (A289, single fibres drawn by its program), hidden by what stands in
/// front of it, and quiet while it rests. Its way and its fibres are `SilkTests` on Linux.
@MainActor
@Suite("Silk thread", .serialized)
struct SilkPictureTests {
    struct Tile: CustomTestStringConvertible, Sendable {
        let width: Double
        let size: SIMD2<Double>
        /// The draft's picture on a dark ground, the mean colour of every 10 by 10 points of the screen.
        let draft: String

        var testDescription: String { "\(width) pt" }

        func strand(_ machine: SilkMachine) throws -> SilkStrand {
            let far = max(12, width * 0.9) * 2
            let knots = [(-far, 0.72), (size.x * 0.18, 0.52), (size.x * 0.42, 0.30), (size.x * 0.62, 0.56), (size.x * 0.80, 0.74), (size.x + far, 0.30)]
                .map { SilkPoint(x: $0.0, y: $0.1 * size.y, width: width) }
            let way = SilkWay(through: knots, step: 0.8)
            let bundle = try #require(SilkBundle(SilkYarn(along: way, spin: .init(width: width, seed: 3)), on: machine))
            return SilkStrand(way: way.shimmering(from: 3), bundle: bundle, shadows: [SilkShadow(beside: SIMD2(1.5, 2.5), spread: 1.6, dark: 0.4)])
        }
    }

    nonisolated static let tiles = [
        Tile(width: 2.6, size: SIMD2(150, 60), draft: """
            CAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLGgsPGQkNCgkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCQkLKA4TKA0R\
            DAkLCAgKFAcLEggLCAkLCAkLCAkLCAkLCAkLCAkLHgsPJQsQJgwRCwkLCAkLCAkLCAkLCAkLDQgLFgcLEAkMCAkLCAkLGQwPLBEUCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkL\
            EQgLHgkOIQoPGQoOCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkL
            """),
        Tile(width: 9, size: SIMD2(170, 90), draft: """
            CAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkL\
            CAkLCAkLCAkLCAkLJQ0RSA8XMwgQEwgLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLEgsOayMoaR8lGwoOFAcLOQYPIQgNCAkLCAkLCAkLCAkLCAkLCAkLCAkLCQkLJQ4S\
            XBghiCQuRBgbCwoLCAkLCAkLCggKOAYQMggRDAkLCAkLCAkLCAkLCAkLWSImchgkZRUgOA8VDwkLCAkLCAkLCAkLCAkLCAkLCQkLLQgQSwkVFQkNCwkLGAwPfSkvbi0vCwgKCAkLCAkL\
            CAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLGQcMSwkVWQ8aeh4oPBcaCAkKCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkKCAgKBwgKCAkLCAkLCAkLCAkLCAkLCAkL\
            CAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkL
            """),
        Tile(width: 24, size: SIMD2(260, 150), draft: """
            CAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkL\
            CAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkL\
            CAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCgkLHwoPPAwUTQ4ZNQkSFAcLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkL\
            CAkLCAkLCAkLCAkLCAkLGwsPUBAakiczwjtGjRUpWwgYSAQRKAQMCQgKCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLDgwOJhIUdCIpliEuwUdNtjtE\
            cBMhbw4ebQ0dXgkYMAQNCAgKCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLEAsNCAkLCAkLCAkLGw4QTRgdmzk8oio1sT5Dm0FCKhYYGgwPDwcKNwcQYQoZYgoZLAYOCAgKCAkLCAkL\
            CAkLCAkLCAkLCAkLCAkLFAwOJBATCAkLJg4SWBEcdRcjnjM6qDM7qzk+cS8wIRITGw0QCAkLCAkLBwgKLwYOWggXTgUTMAQNDgcKCAkLCAkLCAkLCAkLCAkLFQ0PQRodlSQwhiAsnh8w\
            hhUnpDQ7liwzaSAlNhUXHg8REAoNCAkLCAkLCAkLCAkLCAgKOQgRZQsaUgcUPQMOEgYKCAkLCAkLCAkLGA0PYScqqTA6tTZBrSY3oiEynDA3XR8jIAwPEwkMDAkLCAkLCAkLCAkLCAkL\
            CAkLCAkLCAkLCAgKJAcNUQgUYQoYUQcUIQcMEggMPw4WiycyuzdCuzhDuUpMZRoiNhAVFQ0OCgkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLFgcLPgUPSwUSSwQS\
            XwkZkBsswz5JujNAkzE3MBIWCAkKCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLDAkLFAgLQAcRZAsZfhQjoSQziSQvShYbGQ0QCAkLCAkLCAkLCAkL\
            CAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLDAkMEAkMHQkNKAoQIgwQGA0PEAwOCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkL\
            CAkLCAkLCAkLCAkLCAkLCAkLCAkLCwkMEgoNCwkMCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkL\
            CAkLCAkLCAkLCAkLCAkL
            """)
    ]
    static let ground = SIMD3(0.03, 0.035, 0.045)

    /// Blue, green, red and share of every pixel.
    static func drawn(_ strands: [SilkStrand], _ screen: SilkScreen, _ machine: SilkMachine) throws -> (bytes: [UInt8], milliseconds: Double) {
        let width = Int(screen.width * screen.scale), height = Int(screen.height * screen.scale)
        let form = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: SilkMachine.format, width: width, height: height, mipmapped: false)
        form.usage = [.renderTarget, .shaderRead]
        let target = try #require(machine.device.makeTexture(descriptor: form)), buffer = try #require(machine.queue.makeCommandBuffer())
        machine.draw(strands, on: target, screen, with: buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        #expect(buffer.error == nil)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return (bytes, (buffer.gpuEndTime - buffer.gpuStartTime) * 1_000)
    }

    private static func machine() async throws -> SilkMachine { try #require(await SilkMachine.shared.value, "the program for the silk does not compile") }

    @Test(arguments: tiles) func itLooksLikeTheDraft(tile: Tile) async throws {
        let machine = try await Self.machine(), strand = try tile.strand(machine), screen = SilkScreen(width: tile.size.x, height: tile.size.y, scale: 3)
        let picture = try Self.drawn([strand], screen, machine), draft = try #require(Data(base64Encoded: tile.draft))
        let columns = Int(tile.size.x) / 10, rows = Int(tile.size.y) / 10, line = Int(tile.size.x) * 3
        #expect(draft.count == columns * rows * 3)
        var off = 0.0, most = 0.0, thread = 0, page = [UInt8]()
        for at in 0..<(line * Int(tile.size.y) * 3) {
            let clear = 1 - Double(picture.bytes[at * 4 + 3]) / 255
            for part in 0..<3 { page.append(UInt8(min(255, Double(picture.bytes[at * 4 + 2 - part]) + clear * Self.ground[part] * 255))) }
            page.append(255)
        }
        for row in 0..<rows {
            for column in 0..<columns {
                for part in 0..<3 {
                    var sum = 0.0
                    for y in 0..<30 { for x in 0..<30 { sum += Double(page[((row * 30 + y) * line + column * 30 + x) * 4 + part]) } }
                    let mine = sum / 900, its = Double(draft[(row * columns + column) * 3 + part])
                    guard abs(its - Self.ground[part] * 255) > 6 || abs(mine - its) > 6 else { continue }
                    (off, most, thread) = (off + abs(mine - its), max(most, abs(mine - its)), thread + 1)
                }
            }
        }
        print("SILK_FACT \(tile) \(strand.bundle.fibres) fibres, \(strand.bundle.points) points: off \(off / Double(max(1, thread))), most \(most), "
              + "cells \(thread), chip \(picture.milliseconds) ms")
        AtlasRenderingTests.emit("silk-\(Int(tile.width * 10))", Self.image(page, line, Int(tile.size.y) * 3)?.jpegData(compressionQuality: 0.9))
        #expect(thread > 12, "there is no thread")
        #expect(off / Double(max(1, thread)) < 3 && most < 12)
    }

    static func image(_ bytes: [UInt8], _ width: Int, _ height: Int) -> UIImage? {
        let form = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)
        guard let data = CGDataProvider(data: Data(bytes) as CFData), let colours = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: colours, bitmapInfo: form,
                       provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent).map { UIImage(cgImage: $0) }
    }

    /// Whatever stands in front of the thread hides it, thread and shadow alike, and only there.
    @Test func whatStandsInFrontHidesIt() async throws {
        let machine = try await Self.machine(), tile = Self.tiles[1], screen = SilkScreen(width: tile.size.x, height: tile.size.y, scale: 3)
        let form = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 2, height: 1, mipmapped: false)
        let front = try #require(machine.device.makeTexture(descriptor: form))
        front.replace(region: MTLRegionMake2D(0, 0, 2, 1), mipmapLevel: 0, withBytes: [UInt8(255), UInt8(0)], bytesPerRow: 2)
        var strand = try tile.strand(machine)
        strand.way = SilkWay(points: strand.way.points.map { point in
            var made = point
            made.hidden = 1
            return made
        })
        strand.cover = .init(texture: front, place: SilkCoverPlace(place: SIMD4(0, 0, tile.size.x, tile.size.y)))
        let bytes = try Self.drawn([strand], screen, machine).bytes, line = Int(tile.size.x) * 3
        func solid(_ columns: Range<Int>) -> Int {
            (0..<Int(tile.size.y) * 3).reduce(0) { sum, row in sum + columns.filter { bytes[(row * line + $0) * 4 + 3] > 8 }.count }
        }
        #expect(solid(0..<line / 4 - 2) == 0 && solid(line * 3 / 4..<line) > 500)
    }

    /// It draws while something moves, comes to rest by itself, and then draws nothing more.
    @Test func atRestItDrawsNothing() async throws {
        let machine = try await Self.machine(), tile = Self.tiles[0]
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene), view = SilkView(machine)
        window.isHidden = false
        window.addSubview(view)
        defer { (window.isHidden, window.windowScene) = (true, nil) }
        view.frame = CGRect(x: 0, y: 100, width: tile.size.x, height: tile.size.y)
        view.layoutIfNeeded()
        let strand = try tile.strand(machine)
        view.show([strand])
        // A view new on the screen draws with the screen's next picture, on a busy Mac after a count that begins at once (nights of 31.12. and
        // 1.1., Z870), and the window's own first picture may ask for it once more (Mac proof 53098906750). Then it rests.
        var told: [String] = []
        for _ in 0..<20 {
            let before = view.pace.still
            CATransaction.flush()
            told.append("\(view.pace.still)\(view.layer.needsDisplay() ? "!" : "")")
            try await Task.sleep(for: .milliseconds(100))
            if before > 0, view.pace.still == before { break }
        }
        let still = view.pace
        try await Task.sleep(for: .milliseconds(600))
        print("SILK_FACT at rest: single pictures \(told.joined(separator: " ")), then \(still.still), 600 ms later \(view.pace.still)")
        #expect((1...2).contains(still.still), "it does not come to rest")
        #expect(view.pace.still == still.still && view.pace.pictures == 0 && !view.isMoving, "it draws although it rests")
        var seconds = 0.0
        view.move({ now in
            seconds = now
            return now < 1
        }, picture: {
            var next = strand
            next.light.place.x = seconds * tile.size.x
            (next.light.around, next.light.lamp, next.light.reach) = (0.6, 0.8, 40)
            return [next]
        })
        for _ in 0..<100 where view.isMoving { try await Task.sleep(for: .milliseconds(50)) }
        let moved = view.pace
        print("SILK_FACT \(moved.line)")
        #expect(!view.isMoving && moved.pictures > 5)
        try await Task.sleep(for: .milliseconds(600))
        #expect(view.pace.pictures == moved.pictures && view.pace.still == moved.still, "it goes on drawing at rest")
    }

    /// The whole start page of an iPhone 18 Pro with a thread as wide as the draft's: how long the chip needs. Only told: a Mac's simulator is no iPhone.
    @Test func aWholeScreen() async throws {
        let machine = try await Self.machine(), screen = SilkScreen(width: 402, height: 874, scale: 3)
        let knots = [SilkPoint(x: -60, y: 520, width: 3.4), SilkPoint(x: 62, y: 578, width: 4), SilkPoint(x: 188, y: 462, width: 4.9),
                     SilkPoint(x: 264, y: 256, width: 4.6), SilkPoint(x: 370, y: 166, width: 3.5), SilkPoint(x: 470, y: 140, width: 3.2)]
        let way = SilkWay(through: knots), began = CACurrentMediaTime(), yarn = SilkYarn(along: way, spin: .init(width: way.widest))
        let made = (CACurrentMediaTime() - began) * 1_000, bundle = try #require(SilkBundle(yarn, on: machine))
        let strand = SilkStrand(way: way, bundle: bundle, shadows: [SilkShadow(beside: SIMD2(1.6, 6))])
        let times = try (0..<20).map { _ in try Self.drawn([strand], screen, machine).milliseconds }.sorted()
        print("SILK_FACT whole screen, \(yarn.fibres) fibres, \(yarn.points) points: made in \(made) ms, chip \(times[10]) ms, most \(times[19]) ms")
        #expect(times[10].isFinite)
    }
}
#endif
