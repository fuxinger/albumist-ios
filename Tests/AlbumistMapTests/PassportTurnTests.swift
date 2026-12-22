import Foundation
import Testing
@testable import AlbumistMap

/// A leaf of the passport: under the finger, let go, in a jump, and the way back.
@Suite("Turning the passport's pages")
struct PassportTurnTests {
    /// Between open and turned over, whatever the finger does.
    @Test func theLeafFollowsTheFinger() {
        #expect(PassportTurn.angle(.forward, dragged: 0) == 0)
        #expect(PassportTurn.angle(.forward, dragged: -150) == -90)
        #expect(PassportTurn.angle(.forward, dragged: -900) == -180)
        #expect(PassportTurn.angle(.forward, dragged: 40) == 0)
        #expect(PassportTurn.angle(.backward, dragged: 0) == -180)
        #expect(PassportTurn.angle(.backward, dragged: 150) == -90)
        #expect(PassportTurn.angle(.backward, dragged: 900) == 0)
        #expect(PassportTurn.angle(.backward, dragged: -40) == -180)
    }

    /// It falls on or back; a flick decides.
    @Test func letGoItFallsOneWay() {
        #expect(!PassportTurn.goesOver(.forward, angle: -40, velocity: 0))
        #expect(PassportTurn.goesOver(.forward, angle: -80, velocity: 0))
        #expect(PassportTurn.goesOver(.forward, angle: -10, velocity: -900))
        #expect(!PassportTurn.goesOver(.forward, angle: -120, velocity: 900))
        #expect(!PassportTurn.goesOver(.backward, angle: -140, velocity: 0))
        #expect(PassportTurn.goesOver(.backward, angle: -100, velocity: 0))
        #expect(PassportTurn.goesOver(.backward, angle: -170, velocity: 900))
        #expect(!PassportTurn.goesOver(.backward, angle: -60, velocity: -900))
    }

    /// No shadow while it lies, the most half way.
    @Test func shadowsAndTimes() {
        for angle in [0.0, -180] {
            #expect(PassportTurn.shade(at: angle) == 0)
            #expect(abs(PassportTurn.cast(at: angle)) < 1e-9)
        }
        #expect(PassportTurn.shade(at: -90) > PassportTurn.shade(at: -45))
        #expect(PassportTurn.cast(at: -90) > PassportTurn.cast(at: -150))
        #expect(PassportTurn.settling(from: -90, to: -180) < 0.45)
        #expect(PassportTurn.settling(from: 0, to: -180) < 0.6)
        // The longest flip, page by page, stays under two seconds.
        let flip = (1...PassportTurn.longestFlip).map { PassportTurn.seconds(left: $0, isAlone: false) }.reduce(0, +)
        #expect(flip < 2)
    }

    /// A tap turns at the edges alone; only the leaves around the open page are drawn.
    @Test func tapsAndLeaves() {
        #expect(PassportTurn.tap(at: 330, width: 345) == .forward)
        #expect(PassportTurn.tap(at: 20, width: 345) == .backward)
        #expect(PassportTurn.tap(at: 170, width: 345) == nil)
        #expect(PassportTurn.tap(at: 0, width: 0) == nil)
        #expect(PassportTurn.leaves(at: 0, last: 5) == 0...1)
        #expect(PassportTurn.leaves(at: 3, last: 5) == 1...4)
        #expect(PassportTurn.leaves(at: 5, last: 5) == 3...5)
        #expect(PassportTurn.leaves(at: 9, last: 2) == 0...2)
    }

    /// Each page once, at most six, none that is gone.
    @Test func theWayBack() {
        var trail = PassportTrail()
        #expect(trail.last == nil && trail.back() == nil)
        trail.leave(.map, offset: 0)
        trail.leave(.country("IS"), offset: 340)
        trail.leave(.map, offset: 12)
        #expect(trail.stops.map(\.page) == [.country("IS"), .map])
        #expect(trail.back() == PassportTrail.Stop(page: .map, offset: 12))
        #expect(trail.last?.offset == 340)
        for index in 0..<9 { trail.leave(.stamps(index), offset: 0) }
        #expect(trail.stops.count == 6 && trail.last?.page == .stamps(8))
        trail.keep([.overview, .stamps(8)])
        #expect(trail.stops.map(\.page) == [.stamps(8)])
        trail.clear()
        #expect(trail.stops.isEmpty)
    }
}
