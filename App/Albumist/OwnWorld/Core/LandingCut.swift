#if ALBUMIST_OWNER

/// The cheapest cut through a picture's points (A272): which belong to the sky and which do not, when every point leans to one side and neighbours
/// of the same colour want to stay together. The search trees of Boykov and Kolmogorov (2004), which stay alive from one path to the next.
struct LandingCut {
    private struct Point {
        /// What it leans to: above zero the sky, below zero the rest.
        var lean: Float = 0
        /// The first of its edges, the edge to its parent in the tree (`root`, `orphan`, or 0: in no tree), and which tree: 0 the sky's, 1 the other.
        var first: Int32 = 0, parent: Int32 = 0, tree: Int32 = 0
        /// How far from the root, and in which round that was found out.
        var steps: Int32 = 0, round: Int32 = 0
        /// The next one that still has to look around: -1 none after it, -2 not in the row.
        var next: Int32 = -2
    }

    /// Two beside each other in the list are the two ways of one edge.
    private struct Edge {
        var to: Int32, next: Int32
        var room: Float
    }

    private static let root: Int32 = -1
    private static let orphan: Int32 = -2

    private var points: [Point]
    private var edges: [Edge]
    private var orphans: [Int32] = []
    private var head: Int32 = -1
    private var tail: Int32 = -1
    private var round: Int32 = 0

    init(count: Int) {
        points = Array(repeating: Point(), count: count)
        edges = [Edge(to: 0, next: 0, room: 0), Edge(to: 0, next: 0, room: 0)]
        edges.reserveCapacity(count * 8 + 2)
    }

    /// `sky` and `rest`: what it costs to take the point away from either.
    mutating func lean(_ point: Int, sky: Float, rest: Float) { points[point].lean += sky - rest }

    /// What it costs to part two points.
    mutating func join(_ one: Int, _ other: Int, _ cost: Float) {
        guard cost > 0 else { return }
        edges.append(Edge(to: Int32(other), next: points[one].first, room: cost))
        points[one].first = Int32(edges.count - 1)
        edges.append(Edge(to: Int32(one), next: points[other].first, room: cost))
        points[other].first = Int32(edges.count - 1)
    }

    /// Cuts once; for every point whether it stays with the sky.
    mutating func sky() -> [Bool] {
        for index in points.indices where points[index].lean != 0 {
            (points[index].steps, points[index].parent, points[index].tree) = (1, Self.root, points[index].lean < 0 ? 1 : 0)
            wake(Int32(index))
        }
        while let bridge = grow() {
            push(through: bridge)
            round += 1
            while let point = orphans.popLast() { adopt(point) }
        }
        return points.map { $0.tree == 0 && $0.parent != 0 }
    }

    // MARK: The trees

    private mutating func wake(_ point: Int32) {
        guard points[Int(point)].next == -2 else { return }
        points[Int(point)].next = -1
        if head < 0 { head = point } else { points[Int(tail)].next = point }
        tail = point
    }

    /// Lets the trees grow until they touch: the edge from the sky's tree to the other.
    private mutating func grow() -> Int32? {
        while head >= 0 {
            let at = Int(head), point = points[at]
            if point.parent != 0 {
                var edge = point.first
                while edge != 0 {
                    let to = Int(edges[Int(edge)].to)
                    if edges[Int(edge ^ point.tree)].room > 0 {
                        if points[to].parent == 0 {
                            (points[to].tree, points[to].parent) = (point.tree, edge ^ 1)
                            (points[to].round, points[to].steps) = (point.round, point.steps + 1)
                            wake(Int32(to))
                        } else if points[to].tree != point.tree {
                            return edge ^ point.tree
                        } else if points[to].steps > point.steps + 1, points[to].round <= point.round {
                            (points[to].parent, points[to].round, points[to].steps) = (edge ^ 1, point.round, point.steps + 1)
                        }
                    }
                    edge = edges[Int(edge)].next
                }
            }
            head = points[at].next
            points[at].next = -2
        }
        return nil
    }

    /// Fills the path over `bridge` until its narrowest place is full; whoever hung on a full edge is an orphan.
    private mutating func push(through bridge: Int32) {
        var least = edges[Int(bridge)].room
        for way in [Int32(1), 0] {
            var at = Int(edges[Int(bridge ^ way)].to)
            while points[at].parent > 0 {
                let edge = points[at].parent
                least = min(least, edges[Int(edge ^ way)].room)
                at = Int(edges[Int(edge)].to)
            }
            least = min(least, abs(points[at].lean))
        }
        edges[Int(bridge)].room -= least
        edges[Int(bridge ^ 1)].room += least
        for way in [Int32(1), 0] {
            var at = Int(edges[Int(bridge ^ way)].to)
            while points[at].parent > 0 {
                let edge = points[at].parent
                edges[Int(edge ^ way ^ 1)].room += least
                edges[Int(edge ^ way)].room -= least
                if edges[Int(edge ^ way)].room <= 0 { leave(at) }
                at = Int(edges[Int(edge)].to)
            }
            points[at].lean += way == 1 ? -least : least
            if points[at].lean == 0 { leave(at) }
        }
    }

    private mutating func leave(_ point: Int) {
        points[point].parent = Self.orphan
        orphans.append(Int32(point))
    }

    /// A new parent in the same tree, the nearest to the root; without one it leaves the tree and its children are orphans.
    private mutating func adopt(_ point: Int32) {
        let at = Int(point), tree = points[at].tree
        var best = Int32.max, found: Int32 = 0, edge = points[at].first
        while edge != 0 {
            let to = Int(edges[Int(edge)].to)
            if edges[Int(edge ^ tree ^ 1)].room > 0, points[to].tree == tree, points[to].parent != 0, let far = distance(to) {
                if far < best { (best, found) = (far, edge) }
                var step = to, steps = far
                while points[step].round != round {
                    steps -= 1
                    (points[step].round, points[step].steps) = (round, steps)
                    step = Int(edges[Int(points[step].parent)].to)
                }
            }
            edge = edges[Int(edge)].next
        }
        points[at].parent = found
        guard found == 0 else {
            (points[at].round, points[at].steps) = (round, best)
            return
        }
        points[at].round = 0
        edge = points[at].first
        while edge != 0 {
            let to = Int(edges[Int(edge)].to), parent = points[to].parent
            if points[to].tree == tree, parent != 0 {
                if edges[Int(edge ^ tree ^ 1)].room > 0 { wake(Int32(to)) }
                if parent > 0, edges[Int(parent)].to == point { leave(to) }
            }
            edge = edges[Int(edge)].next
        }
    }

    /// Steps from the root to a child of `point`; nil if the way up ends at an orphan.
    private mutating func distance(_ point: Int) -> Int32? {
        var at = point, steps: Int32 = 1
        while points[at].round != round {
            let parent = points[at].parent
            if parent == Self.orphan { return nil }
            if parent == Self.root {
                (points[at].round, points[at].steps) = (round, 1)
                return steps + 1
            }
            at = Int(edges[Int(parent)].to)
            steps += 1
        }
        return steps + points[at].steps
    }
}
#endif
