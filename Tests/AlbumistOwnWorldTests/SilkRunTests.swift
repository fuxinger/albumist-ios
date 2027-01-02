import Foundation
import Testing
@testable import AlbumistVoyage

/// The law of the thread (A299, Fuchs' own words: „Die Spitze führt. Der übrige Faden folgt leicht verzögert und schwingt weich aus.“): it grows from
/// its tip without a jerk, comes to rest exactly where it lies, and leaves as it came.
struct SilkRunTests {
    /// Out of the distance, fine, in a bow around the middle, and thick out of the picture at the foot.
    static let knots = [SilkPoint(x: -6, y: 300, width: 1.6), SilkPoint(x: 150, y: 250, width: 2.4), SilkPoint(x: 320, y: 360, width: 5),
                        SilkPoint(x: 210, y: 560, width: 14), SilkPoint(x: 300, y: 900, width: 44, blur: 6)]
    static let run = SilkRun(SilkWay(through: knots).evened().points)
    static let (from, takes) = (1.0, 2.0)

    private static func drawn(_ time: Double) -> SilkWay { run.drawn(.growing(from: from, takes: takes, at: time)) }

    private func far(_ one: SilkPoint, _ other: SilkPoint) -> Double { hypot(one.x - other.x, one.y - other.y) }

    /// How thick the whole thread is there.
    private func whole(at spot: SilkPoint) -> Double { Self.run.points.min { far($0, spot) < far($1, spot) }?.width ?? 0 }

    @Test func atRestItLiesExactlyWhereItWasPut() throws {
        let still = Self.run.drawn(.init())
        #expect(still.points.count == Self.run.points.count && zip(still.points, Self.run.points).allSatisfy { far($0, $1) == 0 && $0.width == $1.width })
        // Its fibres are counted from its tip.
        #expect(try #require(still.points.last).turn == 0 && zip(still.points, still.points.dropFirst()).allSatisfy { $0.turn < $1.turn })
        #expect(SilkRun([]).drawn(.init()).points.isEmpty && Self.run.drawn(.init(tip: 0)).points.isEmpty)
    }

    /// Its tip goes the whole way, slowly at both ends, never in a jerk, and the thread behind it swings but stays near its way.
    @Test func itGrowsFromItsTipWithoutAJerk() throws {
        let times = stride(from: Self.from + 0.1, through: Self.from + Self.takes + 1, by: 1.0 / 60)
        let tips = try times.map { try #require(Self.drawn($0).points.last) }
        let steps = zip(tips, tips.dropFirst()).map { far($0, $1) }, most = Self.run.gone[Self.run.gone.count - 1] * 1.5 / Self.takes / 60
        #expect(steps.allSatisfy { $0 < most * 1.25 }, "the tip jumps by \(steps.max() ?? 0), \(most) is its greatest speed")
        #expect(zip(steps, steps.dropFirst()).allSatisfy { abs($0 - $1) < most * 0.25 }, "it goes in jerks")
        for time in [1.3, 1.9, 2.5, 3.2] {
            for point in Self.drawn(time).points.dropLast(12) {
                let beside = Self.run.points.map { far($0, point) }.min() ?? 99
                #expect(beside < 1.9 * 0.85 * pow(max(point.width, 1), 0.78) + 1, "\(beside) pt beside its way at \(time) s")
            }
        }
    }

    /// The tip's own thickness is that of a free end on the way, and the silk's own when it is there.
    @Test func itsTipIsThinOnTheWayAndWholeWhenItIsThere() throws {
        let onItsWay = Self.drawn(2), there = Self.drawn(3), just = Self.drawn(2.9999)
        let tip = try #require(onItsWay.points.last)
        #expect(tip.width < 0.08 * whole(at: tip) && onItsWay.widest < 20)
        #expect(try #require(there.points.last).width == 44 && there.points.count == Self.run.points.count)
        // No step between the last picture on the way and the first one at rest.
        for (one, other) in zip(just.points.suffix(40).reversed(), there.points.suffix(40).reversed()).dropFirst() {
            #expect(far(one, other) < 9 && abs(one.width - other.width) < 9, "\(one) \(other)")
        }
        let (last, end) = (try #require(just.points.last), try #require(there.points.last))
        #expect(far(last, end) < 0.5)
    }

    /// The fibres hang on the tip, so the silk itself moves along the way; where something holds it, they hang there.
    @Test func theSilkItselfMovesAlongTheWay() throws {
        for time in [1.4, 2.0, 2.7, 3.5] {
            let tip = try #require(Self.drawn(time).points.last)
            #expect(abs(tip.turn) < 1e-9)
        }
        let early = try #require(Self.drawn(1.8).points.first).turn, late = try #require(Self.drawn(2.2).points.first).turn
        #expect(late < early - 1, "the fibres stand still while the thread goes")
        var held = SilkRun.Pull.growing(from: Self.from, takes: Self.takes, at: 2.2)
        held.held = 20
        #expect(abs(Self.run.drawn(held).points[20].turn) < 1e-9)
    }

    /// Its other end leaves in the same direction, and then nothing is left.
    @Test func itsOtherEndLeavesInTheSameDirection() throws {
        let left = Self.run.drawn(.init(tail: 0.5)), points = zip(left.points, Self.run.share)
        #expect(points.allSatisfy { $0.1 > 0.499 || $0.0.alpha == 0 } && points.allSatisfy { $0.1 < 0.58 || $0.0.alpha == 1 })
        #expect(try #require(left.points.last).turn < -1, "the silk does not move on")
        #expect(Self.run.drawn(.init(tail: 1.1)).points.isEmpty)
    }

    /// The draft's film in his words: „vom Faden geholt werden“. It is cast out from the near end and its tip runs ahead into the dark.
    @Test func itIsCastOutAhead() throws {
        var lengths: [Double] = []
        for ahead in [0.9, 0.6, 0.3, 0.05, 0] {
            let way = Self.run.drawn(.init(ahead: ahead))
            lengths.append(way.length)
            #expect(far(try #require(way.points.last), Self.knots[4]) < 1e-6, "its near end moves")
            let tip = try #require(way.points.first)
            if ahead > 0 { #expect(tip.width < 0.08 * whole(at: tip), "its tip is not thin at \(ahead)") }
        }
        let whole = try #require(lengths.last)
        #expect(zip(lengths, lengths.dropFirst()).allSatisfy { $0 < $1 } && zip(lengths, [0.1, 0.4, 0.7, 0.95, 1]).allSatisfy { abs($0 / whole - $1) < 0.01 })
        #expect(Self.run.drawn(.init(ahead: 1)).points.isEmpty)
    }

    /// Long after it has come to rest it only breathes; with Reduce Motion it lies still.
    @Test func itSwingsOutAndThenOnlyBreathes() {
        func most(_ time: Double?) -> Double {
            zip(Self.run.drawn(.init(began: (Self.from, Self.takes), time: time)).points, Self.run.points).map { self.far($0, $1) }.max() ?? 0
        }
        func most(from: Double, until: Double) -> Double { stride(from: from, to: until, by: 0.07).map { most($0) }.reduce(0, max) }
        let late = most(from: 20, until: 30), early = most(from: 3, until: 4)
        #expect(most(nil) == 0 && late < 9 && late > 2 && early > late * 1.4, "\(early) pt, then \(late) pt")
        // What is far away in the photo hardly moves.
        let distant = Self.run.drawn(.init(began: (Self.from, Self.takes), time: 24)).points.prefix(60)
        #expect(zip(distant, Self.run.points).allSatisfy { far($0, $1) < 0.5 })
    }

    /// Many fibres lie on each other: half there, the thread is half there, not nearly whole.
    @Test func manyThinFibresMakeTheThreadAsSolidAsItShouldBe() {
        for solid in [0.1, 0.3, 0.5, 0.7] { #expect(abs(1 - pow(1 - SilkRun.veil(solid), 9) - solid) < 0.02) }
        let all = stride(from: 0.0, through: 1, by: 0.01).map { SilkRun.veil($0) }
        #expect(all.first == 0 && all.last == 1 && zip(all, all.dropFirst()).allSatisfy { $0 <= $1 && $1 - $0 < 0.08 })
    }

    // MARK: Pulled

    /// Pulled, it loses its fine bends first and never has a corner; its ends stay where they are held.
    @Test func pulledItGrowsStraightWithoutACorner() throws {
        let bends = SilkBends(SilkWay(through: Self.knots).evened().points)
        var last = Double.infinity
        for tight in [0, 0.2, 0.4, 0.6, 0.8, 1] {
            let way = bends.taut(tight), line = SilkWay(points: way), (first, end) = (try #require(way.first), try #require(way.last))
            #expect(far(first, Self.knots[0]) < 1e-6 && far(end, Self.knots[4]) < 1e-6)
            #expect(line.length < last + 1e-6, "it grows longer while it is pulled")
            last = line.length
            #expect(Self.sharpest(way) < 0.35, "a corner of \(Self.sharpest(way)) at \(tight)")
        }
        let straight = hypot(Self.knots[4].x - Self.knots[0].x, Self.knots[4].y - Self.knots[0].y)
        #expect(abs(last - straight) < 1)
    }

    /// How much the way turns from one of its points to the next, at most.
    static func sharpest(_ points: [SilkPoint]) -> Double {
        let ways = zip(points, points.dropFirst()).map { atan2($1.y - $0.y, $1.x - $0.x) }
        return zip(ways, ways.dropFirst()).map { abs(remainder($1 - $0, 2 * .pi)) }.max() ?? 0
    }
}
