import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Mac proof of the third wow draft (run 46964459803, 2.12.2026): high up the map drew the point the camera looks at
/// 2.5 to 15.8 points off where it lies, the correction (`FilmFollow`) read that as Apple aiming over 1,400 m under its
/// ground and ran to its limit, and from then on it left out every true reading as a marker at sea level: each of the
/// three stops landed about 2 km off, its marker up to 390 points from the middle and then off the screen. The same
/// code was in main. Test gap: the tests' map drew the point exactly where it lies at every distance, Apple's height
/// was the same near every stop, and no test asked what becomes of a correction no reading confirms (closed here).
extension TripFlightTests {
    @Test("Readings high up, off by points as on the third wow draft's Mac proof, move nothing: each stop lands in the middle",
          arguments: [30.0, 300, 3_000])
    func noiseHighUpMovesNothing(km: Double) {
        let flight = TripFlight(stops: Self.proofPlaces(km), home: km <= 300 ? Self.home : nil)
        let lens = flight.lens
        for off in [Off.steady(300), .steady(-1_000), .byDistance(0.27)] {
            for farOff in [-8.0, -15.8, 6] {
                var apple = FlyingMap(flight: flight, off: off, still: [0, 160, -353])
                apple.farOff = farOff
                let flown = Self.playFlying(flight, apple: apple)
                let label = "\(km) km, \(off), \(farOff) points high up"
                #expect(flown.playback.isFinished && flown.landings.count == flight.visits.count, "\(label)")
                for (index, spot) in flown.landings.sorted(by: { $0.key < $1.key }) {
                    #expect(abs(spot.y - lens.height / 2) < off.landing * lens.height, "\(label): stop \(index) lands at \(Int(spot.y))")
                }
                let worst = flown.descents.max { abs($0.below) < abs($1.below) }
                #expect(worst.map { abs($0.below) < 0.06 * lens.height } ?? false, "\(label): \(Int(worst?.below ?? 0)) points off")
                // The readings high up were there and left out; no correction had to let go.
                let follow = flown.playback.follow
                #expect(km < 300 || follow.coarse > 0, "\(label): no reading high up")
                #expect(follow.releases == 0, "\(label): \(follow.releases) times let go")
            }
        }
    }

    /// The seventh proof's landings: Apple aimed 400 to 1,160 m under the ground, another height at each stop. After a
    /// flight high up, without readings, the first reading at the lake (1,494 m) lies 760 m above the last one taken at
    /// the summit: more than half the lake's height, so the summit's reading would leave it out as a marker at sea level.
    @Test("Apple's height differs from stop to stop: after a flight high up the first reading counts, and each stop lands in the middle",
          arguments: [300.0, 3_000])
    func anotherHeightAtTheNextStopIsTaken(km: Double) {
        for home in [km <= 300 ? Self.home : nil, nil] {
            let flight = TripFlight(stops: Self.proofPlaces(km), home: home)
            let lens = flight.lens
            let off = Off.perStop([-1_160, -400, -1_160])
            let flown = Self.playFlying(flight, apple: FlyingMap(flight: flight, off: off, still: [0, 160, -353]))
            let label = "\(km) km, home \(home != nil)"
            #expect(flown.playback.isFinished && flown.landings.count == flight.visits.count, "\(label)")
            for (index, spot) in flown.landings.sorted(by: { $0.key < $1.key }) {
                #expect(abs(spot.y - lens.height / 2) < 0.01 * lens.height, "\(label): stop \(index) lands at \(Int(spot.y))")
            }
            #expect(flown.playback.follow.releases == 0, "\(label): \(flown.playback.follow.releases) times let go")
        }
    }

    @Test("A correction no reading confirms lets go after a while: the next reading counts, without readings it fades")
    func aCorrectionNoReadingConfirmsLetsGo() {
        // At the lake (1,494 m), 4 km away: a wrong reading 1,000 m under the ground, then the true one, 300 m above it,
        // which lies nearer to the wrong one plus the lake's height: left out as a marker at sea level, until
        // `FilmFollow.patience` has passed; then it counts.
        let lake = FilmCamera(center: Self.dolomites, distance: 4_000, pitch: 33, heading: 80, aim: 1_494)
        var follow = FilmFollow()
        follow.begin()
        follow.gave(lake, aim: 0, extra: 0)
        follow.measured(below: Self.below(reading: -1_000, lift: 0, camera: lake, height: 810), height: 810)
        var readingsAt: [Double: Int] = [:]
        for frame in 0...300 {
            let now = Double(frame) / 60
            let extra = follow.advance(to: now, camera: lake, height: 810)
            follow.gave(lake, aim: 0, extra: extra)
            follow.measured(below: Self.below(reading: 300, lift: extra, camera: lake, height: 810), height: 810)
            if frame % 30 == 0 { readingsAt[now] = follow.readings }
        }
        #expect(readingsAt[1] == 1 && readingsAt[2] == 1 && (readingsAt[2.5] ?? 0) > 1, "\(readingsAt.sorted { $0.key < $1.key })")
        #expect(follow.releases == 1 && abs(follow.extra - 300) < 3, "\(follow.extra) m")

        // The point not drawn at all after one reading: the correction goes back to `FilmAim`'s.
        var unseen = FilmFollow()
        unseen.begin()
        unseen.gave(lake, aim: 0, extra: 0)
        unseen.measured(below: Self.below(reading: -1_000, lift: 0, camera: lake, height: 810), height: 810)
        var extras: [Double] = []
        for frame in 0...360 { extras.append(unseen.advance(to: Double(frame) / 60, camera: lake, height: 810)) }
        #expect(extras[110] < -990 && abs(extras[360]) < 100 && unseen.releases == 1, "\(extras[110]), \(extras[360]) m")

        // High up readings cannot come: there the correction holds, however long.
        let high = FilmCamera(center: Self.dolomites, distance: 200_000, pitch: 10, heading: 80, aim: 1_494)
        var holding = FilmFollow()
        holding.begin()
        holding.gave(lake, aim: 0, extra: 0)
        holding.measured(below: Self.below(reading: -1_000, lift: 0, camera: lake, height: 810), height: 810)
        for frame in 0...60 { _ = holding.advance(to: Double(frame) / 60, camera: lake, height: 810) }
        for frame in 61...660 { _ = holding.advance(to: Double(frame) / 60, camera: high, height: 810) }
        #expect(holding.releases == 0 && abs(holding.extra + 1_000) < 10, "\(holding.extra) m")
    }

    @Test("After half a second without readings the last one no longer tells a marker at sea level; right after it, it does")
    func theLastReadingIsForgottenAfterAWhile() {
        // On a summit (2,500 m): taken 1,000 m under the ground; then 400 m above it lies nearer to a marker at sea level.
        let summit = FilmCamera(center: Self.dolomites, distance: 4_000, pitch: 33, heading: 80, aim: 2_500)
        for (silence, counts) in [(0.2, false), (0.8, true)] {
            var follow = FilmFollow()
            follow.begin()
            follow.gave(summit, aim: 0, extra: 0)
            follow.measured(below: Self.below(reading: -1_000, lift: 0, camera: summit, height: 810), height: 810)
            var extra = 0.0
            for frame in 0...Int(silence * 60) { extra = follow.advance(to: Double(frame) / 60, camera: summit, height: 810) }
            follow.gave(summit, aim: 0, extra: extra)
            follow.measured(below: Self.below(reading: 400, lift: extra, camera: summit, height: 810), height: 810)
            #expect(follow.readings == (counts ? 2 : 1), "\(silence) s without readings")
        }
    }
}
