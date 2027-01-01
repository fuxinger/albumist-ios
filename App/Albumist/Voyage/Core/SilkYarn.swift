#if ALBUMIST_OWNER
import Foundation

/// The single fibres of the silk thread (A299): where each lies in the thread at each point of its way, and which lies in front of which.
/// Worked out once per thread, at rest. While the thread moves only its way changes, and the graphics chip bends the fibres along it
/// (`SilkShader`): that is what makes 300 fibres cheap enough for every picture.
struct SilkYarn: Hashable, Sendable {
    /// How the thread is spun.
    struct Spin: Hashable, Sendable {
        var fibres: Int
        /// How thick a fibre is, in shares of the usual one: a fine thread has few, so they are thicker.
        var thickness: Double
        /// Which share of the fibres stands off a little.
        var loose: Double
        var seed: UInt32 = 11

        init(fibres: Int, thickness: Double, loose: Double, seed: UInt32 = 11) {
            (self.fibres, self.thickness, self.loose, self.seed) = (fibres, thickness, loose, seed)
        }

        /// The more fibres, the wider the thread is at its widest.
        init(width: Double, seed: UInt32 = 11) {
            self.init(fibres: Int((min(300, max(30, 20 + width * 13)) + 0.5).rounded(.down)),
                      thickness: max(1, min(2.6, 4.4 / max(0.1, width))), loose: width > 6 ? 0.14 : 0.03, seed: seed)
        }
    }

    let points: Int
    let fibres: Int
    /// For each fibre, for each point: across the thread and towards the eye, both in half widths, and how much both change along it.
    let table: [SIMD4<Float>]
    /// For each fibre: its half width in half widths of the thread, its shade, how far it stands off.
    let kinds: [SIMD4<Float>]
    /// For each place from the back to the front, for each point: which fibre lies there up to the next point.
    let order: [UInt16]

    /// `from`: how much of the thread lies before this piece of it, in half widths. Two pieces made one after the other fit at their seam.
    init(along way: SilkWay, spin: Spin, from: Double = 0) {
        let points = way.points, count = points.count, fibres = max(1, min(spin.fibres, Int(UInt16.max)))
        (self.points, self.fibres) = (count, fibres)
        guard count > 1 else {
            (table, kinds, order) = ([], [], [])
            return
        }
        let course = Course(points, from: from)
        var chance = SilkChance(spin.seed)
        let made = (0..<fibres).map { Fibre(number: $0, spin: spin, chance: &chance) }
        kinds = made.map { SIMD4(Float($0.width), Float($0.shade), Float($0.loose), 0) }
        let places = made.map { fibre in points.indices.map { fibre.place(at: $0, of: course) } }
        table = places.flatMap { line in
            line.indices.map { index in
                let from = max(0, index - 1), until = min(count - 1, index + 1), long = max(1e-3, course.gone[until] - course.gone[from])
                let change = (line[until] - line[from]) / long
                return SIMD4(Float(line[index].x), Float(line[index].y), Float(change.x), Float(change.y))
            }
        }
        var order = [UInt16](repeating: 0, count: count * fibres)
        for index in 0..<(count - 1) {
            let near = places.indices.map { (places[$0][index].y + places[$0][index + 1].y) / 2 + (made[$0].loose > 1.8 ? 0.3 : 0) }
            for (rank, fibre) in places.indices.sorted(by: { near[$0] == near[$1] ? $0 < $1 : near[$0] < near[$1] }).enumerated() {
                order[rank * count + index] = UInt16(fibre)
            }
        }
        self.order = order
    }

    /// How the thread twists along its way: fine silk lies smooth with a long, lazy turn, close by its three plies show.
    fileprivate struct Course {
        /// The way gone, in half widths; the turns made; how far apart the plies are.
        let gone, turns, plies: [Double]

        init(_ points: [SilkPoint], from: Double) {
            let near = points.map { point -> Double in
                let share = min(1, max(0, (point.width - 3.5) / 9.5))
                return share * share * (3 - 2 * share)
            }
            func turn(_ index: Int) -> Double { 34 - 21 * near[index] }
            var gone = [from], turns = [from / turn(0)]
            for index in points.indices.dropFirst() {
                let long = hypot(points[index].x - points[index - 1].x, points[index].y - points[index - 1].y) / max(0.5, points[index].width / 2)
                gone.append(gone[index - 1] + long)
                turns.append(turns[index - 1] + long / turn(index))
            }
            (self.gone, self.turns, plies) = (gone, turns, near.map { 0.17 + 0.20 * $0 })
        }
    }

    fileprivate struct Fibre {
        let ply, angle, away, shade, width, sway, wander, loose, reach: Double
        let isLeft: Bool

        init(number: Int, spin: Spin, chance: inout SilkChance) {
            ply = Double(number % 3) / 3
            angle = chance.next() * 2 * .pi
            away = chance.next().squareRoot() * 0.66
            shade = chance.next()
            width = (0.018 + 0.020 * chance.next()) * spin.thickness
            sway = chance.next() * 2 * .pi
            wander = chance.next() * 2 * .pi
            loose = chance.next() < spin.loose ? 1 + chance.next() * chance.next() * 2.4 : 0
            isLeft = chance.next() < 0.5
            reach = 5 + chance.next() * 8
        }

        func place(at index: Int, of course: Course) -> SIMD2<Double> {
            let gone = course.gone[index], turn = 2 * Double.pi * (course.turns[index] + ply), apart = course.plies[index]
            let own = angle - gone * 0.16 + 0.35 * sin(gone * 0.21 + sway), away = away * (1 + (0.37 - apart) * 0.55)
            let off = loose * pow(max(0, sin(gone / reach + wander)), 2) * (isLeft ? -0.55 : 0.55)
            return SIMD2(apart * sin(turn) + away * sin(own) + off + 0.05 * sin(gone * 0.9 + wander), apart * cos(turn) + away * cos(own))
        }
    }
}

/// Always the same numbers for the same seed, so a thread looks the same whenever it is made (the draft's own row of numbers).
struct SilkChance: Hashable, Sendable {
    private var state: UInt32

    init(_ seed: UInt32) { state = seed }

    mutating func next() -> Double {
        state = ((state ^ state >> 15) &* 2_246_822_519) ^ ((state ^ state >> 13) &* 3_266_489_917)
        state ^= state >> 16
        return Double(state) / 4_294_967_296
    }
}
#endif
