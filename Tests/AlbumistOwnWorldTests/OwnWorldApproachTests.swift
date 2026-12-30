import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
@testable import AlbumistOwnWorld

/// The film's way to the spot where a photo was taken, and out again (A272).
struct OwnWorldApproachTests {
    static let lens = OwnWorldTrackTests.lens
    static let camera = LandingCamera(pitch: -12, roll: 3, focal: 0.85)

    static func pose(_ flight: TripFlight, _ stop: Int, direction: Double = 230, eye: Double = 6) -> OwnWorldPose {
        OwnWorldPose(place: flight.stops[stop].coordinate, eye: eye, direction: direction, camera: camera, shape: 0.75)
    }

    static func whole(_ flight: TripFlight) -> OwnWorldTrack { OwnWorldTrack(flight, fans: Set(flight.visits.indices)) }

    private static func eye(_ track: OwnWorldTrack, _ time: Double, _ pose: OwnWorldPose) -> OwnWorldEye {
        let row = track.rows[min(max(Int(((time - track.start) * OwnWorldTrack.rate).rounded()), 0), track.rows.count - 1)]
        return OwnWorldEye(row, on: .init(pose.place), screen: .init(lens))
    }

    private static func flown(_ track: OwnWorldTrack, _ flight: TripFlight, _ pose: OwnWorldPose, stop: Int, before: Double? = nil,
                              height: (GeoCoordinate) -> Double = { _ in 4 }) throws -> (track: OwnWorldTrack, times: OwnWorldApproach.Times) {
        let times = try #require(OwnWorldApproach.Times(flight, stop: stop, before: before))
        let approach = OwnWorldApproach(pose, times: times, track: track, lens: lens)
        return (try approach.flown(track, heights: approach.places.map(height)).get(), times)
    }

    private static func failure(_ result: Result<OwnWorldTrack, OwnWorldApproach.Failure>) -> OwnWorldApproach.Failure? {
        if case .failure(let failure) = result { failure } else { nil }
    }

    // MARK: The eye

    private struct ReferenceRow {
        let row: OwnWorldTrack.Row
        let eye: SIMD3<Double>, ahead: SIMD3<Double>
    }

    /// `filmBlick` of the page's `kamera.js`, asked with node for three rows on its zone's middle meridian (14 points under the middle, 874 high).
    @Test func theEyeIsWhereThePageHasIt() {
        let rows: [ReferenceRow] = [
            .init(row: .init(latitude: 46.01, longitude: 9, aim: 2_400, distance: 2_100, pitch: 47.5, heading: 133),
                  eye: SIMD3(-1_123.1413, 1_047.3462, 3_832.1625), ahead: SIMD3(0.5390914, -0.5027109, -0.6757679)),
            .init(row: .init(latitude: 46.01, longitude: 9, aim: 2_650, distance: 60, pitch: 79, heading: 259.5, field: 95.8, roll: 1.2),
                  eye: SIMD3(57.476, 10.6526, 2_663.5286), ahead: SIMD3(-0.965188, -0.178887, -0.190818)),
            .init(row: .init(latitude: 46.01, longitude: 9, aim: 900, distance: 650, pitch: 88, heading: 10, field: 60, roll: -4),
                  eye: SIMD3(-112.7098, -639.2091, 934.7271), ahead: SIMD3(0.1735418, 0.9842043, -0.0350013)),
        ]
        let plain = OwnWorldEye.Plain(GeoCoordinate(latitude: 46.01, longitude: 9))
        for reference in rows {
            let row = reference.row, eye = OwnWorldEye(row, on: plain, screen: .init(Self.lens))
            let off = eye.spot - reference.eye, turned = eye.ahead - reference.ahead
            #expect((off * off).sum().squareRoot() < 0.001 && (turned * turned).sum().squareRoot() < 1e-6, "\(eye.spot) \(eye.ahead)")
            let back = eye.row(on: plain, screen: .init(Self.lens))
            #expect(abs(back.latitude - row.latitude) < 1e-10 && abs(back.longitude - row.longitude) < 1e-10 && abs(back.aim - row.aim) < 1e-6)
            #expect(abs(back.pitch - row.pitch) < 1e-9 && abs(back.heading - row.heading) < 1e-9 && abs((back.field ?? 0) - (row.field ?? 30)) < 1e-9)
        }
    }

    @Test func aDegreeHasTheEarthsOwnLength() {
        // Known lengths of a degree at 46 degrees north: 111 151 m to the north and 77 465 m to the east.
        let plain = OwnWorldEye.Plain(GeoCoordinate(latitude: 46, longitude: 8)), metres = plain.metres(46.01, 8.01)
        #expect(abs(metres.y * 100 - 111_151) < 20 && abs(metres.x * 100 - 77_465) < 20, "\(metres)")
        let place = plain.place(metres)
        #expect(abs(place.latitude - 46.01) < 1e-12 && abs(place.longitude - 8.01) < 1e-12)
    }

    // MARK: Standing

    /// While the photo is there the camera is the photo's own: at its spot, looking its way, held as it was, and the photo fills the width.
    @Test(arguments: [(0, 20.0), (1, 230.0), (2, 95.0), (3, 310.0)])
    func whileThePhotoIsThereItIsThePhotosCamera(_ stop: Int, _ direction: Double) throws {
        let flight = OwnWorldTrackTests.flight(), pose = Self.pose(flight, stop, direction: direction)
        let (track, times) = try Self.flown(Self.whole(flight), flight, pose, stop: stop)
        #expect(times.goes - times.stands > 3.5)
        var widths: [Double] = []
        for time in stride(from: times.stands + 0.02, to: times.goes - 0.02, by: 0.1) {
            let eye = Self.eye(track, time, pose), away = eye.spot - SIMD3(0, 0, pose.eye)
            #expect((away * away).sum().squareRoot() < 0.02, "\(eye.spot)")
            #expect(abs(FilmCamera.turn(from: eye.heading * 180 / .pi, to: direction)) < 0.001 && abs(eye.pitch * 180 / .pi - 78) < 0.001)
            #expect(abs(eye.roll * 180 / .pi - 3) < 0.001)
            widths.append(pose.halfWidth / (eye.slope * Self.lens.width / Self.lens.height))
        }
        let first = try #require(widths.first), last = try #require(widths.last)
        #expect(first >= 1.002 && first < 1.004 && last > 1.038 && last <= 1.041 && widths == widths.sorted(), "\(first) \(last)")
        // The page gets the lens and the lean with it, and the lean its own way round.
        let row = track.values[Int(((times.stands + 1 - track.start) * 60).rounded())]
        #expect(row.count == 8 && abs(row[7] + 3) < 0.001 && row[6] > 60 && track.values.first?.count == 6)
    }

    /// Nothing of the film changes but around this stop, and nowhere it jerks.
    @Test(arguments: [0, 1, 2, 3])
    func theRestOfTheFilmStaysAsItIs(_ stop: Int) throws {
        let flight = OwnWorldTrackTests.flight(), before = Self.whole(flight), pose = Self.pose(flight, stop)
        let (track, times) = try Self.flown(before, flight, pose, stop: stop)
        #expect(track.rows.count == before.rows.count && track.start == before.start && track.rows.allSatisfy(\.isRight))
        for index in track.rows.indices {
            let time = track.start + Double(index) / 60, old = before.rows[index], new = track.rows[index]
            guard time < times.turns || time > times.settles else { continue }
            #expect(old.latitude == new.latitude && old.distance == new.distance && old.pitch == new.pitch && new.field == nil)
            #expect(abs(FilmCamera.turn(from: old.heading, to: new.heading)) < 1e-9)
        }
        let eyes = track.rows.map { OwnWorldEye($0, on: .init(pose.place), screen: .init(Self.lens)) }
        let olds = before.rows.map { OwnWorldEye($0, on: .init(pose.place), screen: .init(Self.lens)) }
        func jerk(_ eyes: [OwnWorldEye], _ index: Int) -> Double {
            let bend = eyes[index + 1].spot - 2 * eyes[index].spot + eyes[index - 1].spot
            return (bend * bend).sum().squareRoot() / max(eyes[index].spot.z, 20)
        }
        var worst = 0.0
        for index in eyes.indices.dropFirst().dropLast() where jerk(olds, index) < 0.002 { worst = max(worst, jerk(eyes, index)) }
        #expect(worst < 0.006, "\(worst) of its height")
    }

    /// It comes from behind the person, forward and down, and draws back the same side: never in from the front.
    @Test(arguments: [0.0, 60, 120, 180, 240, 300])
    func itComesOverTheShoulder(_ direction: Double) throws {
        let flight = OwnWorldTrackTests.flight(), pose = Self.pose(flight, 1, direction: direction)
        let (track, times) = try Self.flown(Self.whole(flight), flight, pose, stop: 1), angle = direction * .pi / 180
        for time in [times.stands - 2.5, times.stands - 2, times.stands - 1.5, times.goes + 1.2, times.goes + 1.6] {
            let eye = Self.eye(track, time, pose), ahead = eye.spot.x * sin(angle) + eye.spot.y * cos(angle)
            #expect(ahead < 1 && eye.spot.z > pose.eye, "\(time - times.stands): \(eye.spot)")
        }
        let heights = stride(from: times.stands - 4, through: times.stands, by: 0.1).map { Self.eye(track, $0, pose).spot.z }
        #expect(heights == heights.sorted(by: >), "it only sinks")
    }

    /// Two in a row: from one straight to the other, each as if it were alone.
    @Test func fromPhotoToPhoto() throws {
        let flight = OwnWorldTrackTests.flight(), one = Self.pose(flight, 1, direction: 200), two = Self.pose(flight, 2, direction: 20)
        let first = try Self.flown(Self.whole(flight), flight, one, stop: 1)
        let second = try Self.flown(first.track, flight, two, stop: 2, before: first.times.goes + 0.5)
        for (pose, times) in [(one, first.times), (two, second.times)] {
            let eye = Self.eye(second.track, (times.stands + times.goes) / 2, pose), away = eye.spot - SIMD3(0, 0, pose.eye)
            #expect((away * away).sum().squareRoot() < 0.02 && abs(FilmCamera.turn(from: eye.heading * 180 / .pi, to: pose.direction)) < 0.001)
        }
    }

    // MARK: The ground

    /// A ridge behind the person: the way goes over it. A wall right behind them: the film ends softly instead.
    @Test func itStaysClearOfTheGround() throws {
        let flight = OwnWorldTrackTests.flight(), pose = Self.pose(flight, 1, direction: 0), plain = OwnWorldEye.Plain(pose.place)
        func land(_ high: Double, _ from: Double) -> (GeoCoordinate) -> Double {
            { place in
                let south = -plain.metres(place.latitude, place.longitude).y
                return 4 + high * min(max((south - from) / 60, 0), 1)
            }
        }
        let ridge = land(60, 90), (track, times) = try Self.flown(Self.whole(flight), flight, pose, stop: 1, height: ridge)
        for time in stride(from: times.leaves, to: times.back, by: 0.05) {
            let eye = Self.eye(track, time, pose), away = hypot(eye.spot.x, eye.spot.y)
            let clear = eye.spot.z - ridge(plain.place(SIMD2(eye.spot.x, eye.spot.y)))
            #expect(clear > min(0.5 + away * 0.25, 30), "\(time - times.stands): \(clear) m over the ground")
        }
        let approach = OwnWorldApproach(pose, times: times, track: Self.whole(flight), lens: Self.lens)
        #expect(Self.failure(approach.flown(Self.whole(flight), heights: approach.places.map(land(400, 4)))) != nil)
        // An eye in the ground, a height missing, and one that is none.
        let places = approach.places
        for wrong in [places.map { _ in 5.5 }, Array(places.map { _ in 4.0 }.dropLast()), places.map { _ in Double.nan }] {
            #expect(Self.failure(approach.flown(Self.whole(flight), heights: wrong))?.problem == .ground)
        }
    }

    @Test func aHurriedWayIsNoneAtAll() throws {
        let flight = OwnWorldTrackTests.flight(), pose = Self.pose(flight, 1), whole = Self.whole(flight)
        var times = try #require(OwnWorldApproach.Times(flight, stop: 1))
        times.leaves = times.stands - 0.6
        let approach = OwnWorldApproach(pose, times: times, track: whole, lens: Self.lens)
        let failure = try #require(Self.failure(approach.flown(whole, heights: approach.places.map { _ in 4 })))
        #expect(failure.problem == .hurry && failure.most.haste > OwnWorldApproach.haste)
        #expect(OwnWorldApproach.Times(flight, stop: 9) == nil)
        // The stop before lets the camera go too late.
        #expect(OwnWorldApproach.Times(flight, stop: 1, before: flight.visits[1].open - 2) == nil)
    }
}
