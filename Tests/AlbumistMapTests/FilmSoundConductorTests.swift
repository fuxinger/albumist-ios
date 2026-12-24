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

        init(_ flight: TripFlight, album: Bool = true, own: [Int: Double] = [:]) {
            self.flight = flight
            score = FilmSoundScoreTests.score(flight, album: album ? FilmSoundScoreTests.long : nil, own: own)
            self.album = album ? TravelBookClock(score: FilmSoundScoreTests.long.score) : nil
            playback = FilmPlayback(flight)
            conductor = FilmSoundConductor(score)
        }

        var isUnderAlbum: Bool { album.map { !$0.isAtCut } ?? false }

        mutating func frame(drawn: Bool = true, landReady: Bool = true, seconds: Double = 1.0 / 60) {
            now += seconds
            let before = album?.time, film = playback.time
            let held = album.map { !$0.isAtCut || !playback.isLoaded } ?? false
            _ = playback.frame(at: now, drawn: drawn, isHeld: held)
            album?.advance(to: now, ready: playback.isLoaded, landReady: landReady)
            let isOver = album?.isOver ?? true, stands = isOver ? playback.time == film && !playback.isFinished : album?.time == before
            let moment = FilmSoundConductor.Moment(now: now, album: isOver ? nil : album?.time, film: playback.time, isWaiting: stands,
                                                   isSkipped: album?.skipped != nil, isHurried: playback.timeline.isHurried, isFinished: playback.isFinished)
            last = conductor.advance(moment)
            for id in last.starts {
                if began[id] != nil { twice.append(id) }
                began[id] = (now, score.cues[id].clock == .album ? album?.time ?? 0 : playback.time)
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
        var late: Double { began.map { $0.value.clock - score.cues[$0.key].start }.max() ?? 0 }
        var bar: Int? { conductor.music.bar }
    }

    /// Runs until the band comes in and tells how far the picture is from its moment.
    static func untilEntrance(_ show: inout Show, moment: FilmSoundScore.Moment, drawn: (Double) -> Bool = { _ in true }, landReady: (Double) -> Bool = { _ in true }) -> Double? {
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
        let first = try #require(Self.untilEntrance(&show, moment: show.score.moments[0])), second = try #require(Self.untilEntrance(&show, moment: show.score.moments[1]))
        #expect(abs(first) < 0.06 && abs(second) < 0.06, "\(first) s, \(second) s beside the picture")
        show.finish()
        #expect(show.twice.isEmpty && show.late < 0.05 && show.began.count == show.score.cues.count, "\(show.began.count) of \(show.score.cues.count)")
        // The last chord has just come with the title.
        #expect((show.bar ?? 0) >= 26)
        show.run(2)
        #expect(show.last.gains.allSatisfy { id, gain in show.score.cues[id].end == nil || gain == 0 }, "a bed under the finished film")
    }

    @Test("While the map loads the place goes on sounding, nothing begins early, and the band still meets its picture")
    func waits() throws {
        var show = Show(FilmSoundScoreTests.film())
        // The country comes 3 s late, the map 5 s, and later views draw slowly.
        let first = try #require(Self.untilEntrance(&show, moment: show.score.moments[0], drawn: { $0 > 30 }, landReady: { $0 > 18.7 }))
        #expect(abs(first) < 0.12, "\(first) s beside „Toskana“")
        while show.isUnderAlbum || show.album?.isOver == false { show.frame(drawn: show.now > 30) }
        #expect(show.last.gains.contains { id, gain in show.score.cues[id].clock == .film && gain > 0 })
        let reveal = try #require(show.flight.reveals.first { $0 > 1 })
        while show.playback.time < reveal, show.now < 200 { show.frame(drawn: show.playback.time < reveal - 1) }
        let began = show.began.count
        show.run(3, drawn: false)
        #expect(show.playback.time == reveal && show.began.count == began && show.last.gains.values.contains { $0 > 0 }, "silence while it waits")
        let second = try #require(Self.untilEntrance(&show, moment: show.score.moments[1]))
        #expect(abs(second) < 0.06, "\(second) s beside the great place")
        #expect(show.twice.isEmpty && show.late < 0.1)
    }

    @Test("Skipped: the album's sounds fade in a third of a second, none of the rest is made up for, and the band comes in with the first place", arguments: [0.8, 3.4, 9.0, 16.0, 20.0])
    func skips(at: Double) throws {
        var show = Show(FilmSoundScoreTests.film())
        show.run(at)
        let before = Set(show.began.keys)
        show.album?.skip()
        show.run(0.5)
        #expect(show.last.gains.allSatisfy { id, gain in show.score.cues[id].clock == .film || gain == 0 })
        #expect(Set(show.began.keys).subtracting(before).count <= 2)
        while show.playback.time < 2, show.now < 60 { show.frame() }
        #expect(show.bar.map { (0..<18).contains($0) } == true, "bar \(show.bar ?? -99)")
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
        #expect(show.loudest <= pow(10, (-17 - FilmSound.level) / 20) + 1e-9)
        #expect(show.began.keys.contains { show.score.cues[$0].source == .own(stop: 0) })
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
