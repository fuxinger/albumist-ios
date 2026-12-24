import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The sound follows the film's own clocks picture by picture: the real album clock and the real film clock, with a map that takes its time.
@Suite("Trip film: the sound stays with the picture")
struct FilmSoundConductorTests {
    /// One showing of the film as the app plays it.
    struct Show {
        let flight: TripFlight
        let score: FilmSoundScore
        var album: TravelBookClock?
        var playback: FilmPlayback
        var conductor: FilmSoundConductor
        var now = 0.0
        /// When each sound began: the screen's time, and its own clock's.
        var began: [FilmSoundCue.ID: (now: Double, clock: Double)] = [:]
        var twice: [FilmSoundCue.ID] = []
        /// When the band came in: the screen's time and how far the picture was from it.
        var entrances: [Double] = []
        var loudest = 0.0
        var last = FilmSoundConductor.Orders()

        /// A tap skips the album while the film is not worked out yet.
        var conductorSkips = false

        /// `joins`: the film is worked out only later (the test lets it join).
        init(_ flight: TripFlight, album: Bool = true, own: [Int: Double] = [:], joins: Double? = nil) {
            self.flight = flight
            score = FilmSoundScoreTests.score(flight, album: album ? FilmSoundScoreTests.long : nil, own: own)
            self.album = album ? TravelBookClock(score: FilmSoundScoreTests.long.score) : nil
            playback = FilmPlayback(flight)
            conductor = FilmSoundConductor(joins == nil ? score : FilmSoundScore(album: FilmSoundScoreTests.long))
        }

        var isUnderAlbum: Bool { album.map { !$0.isAtCut } ?? false }

        mutating func frame(drawn: Bool = true, landReady: Bool = true, seconds: Double = 1.0 / 60) {
            now += seconds
            let before = album?.time, film = playback.time
            let held = album.map { !$0.isAtCut || !playback.isLoaded } ?? false
            _ = playback.frame(at: now, drawn: drawn, isHeld: held)
            album?.advance(to: now, ready: playback.isLoaded, landReady: landReady)
            let isOver = album?.isOver ?? true, stands = isOver ? playback.time == film && !playback.isFinished : album?.time == before
            let isSkipped = album?.skipped != nil || conductorSkips
            let moment = FilmSoundConductor.Moment(now: now, album: isOver ? nil : album?.time, film: playback.time, isWaiting: stands, isSkipped: isSkipped,
                                                   isHurried: playback.timeline.isHurried, isFinished: playback.isFinished)
            last = conductor.advance(moment)
            for cue in last.starts {
                if began[cue.id] != nil { twice.append(cue.id) }
                began[cue.id] = (now, cue.clock == .album ? album?.time ?? 0 : playback.time)
            }
            loudest = max(loudest, last.gains.values.max() ?? 0)
        }

        mutating func run(_ seconds: Double, drawn: Bool = true, landReady: Bool = true) {
            for _ in 0..<Int(seconds * 60) { frame(drawn: drawn, landReady: landReady) }
        }

        /// To the end; `slow`: the map draws each view this late.
        mutating func finish(limit: Double = 400) {
            while !playback.isFinished, now < limit { frame() }
        }

        /// How far each sound began from its place on its clock.
        var late: Double { began.map { $0.value.clock - cue($0.key).start }.max() ?? 0 }
        func cue(_ id: FilmSoundCue.ID) -> FilmSoundCue { conductor.score.cue(id) ?? score.cues[0] }
        var bar: Int? { conductor.music.bar }
    }

    /// Runs until the band comes in and tells how far the picture is from its moment.
    static func untilEntrance(_ show: inout Show, moment: FilmSoundScore.Moment, drawn: (Double) -> Bool = { _ in true },
                              landReady: (Double) -> Bool = { _ in true }) -> Double? {
        while show.now < 400 {
            let before = show.bar
            show.frame(drawn: drawn(show.now), landReady: landReady(show.now))
            if let before, before < 0 || before >= 23, show.bar == 0 {
                return (moment.clock == .album ? show.album?.time ?? 0 : show.playback.time) - moment.time
            }
        }
        return nil
    }

    @Test("Played through: every sound begins once, with its picture, and the end is quiet")
    func whole() throws {
        var show = Show(FilmSoundScoreTests.film())
        let first = try #require(Self.untilEntrance(&show, moment: show.score.moments[0]))
        let second = try #require(Self.untilEntrance(&show, moment: show.score.moments[1]))
        #expect(abs(first) < 0.06 && abs(second) < 0.06, "\(first) s, \(second) s beside the picture")
        show.finish()
        #expect(show.twice.isEmpty && show.late < 0.05 && show.began.count == show.score.cues.count, "\(show.began.count) of \(show.score.cues.count)")
        // The last chord has just come with the title.
        #expect((show.bar ?? 0) >= 26)
        show.run(2)
        #expect(show.last.gains.allSatisfy { id, gain in show.cue(id).end == nil || gain == 0 }, "a bed under the finished film")
    }

    @Test("While the map loads the place goes on sounding, nothing begins early, and the band still meets its picture")
    func waits() throws {
        var show = Show(FilmSoundScoreTests.film())
        // The country comes 3 s late, the map 5 s, and later views draw slowly.
        let first = try #require(Self.untilEntrance(&show, moment: show.score.moments[0], drawn: { $0 > 30 }, landReady: { $0 > 18.7 }))
        #expect(abs(first) < 0.12, "\(first) s beside „Toskana“")
        while show.isUnderAlbum || show.album?.isOver == false { show.frame(drawn: show.now > 30) }
        #expect(show.last.gains.contains { id, gain in show.cue(id).clock == .film && gain > 0 })
        let reveal = try #require(show.flight.reveals.first { $0 > 1 })
        while show.playback.time < reveal, show.now < 200 { show.frame(drawn: show.playback.time < reveal - 1) }
        let began = show.began.count
        show.run(3, drawn: false)
        #expect(show.playback.time == reveal && show.began.count == began && show.last.gains.values.contains { $0 > 0 }, "silence while it waits")
        let second = try #require(Self.untilEntrance(&show, moment: show.score.moments[1]))
        #expect(abs(second) < 0.06, "\(second) s beside the great place")
        #expect(show.twice.isEmpty && show.late < 0.1)
    }

    @Test("Skipped: the album's sounds fade in a third of a second, none of the rest is made up for, and the band comes in with the first place",
          arguments: [0.8, 3.4, 9.0, 16.0, 20.0])
    func skips(at: Double) throws {
        var show = Show(FilmSoundScoreTests.film())
        show.run(at)
        let before = Set(show.began.keys)
        show.album?.skip()
        show.run(0.5)
        #expect(show.last.gains.allSatisfy { id, gain in show.cue(id).clock == .film || gain == 0 })
        #expect(Set(show.began.keys).subtracting(before).count <= 2)
        while show.playback.time < 2, show.now < 60 { show.frame() }
        #expect(show.bar.map { (0..<18).contains($0) } == true, "bar \(show.bar ?? -99)")
        show.finish()
        #expect(show.twice.isEmpty)
    }

    @Test("The film joins its album later, as in the app: nothing sounds twice, and the band meets the same pictures", arguments: [0.5, 6.0, 22.0])
    func joins(after seconds: Double) throws {
        let flight = FilmSoundScoreTests.film(), stops = FilmSoundScoreTests.stops(flight)
        var show = Show(flight, joins: seconds)
        while show.now < seconds { show.frame() }
        show.conductor.join(flight, stops: stops)
        #expect(show.conductor.score == show.score, "the same plan as at once")
        show.finish()
        #expect(show.twice.isEmpty && show.late < 0.05 && show.began.count == show.score.cues.count)
        #expect((show.bar ?? 0) >= 26)
    }

    @Test("Skipped before the film is worked out: the quiet part goes on, and the band still waits for the first place")
    func skipsEarly() throws {
        let flight = FilmSoundScoreTests.film()
        var show = Show(flight, joins: 12)
        show.run(3)
        show.conductorSkips = true
        for _ in 0..<(9 * 60) { show.frame() }
        #expect(show.bar.map { $0 < 0 } == true, "the band came in under nothing, bar \(show.bar ?? -99)")
        show.conductor.join(flight, stops: FilmSoundScoreTests.stops(flight))
        show.album?.skip()
        while show.playback.time < 2, show.now < 60 { show.frame() }
        #expect(show.bar.map { (0..<18).contains($0) } == true, "bar \(show.bar ?? -99)")
    }

    @Test("A stop's own recording joins until the film is there, never after")
    func hears() throws {
        let flight = FilmSoundScoreTests.film()
        var show = Show(flight)
        show.run(27)
        let isIn = show.conductor.hear(own: 9, atStop: 1), isLate = show.conductor.hear(own: 9, atStop: 0)
        #expect(isIn && !isLate)
        #expect(show.conductor.score.cues.contains { $0.source == .own(stop: 1) } && !show.conductor.score.cues.contains { $0.source == .own(stop: 0) })
        #expect(Set(show.conductor.score.cues.map(\.id)).count == show.conductor.score.cues.count)
        let unknown = show.conductor.hear(own: 9, atStop: 99)
        #expect(!unknown)
        show.finish()
        #expect(show.twice.isEmpty)
    }

    @Test("Paused nothing moves, and the time counts for nothing")
    func pauses() {
        var show = Show(FilmSoundScoreTests.film())
        show.run(30)
        let bar = show.conductor.music.position, began = show.began.count
        show.playback.pause(at: show.now)
        show.conductor.pause()
        show.now += 90
        show.playback.resume(at: show.now)
        show.frame()
        #expect(show.conductor.music.position.map { abs($0 - (bar ?? 0)) < 0.05 } == true && show.began.count - began <= 1)
        show.finish(limit: 600)
        #expect(show.twice.isEmpty && show.late < 0.05)
    }

    @Test("A tap at the end: the closing sounds fade and the last chord comes with the title")
    func hurries() throws {
        var show = Show(FilmSoundScoreTests.film())
        let farewell = try #require(show.flight.farewell)
        while show.playback.time < farewell + 3, show.now < 300 { show.frame() }
        show.playback.hurry()
        let began = show.began.count
        while !show.playback.isFinished, show.now < 400 { show.frame() }
        #expect(show.began.count - began <= 3, "\(show.began.count - began) sounds in one second")
        #expect(show.bar == 27 && show.last.musicGain > 0.3)
    }

    @Test("A film without the album, a calm one, one place, a night flight: each has its sound to the end")
    func others() throws {
        let one = Array(FilmFingerprint.tuscany.prefix(1))
        for flight in [FilmSoundScoreTests.film(album: false), FilmSoundScoreTests.film(calm: true), FilmSoundScoreTests.film(stops: one)] {
            var show = Show(flight, album: flight.opening == .album)
            show.finish()
            #expect(show.playback.isFinished && show.twice.isEmpty && show.late < 0.1)
            #expect((show.bar ?? 0) >= 26, "bar \(show.bar ?? -99) at the end")
        }
    }

    @Test("Nothing is louder than the draft's loudest sound, the cover that falls shut")
    func levels() {
        var show = Show(FilmSoundScoreTests.film(), own: [0: 9])
        show.finish()
        #expect(show.loudest <= 1 + 1e-9 && show.loudest > 0.9)
        #expect(show.began.keys.contains { show.cue($0).source == .own(stop: 0) })
    }

    @Test("A hitch of half a second leaves out what is too late and doubles nothing")
    func hitch() {
        var show = Show(FilmSoundScoreTests.film())
        show.run(18)
        show.frame(seconds: 0.5)
        show.finish()
        #expect(show.twice.isEmpty && show.late <= FilmSoundConductor.latest)
    }

    @Test("Shown again, all of it plays again")
    func again() {
        var first = Show(FilmSoundScoreTests.film())
        first.finish()
        var second = Show(FilmSoundScoreTests.film())
        second.finish()
        #expect(first.began.count == second.began.count && first.conductor.music.cuts == second.conductor.music.cuts)
    }

    @Test("Around it: the user's music goes on, a call and unplugged headphones stop the film, with the sound off they change nothing")
    func rules() {
        #expect(FilmSoundRules.reaction(to: .otherMusic(plays: true), isOn: true) == .musicOff)
        #expect(FilmSoundRules.reaction(to: .otherMusic(plays: false), isOn: true) == .musicOn)
        #expect(FilmSoundRules.reaction(to: .headphonesUnplugged, isOn: true) == .pauseFilm)
        #expect(FilmSoundRules.reaction(to: .headphonesUnplugged, isOn: false) == .nothing)
        #expect(FilmSoundRules.reaction(to: .interrupted, isOn: true) == .pauseFilm && FilmSoundRules.reaction(to: .leftApp, isOn: false) == .pauseFilm)
    }
}
