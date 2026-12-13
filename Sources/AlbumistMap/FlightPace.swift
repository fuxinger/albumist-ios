import Foundation

/// How the camera of one flight of the trip film (`TripFlight`) moves along its path (`FlightPath`) over time: it
/// starts from rest, gathers speed, slows down near the top, where both ends of the leg are in view and the line
/// reaches its end, and glides in, ending at `endSpeed` of its top speed (a landing that flows into a slow drift,
/// blind check 6, M4) or at rest.
///
/// Worked out once as a table: the path's share at evenly spaced shares of the flight's time.
struct FlightPace: Sendable {
    /// The path's share at `i / (count - 1)` of the time.
    let shares: [Double]
    /// The speed at the end, in path shares per time share.
    let endSpeed: Double

    /// The share of the time the camera takes to gather speed, and to slow down at the end.
    static let rampIn = 0.3
    static let rampOut = 0.38
    /// Near the top it slows to this share of its speed, over about this share of the time either side.
    static let topSlowdown = 0.55
    static let topWidth = 0.11
    static let samples = 600

    /// - Parameters:
    ///   - endRatio: the speed at the end as a share of the top speed (0: it stops).
    ///   - topShare: the path's share at its highest point, if it has one: the camera lingers there.
    ///   - ramps: the shares of the time to gather speed and to slow down (`rampIn`, `rampOut`).
    init(endRatio: Double, topShare: Double?, ramps: (in: Double, out: Double) = (rampIn, rampOut)) {
        var center = topShare ?? 0.5
        var table = Self.table(endRatio: endRatio, top: topShare.map { _ in center }, ramps: ramps)
        if let topShare {
            // The pause must fall where the path is highest: move it until the table puts it there.
            var low = 0.0, high = 1.0
            for _ in 0..<40 {
                center = (low + high) / 2
                table = Self.table(endRatio: endRatio, top: center, ramps: ramps)
                if Self.lookUp(table.shares, center) < topShare { low = center } else { high = center }
            }
        }
        shares = table.shares
        endSpeed = table.endSpeed
    }

    private static func table(endRatio: Double, top: Double?, ramps: (in: Double, out: Double)) -> (shares: [Double], endSpeed: Double) {
        let n = samples
        func speed(_ t: Double) -> Double {
            let rise = smootherstep(min(t / ramps.in, 1))
            let fall = endRatio + (1 - endRatio) * smootherstep(min((1 - t) / ramps.out, 1))
            var value = rise * fall
            if let top {
                let x = (t - top) / topWidth
                value *= 1 - topSlowdown * exp(-x * x)
            }
            return value
        }
        var sums = [0.0]
        sums.reserveCapacity(n + 1)
        var previous = speed(0)
        for i in 1...n {
            let current = speed(Double(i) / Double(n))
            sums.append(sums[i - 1] + (previous + current) / 2 / Double(n))
            previous = current
        }
        let total = max(sums[n], 1e-12)
        return (sums.map { $0 / total }, speed(1) / total)
    }

    /// The path's share at `time` (a share of the flight's time, 0 ... 1).
    func share(at time: Double) -> Double { Self.lookUp(shares, time) }

    /// The time share at which the path reaches `share` (the inverse of `share(at:)`).
    func time(atShare share: Double) -> Double {
        let target = min(max(share, 0), 1)
        var low = 0, high = shares.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if shares[middle] < target { low = middle } else { high = middle }
        }
        let span = shares[high] - shares[low]
        let fraction = span > 0 ? (target - shares[low]) / span : 0
        return (Double(low) + fraction) / Double(shares.count - 1)
    }

    private static func lookUp(_ table: [Double], _ time: Double) -> Double {
        let t = min(max(time, 0), 1) * Double(table.count - 1)
        let index = min(Int(t), table.count - 2)
        let fraction = t - Double(index)
        return table[index] + (table[index + 1] - table[index]) * fraction
    }

    static func smootherstep(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * t * (t * (t * 6 - 15) + 10)
    }

    static func smoothstep(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }
}
