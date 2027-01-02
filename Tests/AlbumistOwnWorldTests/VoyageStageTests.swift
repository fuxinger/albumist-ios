import Foundation
import Testing
@testable import AlbumistVoyage

/// How the thread lies in the photos of the first opening (A299).
@Suite("The first opening's stage")
struct VoyageStageTests {
    /// The large iPhone, the small one, the 17e.
    static let stages = [VoyageStage(width: 402, height: 874), VoyageStage(width: 375, height: 667), VoyageStage(width: 390, height: 844)]

    static func view(_ kind: VoyageScenes.Kind, on stage: VoyageStage, words: Double = 120) -> VoyagePath.View {
        let horizon = kind == .nothing || kind == .portrait ? [] : Array(repeating: 0.47, count: 12)
        return VoyageFound(faces: kind == .portrait ? [VoyageScenes.face] : [], front: VoyageScenes.front(kind))
            .view(SIMD4(0, 0, 1, 1), width: stage.width, height: stage.photo, lines: (horizon: horizon, sky: horizon), words: words, melts: VoyageStage.melts)
    }

    /// Every kind of photo on both sides, one after the other as in the film. Worked out once.
    private static let lies = stages.flatMap { stage in
        VoyageScenes.Kind.allCases.enumerated().flatMap { turn, kind in
            (stage == stages[0] ? [VoyageStage.Side.left, .right] : [turn.isMultiple(of: 2) ? .left : .right]).map { side in
                (stage: stage, kind: kind, lie: stage.laid(view(kind, on: stage), side: side, turn: turn))
            }
        }
    }

    /// How narrow the bow is at a point, in points: over so many neighbours on each side.
    private func bow(_ way: [SilkPoint], _ index: Int, _ reach: Int = 5) -> Double {
        let one = SIMD2(way[index].x - way[index - reach].x, way[index].y - way[index - reach].y)
        let two = SIMD2(way[index + reach].x - way[index].x, way[index + reach].y - way[index].y)
        let long = (hypot(one.x, one.y) + hypot(two.x, two.y)) / 2
        return long / max(abs(atan2(one.x * two.y - one.y * two.x, one.x * two.x + one.y * two.y)), 1e-6)
    }

    @Test("Beside the words, never over them: in every photo, on both sides, on every iPhone")
    func besideTheWords() throws {
        for (stage, kind, lie) in Self.lies {
            let way = lie.run.points, foot = stage.top + stage.photo
            let edge = try #require(lie.inside.last), far = try #require(way.first), near = try #require(way.last)
            #expect(way.allSatisfy { [$0.x, $0.y, $0.width, $0.blur, $0.alpha].allSatisfy(\.isFinite) })
            // The place and the year stand close under the photo (`VoyageCaption`), 120 to either side.
            let band = foot + 16 * stage.unit...foot + 98 * stage.unit
            let words = way.filter { band.contains($0.y) && abs($0.x - stage.width / 2) < 120 + $0.width / 2 }
            #expect(words.isEmpty, "\(kind), \(lie.side): \(words.count) points over the words")
            // Fine and far away in the photo; it leaves it at its side, and comes thick out of the picture.
            #expect(far.width < 1.2 && far.y > stage.top && far.y < foot && near.y > stage.height + 30 && near.width > 30)
            #expect(edge.y < foot + 4 && (edge.x > stage.width / 2) == (lie.side == .right), "it leaves the photo at the wrong side")
            #expect(lie.cost < 1.2, "\(kind), \(lie.side): no good way, \(lie.cost)")
            #expect(zip(way, way.dropFirst()).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 9 }, "a gap in the thread")
        }
    }

    @Test("No corner: where it is thick it bends wide, and nowhere like wire")
    func noCornerOnTheStage() {
        for (_, kind, lie) in Self.lies {
            let way = lie.run.points
            for index in 6..<(way.count - 6) {
                // Far away one looks along the ground: there a wide turn is a flat one.
                let (bow, wide) = (bow(way, index), way[index].width)
                #expect(bow > max(wide < 1 ? 2.4 : 3, 0.55 * wide), "\(kind), \(lie.side): a bow of \(bow) pt at \(index), \(wide) pt wide")
            }
        }
    }

    /// Out of the photo and past the words it goes on in the same way: the two parts are worked out apart, and once one saw where they met (Mac run
    /// 53207159011, 12 degrees in the middle and 23 at worst).
    @Test("No kink where it leaves the photo")
    func noKinkAtThePhotosFoot() throws {
        for (stage, kind, lie) in Self.lies {
            let way = lie.run.points, seam = lie.inside.count - 1
            try #require(seam > 8 && seam < way.count - 8)
            func heads(_ one: SilkPoint, _ other: SilkPoint) -> SIMD2<Double> { SIMD2(other.x - one.x, other.y - one.y) }
            let before = heads(way[seam - 3], way[seam]), after = heads(way[seam], way[seam + 3])
            let turn = abs(atan2(before.x * after.y - before.y * after.x, before.x * after.x + before.y * after.y)) * 180 / .pi
            #expect(turn < 7, "\(kind), \(lie.side), \(stage.width): \(turn) degrees")
        }
        // The rounding moves only what lies near the seam, and no end.
        let corner = (0...60).map { SilkPoint(x: Double(min($0, 30)) * 4, y: Double(max($0 - 30, 0)) * 4, width: 3) }
        let round = SilkWay.rounded(corner, at: 30, over: 40)
        #expect(round.count == corner.count && round.first == corner.first && round.last == corner.last && round[10] == corner[10] && round[50] == corner[50])
        #expect(hypot(round[30].x - corner[30].x, round[30].y - corner[30].y) > 3 && SilkWay.rounded(corner, at: 99, over: 40) == corner)
    }

    /// „Überall gleich“ must never be true again: each photo's thread lies differently, also where the photos are alike.
    @Test("No photo's thread lies as the one before it")
    func everyPhotoHasItsOwnWay() {
        let stage = Self.stages[0], views = [VoyageScenes.Kind.sea, .nothing].map { Self.view($0, on: stage) }
        for view in views {
            let ways = (0..<4).map { stage.laid(view, side: .right, turn: $0).inside }
            for (one, other) in zip(ways, ways.dropFirst()) {
                let apart = (0..<40).reduce(0.0) { sum, place in
                    let (a, b) = (one[place * (one.count - 1) / 39], other[place * (other.count - 1) / 39])
                    return sum + hypot(a.x - b.x, a.y - b.y) / 40
                }
                #expect(apart > 14, "two threads only \(apart) pt apart")
            }
        }
    }

    @Test("The start page's photo lies on the stage point for point, and grows until it is the page")
    func thePageGrowsOutOfTheStage() {
        let stage = Self.stages[0], stageCut = CGRect(x: 0.2, y: 0.1, width: 0.58, height: 0.9)
        let pageCut = CGRect(x: 0.3, y: 0.05, width: 0.37, height: 0.95)
        // The photo's own shape makes both cuts true: as wide as the stage, as high as the page.
        let shape = stage.width / stageCut.width / (stage.photo / stageCut.height), pageHeight = stage.width / pageCut.width / shape * pageCut.height
        let growth = stage.growth(stage: stageCut, page: pageCut, pageHeight: pageHeight)
        for at in [CGPoint(x: 0.35, y: 0.3), CGPoint(x: 0.6, y: 0.8)] {
            let onStage = SIMD2((at.x - stageCut.minX) / stageCut.width * stage.width, stage.top + (at.y - stageCut.minY) / stageCut.height * stage.photo)
            let onPage = SilkPoint(x: (at.x - pageCut.minX) / pageCut.width * stage.width, y: (at.y - pageCut.minY) / pageCut.height * pageHeight)
            let small = growth.place(onPage), large = growth.grown(1).place(onPage)
            #expect(abs(small.x - onStage.x) < 0.01 && abs(small.y - onStage.y) < 0.01, "\(small) is not \(onStage)")
            #expect(abs(large.x - onPage.x) < 1e-9 && abs(large.y - onPage.y) < 1e-9)
        }
        #expect(stage.growth(stage: .zero, page: pageCut, pageHeight: 9) == VoyageStage.Growth(scale: 1, left: 0, top: 0))
    }
}
