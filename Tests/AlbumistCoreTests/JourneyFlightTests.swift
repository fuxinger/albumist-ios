import Foundation
import Testing
@testable import AlbumistCore

/// A195: the flight through the years, its clock under a finger, and the lights, against the accepted draft
/// (`zeitreise-2026-12-23/seite/z.js`).
@Suite("Journey: flight, clock and lights")
struct JourneyFlightTests {
    static let flight = JourneyFlight(years: [2017, 2018, 2019, 2021, 2022, 2023, 2024, 2025, 2026])
    static let screen = (width: 402.0, height: 874.0)

    @Test func theTimesOfTheDraft() {
        // The draft begins at 5.2 s, 1.8 s after its reading: nine years, then the landing.
        #expect(Self.flight.begin(of: 0) == 1.8)
        #expect(abs(Self.flight.end - (1.8 + 9 * 2.7)) < 1e-9)
        #expect(abs(Self.flight.total - Self.flight.end - 1.25) < 1e-9)
        #expect(Self.flight.position(at: 0) == -0.8)
        #expect(abs(Self.flight.position(at: 1.8 + 1.15)) < 1e-9)
        // Half way to the second year, and at the end of the look at it.
        #expect(abs(Self.flight.position(at: Self.flight.begin(of: 1) + 0.575) - (0.035 + 1) / 2) < 1e-9)
        #expect(abs(Self.flight.position(at: Self.flight.begin(of: 2) - 1e-9) - 1.035) < 1e-6)
        #expect(abs(Self.flight.position(at: 1_000) - 8.035) < 1e-9)
    }

    /// Never back, never a jump: at most the fastest part of a flight in one picture.
    @Test func theFlightOnlyGoesForward() {
        var last = Self.flight.position(at: 0)
        for picture in 1...Int(Self.flight.total * 120) {
            let position = Self.flight.position(at: Double(picture) / 120)
            #expect(position >= last && position - last < 0.03)
            last = position
        }
    }

    /// 2020 has no trip: the year rolls through it on the way.
    @Test func yearsWithoutATripRollThrough() {
        #expect(Self.flight.year(at: 2) == 2019)
        #expect(Self.flight.year(at: 2.5) == 2020)
        #expect(Self.flight.year(at: 3) == 2021)
        #expect(Self.flight.year(at: -0.8) == 2017 && Self.flight.year(at: 99) == 2026)
        #expect(Self.flight.years[Self.flight.stop(nearest: 2020)] == 2019)
        #expect(Self.flight.years[Self.flight.stop(nearest: 2020.6)] == 2021)
        #expect(Self.flight.years[Self.flight.stop(nearest: 1990)] == 2017)
    }

    @Test func aFlightWithoutYearsIsHarmless() {
        let none = JourneyFlight(years: [])
        #expect(none.position(at: 5) == -0.8 && none.year(at: 0) == 0 && none.stop(nearest: 2020) == 0 && none.nearest(to: 0).index == 0)
        var clock = JourneyClock(flight: none)
        clock.go(to: 3)
        clock.advance(by: 0.05)
        #expect(!clock.isJumping)
    }

    // MARK: Photos

    @Test func thePhotoInFrontStandsWhereTheDraftHasIt() throws {
        let front = try #require(JourneyFlight.place(0, of: 3, at: 3, size: Self.screen))
        #expect(front.x == 0 && front.y == 0 && front.scale == 1 && front.opacity == 1 && front.brightness == 1 && front.degrees == 0)
        // The first photo at the side, nearer than the front one (draft: k = 1/(1 - .34 * 1.85)).
        let side = try #require(JourneyFlight.place(1, of: 3, at: 2.9, size: Self.screen))
        let near = 1 / (1 + (0.1 - 0.34) * 1.85)
        #expect(abs(side.x + 402 * 0.47 * near * 0.86) < 1e-9)
        #expect(abs(side.y + 95 * near * 1.05) < 1e-9)
        #expect(side.degrees == -3 && abs(side.scale - near) < 1e-9)
    }

    /// Behind it everything is out of sight, so that nothing is drawn twice; at most two years are on the screen at once.
    @Test func onlyTheNearYearsAreDrawn() {
        for tenth in -8...90 {
            let position = Double(tenth) / 10
            let years = Self.flight.years.indices.filter { index in
                (0...4).contains { JourneyFlight.place($0, of: index, at: position, size: Self.screen) != nil }
            }
            #expect(years.count <= 3, "\(position): \(years)")
        }
        #expect(JourneyFlight.place(0, of: 0, at: 1, size: Self.screen) == nil)
        #expect(JourneyFlight.place(5, of: 0, at: 0, size: Self.screen) == nil)
    }

    /// „Bewegung reduzieren“: always one photo at least half there, never two at full.
    @Test func stillBlendsOver() {
        for tenth in 0...80 {
            let position = Double(tenth) / 10
            let there = (0...8).map { JourneyFlight.still($0, at: position) }
            #expect(there.max()! >= 0.29 && there.count { $0 == 1 } <= 1)
        }
    }

    @Test func theLandingArrives() {
        #expect(JourneyFlight.landing(at: 0) == .init(way: 0, words: 1, room: 1))
        #expect(JourneyFlight.landing(at: 1) == .init(way: 1, words: 0, room: 0))
        // The words are gone before the room opens far.
        #expect(JourneyFlight.landing(at: 0.26).words == 0 && JourneyFlight.landing(at: 0.26).room > 0.85)
    }

    // MARK: Clock

    static func clock(at seconds: Double) -> JourneyClock {
        var clock = JourneyClock(flight: flight)
        while clock.time < seconds { clock.advance(by: 0.02) }
        return clock
    }

    @Test func playsOnceThroughToTheEnd() {
        var clock = JourneyClock(flight: Self.flight), pictures = 0
        while !clock.isOver { clock.advance(by: 1 / 60); pictures += 1 }
        #expect(abs(Double(pictures) / 60 - Self.flight.total) < 0.1)
        #expect(clock.landing == 1)
    }

    /// A call, the lock, another app: the time in between does not count, and the show goes on where it was.
    @Test func aLongBreakDoesNotSkipAhead() {
        var clock = Self.clock(at: 6)
        let before = clock.time
        clock.advance(by: 3_600)
        #expect(clock.time - before <= JourneyClock.longestStep + 1e-9)
        for nonsense in [-5, Double.nan, .infinity] { clock.advance(by: nonsense) }
        #expect(clock.time >= before && clock.time.isFinite)
    }

    @Test func aFingerOnThePhotoHolds() {
        var clock = Self.clock(at: 6)
        let before = clock
        clock.isHeld = true
        for _ in 0..<100 { clock.advance(by: 0.02) }
        #expect(clock.time == before.time && clock.position == before.position)
        clock.isHeld = false
        clock.advance(by: 0.02)
        #expect(clock.time > before.time)
    }

    @Test func aFingerOnTheLineGoesToTheYearAndStaysUntilItLifts() {
        var clock = Self.clock(at: 6)
        clock.scrub(to: 2020)
        #expect(clock.isJumping)
        for _ in 0..<60 { clock.advance(by: 0.02) }
        #expect(!clock.isJumping && clock.position == 2)
        clock.scrub(to: 2024.8)
        for _ in 0..<60 { clock.advance(by: 0.02) }
        #expect(clock.position == 7)
        clock.endScrub()
        clock.advance(by: 0.02)
        #expect(clock.time > Self.flight.arrival(at: 7))
        // From there it plays to the end.
        while !clock.isOver { clock.advance(by: 0.05) }
    }

    @Test func aSwipeGoesOneYear() {
        var clock = Self.clock(at: Self.flight.arrival(at: 3) + 0.5)
        clock.isHeld = true
        clock.swipe(1)
        #expect(!clock.isHeld)
        clock.swipe(1)
        for _ in 0..<30 { clock.advance(by: 0.02) }
        #expect(clock.flight.nearest(to: clock.position).index == 5)
        clock.swipe(-1)
        for _ in 0..<30 { clock.advance(by: 0.02) }
        #expect(clock.flight.nearest(to: clock.position).index == 4)
        clock.go(to: 0)
        for _ in 0..<30 { clock.advance(by: 0.02) }
        clock.swipe(-1)
        #expect(!clock.isJumping && clock.flight.nearest(to: clock.position).index == 0)
    }

    /// Not during the title and not once it lands.
    @Test func noFingerBeforeTheFirstYearOrWhileItLands() {
        var clock = Self.clock(at: 1)
        clock.scrub(to: 2024)
        #expect(!clock.isJumping && !clock.isScrubbing)
        clock = Self.clock(at: Self.flight.end + 0.1)
        clock.swipe(-1)
        clock.scrub(to: 2018)
        #expect(!clock.isJumping && clock.isLanding)
    }

    // MARK: Lights

    static let room = JourneyLights.Room(width: 402, height: 874, centreX: 201, centreY: 344, free: 146, line: 724)
    static let photos = [2017: 812, 2018: 1460, 2019: 2930, 2020: 1105, 2021: 2240, 2022: 2870, 2023: 2610, 2024: 3905, 2025: 3350, 2026: 3534]

    static func lights() -> JourneyLights {
        var lights = JourneyLights(photos: 24_816)
        lights.setYears(photos: photos, stops: flight.years, now: 2026)
        return lights
    }

    @Test func oneLightForAboutFortyPhotos() {
        #expect(JourneyLights.count(photos: 24_816) == 650)
        #expect(JourneyLights.count(photos: 14_776) == 388)
        #expect(JourneyLights.count(photos: 0) == JourneyLights.fewest && JourneyLights.count(photos: 200_000) == JourneyLights.most)
        let lights = Self.lights()
        #expect(lights.years == 2017...2026 && lights.yearOf.count == lights.number)
        // As many as its share of the photos, the first years first.
        #expect(abs(lights.yearOf.count { $0 == 7 } - 650 * 3905 / 24_816) <= 4)
        #expect(lights.yearOf == lights.yearOf.sorted())
    }

    /// A photo with the date 1970 or 2031 does not stretch the line; real years before the first trip belong to it.
    @Test func wrongDatesDoNotStretchTheLine() {
        var lights = JourneyLights(photos: 10_000)
        lights.setYears(photos: [1970: 3, 2004: 20, 2012: 4_000, 2013: 3_000, 2020: 3_000, 2031: 9], stops: [2013, 2020], now: 2026)
        #expect(lights.years == 2012...2020)
        #expect(Set(lights.yearOf) == Set(0...8))
        // Before anything is known: no line.
        var early = JourneyLights(photos: 10_000)
        early.setYears(photos: [:], stops: [], now: 2026)
        #expect(early.years == nil && early.yearOf.isEmpty)
    }

    /// While the library is read they circle around the number and leave its middle free.
    @Test func theyCircleAroundTheNumber() {
        let lights = JourneyLights(photos: 24_816)
        let dots = lights.dots(seconds: 9, show: -1, head: nil, opening: 0, still: false, in: Self.room)
        #expect(dots.count == lights.number)
        #expect(dots.allSatisfy { hypot($0.x - 201, ($0.y - 344) / 1.06) >= 145.9 })
        // They come in one after the other.
        #expect(lights.dots(seconds: 0, show: -1, head: nil, opening: 0, still: false, in: Self.room).isEmpty)
        #expect((100..<600).contains(lights.dots(seconds: 1.2, show: -1, head: nil, opening: 0, still: false, in: Self.room).count))
    }

    /// Then they are the line: all near it, golden up to the year shown, cool after it.
    @Test func theyBecomeTheLine() {
        let lights = Self.lights()
        let dots = lights.dots(seconds: 20, show: 6, head: 4, opening: 1, still: false, in: Self.room)
        #expect(dots.allSatisfy { abs($0.y - Self.room.y(at: $0.x)) < 30 })
        let head = Self.room.x(of: 4, count: 10)
        #expect(dots.filter { $0.x < head - 5 }.allSatisfy(\.isGolden) && !dots.filter { $0.x > head + 5 }.contains(where: \.isGolden))
        #expect(dots.filter { $0.x < head - 60 }.map(\.opacity).reduce(0, +) > 0)
    }

    /// Nothing leaps: between two pictures no light moves far, also when the years become known.
    @Test func nothingLeaps() {
        var lights = JourneyLights(photos: 24_816)
        var last = lights.dots(seconds: 8, show: -1, head: nil, opening: 0, still: false, in: Self.room)
        lights.setYears(photos: Self.photos, stops: Self.flight.years, now: 2026)
        for picture in 0...180 {
            let show = Double(picture) / 60
            let dots = lights.dots(seconds: 8 + show, show: show, head: show > 1.8 ? 0 : nil, opening: JourneyFlight.opening(at: show), still: false, in: Self.room)
            #expect(zip(last, dots).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 40 })
            last = dots
        }
    }

    /// „Bewegung reduzieren“: a light stands where it stands and blends over once.
    @Test func stillLightsDoNotMove() {
        let lights = Self.lights()
        let ring = lights.dots(seconds: 9, show: -1, head: nil, opening: 0, still: true, in: Self.room)
        let later = lights.dots(seconds: 15, show: -1, head: nil, opening: 0, still: true, in: Self.room)
        #expect(ring == later)
        let half = lights.dots(seconds: 15, show: 0.4, head: nil, opening: 0, still: true, in: Self.room)
        #expect(half.allSatisfy { $0.opacity < 0.05 })
    }

    @Test func aFingerFindsTheYearOfTheLine() {
        for year in 0..<10 { #expect(abs(Self.room.year(at: Self.room.x(of: Double(year), count: 10), count: 10) - Double(year)) < 1e-9) }
        #expect(Self.room.year(at: -50, count: 10) == 0 && Self.room.year(at: 900, count: 10) == 9)
    }

    @Test func labelsFindRoom() {
        #expect(JourneyLights.labels(2017...2026, width: 354, room: 90) == [2017, 2020, 2023, 2026])
        #expect(JourneyLights.labels(2020...2023, width: 354, room: 60) == [2020, 2021, 2022, 2023])
        #expect(JourneyLights.labels(1999...2026, width: 327, room: 60).count <= 5)
    }
}
