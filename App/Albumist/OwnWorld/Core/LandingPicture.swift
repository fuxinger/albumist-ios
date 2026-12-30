#if ALBUMIST_OWNER
import Foundation

/// What is where in a photo (A272), as a network and the sky's sharpened mask say it: nothing of the photo itself is in here.
struct LandingPicture: Sendable {
    /// The network's classes, put together to what matters for landing.
    enum Kind: Int, CaseIterable, Sendable {
        case sky, building, tree, mountain, water, ground, front, other
    }

    /// The upright photo as the sky's mask sees it: its long side has about 1,024 points.
    let width: Int
    let height: Int
    /// 1 where the sky is, row by row.
    let sky: [UInt8]
    /// The classes' picture: `Kind.allCases` one after the other, each row by row, 255 = certain.
    let kinds: [UInt8]
    let kindsWidth: Int
    let kindsHeight: Int

    init?(width: Int, height: Int, sky: [UInt8], kinds: [UInt8], kindsWidth: Int) {
        guard width >= 100, height >= 100, sky.count == width * height, kindsWidth > 1 else { return nil }
        let rows = kinds.count / (kindsWidth * Kind.allCases.count)
        guard rows > 1, rows * kindsWidth * Kind.allCases.count == kinds.count else { return nil }
        (self.width, self.height, self.sky, self.kinds, self.kindsWidth, kindsHeight) = (width, height, sky, kinds, kindsWidth, rows)
    }

    var long: Double { Double(max(width, height)) }

    /// How far down the sky has to begin to be the sky: the first fiftieth of the picture.
    private var crown: Int { max(2, height / 50) }

    /// The columns that are looked at: 180 across the picture.
    var columns: [Int] {
        var last = -1
        return (0..<180).compactMap { step in
            let at = step == 179 ? width - 3 : Int(Double(step) * (Double(width - 5) / 179) + 2)
            defer { last = at }
            return at == last ? nil : at
        }
    }

    // MARK: The sky

    /// The sky without its small holes and without its scraps.
    struct Sky: Sendable {
        let width: Int
        /// 1: a large piece; 2: it hangs on the picture's upper edge, too; 3: only that, the largest of them though it is small.
        let pieces: [UInt8]
        let hangs: Bool
    }

    func cleanSky() -> Sky {
        let closed = Self.spread(Self.spread(sky.map { $0 == 0 ? 0 : 1 }, width: width, height: height, of: 1), width: width, height: height, of: 0)
        var runs = LandingRuns(closed, width: width, height: height)
        runs.join()
        let areas = runs.areas(), limit = 0.004 * Double(width) * Double(height)
        var atTop = Set<Int>()
        for run in runs.all where run.row < crown { atTop.insert(run.piece) }
        let largest = atTop.sorted().max { areas[$0] < areas[$1] }
        var pieces = [UInt8](repeating: 0, count: width * height)
        for run in runs.all {
            let large = Double(areas[run.piece]) > limit, hangs = atTop.contains(run.piece) && (large || run.piece == largest)
            let mark: UInt8 = large ? (hangs ? 2 : 1) : (hangs ? 3 : 0)
            guard mark > 0 else { continue }
            for column in run.from...run.till { pieces[run.row * width + column] = mark }
        }
        return Sky(width: width, pieces: pieces, hangs: !atTop.isEmpty)
    }

    /// Every point that has `value` within two points of itself gets it, too.
    private static func spread(_ mask: [UInt8], width: Int, height: Int, of value: UInt8) -> [UInt8] {
        var across = mask, result = mask
        mask.withUnsafeBufferPointer { mask in
            across.withUnsafeMutableBufferPointer { across in
                for row in 0..<height {
                    let start = row * width
                    for column in 0..<width where mask[start + column] == value {
                        for near in max(0, column - 2)...min(width - 1, column + 2) { across[start + near] = value }
                    }
                }
            }
        }
        across.withUnsafeBufferPointer { across in
            result.withUnsafeMutableBufferPointer { result in
                for at in 0..<(width * height) { result[at] = across[at] }
                for row in 0..<height {
                    for near in max(0, row - 2)...min(height - 1, row + 2) where near != row {
                        for column in 0..<width where across[row * width + column] == value { result[near * width + column] = value }
                    }
                }
            }
        }
        return result
    }

    /// The first row below the sky in a column whose sky begins at the picture's upper edge.
    /// Nothing for a column without such a sky, and for one that is sky down to the picture's lower edge.
    func edge(in column: Int, of sky: Sky, hanging: Bool) -> Int? {
        func isSky(_ row: Int) -> Bool {
            let mark = sky.pieces[row * width + column]
            return hanging ? mark >= 2 : mark == 1 || mark == 2
        }
        guard let first = (0..<crown).first(where: isSky), let end = (first..<height).first(where: { !isSky($0) }), end < height - 3 else { return nil }
        return end
    }

    // MARK: What stands there

    /// One column of the classes' picture, evened out to the photo's size.
    struct Column: Sendable {
        let height: Int
        /// The class picture's rows, eight numbers each.
        let rows: [Float]

        /// Between which two rows of the class picture a row of the photo lies.
        private func place(_ row: Int) -> (row: Int, part: Float) {
            let count = rows.count / 8, at = Float((Double(row) + 0.5) * (Double(count) / Double(height)) - 0.5), whole = Int(at.rounded(.down))
            return whole < 0 ? (0, 0) : whole >= count - 1 ? (count - 1, 0) : (whole, at - Float(whole))
        }

        func add(_ row: Int, to sums: inout [Float]) {
            let at = place(row), next = min(at.row + 1, rows.count / 8 - 1)
            for kind in 0..<8 { sums[kind] += rows[at.row * 8 + kind] * (1 - at.part) + rows[next * 8 + kind] * at.part }
        }

        /// The class that is the most certain in these rows.
        func kind(_ range: Range<Int>) -> Kind {
            var sums = [Float](repeating: 0, count: 8)
            for row in range { add(row, to: &sums) }
            return Kind(rawValue: sums.indices.reduce(0) { sums[$1] > sums[$0] ? $1 : $0 }) ?? .other
        }

        func isMost(_ kind: Kind, at row: Int) -> Bool {
            let at = place(row), next = min(at.row + 1, rows.count / 8 - 1)
            var best = -Float.infinity, which = 0
            for each in 0..<8 {
                let value = rows[at.row * 8 + each] * (1 - at.part) + rows[next * 8 + each] * at.part
                if value > best { (best, which) = (value, each) }
            }
            return which == kind.rawValue
        }
    }

    func column(_ column: Int) -> Column {
        let at = Float((Double(column) + 0.5) * (Double(kindsWidth) / Double(width)) - 0.5), whole = Int(at.rounded(.down))
        let first = max(0, min(whole, kindsWidth - 1)), part = whole < 0 || whole >= kindsWidth - 1 ? 0 : at - Float(whole)
        let next = min(first + 1, kindsWidth - 1)
        var rows = [Float](repeating: 0, count: kindsHeight * 8)
        for kind in 0..<8 {
            for row in 0..<kindsHeight {
                let start = (kind * kindsHeight + row) * kindsWidth
                rows[row * 8 + kind] = Float(kinds[start + first]) / 255 * (1 - part) + Float(kinds[start + next]) / 255 * part
            }
        }
        return Column(height: height, rows: rows)
    }

    /// The class right below the sky's edge.
    func kind(below edge: Int, in column: Column) -> Kind {
        column.kind(min(height - 1, edge + 2)..<min(height, edge + 2 + max(4, height / 40)))
    }
}

/// The stretches of ones in every row of a mask, and which of them belong together.
private struct LandingRuns {
    struct Run {
        let row: Int
        let from: Int
        let till: Int
        var piece: Int
    }

    private(set) var all: [Run] = []
    private var parents: [Int] = []
    private let starts: [Int]

    init(_ mask: [UInt8], width: Int, height: Int) {
        var starts: [Int] = []
        for row in 0..<height {
            starts.append(all.count)
            var column = 0
            while column < width {
                guard mask[row * width + column] != 0 else { column += 1; continue }
                let from = column
                while column < width, mask[row * width + column] != 0 { column += 1 }
                all.append(Run(row: row, from: from, till: column - 1, piece: all.count))
            }
        }
        starts.append(all.count)
        self.starts = starts
    }

    /// Stretches that lie over each other in neighbouring rows are one piece.
    mutating func join() {
        parents = Array(all.indices)
        for row in 1..<max(1, starts.count - 1) {
            var upper = starts[row - 1], lower = starts[row]
            while upper < starts[row], lower < starts[row + 1] {
                if all[upper].from <= all[lower].till, all[lower].from <= all[upper].till {
                    let one = root(upper), two = root(lower)
                    parents[max(one, two)] = min(one, two)
                }
                if all[upper].till < all[lower].till { upper += 1 } else { lower += 1 }
            }
        }
        for at in all.indices { all[at].piece = root(at) }
    }

    private mutating func root(_ run: Int) -> Int {
        var at = run
        while parents[at] != at {
            parents[at] = parents[parents[at]]
            at = parents[at]
        }
        return at
    }

    func areas() -> [Int] {
        var areas = [Int](repeating: 0, count: all.count)
        for run in all { areas[run.piece] += run.till - run.from + 1 }
        return areas
    }
}
#endif
