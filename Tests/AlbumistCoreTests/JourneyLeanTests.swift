import Testing
@testable import AlbumistCore

/// The year's front photo answers a tilt only while it stands (`JourneyLean`, A220), and never at one blow.
@Suite("Time journey: the photo in front answers a tilt")
struct JourneyLeanTests {
    private static let step = 1.0 / 60

    /// Plays a show; `finger` may do something to its clock before each picture.
    private static func play(_ years: Int, finger: (Int, inout JourneyClock) -> Void = { _, _ in }) -> [(clock: JourneyClock, lean: JourneyLean)] {
        var clock = JourneyClock(flight: JourneyFlight(years: Array(2_019..<2_019 + years))), lean = JourneyLean()
        var seen: [(clock: JourneyClock, lean: JourneyLean)] = []
        for picture in 0..<6_000 where !clock.isOver {
            finger(picture, &clock)
            clock.advance(by: step)
            lean.advance(by: step, shining: clock.shining)
            seen.append((clock, lean))
        }
        return seen
    }

    private static func isEven(_ seen: [(clock: JourneyClock, lean: JourneyLean)], _ stops: Int) -> Bool {
        zip(seen, seen.dropFirst()).allSatisfy { a, b in (0..<stops).allSatisfy { abs(a.lean.share(of: $0) - b.lean.share(of: $0)) < 0.08 } }
    }

    @Test("Each year's photo answers wholly as it stands, none on the way between two, and the last not when it lands")
    func eachYear() {
        let seen = Self.play(3)
        for (clock, lean) in seen {
            for stop in 0..<3 {
                let stands = clock.time > clock.flight.arrival(at: stop) + 0.05 && clock.time < clock.flight.arrival(at: stop) + JourneyFlight.look - 0.41
                if stands { #expect(lean.share(of: stop) == 1, "\(stop) at \(clock.time)") }
                if abs(clock.position - Double(stop)) > 0.4 { #expect(lean.share(of: stop) == 0, "\(stop) at \(clock.position)") }
            }
            if clock.isLanding { #expect((0..<3).allSatisfy { lean.share(of: $0) == 0 }) }
        }
        #expect(Self.isEven(seen, 3))
    }

    @Test("While a finger holds the year the photo goes on answering, and swiping never makes it jump")
    func fingers() {
        let held = Self.play(3) { picture, clock in clock.isHeld = (260..<1_200).contains(picture) }
        #expect(held[300..<1_190].allSatisfy { $0.lean.share(of: 0) == 1 })
        #expect(Self.isEven(held, 3))
        for swipe in stride(from: 150, through: 900, by: 37) {
            let seen = Self.play(5) { picture, clock in
                if picture == swipe || picture == swipe + 9 { clock.swipe(1) }
                if picture == swipe + 120 { clock.swipe(-1) }
            }
            #expect(Self.isEven(seen, 5), "swiped at \(swipe)")
        }
    }

    @Test("The show counts as stuttering only when one picture in ten is late, and at least six")
    func stutters() {
        var before = JourneyPace()
        for _ in 0..<50 { before.count(1 / 20.0, flying: true) }
        var now = before
        #expect(!now.stutters(since: before))
        for picture in 0..<59 { now.count(picture < 5 ? 1 / 20.0 : 1 / 60.0, flying: true) }
        #expect(!now.stutters(since: before))
        now.count(1 / 20.0, flying: true)
        #expect(now.stutters(since: before) && !now.stutters(since: now))
        for _ in 0..<60 { now.count(1 / 60.0, flying: true) }
        #expect(!now.stutters(since: before))
    }

    @Test("While the photo moves the show is watched two seconds at a time; what stuttered while it stood still does not count")
    func watched() {
        /// After how many pictures it is seen, each `late` th of them late from `from` on; the photo moves from `moves` on.
        func seen(late: Int, from: Int = 0, moves: Int = 0, of count: Int = 1_200) -> Int? {
            var watch = JourneyPace.Watch(), pace = JourneyPace()
            for picture in 0..<count {
                pace.count(picture >= from && picture % late == 0 ? 1 / 20.0 : 1 / 60.0, flying: true)
                if watch.stutters(pace, while: picture >= moves) { return picture }
            }
            return nil
        }
        #expect(seen(late: 1_201) == nil && seen(late: 40) == nil)
        // A simulator's pace: every third picture late. Seen within half a second, also after a long calm while.
        #expect(seen(late: 3).map { $0 < 30 } == true)
        #expect(seen(late: 3, from: 900).map { $0 - 900 < 90 } == true, "\(String(describing: seen(late: 3, from: 900)))")
        #expect(seen(late: 3, moves: 600).map { $0 >= 600 } == true)
        // Bad only while the photo stood still.
        var watch = JourneyPace.Watch(), pace = JourneyPace()
        for picture in 0..<600 {
            pace.count(picture < 300 ? 1 / 20.0 : 1 / 60.0, flying: true)
            let stutters = watch.stutters(pace, while: picture >= 300)
            #expect(!stutters, "\(picture)")
        }
    }
}
