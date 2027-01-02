#if ALBUMIST_OWNER
import Foundation

/// What was found in a photo, and which parts of it are shown (A299).
struct VoyageSeen: Codable, Hashable, Sendable {
    var found: VoyageFound
    /// What is seen of it on its page, and on the first opening's stage, in shares of the photo.
    var window: SIMD4<Double>
    var onStage: SIMD4<Double>?
}

/// The same as it is kept on this iPhone until the next opening (A299): „Am nächsten Morgen: Sofort ist Rom da.“ To find it takes a good part of a second,
/// and longer the first time after a start; the same photo has the same answer the next morning.
struct VoyageKept: Codable, Hashable, Sendable {
    /// Goes up when something else is looked for in a photo: then what was kept counts no more.
    static let current = 1

    private(set) var version = VoyageKept.current
    let seen: VoyageSeen
    /// The shape of the first opening's stage it was cut for, width by height; nil: for none.
    let stage: Double?
    /// The colours of the shown part in 12 by 30 points: enough to know the photo again, too few to see who is in it.
    let look: Data

    /// `look`: the shown part as `VoyageGlance` reads it.
    init(_ seen: VoyageSeen, stage: Double?, look: [UInt8]) { (self.seen, self.stage, self.look) = (seen, stage, Data(Self.coarse(look))) }

    /// It was found for such a page. `stage`: the first opening is due and ends with this photo.
    func holds(stage other: Double?) -> Bool {
        guard version == Self.current else { return false }
        return other.map { asked in stage.map { abs($0 - asked) < 1e-6 } ?? false } ?? true
    }

    /// It is the same photo still, and nobody edited it since: where a person was taken out of it, nothing may hide the thread any more.
    func isOf(_ look: [UInt8]) -> Bool {
        let far = zip(Self.coarse(look), self.look).map { abs(Int($0) - Int($1)) }
        return !far.isEmpty && far.count == self.look.count && (far.max() ?? 0) <= 8 && Double(far.reduce(0, +)) / Double(far.count) < 1.5
    }

    /// Four by four points become one; nothing, if it is not such a picture.
    private static func coarse(_ look: [UInt8]) -> [UInt8] {
        let side = 4, wide = VoyageGlance.columns / side, high = VoyageGlance.rows / side
        guard look.count == VoyageGlance.columns * VoyageGlance.rows * 4 else { return [] }
        var sums = [Int](repeating: 0, count: wide * high * 3)
        for row in 0..<high * side {
            for column in 0..<wide * side {
                let point = (row * VoyageGlance.columns + column) * 4, cell = (row / side * wide + column / side) * 3
                for colour in 0..<3 { sums[cell + colour] += Int(look[point + colour]) }
            }
        }
        return sums.map { UInt8($0 / (side * side)) }
    }
}

extension VoyageFront.Full: Codable {
    private enum Key: String, CodingKey { case columns, rows, isGround, runs }

    func encode(to encoder: any Encoder) throws {
        var box = encoder.container(keyedBy: Key.self)
        try box.encode(columns, forKey: .columns)
        try box.encode(rows, forKey: .rows)
        try box.encode(isGround, forKey: .isGround)
        try box.encode(runs, forKey: .runs)
    }

    init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: Key.self)
        let columns = try box.decode(Int.self, forKey: .columns), rows = try box.decode(Int.self, forKey: .rows)
        let runs = try box.decode(Data.self, forKey: .runs)
        guard (2...8_192).contains(columns), (2...8_192).contains(rows), let part = Self.part(of: runs, count: columns * rows) else {
            throw DecodingError.dataCorruptedError(forKey: .runs, in: box, debugDescription: "not as many points as it says")
        }
        self.init(columns: columns, rows: rows, part: part, isGround: try box.decode(Bool.self, forKey: .isGround))
    }

    /// It is the same over long stretches: each of them is its value and, in two bytes, how long it is. What is nearly all or nearly nothing counts as that.
    private var runs: Data {
        func value(_ index: Int) -> UInt8 { part[index] < 6 ? 0 : part[index] > 249 ? 255 : part[index] }
        var made = Data(), index = 0
        while index < part.count {
            let one = value(index)
            var end = index + 1
            while end < part.count, end - index < 65_535, value(end) == one { end += 1 }
            made.append(contentsOf: [one, UInt8((end - index) & 255), UInt8((end - index) >> 8)])
            index = end
        }
        return made
    }

    /// nil: they are not so many.
    private static func part(of runs: Data, count: Int) -> [UInt8]? {
        let runs = [UInt8](runs)
        guard runs.count.isMultiple(of: 3) else { return nil }
        var made: [UInt8] = []
        made.reserveCapacity(count)
        for start in stride(from: 0, to: runs.count, by: 3) {
            let long = Int(runs[start + 1]) | Int(runs[start + 2]) << 8
            guard made.count + long <= count else { return nil }
            made.append(contentsOf: repeatElement(runs[start], count: long))
        }
        return made.count == count ? made : nil
    }
}
#endif
