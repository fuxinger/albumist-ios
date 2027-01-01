#if ALBUMIST_OWNER
import Foundation

/// What stands in front in a photo, people and things (A299): the thread goes behind it. A small picture over the whole page.
struct VoyageFront: Hashable, Sendable {
    let columns: Int
    let rows: Int
    /// How much of each point is in front, row after row, 0 to 255.
    let part: [UInt8]
    /// Everything under the sky, not one thing or person: the thread may also lie on it, where too little of it would be seen behind.
    let isGround: Bool

    /// So many columns are enough for choosing a way: about six points of the screen each. The thread's edge is drawn with the full picture.
    static let wide = 66

    /// nil: the picture does not fit its own size, or nothing stands in front.
    init?(columns: Int, rows: Int, part: [UInt8], isGround: Bool = false) {
        guard columns > 1, rows > 1, part.count == columns * rows, part.contains(where: { $0 > 127 }) else { return nil }
        (self.columns, self.rows, self.part, self.isGround) = (columns, rows, part, isGround)
    }

    /// From the full picture of what is in front. `part`: what the page shows of it, in shares: left, top, width, height; `shape`: the page's height for
    /// its width.
    init?(_ full: Full, part shown: SIMD4<Double> = SIMD4(0, 0, 1, 1), shape: Double) {
        guard shape > 0, full.isSound, shown.z > 0, shown.w > 0 else { return nil }
        let left = shown.x * Double(full.columns), top = shown.y * Double(full.rows), wide = shown.z * Double(full.columns), high = shown.w * Double(full.rows)
        let columns = min(Self.wide, max(Int(wide), 2)), rows = max(2, Int((Double(columns) * shape).rounded()))
        /// The full picture's columns or rows under one of these.
        func under(_ index: Int, _ count: Int, _ from: Double, _ long: Double, _ last: Int) -> Range<Int> {
            let first = min(max(Int(from + Double(index) / Double(count) * long), 0), last - 1)
            return first..<min(max(Int(from + Double(index + 1) / Double(count) * long), first + 1), last)
        }
        let across = (0..<columns).map { under($0, columns, left, wide, full.columns) }
        var part = [UInt8](repeating: 0, count: columns * rows)
        for row in 0..<rows {
            let down = under(row, rows, top, high, full.rows)
            for (column, beside) in across.enumerated() {
                var sum = 0
                for y in down { for x in beside { sum += Int(full.part[y * full.columns + x]) } }
                part[row * columns + column] = UInt8(sum / max(down.count * beside.count, 1))
            }
        }
        self.init(columns: columns, rows: rows, part: part, isGround: full.isGround)
    }

    /// What is in front, as sharp as the thread needs it at its edge.
    struct Full: Hashable, Sendable {
        let columns: Int
        let rows: Int
        let part: [UInt8]
        let isGround: Bool

        init(columns: Int, rows: Int, part: [UInt8], isGround: Bool = false) {
            (self.columns, self.rows, self.part, self.isGround) = (columns, rows, part, isGround)
        }

        var isSound: Bool { columns > 1 && rows > 1 && part.count == columns * rows }

        /// Without its small gaps: where windows mirror the sky, a house cut out along it is full of holes, and the thread showed through them.
        /// Gaps narrower than twice the `reach` close; an edge stays where it is.
        func closed(over reach: Int) -> Full {
            guard isSound, reach > 0 else { return self }
            let wide = spread(spread(part, by: 1, count: columns, reach, max), by: columns, count: rows, reach, max)
            return Full(columns: columns, rows: rows, part: spread(spread(wide, by: 1, count: columns, reach, min), by: columns, count: rows, reach, min),
                        isGround: isGround)
        }

        /// Of each point and those beside it in one direction the brightest or the darkest; over the picture's edge there is nothing to choose from.
        private func spread(_ points: [UInt8], by step: Int, count: Int, _ reach: Int, _ chosen: (UInt8, UInt8) -> UInt8) -> [UInt8] {
            let other = step == 1 ? columns : 1
            return [UInt8](unsafeUninitializedCapacity: points.count) { made, filled in
                points.withUnsafeBufferPointer { points in
                    for line in 0..<points.count / count {
                        let first = line * other
                        for index in 0..<count {
                            var best = points[first + index * step]
                            for beside in Swift.max(index - reach, 0)...Swift.min(index + reach, count - 1) {
                                best = chosen(best, points[first + beside * step])
                            }
                            made[first + index * step] = best
                        }
                    }
                }
                filled = points.count
            }
        }
    }

    /// Where the photo has melted into the dark nothing hides the thread any more (`from`: where that begins, in shares of its height). nil: then
    /// nothing is left in front.
    func melting(from: Double) -> VoyageFront? {
        guard from < 1 else { return self }
        var made = part
        for row in 0..<rows {
            let left = (1 - (Double(row) + 0.5) / Double(rows)) / (1 - from)
            guard left < 1 else { continue }
            for index in row * columns..<(row + 1) * columns { made[index] = UInt8(Double(part[index]) * max(0, left)) }
        }
        return VoyageFront(columns: columns, rows: rows, part: made, isGround: isGround)
    }

    /// How much is in front at a point of the page, 0 to 1; outside of it nothing.
    func covers(_ x: Double, _ y: Double, in room: VoyageRoom) -> Double {
        guard x >= 0, y >= 0, x <= room.width, y <= room.height else { return 0 }
        let across = min(max(x / room.width * Double(columns) - 0.5, 0), Double(columns - 1))
        let down = min(max(y / room.height * Double(rows) - 0.5, 0), Double(rows - 1))
        let left = min(Int(across), columns - 2), top = min(Int(down), rows - 2), beside = across - Double(left), below = down - Double(top)
        func at(_ row: Int, _ column: Int) -> Double { Double(part[row * columns + column]) / 255 }
        let above = at(top, left) * (1 - beside) + at(top, left + 1) * beside, under = at(top + 1, left) * (1 - beside) + at(top + 1, left + 1) * beside
        return above * (1 - below) + under * below
    }

    /// How a way through the photo runs behind it.
    struct Passing: Hashable, Sendable {
        /// The share of the thread that is seen.
        var seen = 1.0
        /// How often it goes behind something.
        var times = 0
        /// Stretches so short that the thread looks dashed: seen between two things, or gone behind a thin one.
        var slivers = 0
        /// How often it comes out of something and goes back in right beside that place, like a tongue.
        var loops = 0
        /// How much of it runs along an edge, half seen.
        var grazes = 0.0
        /// How much of its free end is seen.
        var end = 1.0
    }

    /// `points`: about the same distance from each other. `free`: so many points of the screen from its end on belong to the free end; 0: it goes on.
    func passing(_ points: [SilkPoint], free: Double, in room: VoyageRoom) -> Passing {
        guard points.count > 1 else { return Passing() }
        var made = Passing(), long = 0.0, seen = 0.0, grazes = 0.0, graze = 0.0, stretch = 0.0, wasHidden: Bool?, isFirst = true
        var ends = (seen: 0.0, long: 0.0), lengths = [0.0], out: SIMD2<Double>?
        for (one, next) in zip(points, points.dropFirst()) { lengths.append((lengths.last ?? 0) + hypot(next.x - one.x, next.y - one.y)) }
        let whole = lengths[lengths.count - 1]
        func closes(_ isLast: Bool) {
            // The first and the last stretch go on in the next photo, or end there.
            if stretch < (wasHidden == true ? 14 : 22), !isFirst, !isLast { made.slivers += 1 }
            isFirst = false
            stretch = 0
        }
        for index in 1..<points.count {
            let step = lengths[index] - lengths[index - 1]
            let hidden = covers((points[index].x + points[index - 1].x) / 2, (points[index].y + points[index - 1].y) / 2, in: room)
            long += step
            seen += step * (1 - hidden)
            // Over an edge is no harm; along it is.
            if hidden > 0.15, hidden < 0.85 {
                graze += step
                if graze > 14 { grazes += step }
            } else {
                graze = 0
            }
            if whole - lengths[index] < free { ends = (ends.seen + step * (1 - hidden), ends.long + step) }
            let isHidden = hidden > 0.5
            if let wasHidden, wasHidden != isHidden {
                let here = SIMD2(points[index].x, points[index].y)
                if isHidden, let out, hypot(here.x - out.x, here.y - out.y) < 60 { made.loops += 1 }
                out = isHidden ? nil : here
                closes(false)
            }
            if isHidden, wasHidden != true { made.times += 1 }
            wasHidden = isHidden
            stretch += step
        }
        closes(true)
        made.seen = long > 0 ? seen / long : 1
        made.grazes = long > 0 ? grazes / long : 0
        made.end = ends.long > 0 ? ends.seen / ends.long : 1
        return made
    }
}

extension VoyageFront.Passing {
    /// What speaks against a way: it should go behind something, but be seen, and not come apart. 0 is best.
    var cost: Double {
        // Most of it is seen; the end always is.
        var cost = max(0, 0.62 - seen) * 2.4 + max(0, 0.36 - seen) * 6 + (1 - end) * 4
        // Behind something once or twice, a good piece of it: that is how it lies in the photo and not on it.
        cost += max(0, 0.14 - (1 - seen)) * 3
        cost += Double(max(0, times - 2)) * 0.16 + Double(slivers) * 0.22 + max(0, grazes - 0.05) * 1.6
        return cost
    }
}
#endif
