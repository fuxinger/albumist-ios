import Foundation
import Testing
@testable import AlbumistVoyage

/// The thread goes behind what stands in front in a photo (A299, step 4). Measured on 40 free photos with a cut like Apple's; here the same rules
/// on drawn ones.
@Suite("How the thread lies behind things")
struct VoyageFrontTests {
    private let room = VoyageRoom(width: 402, height: 874, top: 130, foot: 600)
    private let trips = (1...60).map { UInt64($0) &* 0x9E37_79B9_7F4A_7C15 }

    /// A photo over `height` of the page with what `isIn` says, in points of the page.
    private func full(height: Double = 1, _ isIn: (Double, Double) -> Bool) -> VoyageFront.Full {
        let columns = 201, rows = Int(437 * height)
        let part = (0..<columns * rows).map { isIn(Double($0 % columns) * 2 + 1, Double($0 / columns) * 2 + 1) ? UInt8(255) : 0 }
        return VoyageFront.Full(columns: columns, rows: rows, part: part)
    }

    private func front(_ isIn: (Double, Double) -> Bool) throws -> VoyageFront {
        try #require(VoyageFront(full(isIn), height: 1, shape: room.height / room.width))
    }

    private func rest(_ trip: UInt64, isFree: Bool, people: [(head: VoyageBox, body: VoyageBox)] = [], _ front: VoyageFront?,
                      ground: Double? = nil) -> VoyageRest {
        VoyageRest(from: VoyageRest.seam(after: trip &- 1, in: room), until: isFree ? nil : VoyageRest.seam(after: trip, in: room), trip: trip,
                   people: people, front: front, ground: ground, in: room)
    }

    private func points(_ rest: VoyageRest) -> [SilkPoint] {
        SilkWay(through: rest.knots, pieces: Array(repeating: VoyageThread.pieces, count: rest.knots.count - 1)).points
    }

    @Test("The small picture lies over the page as the photo does, also one that takes only its upper part")
    func coarseInFront() throws {
        let whole = try front { x, y in x > 100 && x < 300 && y > 400 && y < 700 }
        #expect(whole.columns == VoyageFront.wide && whole.covers(200, 550, in: room) > 0.99 && whole.covers(200, 380, in: room) < 0.01)
        #expect(whole.covers(80, 550, in: room) < 0.01 && whole.covers(-5, 550, in: room) == 0 && whole.covers(200, 900, in: room) == 0)
        let upper = try #require(VoyageFront(full(height: 0.52) { _, y in y > 300 }, height: 0.52, shape: room.height / room.width))
        #expect(upper.covers(200, 400, in: room) > 0.99 && upper.covers(200, 280, in: room) < 0.01)
        #expect(upper.covers(200, 480, in: room) < 0.01, "under the photo nothing hides it")
        #expect(VoyageFront(full { _, _ in false }, height: 1, shape: 2) == nil, "nothing stands in front")
        #expect(VoyageFront(VoyageFront.Full(columns: 4, rows: 4, part: []), height: 1, shape: 2) == nil)
        #expect(VoyageFront(columns: 3, rows: 3, part: [255]) == nil)
    }

    @Test("Where the photo has melted nothing hides the thread")
    func meltingInFront() {
        let made = full(height: 0.52) { _, _ in true }.melting(from: 0.8), middle = made.columns / 2
        func at(_ share: Double) -> UInt8 { made.part[Int(share * Double(made.rows - 1)) * made.columns + middle] }
        #expect(at(0.5) == 255 && at(0.79) == 255 && at(0.9) < 140 && at(0.9) > 110 && at(1) < 5)
        #expect(full { _, _ in true }.melting(from: 1).part.allSatisfy { $0 == 255 })
    }

    @Test("Behind a rock in the middle: a good part of the thread is seen, some of it is behind, and its end is always seen", arguments: [true, false])
    func behindARock(isFree: Bool) throws {
        let front = try front { x, y in x > 130 && x < 290 && y > 250 && y < 760 }
        for trip in trips {
            let made = rest(trip, isFree: isFree, front), passing = front.passing(points(made), free: isFree ? 90 : 0, in: room)
            #expect(passing.seen > 0.42 && passing.seen < 0.9, "trip \(trip): \(passing)")
            #expect(passing.end > 0.9 && passing.slivers == 0 && passing.times <= 2, "trip \(trip): \(passing)")
            #expect(made.isBehind && made.seen == nil)
        }
    }

    @Test("What is hidden is hidden on the way too, and only where something stands in front")
    func hiddenInFront() throws {
        let front = try front { x, _ in x > 150 && x < 250 }, page = rest(trips[0], isFree: true, front), plain = rest(trips[0], isFree: true, nil)
        let covered = VoyageThread.pieces(of: [.init(number: 3, rest: page)], at: 3, VoyageSway(), in: room)
        #expect(covered.count == 1 && covered[0].way.points.allSatisfy { $0.hidden == 1 })
        let open = VoyageThread.pieces(of: [.init(number: 3, rest: plain)], at: 3, VoyageSway(), in: room)
        #expect(!plain.isBehind && open[0].way.points.allSatisfy { $0.hidden == 0 })
    }

    @Test("From photo to photo it stays one thread, whatever stands in them")
    func seamsInFront() throws {
        let fronts = [try front { x, y in x > 130 && x < 290 && y > 250 }, try front { x, _ in x < 90 }, try front { _, y in y > 300 }]
        for trip in trips {
            for front in fronts {
                let made = rest(trip, isFree: false, front).knots
                #expect(abs(made[0].y - VoyageRest.seam(after: trip &- 1, in: room)) < 0.5 && made[0].x == 0)
                #expect(abs(made[made.count - 1].y - VoyageRest.seam(after: trip, in: room)) < 0.5 && made[made.count - 1].x == room.width)
            }
        }
    }

    @Test("Someone large in the photo: never over the face, never out of the head, never like a sling around it", arguments: [true, false])
    func portraitInFront(isFree: Bool) throws {
        let face = CGRect(x: 170, y: 250, width: 62, height: 72), person = VoyageBox.person(face: face.minX, face.minY, width: face.width, height: face.height)
        func isIn(_ x: Double, _ y: Double) -> Bool {
            hypot((x - 201) / 48, (y - 280) / 62) < 1 || (y > 330 && abs(x - 201) < min(110, 40 + (y - 330) * 1.4))
        }
        let front = try front(isIn)
        var outOfHead = 0
        for trip in trips {
            let made = points(rest(trip, isFree: isFree, people: [person], front))
            var wasHidden: Bool?
            for point in made {
                let isHidden = front.covers(point.x, point.y, in: room) > 0.5
                if let wasHidden, wasHidden != isHidden, person.head.holds(point.x, point.y, air: 0) { outOfHead += 1 }
                wasHidden = isHidden
            }
            var turned = 0.0
            for (one, next) in zip(made, made.dropFirst()) {
                let from = SIMD2(one.x - 201, one.y - 280), to = SIMD2(next.x - 201, next.y - 280)
                turned += atan2(from.x * to.y - from.y * to.x, from.x * to.x + from.y * to.y)
            }
            #expect(abs(turned) < 4.2, "trip \(trip)")
        }
        #expect(outOfHead == 0)
    }

    @Test("Behind a skyline it comes out into the sky; under too little sky it lies on the photo as without")
    func skylineInFront() throws {
        func ground(_ from: Double) throws -> VoyageFront {
            let made = full { _, y in y > from }, all = VoyageFront.Full(columns: made.columns, rows: made.rows, part: made.part, isGround: true)
            return try #require(VoyageFront(all, height: 1, shape: room.height / room.width))
        }
        let wide = try ground(420), low = try ground(150)
        var behind = 0
        for trip in trips {
            behind += rest(trip, isFree: true, wide).isBehind ? 1 : 0
            let made = rest(trip, isFree: true, low), plain = rest(trip, isFree: true, nil)
            #expect(!made.isBehind && made.knots == plain.knots, "trip \(trip)")
        }
        #expect(behind == trips.count, "\(behind) of \(trips.count)")
    }

    @Test("Small people far away: it keeps clear of them, although they are cut out")
    func farAwayInFront() throws {
        let people = [160.0, 230].map { VoyageBox.person(whole: VoyageBox(left: $0, top: 330, right: $0 + 34, foot: 430)) }
        let front = try front { x, y in y > 330 && y < 430 && ((x > 160 && x < 194) || (x > 230 && x < 264)) }
        for trip in trips {
            for isFree in [true, false] {
                let made = points(rest(trip, isFree: isFree, people: people, front))
                let isOver = made.contains { point in
                    people.contains { $0.head.holds(point.x, point.y, air: 4) || $0.body.holds(point.x, point.y, air: 0) }
                }
                #expect(!isOver, "trip \(trip)")
            }
        }
    }

    @Test("A photo that melts halfway down: the thread stays in it as far as it can")
    func landscapeInFront() {
        let ground = 390.0
        func under(_ rest: VoyageRest) -> Double {
            let made = points(rest)
            return Double(made.count { $0.y > ground }) / Double(made.count)
        }
        let free = trips.map { under(rest($0, isFree: true, nil)) }.reduce(0, +)
        let held = trips.map { under(rest($0, isFree: true, nil, ground: ground)) }.reduce(0, +)
        #expect(held < free * 0.75, "\(held) of \(free)")
    }
}
