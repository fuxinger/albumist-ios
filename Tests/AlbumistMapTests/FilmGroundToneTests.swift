import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The colours of the pictures of a flight's ground beside each other (`FilmGroundTone`): recording 50961707574 had the ground a
/// quarter darker from one picture to the next while the camera fell.
@Suite("Trip film: the pictures of the ground run into one another in colour")
struct FilmGroundToneTests {
    static let flight = FilmGroundPicturesTests.film(FilmGroundPicturesTests.trips[0]), shots = flight.groundShots()

    /// The ground's own colour: fields and woods, some kilometres each.
    static func ground(_ place: GeoCoordinate) -> SIMD3<Double> {
        let wave = 0.06 * sin(place.latitude * 40) * cos(place.longitude * 40)
        return SIMD3(0.42 + wave, 0.46 + wave, 0.34 - wave)
    }

    /// Shot `index` in small as Apple took it: the ground, its colours shifted by `by`.
    static func small(_ index: Int, by: SIMD3<Double> = .zero, ground: (GeoCoordinate) -> SIMD3<Double> = ground) -> FilmGroundTone.Small {
        let shot = shots[index]
        let colors = (0..<24 * 52).map { at -> SIMD3<Double> in
            let x = (Double(at % 24) + 0.5) / 24 * shot.lens.width, y = (Double(at / 24) + 0.5) / 52 * shot.lens.height
            let color = shot.lens.ground(x: x, y: y, camera: shot.camera).map(ground) ?? .zero
            return SIMD3(shifted(color.x, by.x), shifted(color.y, by.y), shifted(color.z, by.z))
        }
        return .init(width: 24, height: 52, colors: colors)
    }

    static func shifted(_ share: Double, _ tone: Double) -> Double { share * exp(tone) / (1 - share + share * exp(tone)) }

    @Test("The flights are told apart, and each has all its pictures")
    func flights() throws {
        let flights = FilmGroundTone.flights(Self.shots)
        #expect(flights.flatMap { Array($0) } == Array(Self.shots.indices))
        #expect(flights.count >= 5 && flights.allSatisfy { $0.count > 2 }, "\(flights)")
        for (one, next) in zip(flights, flights.dropFirst()) {
            #expect(Self.shots[next.lowerBound].fadesFrom > Self.shots[one.upperBound - 1].until + 0.1)
        }
        #expect(FilmGroundTone.flights([]).isEmpty)
    }

    @Test("Where Apple's pictures differ, no change is larger than its share, and the ends stay as Apple's map has them")
    func evens() throws {
        let flight = try #require(FilmGroundTone.flights(Self.shots).first)
        // As recorded: from the third picture on the ground is darker, and one of them is bluer.
        let darker = SIMD3(-0.5, -0.5, -0.05), bluer = SIMD3(0, 0, 0.3)
        let taken = flight.map { ($0 - flight.lowerBound >= 2 ? darker : .zero) + ($0 - flight.lowerBound == 3 ? bluer : .zero) }
        let small = Dictionary(uniqueKeysWithValues: zip(flight, zip(flight, taken).map { Self.small($0, by: $1) }))
        let tones = FilmGroundTone.tones(Self.shots, flight: flight, small: small)
        #expect(tones.count == flight.count && tones.first == .zero)
        let last = try #require(tones.last)
        #expect(max(abs(last.x), abs(last.y), abs(last.z)) < 0.02, "\(last)")
        // What shows then: taken + tone. Before, the largest change was 0.5.
        for (index, (one, next)) in zip(zip(taken, tones).map { $0 + $1 }, zip(taken, tones).map { $0 + $1 }.dropFirst()).enumerated() {
            let change = next - one
            #expect(max(abs(change.x), abs(change.y), abs(change.z)) < 0.5 / Double(flight.count - 1) + 0.05, "\(index): \(change)")
        }
    }

    @Test("Pictures of one tone stay as they are; without one of them, or with too little in common, nothing is changed")
    func leavesAlone() throws {
        let flight = try #require(FilmGroundTone.flights(Self.shots).first)
        var small = Dictionary(uniqueKeysWithValues: flight.map { ($0, Self.small($0, by: .zero)) })
        let same = FilmGroundTone.tones(Self.shots, flight: flight, small: small)
        #expect(same.allSatisfy { max(abs($0.x), abs($0.y), abs($0.z)) < 0.05 }, "\(same)")
        small[flight.lowerBound + 1] = nil
        #expect(FilmGroundTone.tones(Self.shots, flight: flight, small: small).allSatisfy { $0 == .zero })
        let two = flight.lowerBound..<flight.lowerBound + 2
        #expect(FilmGroundTone.tones(Self.shots, flight: two, small: small) == [.zero, .zero])
    }

    @Test("The even layers of a tone give the average colour that tone; black stays black, and white white", arguments: [-0.7, -0.2, 0, 0.3, 0.7])
    func washes(tone: Double) {
        let mean = SIMD3(0.2, 0.42, 0.7), wash = FilmGroundTone.wash(SIMD3(repeating: tone), mean: mean)
        // As Core Graphics blends: burnt, then dodged.
        func shown(_ color: SIMD3<Double>) -> SIMD3<Double> {
            let burnt = (1 - (1 - color) / wash.burn).clamped(lowerBound: .zero, upperBound: .one)
            return SIMD3(min(burnt.x / (1 - wash.dodge.x), 1), min(burnt.y / (1 - wash.dodge.y), 1), min(burnt.z / (1 - wash.dodge.z), 1))
        }
        for color in 0..<3 { #expect(abs(shown(mean)[color] - Self.shifted(mean[color], tone)) < 1e-9, "\(color)") }
        #expect(shown(.zero) == .zero && shown(.one) == .one)
        #expect(tone < 0 ? wash.dodge == .zero : wash.burn == .one)
    }

    @Test("At a coast the land keeps its colour, however much lighter the sea is from one picture to the next")
    func coast() throws {
        let land = SIMD3(140.0, 128, 102) / 255, seas = [SIMD3(13.0, 38, 64) / 255, SIMD3(28.0, 62, 88) / 255]
        let flights = FilmGroundTone.flights(Self.shots).filter { $0.count > 4 }
        #expect(flights.count > 3)
        for flight in flights {
            let middle = flight.lowerBound + flight.count / 2, coast = Self.shots[middle].camera.center.longitude + 0.02
            let small = Dictionary(uniqueKeysWithValues: flight.map { index in
                (index, Self.small(index) { $0.longitude < coast ? seas[index < middle ? 0 : 1] : land })
            })
            for (index, tone) in zip(flight, FilmGroundTone.tones(Self.shots, flight: flight, small: small)) {
                #expect(max(abs(tone.x), abs(tone.y), abs(tone.z)) < 0.03, "\(flight) \(index): \(tone)")
            }
        }
    }

    @Test("Woods in a desert do not turn black with its tone, nor the desert white; and a small tone is given in full")
    func keepsTheEnds() {
        let sand = SIMD3(200.0, 175, 140) / 255, wood = SIMD3(55.0, 62, 46) / 255
        let small = FilmGroundTone.Small(width: 24, height: 52, colors: (0..<24 * 52).map { $0 % 4 == 0 ? wood : sand })
        for tone in [-0.7, -0.35, 0.35, 0.7] {
            let wash = FilmGroundTone.wash(SIMD3(repeating: tone), over: small)
            for color in 0..<3 {
                #expect(1 - (1 - wood[color]) / wash.burn[color] > 0.49 * wood[color], "\(tone) \(color)")
                #expect(1 - sand[color] / (1 - wash.dodge[color]) > 0.49 * (1 - sand[color]), "\(tone) \(color)")
            }
        }
        let little = FilmGroundTone.wash(SIMD3(repeating: -0.1), over: small), full = FilmGroundTone.wash(SIMD3(repeating: -0.1), mean: small.mean)
        #expect(little.burn == full.burn && little.dodge == full.dodge)
    }

    @Test("A picture in small has the average colours of its tiles")
    func small() throws {
        let wide = 402, tall = 874
        let bytes = (0..<wide * tall).flatMap { at -> [UInt8] in at % wide < wide / 2 ? [200, 100, 0, 255] : [40, 60, 80, 255] }
        let small = try #require(FilmGroundTone.Small(bytes: bytes, wide: wide, tall: tall))
        #expect(small.width == 24 && small.height == 52 && small.colors.count == 24 * 52)
        #expect(small.color(x: 0.1, y: 0.5) == SIMD3(200, 100, 0) / 255 && small.color(x: 0.9, y: 0.02) == SIMD3(40, 60, 80) / 255)
        #expect(FilmGroundTone.Small(bytes: [1, 2, 3], wide: wide, tall: tall) == nil)
        #expect(FilmGroundTone.Small(bytes: bytes, wide: 0, tall: 0) == nil)
        // Under a layer it is as dark as the picture is.
        let layer = FilmGroundVeil.Layer(columns: 2, rows: 1, values: [255, 255, 255, 255, 204, 204, 204, 255]), burnt = small.burnt(layer)
        let left = try #require(burnt.color(x: 0.1, y: 0.5)), right = try #require(burnt.color(x: 0.9, y: 0.5))
        #expect(abs(left.x - 200.0 / 255) < 1e-9 && abs(left.y - 100.0 / 255) < 1e-9 && abs(left.z) < 1e-9, "\(left)")
        #expect(abs(right.x - 0) < 1e-9 && abs(right.y - 11.25 / 255) < 1e-9 && abs(right.z - 36.25 / 255) < 1e-9, "\(right)")
    }
}
