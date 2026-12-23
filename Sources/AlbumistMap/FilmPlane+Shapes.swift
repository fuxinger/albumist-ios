import Foundation

/// What taking a photo apart by its depth needs (`FilmSwingLayers`): the largest, smallest and middle values around each point, and
/// the nearest marked point.
extension FilmPlane {
    /// The largest value within a circle of `radius` points.
    func largest(_ radius: Int) -> FilmPlane {
        let columns = width, rows = height, r = Double(radius)
        // A circle is a stack of rows, each some points wide.
        let reaches = (-radius...radius).map { Int((r * (1 - Double($0 * $0) / max(r * r, 1)).squareRoot()).rounded()) }
        var wide = values, next = values, out = [Float](repeating: -.infinity, count: values.count)
        for reach in 0...radius {
            if reach > 0 {
                wide.withUnsafeBufferPointer { from in
                    next.withUnsafeMutableBufferPointer { to in
                        for y in 0..<rows {
                            let row = y * columns
                            for x in 0..<columns {
                                let left = from[row + max(x - 1, 0)], right = from[row + min(x + 1, columns - 1)]
                                to[row + x] = max(max(left, right), from[row + x])
                            }
                        }
                    }
                }
                swap(&wide, &next)
            }
            wide.withUnsafeBufferPointer { from in
                out.withUnsafeMutableBufferPointer { to in
                    for offset in -radius...radius where reaches[offset + radius] == reach {
                        for y in max(-offset, 0)..<max(min(rows, rows - offset), max(-offset, 0)) {
                            let row = y * columns, other = (y + offset) * columns
                            for x in 0..<columns { to[row + x] = max(to[row + x], from[other + x]) }
                        }
                    }
                }
            }
        }
        return FilmPlane(width: width, height: height, values: out)
    }

    func smallest(_ radius: Int) -> FilmPlane {
        var turned = FilmPlane(width: width, height: height, values: values.map { -$0 }).largest(radius)
        for index in turned.values.indices { turned.values[index] = -turned.values[index] }
        return turned
    }

    /// Between the two: how much the values change around each point.
    func spread(_ radius: Int) -> FilmPlane {
        var most = largest(radius)
        let least = smallest(radius)
        for index in most.values.indices { most.values[index] -= least.values[index] }
        return most
    }

    /// The middle value of the 5 x 5 points around `index`.
    func middle(at index: Int) -> Float {
        let x = index % width, y = index / width
        return withUnsafeTemporaryAllocation(of: Float.self, capacity: 25) { room in
            var around = room
            for n in 0..<25 {
                around.initializeElement(at: n, to: values[min(max(y + n / 5 - 2, 0), height - 1) * width + min(max(x + n % 5 - 2, 0), width - 1)])
            }
            around.sort()
            return around[12]
        }
    }

    /// The middle value of a square of `side` points around each one, values of 0 ... 1 in 256 steps. Worked out on every second
    /// point: over so large a square nothing of it shows.
    func usual(_ side: Int) -> FilmPlane {
        let small = halved(), radius = side / 4, columns = small.width, rows = small.height
        let steps = small.values.map { Int(min(max($0, 0), 1) * 255 + 0.5) }
        var out = small.values
        let half = (2 * radius + 1) * (2 * radius + 1) / 2
        var counts = [Int32](repeating: 0, count: 256)
        steps.withUnsafeBufferPointer { steps in
            counts.withUnsafeMutableBufferPointer { counts in
                for y in 0..<rows {
                    for step in 0..<256 { counts[step] = 0 }
                    var below = 0, middle = 0
                    func row(_ offset: Int) -> Int { min(max(y + offset, 0), rows - 1) * columns }
                    for offset in -radius...radius {
                        for x in -radius...radius { counts[steps[row(offset) + min(max(x, 0), columns - 1)]] += 1 }
                    }
                    for x in 0..<columns {
                        if x > 0 {
                            let gone = max(x - radius - 1, 0), come = min(x + radius, columns - 1)
                            for offset in -radius...radius {
                                let old = steps[row(offset) + gone], new = steps[row(offset) + come]
                                counts[old] -= 1
                                counts[new] += 1
                                below += (new < middle ? 1 : 0) - (old < middle ? 1 : 0)
                            }
                        }
                        while below > half {
                            middle -= 1
                            below -= Int(counts[middle])
                        }
                        while below + Int(counts[middle]) <= half {
                            below += Int(counts[middle])
                            middle += 1
                        }
                        out[y * columns + x] = Float(middle) / 255
                    }
                }
            }
        }
        return FilmPlane(width: columns, height: rows, values: out).doubled(width: width, height: height)
    }

    /// Every second point.
    private func halved() -> FilmPlane {
        let columns = (width + 1) / 2, rows = (height + 1) / 2
        var out = [Float](repeating: 0, count: columns * rows)
        for y in 0..<rows {
            for x in 0..<columns { out[y * columns + x] = values[2 * y * width + 2 * x] }
        }
        return FilmPlane(width: columns, height: rows, values: out)
    }

    private func doubled(width columns: Int, height rows: Int) -> FilmPlane {
        var out = [Float](repeating: 0, count: columns * rows)
        values.withUnsafeBufferPointer { from in
            for y in 0..<rows {
                let above = (y / 2) * width, under = min((y + 1) / 2, height - 1) * width
                for x in 0..<columns {
                    let left = x / 2, right = min((x + 1) / 2, width - 1)
                    out[y * columns + x] = (from[above + left] + from[above + right] + from[under + left] + from[under + right]) / 4
                }
            }
        }
        return FilmPlane(width: columns, height: rows, values: out)
    }

    /// Smooths each of the things it shows by itself, not over a step larger than about `step`: three times over 11 x 11 points.
    func calmed(step: Float) -> FilmPlane {
        let offsets = (-5...5).flatMap { y in (-5...5).map { (x: $0, y: y) } }.filter { $0.x * $0.x + $0.y * $0.y <= 25 }
        let near = offsets.map { Float(exp(-Double($0.x * $0.x + $0.y * $0.y) / 32)) }
        // (1 - x / 4) to the fourth is close to e to the -x, and quicker.
        let wide = 1 / (8 * step * step), columns = width, rows = height
        var now = values, sum = [Float](repeating: 0, count: columns), weight = sum
        for _ in 0..<3 {
            var next = now
            now.withUnsafeBufferPointer { from in
                sum.withUnsafeMutableBufferPointer { sum in
                    weight.withUnsafeMutableBufferPointer { weight in
                        for y in 0..<rows {
                            let row = y * columns
                            for x in 0..<columns { (sum[x], weight[x]) = (0, 0) }
                            for (offset, share) in zip(offsets, near) {
                                let other = min(max(y + offset.y, 0), rows - 1) * columns
                                func add(_ x: Int, _ at: Int) {
                                    let value = from[other + at], off = value - from[row + x], open = max(1 - off * off * wide, 0)
                                    let counts = share * (open * open) * (open * open)
                                    sum[x] += counts * value
                                    weight[x] += counts
                                }
                                let first = max(-offset.x, 0), last = max(min(columns, columns - offset.x), first)
                                for x in 0..<first { add(x, 0) }
                                for x in first..<last { add(x, x + offset.x) }
                                for x in last..<columns { add(x, columns - 1) }
                            }
                            for x in 0..<columns { next[row + x] = sum[x] / weight[x] }
                        }
                    }
                }
            }
            now = next
        }
        return FilmPlane(width: width, height: height, values: now)
    }

    /// Smoothed as by a lens out of focus (a Gauss curve `sigma` points wide).
    func soft(_ sigma: Float) -> FilmPlane {
        let radius = max(Int((sigma * 3.5).rounded(.up)), 1)
        var shares = (0...radius).map { Float(exp(-Double($0 * $0) / Double(2 * sigma * sigma))) }
        let whole = shares[0] + 2 * shares.dropFirst().reduce(0, +)
        shares = shares.map { $0 / whole }
        let columns = width, rows = height
        var side = [Float](repeating: 0, count: values.count), out = side
        values.withUnsafeBufferPointer { from in
            side.withUnsafeMutableBufferPointer { to in
                for y in 0..<rows {
                    let row = y * columns
                    for (offset, share) in shares.enumerated() {
                        for x in 0..<columns {
                            let both = offset == 0 ? from[row + x] : from[row + max(x - offset, 0)] + from[row + min(x + offset, columns - 1)]
                            to[row + x] += share * both
                        }
                    }
                }
            }
        }
        side.withUnsafeBufferPointer { from in
            out.withUnsafeMutableBufferPointer { to in
                for y in 0..<rows {
                    let row = y * columns
                    for (offset, share) in shares.enumerated() {
                        let above = max(y - offset, 0) * columns, under = min(y + offset, rows - 1) * columns, part = offset == 0 ? share / 2 : share
                        for x in 0..<columns { to[row + x] += part * (from[above + x] + from[under + x]) }
                    }
                }
            }
        }
        return FilmPlane(width: width, height: height, values: out)
    }
}

extension FilmNearest {
    /// For each point the row of the nearest marked one in its column, -1 where there is none.
    fileprivate static func columns(_ marked: [Bool], width: Int, height: Int) -> [Int32] {
        let none = Int32(-1)
        var near = [Int32](repeating: none, count: marked.count)
        near.withUnsafeMutableBufferPointer { near in
            marked.withUnsafeBufferPointer { marked in
                for y in 0..<height {
                    for x in 0..<width { near[y * width + x] = marked[y * width + x] ? Int32(y) : y > 0 ? near[(y - 1) * width + x] : none }
                }
                for y in stride(from: height - 2, through: 0, by: -1) {
                    for x in 0..<width {
                        let under = near[(y + 1) * width + x], here = near[y * width + x]
                        if under >= 0, here < 0 || Int(under) - y < y - Int(here) { near[y * width + x] = under }
                    }
                }
            }
        }
        return near
    }
}

/// For each point the nearest of some marked ones, exactly (Felzenszwalb and Huttenlocher's lower envelope).
struct FilmNearest {
    /// The marked point's index; -1 where there is none at all.
    private(set) var index: [Int32]
    /// How far away it is, in points.
    private(set) var distance: [Float]

    init(_ marked: [Bool], width: Int, height: Int) {
        index = [Int32](repeating: -1, count: marked.count)
        distance = [Float](repeating: 1e6, count: marked.count)
        guard marked.contains(true) else { return }
        // In each column the nearest one's row, and along each row the lowest of the columns' parabolas.
        let near = Self.columns(marked, width: width, height: height)
        var place = [Int](repeating: 0, count: width), from = [Float](repeating: 0, count: width + 1), up = [Float](repeating: 0, count: width)
        index.withUnsafeMutableBufferPointer { index in
            distance.withUnsafeMutableBufferPointer { distance in
                near.withUnsafeBufferPointer { near in
                    for y in 0..<height {
                        var last = -1
                        for x in 0..<width where near[y * width + x] >= 0 {
                            let off = Float(y - Int(near[y * width + x]))
                            up[x] = off * off + Float(x * x)
                            var meets: Float = -.infinity
                            while last >= 0 {
                                meets = (up[x] - up[place[last]]) / Float(2 * (x - place[last]))
                                if meets > from[last] { break }
                                last -= 1
                            }
                            last += 1
                            place[last] = x
                            from[last] = last == 0 ? -.infinity : meets
                        }
                        guard last >= 0 else { continue }
                        from[last + 1] = .infinity
                        var now = 0
                        for x in 0..<width {
                            while from[now + 1] < Float(x) { now += 1 }
                            let column = place[now], row = Int(near[y * width + column]), off = Float((x - column) * (x - column) + (y - row) * (y - row))
                            index[y * width + x] = Int32(row * width + column)
                            distance[y * width + x] = off.squareRoot()
                        }
                    }
                }
            }
        }
    }
}
