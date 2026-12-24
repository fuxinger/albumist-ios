import Foundation
import Testing
@testable import AlbumistCore

/// Which photo of the journey (A195) shows in its own light, brighter than white (HDR), at every picture of the flight. Fuchs asked for it
/// on 24.12.2026 („Ist die mit 60fps und hdr ?“): it had been left out, although he wanted HDR everywhere (E30-140).
@Suite("Journey: the front photo's own light")
struct JourneyShiningTests {
    /// Every picture of the whole flight: which photo shines. One at a time, each year's, in order, while it stands; between two years and
    /// around the show none.
    @Test func onePhotoAtATimeShinesWhileItStands() {
        var clock = JourneyClock(flight: JourneyFlightTests.flight), order: [Int] = [], seconds: [Int: Double] = [:], last: Int?
        while !clock.isOver {
            clock.advance(by: 1 / 60)
            let now = clock.shining
            if let now {
                // On the last bit of its way at most, or standing there.
                #expect(abs(clock.position - Double(now)) < 0.12, "year \(now) at \(clock.position)")
                seconds[now, default: 0] += 1 / 60
                if last != now { order.append(now) }
                #expect(last == nil || last == now, "from one year straight to another: two photos at once")
            }
            last = now
        }
        #expect(order == Array(JourneyFlightTests.flight.years.indices))
        for (index, time) in seconds {
            let whole = JourneyFlight.lightAhead + JourneyFlight.look - (index == 8 ? JourneyFlight.lightFades : 0)
            #expect(abs(time - whole) < 0.05, "year \(index): \(time) s")
        }
        #expect(JourneyFlightTests.clock(at: 1.7).shining == nil && JourneyFlightTests.clock(at: JourneyFlightTests.flight.end + 0.01).shining == nil)
    }

    /// The start page's card shows its photo in ordinary light: the last one has faded when it sets off, however the finger got there.
    @Test func theLastPhotoIsOrdinaryBeforeItLands() {
        var clock = JourneyFlightTests.clock(at: 6)
        clock.go(to: 8)
        while clock.isJumping { clock.advance(by: 1 / 60) }
        #expect(clock.shining == 8)
        while clock.shining != nil { clock.advance(by: 1 / 60) }
        #expect(clock.flight.end - clock.time > JourneyFlight.lightFades - 0.02)
        while !clock.isOver {
            clock.advance(by: 1 / 60)
            #expect(clock.shining == nil)
        }
    }

    /// Held under a finger it goes on shining; on the way to a year under the finger nothing does.
    @Test func theLightUnderAFinger() {
        var clock = JourneyFlightTests.clock(at: JourneyFlightTests.flight.arrival(at: 3) + 0.5)
        clock.isHeld = true
        for _ in 0..<600 { clock.advance(by: 1 / 60) }
        #expect(clock.shining == 3)
        clock.isHeld = false
        clock.scrub(to: 2025)
        #expect(clock.isJumping && clock.shining == nil)
        clock.advance(by: 0.05)
        #expect(clock.isJumping && clock.shining == nil)
        for _ in 0..<30 { clock.advance(by: 0.05) }
        #expect(clock.isScrubbing && clock.shining == 7)
        #expect(JourneyClock(flight: JourneyFlight(years: [])).shining == nil)
    }
}
