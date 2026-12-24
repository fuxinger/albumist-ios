import Foundation
import Testing
@testable import AlbumistMap

/// The band plays in whole bars and comes in on the picture, for a film of any length and however long the map loads on the way.
@Suite("Trip film: the music lands on the picture")
struct FilmMusicTests {
    struct Run {
        var music: FilmMusic
        /// How far beside its picture the goal began (seconds, later than it: positive); nil: never.
        var error: Double?
        var bars: [Int] = []
        var rates = 1.0...1.0
        /// The cuts as the app would hear of them, with the bar that played when it was told.
        var cuts: [(told: Int?, cut: FilmMusic.Cut)] = []
    }

    /// Plays towards a goal `target` film seconds away; the film stands still for `wait.seconds` when it is at `wait.at`.
    static func play(_ target: Double, wait: (at: Double, seconds: Double)? = nil, goal: FilmTune.Goal = .entrance, music: FilmMusic = FilmMusic(),
                     frame: Double = 1.0 / 60) -> Run {
        var run = Run(music: music), film = 0.0, real = 0.0, waited = 0.0, low = 1.0, high = 1.0
        while real < target + 60 {
            let waits = wait.map { film >= $0.at && waited < $0.seconds } ?? false, before = run.music.bar
            let step = run.music.advance(by: frame, to: goal, remaining: target - film, isWaiting: waits)
            if waits { waited += frame } else { film += frame }
            real += frame
            (low, high) = (min(low, run.music.rate), max(high, run.music.rate))
            if let cut = step.cut { run.cuts.append((before, cut)) }
            if let bar = run.music.bar, run.bars.last != bar { run.bars.append(bar) }
            if step.arrived {
                run.error = film - frame - target
                break
            }
        }
        run.rates = low...high
        return run
    }

    @Test("The entrance comes within a twentieth of a second of its picture, for any length")
    func anyLength() throws {
        for target in stride(from: 1.6, through: 62, by: 0.43) {
            let run = Self.play(target), error = try #require(run.error, "never at \(target) s")
            #expect(abs(error) < 0.05, "\(error) s beside it at \(target) s: \(run.bars)")
            #expect(run.rates.lowerBound > 0.97 && run.rates.upperBound < 1.03 && run.bars.last == 0)
        }
    }

    @Test("As in the draft: the quiet beginning, a breath, the band on „Toskana“ 20.9 s after the first picture")
    func draft() throws {
        let run = Self.play(20.9), first = try #require(run.bars.first)
        #expect(first <= -15 && Array(run.bars.suffix(4)) == [-3, -2, -1, 0] && run.cuts.count <= 2, "\(run.bars)")
    }

    @Test("While the map loads the quiet part goes on, and afterwards the entrance still lands", arguments: [0.4, 2.2, 4, 6, 15])
    func waits(seconds: Double) throws {
        for at in [0, 3, 9.5, 14.2, 17.55, 18.9, 20.1] {
            let run = Self.play(20.9, wait: (at, seconds)), error = try #require(run.error)
            #expect(abs(error) < 0.1, "\(error) s beside it, waited \(seconds) s at \(at) s: \(run.bars)")
            #expect(!run.bars.dropLast().contains { $0 >= 0 }, "the band plays before its time: \(run.bars)")
        }
    }

    @Test("From one entrance to the next the band plays on, becomes quiet and takes its breath, then comes in again")
    func again() throws {
        let first = Self.play(20.9).music
        for target in stride(from: 28.0, through: 130, by: 3.7) {
            let run = Self.play(target, music: first), error = try #require(run.error)
            #expect(abs(error) < 0.05, "\(error) s beside it at \(target) s")
            let quiet = run.bars.reversed().dropFirst().prefix { $0 < 0 }.count
            #expect((6...20).contains(quiet), "\(quiet) quiet bars before the entrance at \(target) s: \(run.bars)")
        }
    }

    @Test("The last chord falls on the closing titles, out of whatever plays")
    func chord() throws {
        for music in [Self.play(20.9).music, Self.play(8).music, FilmMusic()] {
            for target in stride(from: 12.0, through: 80, by: 5.3) {
                let run = Self.play(target, goal: .chord, music: music), error = try #require(run.error)
                #expect(abs(error) < 0.06 && Array(run.bars.suffix(5)) == [23, 24, 25, 26, 27], "\(error) s, \(run.bars)")
            }
        }
    }

    @Test("It is cut only where a bar begins or on one of its beats, by a seam that is on the list, and the app hears of it in time")
    func seams() {
        for target in stride(from: 4.0, through: 150, by: 7.3) {
            let run = Self.play(target, wait: (target / 2, 3))
            for (index, one) in run.cuts.enumerated() {
                guard let at = one.cut.at, let told = one.told else {
                    #expect(index == 0, "silence in the middle")
                    continue
                }
                let isLast = index == run.cuts.count - 1 && one.cut.to == FilmTune.time(0)
                #expect(isLast || abs(at - FilmTune.time(told + 1)) < 1e-6, "leaves bar \(told) in the middle")
                #expect(isLast || FilmTune.steps(before: told + 1, to: .entrance).contains { FilmTune.time($0.bar, beat: $0.beat) == one.cut.to })
                #expect(one.cut.after > 0.1 && one.cut.after <= FilmMusic.ahead + 0.01 || isLast, "told \(one.cut.after) s before")
            }
        }
    }

    @Test("Without a goal the band goes round, a silence ends with its last bars, and it is over when the recording is")
    func ends() {
        var music = Self.play(6).music
        for _ in 0..<(60 * 60) { _ = music.advance(by: 1.0 / 60, to: nil, remaining: 0) }
        #expect(music.bar.map { (0..<18).contains($0) } == true)
        let cut = music.jump(to: FilmTune.ending)
        #expect(cut.to == FilmTune.time(23) && abs(FilmTune.time(27) - FilmTune.time(23) - 5.92) < 0.02)
        for _ in 0..<(60 * 16) { _ = music.advance(by: 1.0 / 60, to: nil, remaining: 0) }
        #expect(music.isOver)
    }

    @Test("Thirty pictures a second and single long hitches change nothing")
    func slowScreen() throws {
        #expect(abs(try #require(Self.play(33.3, frame: 1.0 / 30).error)) < 0.06)
        #expect(abs(try #require(Self.play(33.3, frame: 1.0 / 12).error)) < 0.12)
    }

    @Test("The way is found fast enough to look for it at every bar")
    func fast() {
        _ = Self.play(5)
        let clock = ContinuousClock(), took = clock.measure { _ = Self.play(120) }
        #expect(took < .seconds(1), "\(took) for two minutes")
    }
}
