import Foundation
import Testing
@testable import AlbumistMap

/// What is heard of the music: every cut on its sample, no gap, no click, the recording untouched where it simply plays on.
@Suite("Trip film: the music as it is played")
struct FilmMusicTapeTests {
    static let pace = 8_000.0
    /// The recording says where it is: a slow ramp left, a soft tone right.
    static let samples: [Int16] = (0..<Int(77 * pace)).flatMap { index -> [Int16] in
        [Int16(Double(index) / (77 * pace) * 30_000), Int16(9_000 * sin(Double(index) * 0.05))]
    }

    static func read(_ tape: inout FilmMusicTape, _ seconds: Double) -> (left: [Float], right: [Float]) {
        var left: [Float] = [], right: [Float] = []
        // In the app it is asked for in small pieces.
        for _ in 0..<Int((seconds * pace / 160).rounded()) {
            tape.read(160) { _, one, other in
                left.append(one)
                right.append(other)
            }
        }
        return (left, right)
    }

    /// The second of the recording a left sample is from.
    static func place(_ value: Float) -> Double { FilmTune.offset + Double(value) * 32_768 / 30_000 * 77 }

    @Test("It begins after its rest, exactly at its place, and plays the recording as it is")
    func begins() {
        var tape = FilmMusicTape(samples: Self.samples, pace: Self.pace)
        tape.order(.init(after: 0.5, at: nil, to: 110, fadeOut: 0, fadeIn: 0))
        let heard = Self.read(&tape, 2)
        #expect(heard.left.prefix(4_000).allSatisfy { $0 == 0 } && abs(Self.place(heard.left[4_000]) - 110) < 0.005)
        let first = Int(10 * Self.pace)
        #expect((0..<8_000).allSatisfy { heard.right[4_000 + $0] == Float(Double(Self.samples[(first + $0) * 2 + 1]) / 32_768) })
    }

    @Test("A cut told beforehand falls on its sample; one told too late goes on where it would be", arguments: [0.3, -0.2])
    func cuts(ahead: Double) {
        var tape = FilmMusicTape(samples: Self.samples, pace: Self.pace)
        tape.order(.init(after: 0, at: nil, to: 110, fadeOut: 0, fadeIn: 0))
        _ = Self.read(&tape, 1)
        tape.order(.init(after: ahead, at: 111 + ahead, to: 140, fadeOut: 0, fadeIn: 0))
        let heard = Self.read(&tape, 1)
        let cut = heard.left.firstIndex { Self.place($0) > 130 } ?? -1
        #expect(abs(Double(cut) / Self.pace - max(ahead, 0)) < 0.001)
        #expect(tape.position.map { abs($0 - (140 + 1 - ahead)) < 0.001 } == true, "\(tape.position ?? 0)")
    }

    @Test("Over a cut nothing gets louder than the recording, and there is no hole in it")
    func fades() {
        var tape = FilmMusicTape(samples: Self.samples, pace: Self.pace)
        tape.order(.init(after: 0, at: nil, to: 110, fadeOut: 0, fadeIn: 0.3))
        let begin = Self.read(&tape, 1)
        #expect(begin.right.prefix(80).allSatisfy { abs($0) < 0.02 }, "it fades in")
        tape.order(.init(after: 0.2, at: 111.2, to: 140, fadeOut: 0.06, fadeIn: 0.04))
        let heard = Self.read(&tape, 1).right
        for start in stride(from: 0, to: heard.count - 200, by: 100) {
            let most = heard[start..<start + 200].map { abs($0) }.max() ?? 0
            #expect(most > 0.1 && most < 0.4, "\(most) at \(start)")
        }
        #expect(zip(heard, heard.dropFirst()).allSatisfy { abs($0 - $1) < 0.05 }, "a click")
    }

    @Test("A little faster or slower it stays smooth and is where the plan has it")
    func speeds() {
        for rate in [0.975, 1.0, 1.025] {
            var tape = FilmMusicTape(samples: Self.samples, pace: Self.pace)
            tape.order(.init(after: 0, at: nil, to: 110, fadeOut: 0, fadeIn: 0))
            tape.rate = rate
            let heard = Self.read(&tape, 4).right
            #expect(tape.position.map { abs($0 - 110 - 4 * rate) < 1e-6 } == true)
            #expect(zip(heard, heard.dropFirst()).allSatisfy { abs($0 - $1) < 0.0145 })
        }
    }

    @Test("Together with the plan: the entrance is heard within a twentieth of a second of its picture")
    func together() throws {
        for length in [6.0, 20.9, 41.3] {
            var music = FilmMusic(), tape = FilmMusicTape(samples: Self.samples, pace: Self.pace), entrance: Double?
            let ahead = 0.15
            var made = 0.0
            for frame in 0..<Int((length + 2) * 60) {
                let now = Double(frame) / 60, goal = now < length + 0.2 ? FilmTune.Goal.entrance : nil
                let step = music.advance(by: frame == 0 ? 0 : 1.0 / 60, to: goal, remaining: length - now)
                if let cut = step.cut { tape.order(cut) }
                tape.rate = music.rate
                while made < now + ahead {
                    let left = Self.read(&tape, 0.02).left
                    if entrance == nil, let index = left.firstIndex(where: { abs(Self.place($0) - FilmTune.time(FilmTune.entrance)) < 0.02 }) {
                        entrance = made + Double(index) / Self.pace
                    }
                    made += 0.02
                }
            }
            let heard = try #require(entrance, "no entrance in \(length) s")
            #expect(abs(heard - length) < 0.05, "\(heard) for \(length)")
        }
    }

    @Test("Before anything is ordered, after a clearing, without a recording and past its end there is silence, no crash")
    func silence() {
        var tape = FilmMusicTape(samples: Self.samples, pace: Self.pace)
        #expect(Self.read(&tape, 0.1).left.allSatisfy { $0 == 0 })
        tape.order(.init(after: 0, at: nil, to: 176.5, fadeOut: 0, fadeIn: 0))
        #expect(Self.read(&tape, 2).left.suffix(1_000).allSatisfy { $0 == 0 })
        tape.clear()
        #expect(tape.position == nil && Self.read(&tape, 0.1).left.allSatisfy { $0 == 0 })
        var none = FilmMusicTape(samples: [], pace: Self.pace)
        none.order(.init(after: 0, at: nil, to: 110, fadeOut: 0, fadeIn: 0))
        #expect(none.isEmpty && Self.read(&none, 0.1).right.allSatisfy { $0 == 0 })
    }

    @Test("A tape that ran away from the film comes back slowly; what is right, what is about to be cut and what is far off stays", arguments: [0.12, -0.2])
    func returns(away: Double) throws {
        var tape = FilmMusicTape(samples: Self.samples, pace: Self.pace), heard = 110.0
        tape.order(.init(after: 0, at: nil, to: 110 - away, fadeOut: 0, fadeIn: 0))
        // The app reads 0.15 s ahead of what is heard.
        _ = Self.read(&tape, 0.15)
        for _ in 0..<(50 * 42) {
            let before = try #require(tape.position)
            heard += 0.02
            tape.keep(to: heard, ready: 0.15)
            _ = Self.read(&tape, 0.02)
            // Half a hundredth faster or slower at most: nobody hears it.
            #expect(abs(try #require(tape.position) - before - 0.02) < 0.000_11)
        }
        let position = try #require(tape.position)
        // It has read one piece more since it was told.
        #expect(abs(heard + 0.15 + 0.02 - position) <= FilmMusicTape.slack + 0.001)
        var other = tape
        tape.keep(to: position + 5, ready: 0)
        other.keep(to: nil, ready: 0)
        #expect(Self.read(&tape, 0.5).left == Self.read(&other, 0.5).left)
    }

    @Test("A cut that was lost with a changed output: soon it is where the film is, and a cut it never came to is forgotten")
    func strays() throws {
        var tape = FilmMusicTape(samples: Self.samples, pace: Self.pace), heard = 140.0
        tape.order(.init(after: 0, at: nil, to: 110, fadeOut: 0, fadeIn: 0))
        tape.order(.init(after: 0.3, at: 170, to: 130, fadeOut: 0, fadeIn: 0))
        for _ in 0..<60 {
            heard += 0.02
            tape.keep(to: heard, ready: 0.16)
            _ = Self.read(&tape, 0.02)
        }
        #expect(abs(try #require(tape.position) - heard - 0.16) < 0.05)
    }
}
