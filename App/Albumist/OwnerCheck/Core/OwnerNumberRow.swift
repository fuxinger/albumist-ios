#if ALBUMIST_OWNER
import Foundation

/// The running numbers of the iPhone's own file names in the order the photos were taken (idea T21, finding Z274): every iPhone counts its shots
/// (IMG_4711, IMG_4712 …, after 9999 from the start again). A friend's photo has the friend's number and falls out of the row.
///
/// The own row is the longest chain of shots, where each whole round of 10,000 the counter would have to turn costs `cost` shots: a friend's thirty
/// photos in between need a round of their own and stay out, a real round holds many more. Measured on 30.12.2026 with the numbers of 61 people
/// (YFCC100M, 34,159 iPhone photos, eight to thirty foreign ones put in between): of the denser half 95 to 98 % of the own photos are in the row and
/// 87 to 91 % of the foreign ones out of it; a trip of one's own is called a stranger's in 0.1 to 0.8 %.
struct OwnerNumberRow: Sendable {
    static let round = 10_000
    /// So far a number may lie beside the shots around it: shots of one second, or a clock that was set.
    static let slack = 60
    /// The shots around it are farther apart than this: nobody can tell.
    static let widest = 3_000

    /// In the order they were taken.
    let times: [Date]
    let numbers: [Int]
    /// The places of the own row in them.
    let chain: [Int]
    /// How often the counter went round, and what a round cost.
    let rounds: Double
    let cost: Double

    /// `shots`: in the order they were taken.
    init(_ shots: [(time: Date, number: Int)]) {
        (times, numbers) = (shots.map(\.time), shots.map(\.number))
        var cost = 30.0, chain = Self.chain(numbers, cost: cost)
        // A tenth of the photos the library keeps of a round.
        for _ in 0..<3 {
            let next = min(max(0.1 * Double(chain.count) / max(Self.rounds(chain, numbers), 1 / Double(Self.round)), 30), 500)
            guard abs(next - cost) >= 1 else { break }
            cost = next
            chain = Self.chain(numbers, cost: cost)
        }
        (self.chain, self.cost, rounds) = (chain, cost, Self.rounds(chain, numbers))
    }

    private static func rounds(_ chain: [Int], _ numbers: [Int]) -> Double {
        Double(zip(chain, chain.dropFirst()).reduce(0) { $0 + steps(from: numbers[$1.0], to: numbers[$1.1]) }) / Double(round)
    }

    /// How far the counter goes from one number to the other.
    static func steps(from a: Int, to b: Int) -> Int { (b - a + 2 * round) % round }

    /// The chain with the most shots after what its rounds cost. For each number the best chain up to a smaller or the same one is kept in a tree
    /// (Fenwick), so a library of 100,000 photos takes no longer than a glance.
    static func chain(_ numbers: [Int], cost: Double) -> [Int] {
        typealias Best = (value: Double, shot: Int)
        var tree = [Best](repeating: (-.infinity, -1), count: round + 2), before = [Int](repeating: -1, count: numbers.count)
        var best: Best = (-.infinity, -1), last: Best = (-.infinity, -1)
        for (shot, number) in numbers.enumerated() {
            let way = cost * Double(number) / Double(round)
            // It begins here, goes on from a smaller number, or from any after one more round.
            var own: Best = (1 + way, -1), node = number + 1
            while node > 0 {
                if tree[node].value + 1 > own.value { own = (tree[node].value + 1, tree[node].shot) }
                node -= node & -node
            }
            if best.value - cost + 1 > own.value { own = (best.value - cost + 1, best.shot) }
            before[shot] = own.shot
            node = number + 1
            while node <= round + 1 {
                if own.value > tree[node].value { tree[node] = (own.value, shot) }
                node += node & -node
            }
            if own.value > best.value { best = (own.value, shot) }
            if own.value - way > last.value { last = (own.value - way, shot) }
        }
        var chain: [Int] = [], shot = last.shot
        while shot >= 0 {
            chain.append(shot)
            shot = before[shot]
        }
        return chain.reversed()
    }

    /// Two shots of the row, and what lies between them.
    struct Gap: Equatable, Sendable {
        var from: Int
        var wide: Int

        init?(from: Int, to: Int) {
            let steps = OwnerNumberRow.steps(from: from, to: to)
            // The second one a little back: as good as none.
            wide = steps > OwnerNumberRow.round - 200 ? 0 : steps
            guard wide <= OwnerNumberRow.widest else { return nil }
            self.from = from
        }

        func holds(_ number: Int) -> Bool {
            OwnerNumberRow.steps(from: from - OwnerNumberRow.slack, to: number) <= wide + 2 * OwnerNumberRow.slack
        }

        /// So often any other number would lie in it too.
        var chance: Double { Double(wide + 2 * OwnerNumberRow.slack) / Double(OwnerNumberRow.round) }
    }

    /// The row right before the shot `first` and right after the shot `last`; nil: it does not go on there, or too far away.
    func gap(from first: Int, to last: Int) -> Gap? { gap(before: place { $0 >= first }, after: place { $0 > last }) }

    /// The row right before and after a moment: the number a photo gets that comes to this iPhone then.
    func gap(at time: Date) -> Gap? {
        let next = place { times[$0] > time }
        return gap(before: next, after: next)
    }

    private func gap(before: Int, after: Int) -> Gap? {
        guard before > 0, after < chain.count else { return nil }
        return Gap(from: numbers[chain[before - 1]], to: numbers[chain[after]])
    }

    /// The first of the chain of which that holds; it holds of all after it.
    private func place(_ holds: (Int) -> Bool) -> Int {
        var low = 0, high = chain.count
        while low < high {
            let middle = (low + high) / 2
            if holds(chain[middle]) { high = middle } else { low = middle + 1 }
        }
        return low
    }
}
#endif
