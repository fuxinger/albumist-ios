import Foundation
import Testing
@testable import AlbumistVoyage

/// What stands in front in a photo, and what the app makes of it (A299): the thread goes behind it. Here on drawn photos; on 75 free ones it was
/// looked at, all on one sheet.
@Suite("What stands in front of the thread")
struct VoyageFrontTests {
    private let room = VoyageRoom(width: 402, height: 874, top: 130, foot: 600)

    /// A photo with what `isIn` says, in points of the page.
    private func full(height: Double = 1, _ isIn: (Double, Double) -> Bool) -> VoyageFront.Full {
        let columns = 201, rows = Int(437 * height)
        let part = (0..<columns * rows).map { isIn(Double($0 % columns) * 2 + 1, Double($0 / columns) * 2 + 1) ? UInt8(255) : 0 }
        return VoyageFront.Full(columns: columns, rows: rows, part: part)
    }

    private func front(_ isIn: (Double, Double) -> Bool) throws -> VoyageFront {
        try #require(VoyageFront(full(isIn), shape: room.height / room.width))
    }

    // MARK: The small picture

    @Test("The small picture lies over the page as the photo does")
    func coarseInFront() throws {
        let whole = try front { x, y in x > 100 && x < 300 && y > 400 && y < 700 }
        #expect(whole.columns == VoyageFront.wide && whole.covers(200, 550, in: room) > 0.99 && whole.covers(200, 380, in: room) < 0.01)
        #expect(whole.covers(80, 550, in: room) < 0.01 && whole.covers(-5, 550, in: room) == 0 && whole.covers(200, 900, in: room) == 0)
        #expect(VoyageFront(full { _, _ in false }, shape: 2) == nil, "nothing stands in front")
        #expect(VoyageFront(VoyageFront.Full(columns: 4, rows: 4, part: []), shape: 2) == nil && VoyageFront(columns: 3, rows: 3, part: [255]) == nil)
        #expect(VoyageFront(full { _, _ in true }, part: SIMD4(0, 0, 0, 1), shape: 2) == nil && VoyageFront(full { _, _ in true }, shape: 0) == nil)
    }

    @Test("A page that shows only a part of the photo has that part in front of it")
    func aPartInFront() throws {
        // In the photo it stands from 100 to 300 of 402; the page shows the middle half of its width and the lower half of its height.
        let all = full { x, y in x > 100 && x < 300 && y > 655 }
        let part = try #require(VoyageFront(all, part: SIMD4(0.25, 0.5, 0.5, 0.5), shape: room.height / room.width))
        #expect(part.covers(30, 500, in: room) > 0.99 && part.covers(380, 500, in: room) > 0.99 && part.covers(200, 380, in: room) < 0.01)
        let beside = try #require(VoyageFront(all, part: SIMD4(0.5, 0.5, 0.5, 0.5), shape: room.height / room.width))
        #expect(beside.covers(180, 700, in: room) > 0.99 && beside.covers(215, 700, in: room) < 0.01)
    }

    @Test("Where the photo has melted nothing hides the thread")
    func meltingInFront() throws {
        let made = try #require(try front { _, _ in true }.melting(from: 0.8)), middle = made.columns / 2
        func at(_ share: Double) -> UInt8 { made.part[Int(share * Double(made.rows - 1)) * made.columns + middle] }
        #expect(at(0.5) == 255 && at(0.79) == 255 && at(0.9) < 140 && at(0.9) > 110 && at(1) < 5)
        #expect(try front { _, _ in true }.melting(from: 1)?.part.allSatisfy { $0 == 255 } == true)
        #expect(try front { _, y in y > 830 }.melting(from: 0.8) == nil, "only what has melted stood in front")
    }

    @Test("Windows that mirror the sky make no holes in a house cut out along it; its edge stays where it is")
    func closedInFront() {
        // A tower with windows up to its very edge, the sky beside it, and a gap between two towers wide enough to see through.
        func isTower(_ x: Double, _ y: Double) -> Bool { y > 300 && ((x > 100 && x < 200) || (x > 240 && x < 300)) }
        func isWindow(_ x: Double, _ y: Double) -> Bool { Int(x / 2) % 5 < 2 && Int(y / 2) % 6 < 3 }
        let holes = full { isTower($0, $1) && !isWindow($0, $1) }, whole = full(isTower), made = holes.closed(over: 4)
        #expect(holes.part != whole.part && made.columns == whole.columns && made.rows == whole.rows && made.isGround == whole.isGround)
        // All holes are gone but for the tower's outermost points, where a window opens to the sky.
        let wrong = zip(made.part, whole.part).count { $0 != $1 }, before = zip(holes.part, whole.part).count { $0 != $1 }
        #expect(wrong < before / 20, "\(wrong) of \(before)")
        #expect(zip(made.part, whole.part).allSatisfy { $0 <= $1 }, "it never grows over the sky")
        #expect(whole.closed(over: 4) == whole && whole.closed(over: 0) == whole)
        #expect(VoyageFront.Full(columns: 4, rows: 4, part: []).closed(over: 3).part.isEmpty)
    }

    @Test("Left for right, and back")
    func turnedInFront() throws {
        let one = try front { x, _ in x < 100 }, other = try #require(one.turned)
        #expect(one.covers(50, 400, in: room) > 0.99 && other.covers(50, 400, in: room) < 0.01 && other.covers(352, 400, in: room) > 0.99)
        #expect(other.turned == one)
    }

    @Test("How a way runs behind things: seen, gone, in short pieces, along an edge")
    func passingInFront() throws {
        func line(_ y: Double, until: Double = 402) -> [SilkPoint] { stride(from: 0, through: until, by: 3).map { SilkPoint(x: $0, y: y) } }
        let rock = try front { x, y in x > 150 && x < 250 && y > 300 }
        let over = rock.passing(line(200), free: 90, in: room), behind = rock.passing(line(500), free: 90, in: room)
        #expect(over.seen == 1 && over.times == 0 && over.end == 1 && behind.times == 1 && abs(behind.seen - 0.75) < 0.02 && behind.end == 1)
        #expect(rock.passing(line(500, until: 200), free: 60, in: room).end < 0.3, "its end is gone behind the rock")
        #expect(rock.passing(line(300), free: 0, in: room).grazes > 0.1, "along the edge")
        let fence = try front { x, _ in Int(x) % 60 < 10 }, dashed = fence.passing(line(400), free: 0, in: room)
        #expect(dashed.times >= 6 && dashed.slivers >= 5 && dashed.cost > behind.cost + 1)
        #expect(behind.cost < over.cost, "behind something it lies in the photo and not on it")
    }

    // MARK: The judge

    /// A way through these places, at equal distances.
    private func way(_ places: [(Double, Double)], behind isBehind: Bool = true, isFree: Bool = true, _ judge: VoyageJudge) -> VoyageJudge.Way {
        let points = VoyageFilm.evenly(places.map { SilkPoint(x: $0.0, y: $0.1) }, 110).map { SIMD2($0.x, $0.y) }
        return VoyageJudge.Way(points: points, behind: isBehind ? judge.behind(points, until: points.count) : 0..<0, isFree: isFree)
    }

    private func judge(_ kind: VoyageScenes.Kind) -> VoyageJudge { VoyageJudge(VoyageScenes.view(kind, in: VoyageScenes.pro), in: VoyageScenes.pro.room) }

    private func reason(_ name: String, _ way: VoyageJudge.Way, _ judge: VoyageJudge) throws -> Double {
        judge.parts(way)[try #require(VoyageJudge.reasons.firstIndex(of: name))]
    }

    @Test("It may lie behind a rock, hardly across it; and it may not leave the page or bend like wire")
    func theJudge() throws {
        let rock = judge(.rock), sea = judge(.sea)
        let behind = way([(-10, 300), (120, 420), (200, 470), (300, 430), (330, 330), (250, 260)], rock)
        let across = way([(-10, 300), (120, 420), (200, 470), (300, 430), (330, 330), (250, 260)], behind: false, rock)
        #expect(rock.hasFront && !rock.isLand && !sea.hasFront && rock.isCovered(SIMD2(200, 450)) && !rock.isCovered(SIMD2(200, 250)))
        #expect(try reason("over", across, rock) > reason("over", behind, rock) && rock.cost(across) > rock.cost(behind))
        let out = way([(-10, 300), (200, 40), (390, 60)], sea), wire = way([(-10, 300), (200, 420), (205, 424), (60, 300)], sea)
        #expect(try reason("out", out, sea) > 1 && reason("out", behind, rock) < 0.05 && reason("sharp", wire, sea) > reason("sharp", behind, rock) + 0.01)
        let straight = way([(-10, 300), (200, 300), (380, 300)], sea)
        #expect(try reason("turned", straight, sea) > 0.4, "a straight line is no silk")
    }

    @Test("Across a face it never goes, and it never grows out of a head")
    func theJudgeOfPeople() throws {
        let person = judge(.portrait), face = VoyageScenes.face, room = VoyageScenes.pro.room
        let middle = SIMD2((face.x + face.z / 2) * room.width, (face.y + face.w / 2) * VoyageScenes.pro.height)
        let over = way([(-10, 300), (middle.x, middle.y), (390, 330)], behind: false, person)
        let beside = way([(-10, 200), (60, 300), (90, 420), (60, 520), (40, 560)], person)
        #expect(try reason("harm", over, person) > 5 && reason("harm", beside, person) < 1)
        let outOfHead = way([(-10, 300), (middle.x, middle.y), (390, 330)], person)
        #expect(try reason("heads", outOfHead, person) >= 1)
    }

    @Test("Across the face of somebody at the page's side it does not come in or go out either: there it is behind them; across a sleeve it is seen")
    func theJudgeAtTheSides() {
        // The page's edges cut through two who stand there, and so their heads are known only roughly (an old photo of a couple, 2 January 2027).
        let faces = [SIMD4(0, 0.25, 0.14, 0.09), SIMD4(0.86, 0.25, 0.14, 0.09)]
        let found = VoyageFound(faces: faces, front: full { x, y in (x < 80 || x > 322) && y > 190 })
        let judge = VoyageJudge(found.view(SIMD4(0, 0, 1, 1), width: 402, height: 874), in: room)
        func goes(_ y: Double) -> [SIMD2<Double>] { (0...103).map { SIMD2(4 * Double($0) - 4, y) } }
        let sleeves = judge.behind(goes(650))
        #expect(judge.behind(goes(260)) == 0..<104 && sleeves.lowerBound > 18 && sleeves.upperBound < 84, "\(sleeves)")
        #expect(judge.behind(goes(260), until: 50) == 0..<50, "round something it still comes back before it")
    }

    @Test("Under a tree it comes out, under a rock it does not")
    func theJudgeOfFeet() throws {
        func judge(_ isIn: @escaping (Double, Double) -> Bool) -> VoyageJudge {
            let found = VoyageFound(front: full(isIn))
            return VoyageJudge(found.view(SIMD4(0, 0, 1, 1), width: 402, height: 874), in: room)
        }
        let places = [(-10.0, 560.0), (120, 520), (200, 400), (300, 300), (330, 200)]
        let stone = judge { x, y in y > 300 && y < 460 && x > 100 && x < 330 }, leaves = judge { x, y in y < 460 && x > 100 && x < 330 }
        #expect(try reason("feet", way(places, stone), stone) > 0.2 && reason("feet", way(places, leaves), leaves) == 0)
    }
}
