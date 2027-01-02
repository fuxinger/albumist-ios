#if ALBUMIST_OWNER
import Metal
import Testing
import UIKit
@testable import Albumist

/// The start page's two layers (A299) as Metal draws them: beside the draft's own pictures (drawn by its program in a browser), the thread hidden by what
/// stands in front of it, and quiet while it rests. Its way and its fibres are `SilkTests` on Linux.
@MainActor
@Suite("Silk thread", .serialized)
struct SilkPictureTests {
    struct Tile: CustomTestStringConvertible, Sendable {
        let width: Double
        let size: SIMD2<Double>
        /// The draft's picture on a dark ground, the mean colour of every 10 by 10 points of the screen.
        let draft: String

        var testDescription: String { "\(width) pt" }

        var way: SilkWay {
            let far = max(12, width * 0.9) * 2
            let knots = [(-far, 0.72), (size.x * 0.18, 0.52), (size.x * 0.42, 0.30), (size.x * 0.62, 0.56), (size.x * 0.80, 0.74), (size.x + far, 0.30)]
                .map { SilkPoint(x: $0.0, y: $0.1 * size.y, width: width) }
            return SilkWay(through: knots).evened().spun().shimmering()
        }

        /// Without its own light: the draft had none.
        var thread: VoyagePicture.Thread {
            VoyagePicture.Thread(way: way, light: SilkLight(), shadow: SilkShadow(beside: SIMD2(1.5, 2.5), spread: 1.6, dark: 0.4), glow: SilkGlow(much: 0))
        }

        func screen(_ scale: Double = 3) -> SilkScreen { SilkScreen(width: size.x, height: size.y, scale: scale) }
    }

    nonisolated static let tiles = [
        Tile(width: 2.6, size: SIMD2(150, 60), draft: """
            CAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCQkLHwsPGwkOCgkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCQkLJA0RKw\
            0SDgkLCAgKFwgMFggNCAkLCAkLCAkLCAkLCAkLCAkLIAoPIgoPHwoOCggLCAkLCAkLCAkLCAkLDggLGwgNEQkMCAkLCAkLGAwPKg8TCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkL\
            CAkLEAgLFwgMHQkNFQoNCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkL
            """),
        Tile(width: 9, size: SIMD2(170, 90), draft: """
            CAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCA\
            kLCAkLCAkLCAkLCAkLJQ0RSQ4YNQgRFAgMCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLEQsNZSAmcCQpIAoOGAcLPAYQHwgNCAkLCAkLCAkLCAkLCAkLCAkLCQkLCwkM\
            HQsPSRIZdSAoOhQYCAkKCAkLCAkLDAgLPQYQMAgQCwkLCAkLCAkLCAkLCgkLXSUncBQhWBAaLQ0SCwgLCAkLCAkLCAkLCAkLCAkLCgkLLgcPRwgUEwkMCgkLFg0PcCUpYiMnDQkLCA\
            kLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLGAgMRggTUwwXZRYfMRIVCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkKCQgKBwgKCAkLCAkLCAkLCAkL\
            CAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkL
            """),
        Tile(width: 24, size: SIMD2(260, 150), draft: """
            CAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCA\
            kLCAkLCggKCQkKCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCQkLCwgKDwkLDQkMDQkLCQgKCQkKCAkLCAkLCAkL\
            CAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCQkLEQkMGwsPPhEXUA4ZPQsVIAgOEQgLCQkKCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCA\
            kLCAkLCAkLCAkLCAkLCAkLCAkLGQwPVxYelyUzuDdDjxYqXwkZRwMRMgQNEwcKCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCgkLEwoMgCkvsi48\
            0FxdtDZAbBAfZgwbUwcUSAURMAUNEQcLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLDAkMDgkMGgkNNAoQmTc7tTdB0llankZGIQwQDQgKCwcJLQYOTQUSVAcUOgcQCg\
            gKCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLJg0RGQkNMQwSVQ8aahAekysznSo0qDg+ejU2FgoNCAkLCAkLCAkLCAgJNgcPUgcUTwYUNwYQEggLCAkLCAkLCAkLCAkLCAkLCAkLNxYY\
            kSgwhyIslx0thhcomys1iyEsUREZHwwPCAgKCAkLCAkLCAkLCAkLCAkLDggKTQoVZwwbbA4cTwgUGwYLDgkMDAkMCwkMEQoNVCEkpDA5mykzkB0rjhwqkCQvVRgfFgoNCwgLCAkLCA\
            kLCAkLCAkLCAkLCAkLCAkLCAkLDggLNgkRVggVZgsaWAgWJgcOFAkNNA4UfSEsvD5HqC06pD5BSBEYIgoPCQgKCAgKCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCQkL\
            EwgLQwURVgcWXQgYaQwdjB4tuzdDvDRAjjc6IRMUCAkKCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLDQcKQQgSag0chxgnmiEwdBsmPBMYDQ\
            oMCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAgKFAgMJQoPGwoODgoMCAkKCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkL\
            CAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCA\
            kLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkLCAkL
            """)
    ]
    static let ground = SIMD3(0.03, 0.035, 0.045)

    /// One of the two layers of a scene: the photos with the dark over them, on black (`isFloor`), or the silk alone. Blue, green, red and share of
    /// every pixel.
    static func drawn(_ scene: SilkScene, isFloor: Bool = false, isAlone: Bool = false, _ screen: SilkScreen,
                      _ machine: SilkMachine) throws -> (bytes: [UInt8], milliseconds: Double) {
        let width = Int((screen.width * screen.scale).rounded()), height = Int((screen.height * screen.scale).rounded())
        let form = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: SilkMachine.format, width: width, height: height, mipmapped: false)
        form.usage = [.renderTarget, .shaderRead]
        let target = try #require(machine.device.makeTexture(descriptor: form)), buffer = try #require(machine.queue.makeCommandBuffer())
        machine.draw(isFloor ? .floor : isAlone ? .alone : .top, of: machine.moment(scene, on: screen), in: SilkField(), on: target, with: buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        #expect(buffer.error == nil)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return (bytes, (buffer.gpuEndTime - buffer.gpuStartTime) * 1_000)
    }

    /// The same as a picture in the wide colours, as the iPhone's screen has it: for the pictures of whole pages (`VoyageProbe`).
    static func picture(_ scene: SilkScene, _ size: CGSize, isFloor: Bool = false, isAlone: Bool = false, _ machine: SilkMachine) throws -> UIImage? {
        let screen = SilkScreen(width: size.width, height: size.height, scale: 2, isWide: true)
        let bytes = try drawn(scene, isFloor: isFloor, isAlone: isAlone, screen, machine).bytes
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        return image(bytes, Int((screen.width * 2).rounded()), Int((screen.height * 2).rounded()), space)
    }

    /// Blue, green, red and share of every pixel, as `drawn` has them.
    static func image(_ bytes: [UInt8], _ width: Int, _ height: Int, _ space: CGColorSpace) -> UIImage? {
        let form = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return CGDataProvider(data: Data(bytes) as CFData).flatMap { data in
            CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space, bitmapInfo: form, provider: data,
                    decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }.map { UIImage(cgImage: $0) }
    }

    private static func machine() async throws -> SilkMachine { try #require(await SilkMachine.shared.value, "the programs for the silk do not compile") }

    // MARK: Beside the draft

    /// How far the colours of every 10 by 10 points are from the draft's: on the mean and at most, of 255; and how many of them there are.
    private struct Compared {
        var off: Double
        var most: Double
        var cells: Int
    }

    /// `part`: only of these columns and rows.
    private static func compared(_ bytes: [UInt8], on ground: SIMD3<Double>, _ screen: SilkScreen, with draft: String,
                                 in part: ClosedRange<Int>? = nil) throws -> Compared {
        let draft = try #require(Data(base64Encoded: draft)), side = Int(10 * screen.scale), line = Int(screen.width * screen.scale)
        let columns = Int(screen.width) / 10, rows = Int(screen.height) / 10
        #expect(draft.count == columns * rows * 3)
        var off = 0.0, most = 0.0, cells = 0
        for cell in 0..<columns * rows where part.map({ $0.contains(cell % columns) && $0.contains(cell / columns) }) ?? true {
            var sums = SIMD3(0.0, 0, 0)
            for y in 0..<side {
                for x in 0..<side {
                    let at = ((cell / columns * side + y) * line + cell % columns * side + x) * 4, clear = 1 - Double(bytes[at + 3]) / 255
                    sums += SIMD3(Double(bytes[at + 2]), Double(bytes[at + 1]), Double(bytes[at])) + ground * 255 * clear
                }
            }
            for part in 0..<3 {
                let mine = sums[part] / Double(side * side), its = Double(draft[cell * 3 + part])
                guard abs(its - ground[part] * 255) > 6 || abs(mine - its) > 6 else { continue }
                (off, most, cells) = (off + abs(mine - its), max(most, abs(mine - its)), cells + 1)
            }
        }
        return Compared(off: off / Double(max(1, cells)), most: most, cells: cells)
    }

    @Test(arguments: tiles) func itLooksLikeTheDraft(tile: Tile) async throws {
        let machine = try await Self.machine(), screen = tile.screen(), scene = SilkScene(picture: VoyagePicture(threads: [tile.thread]))
        let drawn = try Self.drawn(scene, screen, machine), found = try Self.compared(drawn.bytes, on: Self.ground, screen, with: tile.draft)
        print("SILK_FACT \(tile): off \(found.off), most \(found.most), cells \(found.cells), chip \(drawn.milliseconds) ms")
        #expect(found.cells > 12, "there is no thread")
        #expect(found.off < 3 && found.most < 12)
    }

    /// A photo half out of the dark, its edges melting into it, and the page's own dark over it: a free one (`FilmProof/FOTOS.md`).
    @Test func aPhotoComesOutOfTheDarkAsInTheDraft() async throws {
        let machine = try await Self.machine(), screen = SilkScreen(width: 150, height: 200, scale: 3)
        let photo = try #require(FilmProofTests.photo(named: "start-rom")?.cgImage), space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let paper = try #require(CGContext(data: nil, width: photo.width, height: photo.height, bitsPerComponent: 8, bytesPerRow: photo.width * 4, space: space,
                                           bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        paper.draw(photo, in: CGRect(x: 0, y: 0, width: photo.width, height: photo.height))
        let rome = try #require(paper.makeImage().flatMap { SilkPrint($0, on: machine) })
        var shot = VoyagePicture.Shot(photo: "rom", place: SIMD4(10, 10, 130, 180), part: SIMD4(0.1, 0.2, 0.8, 0.5))
        (shot.light, shot.edges) = (0.8, SIMD4(30, 30, 30, 60))
        let scene = SilkScene(picture: VoyagePicture(shots: [shot], shade: VoyageShade()), prints: ["rom": rome])
        let drawn = try Self.drawn(scene, isFloor: true, screen, machine), found = try Self.compared(drawn.bytes, on: SIMD3(0, 0, 0), screen, with: Self.photo)
        print("SILK_FACT photo: off \(found.off), most \(found.most), cells \(found.cells), chip \(drawn.milliseconds) ms")
        AtlasRenderingTests.emit("silk-photo", Self.image(drawn.bytes, 450, 600, space)?.jpegData(compressionQuality: 0.9))
        #expect(found.cells > 200, "there is no photo")
        // Its edges fray like a cloud, and every chip makes another cloud of that; the photo itself is the draft's.
        #expect(found.off < 3 && found.most < 18)
        let middle = try Self.compared(drawn.bytes, on: SIMD3(0, 0, 0), screen, with: Self.photo, in: 4...10)
        print("SILK_FACT the photo's middle: off \(middle.off), most \(middle.most), cells \(middle.cells)")
        #expect(middle.cells > 100 && middle.off < 1.5 && middle.most < 5)
    }

    private static let photo = """
        AAEDAAEDAAEDAAEDAAEDAAEDAAEDAAEDAAEDAAEDAAEDAAEDAAEDAAEDAAEDAAECAAECAQMFBQcKBwkNBggMBAYKBAYJAwUIAgQHAgQGAQMFAAEDAAECAAECAAAAAQIDExceKS86NDtHMT\
        hFKjI/KDE+JS48ISo3Iio3HyYxDhIYAAEBAAAAAAAAAwQGJCk0TlZnXmd6VWF3T11zTVtySlhvR1VrSVdtRVJmJCs1AwMFAAAAAAAABAUHJyw2Vl5wZG+EYG2FWmmCWmiCV2Z/VWR9VmR9\
        UV1zLzRABQYIAAAAAAAABAQGJyo0VFprY2yDYm2EYGuDXmqCX2uDYGuCYWyCV2B0NDlEBgYHAAAAAAAAAgMEIiUuUlhoY2p/Zm2DbXOHeHyOgoOUfH+QfH+QbG9+OT1GBAQFAAAAAAAAAw\
        MELCwzYGBseXiGgH+MhYKPi4iUjImVi4iVh4aUcHJ/HiczAgUHAAAAAAAAAwMDMy8zbGZti4OJjoaMjoWMjoWOjoWOj4eQjIWPbGZvKCYpBAQEAAAAAAAABQMDOzIweGlnpo6FtJuPppGL\
        p5GLqpWNrpqVeG90d11UNyUcCQUDAAAAAAAACggEXVM8xLKD6dif6tui0r6Q0sWVraF/hnFkW1BQRDxCJCAjBQQFAAAAAAAAAQEBMiwhdWdOcGtZODs8Q0NFZlpNWlFUSEJFTkdHSD8+Jy\
        EhBQQEAAAAAAABAAEBEA8RNC8wNi0wTkRHVUZEVUNCU0hLSUZMRkVMPz1EHx4iBAQEAAABAAEDAQEDDQcHBAgKCQ0QHh8iNCUjRzU1QTU3Pj9INjQ7MS4zHx4jBAMFAAEDAAEDAQEDCgUF\
        BAUHAwUIFBMWNRwWMSQlPi0sMS40MiswLCUnGBUXAwMEAAEDAAEEAAIECAkLDhEWEBEVDhEWDhEWEhQZFhccERQaEBMYCwwQAgQHAAEEAAEEAAIEAAIEBgYJCQoNBgkMBwkNAwUJBgYKBQ\
        UIBAYJCAoPBQcKAQIFAAIEAAIEAAIFAAIFAAIFAAIFAAIFAAIFAAIFAQIFAAIFAAIFAAIFAAIFAAIFAAIFAAIFAAIGAAIGAAIGAAIGAAIGAAIGAAIGAAIGAAIGAAIGAAIGAAIGAAIGAAIG\
        AAIGAAIGAAIGAAIGAAIGAAIGAAIGAAIGAAIGAAIGAAIGAAIGAAIGAAIGAAIGAAIG
        """

    /// Whatever stands in front of the thread hides it, thread and shadow alike, and only there.
    @Test func whatStandsInFrontHidesIt() async throws {
        let machine = try await Self.machine(), tile = Self.tiles[1], screen = tile.screen(), space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let grey = try #require(Self.image([UInt8](repeating: 128, count: 64), 4, 4, space)?.cgImage)
        let front = VoyageFront.Full(columns: 2, rows: 2, part: [255, 0, 255, 0], isGround: false)
        let half = try #require(SilkPrint(grey, front: front, on: machine)), place = SIMD4(0, 0, tile.size.x, tile.size.y)
        var thread = tile.thread
        (thread.way, thread.cover) = (thread.way.hidden(in: place), .init(photo: "front", place: place))
        let scene = SilkScene(picture: VoyagePicture(threads: [thread]), prints: ["front": half])
        let bytes = try Self.drawn(scene, screen, machine).bytes, line = Int(tile.size.x) * 3
        func solid(_ columns: Range<Int>) -> Int {
            (0..<Int(tile.size.y) * 3).reduce(0) { sum, row in sum + columns.filter { bytes[(row * line + $0) * 4 + 3] > 8 }.count }
        }
        #expect(solid(0..<line / 4 - 2) == 0 && solid(line * 3 / 4..<line) > 500)
    }

    // MARK: At rest and in motion

    /// It draws while something moves, comes to rest by itself, and then draws nothing more.
    @Test func atRestItDrawsNothing() async throws {
        let machine = try await Self.machine(), tile = Self.tiles[0]
        let windows = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: windows), view = SilkView(machine)
        window.isHidden = false
        window.addSubview(view)
        defer { (window.isHidden, window.windowScene) = (true, nil) }
        view.frame = CGRect(x: 0, y: 100, width: tile.size.x, height: tile.size.y)
        view.layoutIfNeeded()
        view.show(SilkScene(picture: VoyagePicture(threads: [tile.thread])))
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
        }, scene: {
            var next = tile.thread
            (next.light.around, next.light.lamp, next.light.reach, next.light.place.x) = (0.6, 0.8, 40, seconds * tile.size.x)
            return SilkScene(picture: VoyagePicture(threads: [next]))
        })
        for _ in 0..<100 where view.isMoving { try await Task.sleep(for: .milliseconds(50)) }
        let moved = view.pace
        print("SILK_FACT \(moved.line)")
        #expect(!view.isMoving && moved.pictures > 5)
        try await Task.sleep(for: .milliseconds(600))
        #expect(view.pace.pictures == moved.pictures && view.pace.still == moved.still, "it goes on drawing at rest")
    }

    /// The photo's layer is drawn with the thread, and not again while only the thread moves.
    @Test func thePhotoIsDrawnOnlyWhenItChanges() async throws {
        let machine = try await Self.machine(), floor = SilkFloor(machine), view = SilkView(machine, over: floor)
        let windows = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first), window = UIWindow(windowScene: windows)
        window.isHidden = false
        defer { (window.isHidden, window.windowScene) = (true, nil) }
        for layer in [floor, view] {
            layer.frame = CGRect(x: 0, y: 100, width: 150, height: 200)
            window.addSubview(layer)
            layer.layoutIfNeeded()
        }
        var shade = VoyageShade(), thread = Self.tiles[0].thread
        func shows() async throws {
            view.show(SilkScene(picture: VoyagePicture(threads: [thread], shade: shade)))
            CATransaction.flush()
            try await Task.sleep(for: .milliseconds(300))
        }
        try await shows()
        let first = floor.pictures
        #expect(first > 0, "there is no photo's layer")
        thread.light.around = 0.5
        try await shows()
        #expect(floor.pictures == first, "the photo is drawn again though only the sheen of the thread moved")
        shade.much = 0.4
        try await shows()
        #expect(floor.pictures == first + 1, "the photo's layer stays as it was: \(floor.pictures) after \(first)")
        // The silk's light falls on it: where that changes, it is another picture.
        thread.glow = SilkGlow()
        try await shows()
        #expect(floor.pictures == first + 2, "the silk shines and the photo does not know: \(floor.pictures) after \(first)")
    }

    /// The whole start page of an iPhone 18 Pro, a photo and a thread as wide as the draft's: how long the chip needs. Only told: a Mac's simulator is no
    /// iPhone.
    @Test func aWholeScreen() async throws {
        let machine = try await Self.machine(), screen = SilkScreen(width: 402, height: 874, scale: 3, isWide: true)
        let knots = [SilkPoint(x: -6, y: 300, width: 2.2), SilkPoint(x: 120, y: 250, width: 3), SilkPoint(x: 300, y: 330, width: 5),
                     SilkPoint(x: 340, y: 520, width: 9), SilkPoint(x: 200, y: 640, width: 20), SilkPoint(x: 330, y: 900, width: 52, blur: 9)]
        let began = CACurrentMediaTime(), way = SilkWay(through: knots).evened().spun().shimmering(), made = (CACurrentMediaTime() - began) * 1_000
        let thread = VoyagePicture.Thread(way: way, light: SilkLight(), shadow: SilkShadow(beside: SIMD2(1.6, 6)))
        let bytes = [UInt8](repeating: 128, count: 1_206 * 2_622 * 4)
        let photo = try #require(Self.image(bytes, 1_206, 2_622, CGColorSpaceCreateDeviceRGB())?.cgImage)
        let shot = VoyagePicture.Shot(photo: "grey", place: SIMD4(0, 0, 402, 874)), grey = try #require(SilkPrint(photo, on: machine))
        let scene = SilkScene(picture: VoyagePicture(shots: [shot], threads: [thread], shade: VoyageShade()), prints: ["grey": grey])
        var dark = scene
        dark.picture.threads[0].glow.much = 0
        func takes(_ scene: SilkScene, isFloor: Bool) throws -> Double {
            try (0..<12).map { _ in try Self.drawn(scene, isFloor: isFloor, screen, machine).milliseconds }.sorted()[6]
        }
        let silk = try takes(scene, isFloor: false), floor = try takes(scene, isFloor: true), without = try takes(dark, isFloor: true)
        let lamps = CACurrentMediaTime(), many = scene.picture.lamps(on: SIMD2(402, 874)).count, counted = (CACurrentMediaTime() - lamps) * 1_000
        print("SILK_FACT whole screen, \(way.points.count) points made in \(made) ms, \(many) lamps in \(counted) ms, chip for the silk \(silk) ms, "
            + "for the photo \(floor) ms, without the silk's light \(without) ms")
        #expect(silk.isFinite && floor.isFinite)
    }
}

// MARK: Its own light

extension SilkPictureTests {
    /// „Ganz leicht und mystisch leuchten“ (Fuchs, 2 January 2027): a photo beside the silk is lit by it, and the dark around it too, faintly; further
    /// away nothing changes. A light that runs along it is much brighter.
    @Test func theSilkLightsWhatLiesAroundIt() async throws {
        let machine = try await Self.machine(), screen = SilkScreen(width: 200, height: 300, scale: 3), space = CGColorSpaceCreateDeviceRGB()
        let way = SilkWay(points: (0...150).map { SilkPoint(x: 60, y: Double($0) * 2, width: 3) })
        let plain = try #require(Self.image([UInt8](repeating: 128, count: 64 * 64 * 4), 64, 64, space)?.cgImage)
        let grey = try #require(SilkPrint(plain, on: machine)), shot = VoyagePicture.Shot(photo: "grey", place: SIMD4(0, 0, 200, 150))
        func red(_ glow: SilkGlow, x: Int, y: Int) throws -> SIMD2<Int> {
            let picture = VoyagePicture(shots: [shot], threads: [.init(way: way, light: SilkLight(), glow: glow)])
            let bytes = try Self.drawn(SilkScene(picture: picture, prints: ["grey": grey]), isFloor: true, screen, machine).bytes
            var sum = SIMD2(0, 0)
            for off in 0..<36 {
                let at = ((y * 3 + off / 6) * 600 + x * 3 + off % 6) * 4
                sum &+= SIMD2(Int(bytes[at + 2]), Int(bytes[at + 1]))
            }
            return SIMD2(sum.x / 36, sum.y / 36)
        }
        let none = SilkGlow(much: 0), calm = SilkGlow(), runs = SilkGlow(runs: [.init(at: 0.25)])
        var told: [String] = []
        // On the photo, 8 and 110 points beside the silk; in the dark under it the same.
        for (y, name) in [(75, "photo"), (240, "dark")] {
            let (off, near, bright) = (try red(none, x: 68, y: y), try red(calm, x: 68, y: y), try red(runs, x: 68, y: y)), far = try red(calm, x: 170, y: y)
            told.append("\(name): \(off.x) \(off.y), lit \(near.x) \(near.y), by a light \(bright.x) \(bright.y), far \(far.x) \(far.y)")
            #expect(near.x > off.x + 12 && near.x < off.x + 90 && near.x - off.x > 2 * (near.y - off.y), "\(told)")
            #expect(abs(far.x - off.x) < 12)
            if y == 75 { #expect(bright.x > near.x + 20, "\(told)") }
        }
        print("SILK_FACT light \(told.joined(separator: "; "))")
        // Alone on its sheet it only adds to what will lie under it.
        let alone = VoyagePicture(threads: [.init(way: way, light: SilkLight())], sparks: [.init(place: SIMD2(150, 150), reach: 12, strength: 1)])
        let bytes = try Self.drawn(SilkScene(picture: alone), isAlone: true, screen, machine).bytes, spark = (450 * 600 + 450) * 4
        #expect(bytes[spark + 2] > 240 && bytes[spark + 3] > 240 && bytes[(450 * 600 + 300) * 4 + 3] < 60, "the single light is missing, or covers all")
    }

    /// In a bend hardly wider than the silk its light must not lie over itself: it burned there as a bright crease (film of the first opening, Mac run
    /// 53279793058). Worked out, that was 22 times the light beside a straight stretch; now it is one and a half times.
    @Test func aNarrowBendDoesNotBurn() async throws {
        let machine = try await Self.machine(), screen = SilkScreen(width: 200, height: 300, scale: 3)
        let down: [SIMD2<Double>] = (0...70).map { step in SIMD2<Double>(80, Double(step) * 2.5) }
        let up: [SIMD2<Double>] = down.reversed().map { spot in SIMD2<Double>(110, spot.y) }
        let round: [SIMD2<Double>] = (1..<24).map { step in
            let turn = Double(step) / 24 * Double.pi, x: Double = 95 - 15 * cos(turn), y: Double = 175 + 15 * sin(turn)
            return SIMD2<Double>(x, y)
        }
        func brightest(_ spots: [SIMD2<Double>]) throws -> Int {
            let way = SilkWay(points: spots.map { SilkPoint(x: $0.x, y: $0.y, width: 16) })
            let scene = SilkScene(picture: VoyagePicture(threads: [.init(way: way, light: SilkLight())]))
            let bytes = try Self.drawn(scene, isAlone: true, screen, machine).bytes
            var most = 0
            for y in stride(from: 20, to: 280, by: 3) {
                for x in stride(from: 10, to: 190, by: 3) {
                    // Beside the silk itself, which is eight points wide to each side.
                    let here = SIMD2<Double>(Double(x), Double(y)), isOnSilk = spots.contains { spot in hypot(spot.x - here.x, spot.y - here.y) < 11 }
                    if isOnSilk { continue }
                    var sum = 0
                    for pixel in 0..<25 {
                        let row = y * 3 + pixel / 5, column = x * 3 + pixel % 5
                        sum += Int(bytes[(row * 600 + column) * 4 + 2])
                    }
                    most = max(most, sum / 25)
                }
            }
            return most
        }
        let straight = try brightest(down), bend = try brightest(down + round + up)
        print("SILK_FACT beside a straight stretch \(straight), in a narrow bend \(bend)")
        #expect(straight > 8 && bend < 2 * straight + 10, "beside a straight stretch \(straight), in a narrow bend \(bend)")
    }

    /// Pulled up the photo hangs over the earth: it lies on the page's top sheet then, and nothing of it is left on the floor.
    @Test func aPhotoThatSinksLiesOverThePage() async throws {
        let machine = try await Self.machine(), screen = SilkScreen(width: 200, height: 300, scale: 3), space = CGColorSpaceCreateDeviceRGB()
        let plain = try #require(Self.image([UInt8](repeating: 128, count: 64 * 64 * 4), 64, 64, space)?.cgImage)
        var picture = VoyagePicture(shots: [.init(photo: "grey", place: SIMD4(0, 0, 200, 150))])
        picture.isAbove = true
        let scene = SilkScene(picture: picture, prints: ["grey": try #require(SilkPrint(plain, on: machine))])
        let floor = try Self.drawn(scene, isFloor: true, screen, machine).bytes, top = try Self.drawn(scene, screen, machine).bytes
        #expect(stride(from: 0, to: floor.count, by: 4).allSatisfy { floor[$0] == 0 && floor[$0 + 1] == 0 && floor[$0 + 2] == 0 }, "a rest is on the floor")
        let photo = (225 * 600 + 300) * 4, below = (750 * 600 + 300) * 4
        #expect(top[photo + 3] > 250 && top[photo + 1] > 60 && top[below + 3] == 0, "\(top[photo..<photo + 4]), \(top[below..<below + 4])")
    }

    /// Its melting side keeps its colour over the earth: a sky whose colour was stronger than what it covered turned grey there.
    @Test func aPhotoThatSinksKeepsItsColourAtItsSides() async throws {
        let machine = try await Self.machine(), screen = SilkScreen(width: 200, height: 300, scale: 3), space = CGColorSpaceCreateDeviceRGB()
        let sky = (0..<64 * 64).flatMap { _ -> [UInt8] in [215, 140, 70, 255] }, plain = try #require(Self.image(sky, 64, 64, space)?.cgImage)
        var shot = VoyagePicture.Shot(photo: "sky", place: SIMD4(0, 0, 200, 300))
        (shot.whole, shot.edges) = (0, SIMD4(90, 90, 90, 90))
        var picture = VoyagePicture(shots: [shot])
        picture.isAbove = true
        let top = try Self.drawn(SilkScene(picture: picture, prints: ["sky": try #require(SilkPrint(plain, on: machine))]), screen, machine).bytes
        var (worst, halves, greys) = (0, 0, 0)
        for at in stride(from: 0, to: top.count, by: 4) {
            let (blue, green, red, cover) = (Int(top[at]), Int(top[at + 1]), Int(top[at + 2]), Int(top[at + 3]))
            worst = max(worst, max(blue, green, red) - cover)
            guard blue > 50, blue < 150 else { continue }
            halves += 1
            if blue - red < blue / 4 { greys += 1 }
        }
        #expect(worst <= 1 && halves > 20_000 && greys == 0, "stronger by \(worst), \(greys) of \(halves) are grey")
    }
}
#endif
