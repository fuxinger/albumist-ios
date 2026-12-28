import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The album's timetable and its clock (`TravelBookScore`, `TravelBookClock`).
@Suite("Reisealbum: its clock")
struct TravelBookClockTests {
    static let long = TravelBookScore(version: .long, leaves: 3), short = TravelBookScore(version: .short, leaves: 3)

    @Test("The accepted draft's times: open at 1.9 s, pages at 5.6, 10.6 and 15.6 s, the country from 17.6 s, the clouds thickest at 25.5 s")
    func draft() {
        let score = Self.long
        #expect(abs(score.opens.lowerBound - 1.9) < 1e-9 && abs(score.opens.upperBound - 4.1) < 1e-9 && score.leaves == 3)
        #expect(zip(score.turns, [5.6, 10.6, 15.6]).allSatisfy { abs($0 - $1) < 1e-9 } && abs(score.rises - 17.6) < 1e-9)
        #expect(abs(score.cut - 25.5) < 1e-9 && abs(score.end - 26.45) < 1e-9)
    }

    @Test("The short version has one leaf and is over in a third of the time")
    func shorter() {
        #expect(Self.short.leaves == 1 && Self.short.turns.count == 1 && Self.short.end < 10.5, "\(Self.short.end)")
    }

    @Test("Every page lies open long enough to be looked at, right before left before the next one", arguments: 1...3)
    func pagesHaveTime(leaves: Int) {
        let score = TravelBookScore(version: .long, leaves: leaves)
        for index in 0..<leaves {
            let right = score.rightPage(index), left = score.leftPage(index)
            #expect(right.upperBound - right.lowerBound > 1.4 && left.upperBound - left.lowerBound > 1.4 && right.lowerBound < left.lowerBound)
        }
    }

    @Test("Something slow waits for a moment in which no page moves, never longer than one page turn and never in the short version")
    func calmMoments() {
        let score = Self.long, last = score.turns.last ?? 0
        let moving = [score.opens] + score.turns.map { $0...($0 + TravelBookScore.turnSeconds) }
        for time in stride(from: 0.0, to: score.end + 3, by: 0.05) {
            let begins = time + score.calm(after: time)
            #expect(begins - time < 3.1, "\(time)")
            if time + 0.8 <= last {
                #expect(moving.allSatisfy { $0.upperBound <= begins + 1e-9 || $0.lowerBound >= begins + 0.8 - 1e-9 }, "\(time): \(begins)")
            } else {
                // From here on something always moves up to the clouds: better at once than a longer wait in them.
                #expect(begins == time)
            }
        }
        #expect(score.calm(after: score.rises + 1) == 0 && score.calm(after: 99) == 0 && Self.short.calm(after: 1) == 0)
    }

    struct Run {
        var times: [Double] = []
        var clock: TravelBookClock
        var now = 0.0

        init(_ score: TravelBookScore) { clock = TravelBookClock(score: score) }

        mutating func play(_ seconds: Double, ready: Bool = true, landReady: Bool = true, rate: Double = 60) {
            for _ in 0..<Int((seconds * rate).rounded()) {
                now += 1 / rate
                clock.advance(to: now, ready: ready, landReady: landReady)
                times.append(clock.time)
            }
        }

        var goesBack: Bool { zip(times, times.dropFirst()).contains { $0 > $1 } }
    }

    @Test("With everything there it runs through in its own time and never back", arguments: [long, short])
    func runsThrough(score: TravelBookScore) {
        var run = Run(score)
        run.play(score.end + 0.1)
        #expect(run.clock.isOver && !run.goesBack && run.clock.waited == 0 && run.clock.held == 0)
    }

    @Test("It waits in thick clouds that drift until the film can begin, however long that takes", arguments: [long, short])
    func waitsInClouds(score: TravelBookScore) {
        var run = Run(score)
        run.play(score.cut + 8, ready: false)
        #expect(run.clock.isAtCut && !run.clock.isOver && run.clock.time == score.cut && abs(run.clock.waited - 8) < 0.1 && run.clock.cloud > 0.999)
        let drift = run.clock.drift
        run.play(1, ready: false)
        #expect(run.clock.drift > drift + 0.9)
        run.play(1)
        #expect(run.clock.isOver && run.clock.cloud < 0.001)
    }

    @Test("It holds the last page for its country, but not for ever")
    func holdsForCountry() {
        var run = Run(Self.long)
        run.play(Self.long.holds + 3, landReady: false)
        #expect(run.clock.time <= Self.long.holds + 0.02 && abs(run.clock.held - 3) < 0.1)
        run.play(0.5)
        #expect(run.clock.time > Self.long.holds + 0.4)
        var patient = Run(Self.long)
        patient.play(Self.long.end + TravelBookScore.longestHold + 0.2, landReady: false)
        #expect(patient.clock.isOver && abs(patient.clock.held - TravelBookScore.longestHold) < 0.1)
    }

    @Test("A tap at any moment closes the clouds within 0.6 s, and the film begins", arguments: [long, short])
    func skips(score: TravelBookScore) {
        for moment in stride(from: 0.0, to: score.cut, by: 0.7) {
            var run = Run(score)
            run.play(moment)
            let before = run.clock.cloud
            run.clock.skip()
            run.clock.skip()
            #expect(abs(run.clock.cloud - before) < 0.05, "the clouds jump at \(moment) s")
            var clouds = run.clock.cloud
            for _ in 0..<36 where !run.clock.isAtCut {
                run.play(1.0 / 60)
                #expect(abs(run.clock.cloud - clouds) < 0.09)
                clouds = run.clock.cloud
            }
            #expect(run.clock.isAtCut && run.clock.cloud > 0.99, "\(run.clock.cloud) at \(moment) s")
            run.play(1)
            #expect(run.clock.isOver && !run.goesBack)
        }
    }

    @Test("Skipped while the country still loads and the film is not there: clouds until it is")
    func skipsWhileLoading() {
        var run = Run(Self.long)
        run.play(Self.long.holds + 2, ready: false, landReady: false)
        run.clock.skip()
        run.play(3, ready: false, landReady: false)
        #expect(run.clock.time == Self.long.cut && run.clock.cloud > 0.99)
        run.play(1, landReady: false)
        #expect(run.clock.isOver)
    }

    @Test("Paused it stands, also in the clouds; going on it neither jumps nor counts the pause", arguments: [3.0, 12, 25.6])
    func pauses(moment: Double) {
        var run = Run(Self.long)
        run.play(moment, ready: false)
        let time = run.clock.time
        run.clock.pause()
        run.play(40, ready: false)
        #expect(run.clock.time == time)
        run.clock.resume()
        run.play(1.0 / 60, ready: false)
        #expect(run.clock.time - time < 0.02)
    }

    @Test("After a hitch it goes on where it was; 30 pictures a second show the same album")
    func hitches() {
        var run = Run(Self.long)
        run.play(2)
        run.now += 3
        run.play(1.0 / 60)
        #expect(run.clock.time < 2.1)
        var slow = Run(Self.long)
        slow.play(10, rate: 30)
        #expect(abs(slow.clock.time - 10) < 0.04)
    }
}
