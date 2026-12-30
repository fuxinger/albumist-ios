import Foundation

/// Finds the sky of a photo, for the film's depth effect (Fuchs 22.12.2026: „Ja zum Testen“): what stands in front of it, a
/// church, houses, trees, then lies before the place's name (`FilmCutout`). Apple's own request for a photo's subject finds
/// people, animals and things, not a town before its sky, and does not run in the simulator; this needs no model and runs on
/// Linux too.
///
/// The sky is what hangs together from the photo's upper edge with only soft changes: an edge ends it. Then it is held against
/// a smooth sky (`fitted`), so a wall or a field of nearly its colour does not count; whatever floats in it without touching
/// the ground, a cloud, a bird, belongs to it.
struct FilmSkyCut: Sendable {
    /// The photo's longer side for this, in points.
    static let longSide = 384
    /// How much two neighbours in the sky may differ, and a point from the sky it came over.
    static let step: Float = 0.045
    static let drift: Float = 0.10
    /// Farther from the smooth sky than this, it is none.
    static let farFromFitted: Float = 0.22
    /// Smaller pieces of sky than this share of the photo are none.
    static let smallestPiece = 0.004

    let width: Int
    let height: Int
    let colors: [SIMD3<Float>]
    private(set) var sky: [Bool]

    /// The points of the upper edge the sky may begin at.
    private var band: Int { min(max(2, height / 60), height) }

    init(_ photo: FilmPixels) {
        width = photo.width
        height = photo.height
        colors = (0..<(photo.width * photo.height)).map(photo.color)
        sky = Array(repeating: false, count: photo.width * photo.height)
        grow()
        guard sky.contains(true) else { return }
        clean()
    }

    /// From the upper edge down, neighbour by neighbour, as long as nothing changes at once.
    private mutating func grow() {
        var over = colors, queue: [Int] = []
        queue.reserveCapacity(width * height)
        for y in 0..<min(band, height) {
            for x in 0..<width where change(x, y) < Self.step {
                sky[y * width + x] = true
                queue.append(y * width + x)
            }
        }
        var next = 0
        while next < queue.count {
            let at = queue[next], x = at % width, y = at / width
            next += 1
            for (dx, dy) in [(0, 1), (1, 0), (-1, 0), (0, -1)] {
                let u = x + dx, v = y + dy
                guard u >= 0, v >= 0, u < width, v < height, !sky[v * width + u] else { continue }
                let there = v * width + u, color = colors[there]
                guard color.off(colors[at]) < Self.step, color.off(over[at]) < Self.drift else { continue }
                sky[there] = true
                over[there] = over[at] * 0.85 + color * 0.15
                queue.append(there)
            }
        }
    }

    private func change(_ x: Int, _ y: Int) -> Float {
        let here = colors[y * width + x]
        return max(x > 0 ? here.off(colors[y * width + x - 1]) : 0, y > 0 ? here.off(colors[(y - 1) * width + x]) : 0)
    }

    private mutating func clean() {
        let smooth = fitted()
        for index in sky.indices where sky[index] && colors[index].off(smooth[index]) >= Self.farFromFitted { sky[index] = false }
        // A leak along a wall is narrow: only where the sky is five points wide does it count, what lies next to that too.
        let core = Self.narrowed(sky, width: width, height: height)
        sky = Self.widened(core, width: width, height: height, within: sky)
        let pieces = FilmPieces(sky, width: width, height: height)
        let least = Int(Double(width * height) * Self.smallestPiece), top = Set(pieces.names[0..<(band * width)])
        sky = pieces.names.map { $0 > 0 && top.contains($0) && pieces.sizes[$0] >= least }
        // What does not touch the ground floats in the sky.
        let rest = FilmPieces(sky.map { !$0 }, width: width, height: height)
        var ground = Set(rest.names[((height - 1) * width)...])
        for y in (height / 2)..<height { ground.formUnion([rest.names[y * width], rest.names[y * width + width - 1]]) }
        sky = rest.names.map { $0 == 0 || !ground.contains($0) }
    }

    /// `mask` without the points nearer than three to one outside it.
    static func narrowed(_ mask: [Bool], width: Int, height: Int) -> [Bool] {
        FilmPlane(mask.map { !$0 }, width: width, height: height).blurred(1).values.map { $0 < 1e-6 }
    }

    /// `mask` and the points of `limit` nearer than three to it.
    static func widened(_ mask: [Bool], width: Int, height: Int, within limit: [Bool]) -> [Bool] {
        zip(FilmPlane(mask, width: width, height: height).blurred(1).values, limit).map { $0 > 1e-6 && $1 }
    }

    /// The smooth sky through the sky's points: each channel a curve of the second degree across and down.
    func fitted() -> [SIMD3<Float>] {
        func terms(_ index: Int) -> [Double] {
            let x = Double(index % width) / Double(width) - 0.5, y = Double(index / width) / Double(height)
            return [1, x, y, x * x, x * y, y * y]
        }
        var rows = Array(repeating: Array(repeating: 0.0, count: 9), count: 6), seen = 0
        for index in sky.indices where sky[index] {
            seen += 1
            guard seen % 7 == 0 else { continue }
            let t = terms(index), c = colors[index]
            for i in 0..<6 {
                for j in 0..<6 { rows[i][j] += t[i] * t[j] }
                rows[i][6] += t[i] * Double(c.x)
                rows[i][7] += t[i] * Double(c.y)
                rows[i][8] += t[i] * Double(c.z)
            }
        }
        for i in 0..<6 { rows[i][i] += 1e-6 * Double(max(seen, 1)) }
        let solved = Self.solved(rows)
        return colors.indices.map { index in
            let t = terms(index)
            func channel(_ k: Int) -> Float { Float((0..<6).reduce(0) { $0 + t[$1] * solved[$1][k] }) }
            return SIMD3(channel(0), channel(1), channel(2))
        }
    }

    /// Six equations with three right sides each (columns 6 to 8), by elimination.
    private static func solved(_ equations: [[Double]]) -> [[Double]] {
        var rows = equations
        for i in rows.indices {
            let best = (i..<rows.count).max { abs(rows[$0][i]) < abs(rows[$1][i]) } ?? i
            rows.swapAt(i, best)
            let lead = rows[i][i]
            guard abs(lead) > 1e-12 else { continue }
            for k in i..<9 { rows[i][k] /= lead }
            for j in rows.indices where j != i && rows[j][i] != 0 {
                let share = rows[j][i]
                for k in i..<9 { rows[j][k] -= share * rows[i][k] }
            }
        }
        return rows.map { Array($0[6...]) }
    }
}

/// The pieces of a mask that hang together, by a name for each point: 0 outside the mask.
struct FilmPieces {
    private(set) var names: [Int]
    /// How many points each name has.
    private(set) var sizes: [Int]

    init(_ mask: [Bool], width: Int, height: Int) {
        var names = Array(repeating: 0, count: mask.count), same = [0]
        func root(_ name: Int) -> Int {
            var name = name
            while same[name] != name {
                same[name] = same[same[name]]
                name = same[name]
            }
            return name
        }
        for index in mask.indices where mask[index] {
            let up = index >= width ? names[index - width] : 0, left = index % width > 0 ? names[index - 1] : 0
            if up == 0, left == 0 {
                same.append(same.count)
                names[index] = same.count - 1
            } else if up == 0 || left == 0 {
                names[index] = up + left
            } else {
                let a = root(up), b = root(left)
                same[max(a, b)] = min(a, b)
                names[index] = min(a, b)
            }
        }
        var sizes = Array(repeating: 0, count: same.count)
        for index in names.indices where names[index] > 0 {
            names[index] = root(names[index])
            sizes[names[index]] += 1
        }
        self.names = names
        self.sizes = sizes
    }
}
