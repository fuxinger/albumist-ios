import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// How the film swings a photo a little, as if one stood there (`FilmSwingLayers`, `FilmSwing`, `FilmDepthWindows`).
@Suite("Trip film: the photo's swing with depth")
struct FilmSwingTests {
    /// A house before the sky over a meadow that comes nearer toward the photo's foot; drawn small, the debug build is slow.
    struct Scene {
        var width = 150, height = 210
        /// Left, right and upper edge of the house, in shares; its depth.
        var house: (Double, Double, Double) = (0.3, 0.62, 0.3), near = 0.6

        static let sky = SIMD3<Double>(0.35, 0.55, 0.9), wall = SIMD3<Double>(0.8, 0.3, 0.2), meadow = SIMD3<Double>(0.25, 0.5, 0.2)

        func isHouse(_ x: Int, _ y: Int) -> Bool {
            let u = (Double(x) + 0.5) / Double(width), v = (Double(y) + 0.5) / Double(height)
            return u > house.0 && u < house.1 && v > house.2 && v < 0.8
        }

        func color(_ x: Int, _ y: Int) -> SIMD3<Double> {
            isHouse(x, y) ? Self.wall : Double(y) > 0.7 * Double(height) ? Self.meadow : Self.sky + SIMD3(repeating: 0.05 * Double(y) / Double(height))
        }

        var photo: FilmPixels {
            var bytes: [UInt8] = []
            for y in 0..<height { for x in 0..<width { let c = color(x, y); bytes += [c.x, c.y, c.z, 1].map { UInt8($0 * 255) } } }
            return FilmPixels(width: width, height: height, bytes: bytes)!
        }

        /// As the model tells it: soft over a few points at the edges.
        var depth: [Float] {
            var values = [Float](repeating: 0.03, count: width * height)
            for y in 0..<height {
                for x in 0..<width {
                    let v = Double(y) / Double(height)
                    if v > 0.7 { values[y * width + x] = Float(0.03 + (v - 0.7) / 0.3 * 0.97) }
                    if isHouse(x, y) { values[y * width + x] = Float(max(near, 0.03 + (v - 0.7) / 0.3 * 0.97)) }
                }
            }
            return FilmPlane(width: width, height: height, values: values).soft(0.8).values
        }

        var subject: [UInt8] {
            (0..<width * height).map { isHouse($0 % width, $0 / width) || Double($0 / width) > 0.7 * Double(height) ? 255 : 0 }
        }
    }

    private func color(_ bytes: [UInt8], _ index: Int) -> SIMD3<Double> {
        SIMD3(Double(bytes[index * 4]), Double(bytes[index * 4 + 1]), Double(bytes[index * 4 + 2])) / 255
    }

    private func off(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { ((a - b) * (a - b)).sum().squareRoot() }

    @Test("The photo stays itself, and behind the house the sky goes on, as far as it can come to light")
    func takenApart() throws {
        let scene = Scene(), photo = scene.photo, layers = try #require(FilmSwingLayers(photo: photo, depth: scene.depth, subject: scene.subject))
        let left = Int(0.3 * Double(scene.width)), top = Int(0.3 * Double(scene.height))
        var wrong = 0, open = 0, notSky = 0, mixed = 0
        for y in 0..<scene.height {
            for x in 0..<scene.width {
                let index = y * scene.width + x
                if layers.own[index * 4 + 3] == 255 {
                    if off(color(layers.own, index), color(photo.bytes, index)) > 0.02 { wrong += 1 }
                } else { open += 1 }
                // Inside the house, above the meadow, near its edges: the sky, far away.
                if scene.isHouse(x, y), y < Int(0.6 * Double(scene.height)), x < left + 20 || y < top + 20 {
                    if off(color(layers.ground, index), Scene.sky) > 0.12 || layers.depths[index * 2 + 1] > 6_000 { notSky += 1 }
                    // Before the sky the name stands behind the house and before what lies behind that.
                    if layers.subject[index * 2] != 255 || layers.subject[index * 2 + 1] != 0 { mixed += 1 }
                }
            }
        }
        #expect(wrong == 0 && open > 200 && open < scene.width * scene.height / 12, "\(wrong) points of another colour, \(open) open ones")
        #expect(notSky < 12 && mixed < 12, "\(notSky) points behind the house are not sky, \(mixed) wrongly the subject's")
        #expect(layers.quality.hidden > 0.1 && layers.quality.busy < 0.011)
        #expect(FilmSwingLayers(photo: photo, depth: scene.depth)?.subject.isEmpty == true)
        #expect(FilmSwingLayers(photo: photo, depth: [0.5]) == nil)
    }

    @Test("What stands in between goes on as sky too: no edge of its own draws itself out beside the house (Siena, 23.12.2026)")
    func noStreaks() throws {
        // The house's right part lies a little farther away than the rest, as the model saw the cathedral's corner.
        let scene = Scene(), right = Int(0.62 * Double(scene.width))
        var depth = scene.depth
        for y in Int(0.32 * Double(scene.height))..<Int(0.62 * Double(scene.height)) {
            for x in right - 9..<right - 1 { depth[y * scene.width + x] = 0.5 }
        }
        let layers = try #require(FilmSwingLayers(photo: scene.photo, depth: depth))
        var near = 0
        for y in Int(0.36 * Double(scene.height))..<Int(0.58 * Double(scene.height)) {
            for x in right - 22..<right - 2 where layers.depths[(y * scene.width + x) * 2 + 1] > 8_000 { near += 1 }
        }
        #expect(near == 0, "\(near) points behind the house's edge are not the sky")
    }

    @Test("A photo all of one distance has nothing to take apart, and is not swung")
    func flat() throws {
        let scene = Scene(), wall = [Float](repeating: 1, count: scene.width * scene.height)
        let layers = try #require(FilmSwingLayers(photo: scene.photo, depth: wall))
        #expect(layers.quality.hidden == 0 && layers.quality.edges == 0 && layers.own == scene.photo.bytes)
        #expect(FilmSwing(layers, depth: wall) == nil)
        let open = Scene(house: (0, 0, 1)), meadow = try #require(FilmSwingLayers(photo: open.photo, depth: open.depth))
        #expect(FilmSwing(meadow, depth: open.depth) != nil && FilmSwing(meadow, depth: open.depth, people: 3) == nil)
    }

    @Test("Only photos that carry it: the values of the film's free photos (22.12.2026)")
    func carries() {
        let deep = (0..<700).map { Float($0) / 700 }
        // Hidden, edges, detail behind the edges: Siena's cathedral from both sides, a tram in its street; a balcony's grille, a street
        // full of wires, a harbour full of rigging.
        let good = [(0.185, 0.042, 0.0045), (0.201, 0.035, 0.0061), (0.040, 0.011, 0.0066)]
        let calm = [(0.371, 0.177, 0.0340), (0.110, 0.027, 0.0091), (0.141, 0.044, 0.0110)]
        for (hidden, edges, busy) in good { #expect(FilmSwing.carries(.init(hidden: hidden, edges: edges, busy: busy), depth: deep, people: 0)) }
        for (hidden, edges, busy) in calm { #expect(!FilmSwing.carries(.init(hidden: hidden, edges: edges, busy: busy), depth: deep, people: 0)) }
        // A page or a wall: all about equally far away.
        #expect(!FilmSwing.carries(.init(hidden: 0, edges: 0, busy: 0), depth: deep.map { 0.7 + 0.3 * $0 }, people: 0))
    }

    @Test("Without strength it is the photo as it was taken; the thing it looks at stays, the near goes one way and the far the other",
          arguments: [(600, 900), (900, 600)])
    func swings(size: (Int, Int)) {
        let swing = FilmSwing(width: size.0, height: size.1, depth: (0..<700).map { Float($0) / 700 })
        let whole = PhotoPair.Rect(x: 0, y: 0, width: 300, height: 300 * Double(size.1) / Double(size.0))
        let still = swing.lines(swing.pose(1.2, strength: 0), photo: whole, size: (whole.width, whole.height))
        for near in [0.0, 0.4, 1] {
            for (u, v) in [(0.0, 0.0), (0.3, 0.8), (1, 1)] {
                let place = still.place(u, v, near: near)
                #expect(abs(place.x - u) < 1e-5 && abs(place.y - v) < 1e-5)
            }
        }
        // From one side to the other and back, softly.
        let first = swing.pose(0), last = swing.pose(FilmSwing.seconds)
        #expect(first.x == -swing.aside && abs(last.x - swing.aside) < 1e-9 && abs(swing.pose(FilmSwing.seconds * 2).x + swing.aside) < 1e-9)
        #expect(abs(swing.pose(0.1).x - first.x) < 0.002)
        for pose in [first, last] {
            let lines = swing.lines(pose, photo: whole, size: (whole.width, whole.height))
            let focus = lines.place(0.5, 0.5, near: swing.focus), near = lines.place(0.5, 0.5, near: 1), far = lines.place(0.5, 0.5, near: 0)
            #expect(abs(focus.x - 0.5) < 0.004 && abs(focus.y - 0.5) < 0.004)
            #expect((near.x - focus.x) * (far.x - focus.x) < 0 && abs(near.x - far.x) > 0.05)
            #expect(abs(abs(near.x - focus.x) - swing.goes(1)) < 0.012)
            // Where the screen's middle shows the photo farther right, the near thing itself has gone to the left.
            #expect(abs(near.x - focus.x + swing.goes(1, at: pose)) < 0.012 && abs(far.x - focus.x + swing.goes(0, at: pose)) < 0.012)
        }
    }

    @Test("The photo's border never comes into the card, whatever part of it that shows", arguments: [(600, 900), (900, 600), (900, 675)])
    func covers(size: (Int, Int)) {
        let swing = FilmSwing(width: size.0, height: size.1, depth: (0..<700).map { Float($0) / 700 })
        let aspect = Double(size.0) / Double(size.1)
        for (card, window) in [((300.0, 300 / aspect), PhotoPair.Rect(x: 0, y: 0, width: 1, height: 1)),
                               ((201, 437), PhotoPair.Rect(x: 0.02, y: 0, width: min(0.46 / aspect, 0.98), height: min(aspect / 0.46, 1))),
                               ((240, 240), PhotoPair.Rect(x: 1 - min(1 / aspect, 1), y: 0, width: min(1 / aspect, 1), height: min(aspect, 1)))] {
            // As every other print: exactly the window, cut around its focus.
            let still = swing.lies(in: card, window: window, focus: (window.midX, window.midY), strength: 0)
            #expect(abs(-still.x / still.width - window.x) < 0.02 && still.width <= card.0 / window.width * 1.03)
            var before = still
            for step in 1...20 {
                let now = swing.lies(in: card, window: window, focus: (window.midX, window.midY), strength: Double(step) / 20)
                #expect(abs(now.x - before.x) < 4 && abs(now.width - before.width) < 5, "a jump at \(step)")
                before = now
            }
            var out = 0.0
            for step in 0...22 {
                let lines = swing.lines(swing.pose(Double(step) / 4), photo: before, size: card)
                for (u, v) in [(0.0, 0.0), (1, 0), (0, 1), (1, 1), (0.5, 0), (0.5, 1)] {
                    for near in [0.0, 0.5, 1] {
                        let place = lines.place(u, v, near: near)
                        out = max(out, -place.x, place.x - 1, -place.y, place.y - 1)
                    }
                }
            }
            #expect(out < 0.016, "\(out) of the photo beyond its border")
        }
    }

    @Test("The model's windows cover the photo, and what each says in its own measure becomes one depth",
          arguments: [(600, 900), (900, 600), (900, 675), (675, 900)])
    func windows(size: (Int, Int)) throws {
        let windows = FilmDepthWindows(width: size.0 / 3, height: size.1 / 3), width = size.0 / 3, height = size.1 / 3
        #expect(windows.windows[0] == .init(x: 0, y: 0, width: width, height: height) && windows.windows.count <= 5)
        for window in windows.windows { #expect(window.x >= 0 && window.y >= 0 && window.x + window.width <= width && window.y + window.height <= height) }
        func near(_ x: Double, _ y: Double) -> Double { 0.1 + 0.9 * (y * y) * (0.7 + 0.3 * sin(x * 5)) }
        let seen = windows.windows.enumerated().map { number, window -> [Float] in
            let times = 1 + 0.3 * Double(number), plus = 0.05 * Double(number)
            return (0..<FilmDepthWindows.modelWidth * FilmDepthWindows.modelHeight).map { index in
                let u = (Double(index % FilmDepthWindows.modelWidth) + 0.5) / Double(FilmDepthWindows.modelWidth)
                let v = (Double(index / FilmDepthWindows.modelWidth) + 0.5) / Double(FilmDepthWindows.modelHeight)
                let x = (Double(window.x) + u * Double(window.width)) / Double(width), y = (Double(window.y) + v * Double(window.height)) / Double(height)
                return Float((near(x, y) - plus) / times)
            }
        }
        let joined = try #require(windows.joined(seen))
        let real = joined.indices.map { near((Double($0 % width) + 0.5) / Double(width), (Double($0 / width) + 0.5) / Double(height)) }
        let most = real.max() ?? 1, worst = joined.indices.map { abs(Double(joined[$0]) - real[$0] / most) }.max() ?? 1
        #expect(worst < 0.02, "up to \(worst) off")
        #expect(windows.joined(Array(seen.dropLast())) == nil)
        var broken = seen
        broken[0][5] = .nan
        #expect(windows.joined(broken) == nil && windows.joined(seen.map { $0.map { _ in 0 } }) == nil)
        #expect(FilmDepthWindows.stretched([0.2, 0.6, 1]).map { ($0 * 10).rounded() } == [0, 5, 10])
    }
}
