import Foundation
import Testing
import AlbumistCore
@testable import AlbumistVoyage

/// The earth in the hand (A299): „Wenn man die Welt bedienen will, sollten alle Punkte nach unten rutschen, dass nichts verdeckt wird“ (Fuchs,
/// 2 January 2027).
@Suite("The earth in the hand")
struct VoyageGraspTests {
    /// iPhone 18 Pro, iPhone SE, and the largest iPhone.
    private static let rooms = [VoyageScreen(size: CGSize(width: 402, height: 874), top: 116, foot: 34),
                                VoyageScreen(size: CGSize(width: 375, height: 667), top: 74), VoyageScreen(size: CGSize(width: 440, height: 956), top: 116, foot: 34)]
        .map { VoyageGrasp.Room($0) }
    private static let beat = 1 / 120.0

    private static func rests(_ room: VoyageGrasp.Room, _ place: GeoCoordinate = VoyageGlobeTests.places[0]) -> VoyageGlobe {
        VoyageGlobe(showing: place, width: room.width, sky: VoyageGlobe.Sky(top: room.top - 50, height: room.height))
    }

    /// So many seconds go by; `hand` says where the finger is, and after each beat one looks at it.
    private static func runs(_ grasp: inout VoyageGrasp, _ seconds: Double, _ rests: VoyageGlobe, hand: ((Double) -> SIMD2<Double>)? = nil,
                             look: ((VoyageGrasp) -> Void)? = nil) {
        for step in 1...Int((seconds / beat).rounded()) {
            if let hand { grasp.goes(to: hand(Double(step) * beat), rests) }
            grasp.beats(beat, rests)
            look?(grasp)
        }
    }

    /// Whole it stands between the round buttons and the iPhone's own foot, and nothing is over it.
    @Test func itFloatsWholeInTheFreeRoom() {
        for room in Self.rooms {
            let rests = Self.rests(room)
            var grasp = VoyageGrasp(room: room)
            #expect(grasp.globe(rests) == rests && grasp.alone == 0 && grasp.isStill)
            grasp.takes(at: SIMD2(room.width / 2, room.height * 0.4), rests)
            Self.runs(&grasp, 1.2, rests)
            let globe = grasp.globe(rests)
            #expect(grasp.alone > 0.99 && grasp.isHeld && !grasp.isStill)
            #expect(globe.centre.y - globe.radius > room.top && globe.centre.y + globe.radius < room.foot, "\(room): \(globe.centre), \(globe.radius)")
            #expect(abs(globe.centre.x - room.width / 2) < 0.1 && globe.radius > 0.4 * room.width && globe.radius < room.width / 2 - 8)
        }
    }

    /// What one took stays under the finger, also while the earth still comes into the hand.
    @Test func thePlaceStaysUnderTheFinger() throws {
        let room = Self.rooms[0], rests = Self.rests(room)
        var grasp = VoyageGrasp(room: room)
        let from = SIMD2(150.0, 360.0), taken = try #require(rests.place(at: from))
        grasp.takes(at: from, rests)
        func finger(_ time: Double) -> SIMD2<Double> { from + SIMD2(150 * VoyageGlobe.smooth(time, 0, 1.4), 90 * VoyageGlobe.smooth(time, 0.3, 1.4)) }
        var now = 0.0
        Self.runs(&grasp, 1.4, rests, hand: finger, look: { grasp in
            now += Self.beat
            let under = grasp.globe(rests).place(at: finger(now)) ?? SIMD3(0, 0, 0)
            #expect(VoyageGlobe.angle(under, taken) < 1e-6, "at \(now) s another place lies there")
        })
        #expect(abs(grasp.globe(rests).middle.longitude - rests.middle.longitude) > 20)
    }

    /// Left alone it runs out, waits, turns back to the trip, and the words come again. Nothing of that is a jump.
    @Test(arguments: [0, 1, 2]) func leftAloneItComesBack(number: Int) {
        let room = Self.rooms[number], rests = Self.rests(room, VoyageGlobeTests.places[number]), middle = SIMD2(room.width / 2, room.height * 0.45)
        var grasp = VoyageGrasp(room: room), before = rests, words = 0.0, time = 0.0, isBack: Double?
        func look(_ grasp: VoyageGrasp) {
            time += Self.beat
            let now = grasp.globe(rests), turned = VoyageGlobe.angle(VoyageGlobe.vector(before.middle), VoyageGlobe.vector(now.middle))
            #expect(hypot(now.centre.x - before.centre.x, now.centre.y - before.centre.y) < 0.02 * room.height, "at \(time) s it jumps")
            #expect(abs(now.radius - before.radius) < 0.03 * room.width && turned * now.radius < 0.06 * room.width, "at \(time) s it jumps")
            #expect(abs(grasp.alone - words) < 0.05 && (0...1).contains(grasp.alone) && abs(now.middle.latitude) <= 80, "at \(time) s")
            (before, words) = (now, grasp.alone)
            if grasp.isStill, isBack == nil { isBack = time }
        }
        grasp.takes(at: middle, rests)
        Self.runs(&grasp, 0.9, rests, hand: { middle + SIMD2(150 * $0, 110 * $0) }, look: look)
        grasp.leaves()
        Self.runs(&grasp, 2, rests, look: look)
        #expect(grasp.alone > 0.99 && !grasp.isStill, "it did not wait")
        Self.runs(&grasp, 9, rests, look: look)
        #expect(grasp.isStill && grasp.globe(rests) == rests && grasp.alone == 0)
        // It runs out for three seconds at most.
        #expect((isBack ?? 99) < 0.9 + 3.2 + VoyageGrasp.waits + 2.7, "it is back after \(isBack ?? 99) s")
    }

    /// Two fingers bring it nearer, up to where its pictures are sharp; further apart they ask for the large globe.
    @Test func twoFingersBringItNearer() {
        let room = Self.rooms[0], rests = Self.rests(room), middle = SIMD2(201.0, 430.0)
        var grasp = VoyageGrasp(room: room)
        func apart(_ much: Double) {
            grasp.takes(at: middle, rests)
            for _ in 0..<60 {
                grasp.goes(to: middle, near: pow(much, 1 / 60), rests)
                grasp.beats(Self.beat, rests)
            }
        }
        apart(1)
        Self.runs(&grasp, 1, rests)
        let whole = grasp.globe(rests).radius
        apart(1.8)
        #expect(abs(grasp.globe(rests).radius / whole - 1.8) < 0.02 && !grasp.wantsMore)
        apart(8)
        #expect(grasp.globe(rests).radius / whole < VoyageGrasp.nearest * 1.21 && grasp.wantsMore)
        grasp.leaves()
        Self.runs(&grasp, 1, rests)
        #expect(abs(grasp.globe(rests).radius / whole - VoyageGrasp.nearest) < 0.01, "it does not spring back to its nearest")
        // Together it grows no smaller than whole.
        apart(0.05)
        grasp.leaves()
        Self.runs(&grasp, 1, rests)
        #expect(abs(grasp.globe(rests).radius / whole - 1) < 0.02)
    }

    /// Beside the earth the finger turns it too, and far to the north or south it stops before the pole.
    @Test func besideItAndAtThePole() {
        let room = Self.rooms[0], rests = Self.rests(room)
        var grasp = VoyageGrasp(room: room)
        grasp.takes(at: SIMD2(20, 130), rests)
        Self.runs(&grasp, 1, rests, hand: { SIMD2(20 + 60 * $0, 130) })
        #expect(abs(grasp.globe(rests).middle.longitude - rests.middle.longitude) > 5)
        for pull in [400.0, -400] {
            for _ in 0..<4 {
                grasp.takes(at: SIMD2(201, 430 - pull / 3), rests)
                Self.runs(&grasp, 0.5, rests, hand: { SIMD2(201, 430 - pull / 3 + pull * $0) }, look: { grasp in
                    #expect(abs(grasp.globe(rests).middle.latitude) <= 80 + 1e-9)
                })
            }
        }
    }

    /// The page goes back to its photo, or somebody taps beside the earth: it leaves the hand at once, held or not. Asked twice it goes once.
    @Test func itLeavesTheHandWhenThePageGoes() {
        let room = Self.rooms[0], rests = Self.rests(room)
        var grasp = VoyageGrasp(room: room)
        grasp.takes(at: SIMD2(201, 430), rests)
        Self.runs(&grasp, 1, rests, hand: { SIMD2(201 + 100 * $0, 430) })
        for _ in 0..<60 {
            grasp.lets(go: 0.5)
            grasp.goes(to: SIMD2(20, 300), rests)
            grasp.beats(Self.beat, rests)
        }
        Self.runs(&grasp, 0.1, rests)
        #expect(grasp.isStill && grasp.globe(rests) == rests)
        grasp.lets(go: 0.5)
        #expect(grasp.isStill)
    }

    /// Reduce Motion: it turns under the finger and does nothing by itself: no growing, no running out, no way back. The words fade.
    @Test func calmItOnlyFollowsTheFinger() {
        let room = Self.rooms[0], rests = Self.rests(room)
        var grasp = VoyageGrasp(room: room, isCalm: true)
        grasp.takes(at: SIMD2(150, 330), rests)
        Self.runs(&grasp, 0.8, rests, hand: { SIMD2(150 + 90 * $0, 330) }, look: { grasp in
            #expect(grasp.globe(rests).radius == rests.radius && grasp.globe(rests).centre == rests.centre)
        })
        let turned = grasp.globe(rests)
        grasp.leaves()
        #expect(grasp.alone > 0.9 && abs(turned.middle.longitude - rests.middle.longitude) > 5)
        Self.runs(&grasp, VoyageGrasp.waits + 1, rests, look: { #expect($0.globe(rests) == turned, "it moves by itself") })
        #expect(grasp.isStill && grasp.alone == 0, "\(grasp)")
    }
}
