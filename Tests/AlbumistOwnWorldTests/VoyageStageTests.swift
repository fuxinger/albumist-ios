import Foundation
import Testing
@testable import AlbumistVoyage

/// How the thread lies while the first opening plays (A299).
@Suite("The first opening's stage")
struct VoyageStageTests {
    /// The large iPhone, the small one, the 17e.
    static let stages = [VoyageStage(width: 402, height: 874, bar: 62), VoyageStage(width: 375, height: 667, bar: 20),
                         VoyageStage(width: 390, height: 844, bar: 47)]

    private func points(_ pose: VoyageStage.Pose) -> [SilkPoint] { Self.stages[0].way(from: pose, to: pose, 1).points }

    @Test("Beside the words, never over them: in every photo, on both sides, on every iPhone", arguments: stages)
    func besideTheWords(_ stage: VoyageStage) {
        let foot = stage.top + stage.photo
        for trip in 0..<60 as Range<UInt64> {
            for side in [VoyageStage.Side.left, .right] {
                let pose = stage.lying(in: trip &* 7_919_191, people: [], front: nil, side: side), way = points(pose)
                #expect(pose.knots.count == VoyageStage.knots && way.count == VoyageStage.points)
                #expect(way.allSatisfy { [$0.x, $0.y, $0.width, $0.blur, $0.alpha].allSatisfy(\.isFinite) })
                // The place and the year: 13 % clear on either side, some 110 points under the photo.
                let words = way.filter { $0.y > foot + 18 && $0.y < foot + 118 && $0.x > stage.width * 0.13 && $0.x < stage.width * 0.87 }
                #expect(words.isEmpty, "trip \(trip), \(side): \(words.count) points over the words")
                // From beyond the lower edge, thick, into the photo, fine.
                #expect(way[0].y > stage.height && way[0].width > 12 && way[way.count - 1].y < foot && way[way.count - 1].width < 5)
                // No corner: from point to point it turns only a little.
                for index in 6..<(way.count - 6) {
                    let one = SIMD2(way[index].x - way[index - 6].x, way[index].y - way[index - 6].y)
                    let two = SIMD2(way[index + 6].x - way[index].x, way[index + 6].y - way[index].y)
                    let turn = abs(atan2(one.x * two.y - one.y * two.x, one.x * two.x + one.y * two.y))
                    #expect(turn < 0.9, "trip \(trip), \(side): a corner of \(turn) at \(index)")
                }
            }
        }
    }

    @Test("In the dark its tip is the full stop, and it runs over neither sentence", arguments: stages)
    func theThreadIsTheFullStop(_ stage: VoyageStage) {
        for x in stride(from: stage.width * 0.4, through: stage.width * 0.86, by: 20) {
            let stop = SIMD2(x, stage.height * 0.42), way = points(stage.rising(to: stop))
            #expect(abs(way[way.count - 1].x - stop.x) < 0.01 && abs(way[way.count - 1].y - stop.y) < 0.01)
            // The first one ends at its tip, the second one stands under it.
            #expect(!way.contains { $0.y < stop.y - 4 && $0.x < stage.width * 0.88 }, "over the first sentence, stop at \(x)")
            #expect(!way.contains { $0.y > stop.y + 40 && $0.y < stop.y + 190 && $0.x < stage.width * 0.86 }, "over the second one, stop at \(x)")
        }
    }

    @Test("At the place it comes back to it leaves at the side: the years have the room under the photo", arguments: stages)
    func theThreadLeavesTheStage(_ stage: VoyageStage) {
        for trip in 0..<30 as Range<UInt64> {
            let way = points(stage.leaving(stage.lying(in: trip &* 7_919_191, people: [], front: nil, side: .right), .right)), foot = stage.top + stage.photo
            #expect(way[0].x > stage.width && !way.contains { $0.y > foot + 16 && $0.x < stage.width }, "trip \(trip)")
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
        let room = VoyageRoom(width: 402, height: 874, top: 130, foot: 600)
        let rest = VoyageRest(from: VoyageRest.seam(after: 5, in: room), until: nil, trip: 6, people: [], in: room)
        let end = stage.arriving(rest.knots, growth, share: 1, seen: nil, isBehind: false).knots
        for (one, other) in zip(end.suffix(VoyageLay.knots), rest.knots) { #expect(abs(one.x - other.x) < 1e-9 && abs(one.y - other.y) < 1e-9) }
        #expect(end.prefix(VoyageStage.near).allSatisfy { $0.x <= rest.knots[0].x }, "at the end it comes from the trip before, beyond the edge")
        // It gets there without a jump.
        var last = stage.arriving(rest.knots, growth, share: 0, seen: nil, isBehind: false).knots
        for step in 1...100 {
            let now = stage.arriving(rest.knots, growth, share: Double(step) / 100, seen: nil, isBehind: false).knots
            for (one, other) in zip(now, last) { #expect(hypot(one.x - other.x, one.y - other.y) < 26) }
            last = now
        }
    }

    @Test("From photo to photo: hidden only by the photo that is seen, and what is hidden behind a person stays so")
    func betweenTwoStages() {
        let stage = Self.stages[0]
        var old = stage.lying(in: 1, people: [], front: nil, side: .right), new = stage.lying(in: 99, people: [], front: nil, side: .right)
        (old.isBehind, new.isBehind) = (true, true)
        new.seen = Array(repeating: 0, count: VoyageStage.points)
        #expect(stage.way(from: old, to: new, 0).points.allSatisfy { $0.hidden == 1 && $0.alpha == 1 })
        #expect(stage.way(from: old, to: new, 0.5).points.allSatisfy { $0.hidden == 0 && abs($0.alpha - 0.5) < 1e-9 })
        #expect(stage.way(from: old, to: new, 1).points.allSatisfy { $0.hidden == 1 && $0.alpha == 0 })
        // Drifting it stays where it enters the photo.
        let still = points(old), moved = stage.way(from: old, to: old, 1, drift: 3).points
        #expect(zip(still, moved).suffix(200).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 0.5 })
        #expect(zip(still, moved).contains { hypot($0.x - $1.x, $0.y - $1.y) > 1 })
        #expect(stage.way(from: .init(knots: []), to: new, 1).points.isEmpty)
    }

    /// Where a piece of thread ends on the screen: only its tip in the photo may.
    private func looseEnds(_ way: [SilkPoint], on stage: VoyageStage) -> Int {
        way[0].x > -4 && way[0].x < stage.width + 4 && way[0].y < stage.height + 4 ? 1 : 0
    }

    @Test("On its way the thread neither folds up nor shows its near end", arguments: stages)
    func neverFolds(_ stage: VoyageStage) {
        let room = VoyageRoom(width: stage.width, height: stage.height, top: 130, foot: stage.height * 0.68)
        for trip in 0..<24 as Range<UInt64> {
            let rest = VoyageRest(from: VoyageRest.seam(after: trip, in: room), until: nil, trip: trip &* 31_337, people: [], in: room).knots
            func lying(_ number: UInt64, _ side: VoyageStage.Side, _ turned: Bool) -> VoyageStage.Pose {
                stage.lying(in: number &* 7_919_191, people: [], front: nil, side: side, turned: turned)
            }
            let growth = VoyageStage.Growth(scale: 0.62, left: stage.width * 0.17, top: stage.top - 14)
            let poses = [stage.rising(to: SIMD2(stage.width * 0.72, stage.height * 0.42)), lying(trip, .right, false), lying(trip + 1, .right, true),
                         stage.leaving(lying(trip + 2, .right, true), .right), lying(trip + 3, .left, false), lying(trip + 4, .left, true),
                         stage.arriving(rest, growth, share: 0, seen: nil, isBehind: false)]
            var ways = zip(poses, poses.dropFirst()).flatMap { one, next in (0...12).map { stage.way(from: one, to: next, Double($0) / 12).points } }
            ways += (0...12).map { points(stage.arriving(rest, growth, share: Double($0) / 12, seen: nil, isBehind: false)) }
            for (number, way) in ways.enumerated() {
                #expect(looseEnds(way, on: stage) == 0, "trip \(trip), \(number): it ends at \(way[0].x), \(way[0].y)")
                for index in 6..<(way.count - 6) {
                    let one = SIMD2(way[index].x - way[index - 6].x, way[index].y - way[index - 6].y)
                    let two = SIMD2(way[index + 6].x - way[index].x, way[index + 6].y - way[index].y)
                    #expect(abs(atan2(one.x * two.y - one.y * two.x, one.x * two.x + one.y * two.y)) < 1.15, "trip \(trip), \(number): a fold at \(index)")
                }
            }
        }
    }

    @Test("The line of the years has gaps for them and gives way under the finger")
    func theLineOfTheYears() {
        let stage = Self.stages[0], gaps = [80.0...140, 260.0...320]
        let rests = stage.years(at: 700, gaps: gaps, touch: nil, pressed: 0).points, held = stage.years(at: 700, gaps: gaps, touch: 200, pressed: 1).points
        #expect(rests.allSatisfy { abs($0.y - 700) < 1e-6 } && rests[0].x < 0 && rests[rests.count - 1].x > stage.width)
        #expect(rests.filter { point in gaps.contains { $0.lowerBound + 2 < point.x && point.x < $0.upperBound - 2 } }.allSatisfy { $0.alpha == 0 })
        #expect(rests.contains { abs($0.x - 200) < 5 && $0.alpha == 1 })
        #expect((held.map(\.y).max() ?? 0) > 712 && held.count == rests.count && held.count == VoyageStage.yearKnots * 9 + 1)
    }
}
