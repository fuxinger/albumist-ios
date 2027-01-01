#if ALBUMIST_OWNER
import Foundation

/// The single fibres of the silk thread (A299), worked out once for every thread there is: where each lies in the thread, all along it, and which lies
/// in front of which. Counted in turns, not in points of the screen: fine silk goes round slowly, silk close by quickly, and it is the same silk. So
/// one table does for every way, however long and thick, and while a thread is pulled its fibres travel with it. After `turns` it begins anew.
struct SilkYarn: Hashable, Sendable {
    /// So many turns, so many places for each of them, and so many fibres where the thread is thickest.
    static let turns = 24
    static let steps = 24
    static let fibres = 300
    static let places = turns * steps

    /// For each fibre, for each place: how far it lies beside its ply, across the thread and towards the eye, in half widths, and how much that
    /// changes with a whole turn.
    let table: [SIMD4<Float>]
    /// For each fibre: its half width in half widths of the thread, its shade, how far it stands off (below 0: only where the thread is thick; fine
    /// silk lies smoother), its ply in turns.
    let kinds: [SIMD4<Float>]
    /// For each bundle (`Bundle.all`), for each rank from the back to the front, for each place: which fibre lies there up to the next one.
    let orders: [[UInt16]]

    /// A thread with fewer fibres is made of the first ones, so it is cheaper to draw.
    enum Bundle {
        static let all = [300, 160, 88, 48]

        /// The smallest one that has so many.
        static func holding(_ fibres: Double) -> Int { all.lastIndex { Double($0) >= fibres } ?? 0 }
    }

    init(seed: UInt32 = 11) {
        var chance = SilkChance(seed)
        let made = (0..<Self.fibres).map { Fibre(number: $0, chance: &chance) }, places = Self.places
        kinds = made.enumerated().map { number, fibre in
            SIMD4(Float(fibre.width), Float(fibre.shade), Float(number % 5 == 0 ? fibre.loose : -fibre.loose), Float(fibre.ply))
        }
        let lies = made.map { fibre in (0..<places).map { fibre.beside(Double($0) / Double(Self.steps)) } }
        table = lies.flatMap { line in
            line.indices.map { place in
                let change = (line[(place + 1) % places] - line[(place + places - 1) % places]) * (Double(Self.steps) / 2)
                return SIMD4(Float(line[place].x), Float(line[place].y), Float(change.x), Float(change.y))
            }
        }
        var orders = Bundle.all.map { [UInt16](repeating: 0, count: $0 * places) }
        for place in 0..<places {
            let next = (place + 1) % places
            let near = made.indices.map { fibre -> Double in
                let turned = 2 * Double.pi * ((Double(place) + 0.5) / Double(Self.steps) + made[fibre].ply)
                return 0.27 * cos(turned) + (lies[fibre][place].y + lies[fibre][next].y) / 2 + (made[fibre].loose > 1.8 ? 0.3 : 0)
            }
            let sorted = made.indices.sorted { near[$0] == near[$1] ? $0 < $1 : near[$0] < near[$1] }
            for (bundle, count) in Bundle.all.enumerated() {
                for (rank, fibre) in sorted.lazy.filter({ $0 < count }).enumerated() { orders[bundle][rank * places + place] = UInt16(fibre) }
            }
        }
        self.orders = orders
    }

    // MARK: How thick, how many, how tight

    /// 0: fine silk, smooth, with a long, lazy turn. 1: close by, where its three plies show.
    static func near(_ width: Double) -> Double {
        let share = min(1, max(0, (width - 3.5) / 9.5))
        return share * share * (3 - 2 * share)
    }

    /// How often the fibres go round each other on a stretch of the way.
    static func turns(along length: Double, width: Double) -> Double { length / max(0.5, width / 2) / (34 - 21 * near(width)) }

    /// So many fibres a thread this thick needs: the more, the wider it is. Out of focus fewer look the same, each of them wider.
    static func fibres(width: Double, blur: Double) -> Double {
        let sharp = min(300, max(30, 20 + width * 13))
        return blur > 0 ? min(sharp, max(44, 7 * width / blur)) : sharp
    }

    fileprivate struct Fibre {
        let ply, angle, away, shade, width, sway, wander, loose, waves: Double
        let isLeft: Bool

        init(number: Int, chance: inout SilkChance) {
            ply = Double(number % 3) / 3
            angle = chance.next() * 2 * .pi
            away = chance.next().squareRoot() * 0.66
            shade = chance.next()
            width = 0.018 + 0.020 * chance.next()
            sway = chance.next() * 2 * .pi
            wander = chance.next() * 2 * .pi
            loose = chance.next() < 0.14 ? 1 + chance.next() * chance.next() * 2.4 : 0
            isLeft = chance.next() < 0.5
            waves = (6 + chance.next() * 9).rounded()
        }

        /// Beside its ply after so many turns. All of it comes back to where it was after `SilkYarn.turns`.
        func beside(_ turn: Double) -> SIMD2<Double> {
            let whole = 2 * Double.pi * turn / Double(SilkYarn.turns), own = angle - 12 * whole + 0.35 * sin(16 * whole + sway)
            let off = loose * pow(max(0, sin(waves * whole + wander)), 2) * (isLeft ? -0.55 : 0.55)
            return SIMD2(away * sin(own) + off + 0.05 * sin(69 * whole + wander), away * cos(own))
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
