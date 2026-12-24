import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The app has twenty players: every sound of a film finds one, and no player is taken away from a sound that still plays.
@Suite("Trip film: which player plays which sound")
struct FilmSoundDeskTests {
    /// How long the app's strokes are (seconds, rounded up).
    static func length(_ source: FilmSoundCue.Source) -> Double? {
        guard case .clip(let sound) = source else { return 6 }
        return switch sound {
        case .car1, .car2, .car3, .car4, .car5: 8.5
        case .villageBell: 9.4
        case .rumble, .debris, .wings: 3.2
        case .whoosh: 2.5
        case .letter: 0.16
        case .pop1, .pop2, .card1, .card2, .card3, .card4: 0.6
        default: 1.8
        }
    }

    /// What the players do while a film plays, checked at every picture.
    struct Players {
        struct Sound {
            var cue: FilmSoundCue
            var volume: Double
            var since: Double
        }

        var plays: [Int: Sound] = [:]
        var desk = FilmSoundDesk()
        var faults: [String] = []
        var most = 0

        mutating func take(_ orders: FilmSoundConductor.Orders, _ cue: (FilmSoundCue.ID) -> FilmSoundCue?, now: Double) {
            for command in desk.commands(for: orders, cues: orders.gains.keys.sorted().compactMap(cue), now: now, length: FilmSoundDeskTests.length) {
                switch command {
                case .begin(let player, let cue, let volume):
                    if let one = plays[player] { faults.append("\(cue.source) cuts \(one.cue.source) off") }
                    if (player < FilmSoundDesk.beds) != (cue.end != nil) || !(0..<FilmSoundDesk.players).contains(player) { faults.append("player \(player)") }
                    plays[player] = Sound(cue: cue, volume: volume, since: now)
                case .volume(let player, let volume):
                    if plays[player] == nil { faults.append("volume of nothing") }
                    plays[player]?.volume = volume
                case .end(let player):
                    if let one = plays[player], one.cue.end == nil, now - one.since < FilmSoundDeskTests.length(one.cue.source) ?? 0 {
                        faults.append("\(one.cue.source) ends early")
                    }
                    plays[player] = nil
                }
            }
            most = max(most, plays.count)
            for (_, one) in plays where abs((orders.gains[one.cue.id] ?? 0) - one.volume) > 2e-4 { faults.append("\(one.cue.source) at \(one.volume)") }
        }
    }

    @Test("A whole film: every sound has its player, as loud as it should be, until it is over", arguments: [true, false])
    func whole(album: Bool) {
        var show = FilmSoundConductorTests.Show(FilmSoundScoreTests.film(), album: album, own: [1: 6]), players = Players()
        while !show.playback.isFinished, show.now < 400 {
            show.frame()
            players.take(show.last, show.conductor.score.cue, now: show.now)
        }
        #expect(players.faults.isEmpty, "\(players.faults.prefix(5))")
        #expect(players.desk.leftOut == 0 && players.desk.sounds == show.began.count && players.most <= 16, "\(players.most) at once")
    }

    @Test("After the sound was off, a place goes on where the film is; a page that turned meanwhile is not heard")
    func clears() throws {
        var show = FilmSoundConductorTests.Show(FilmSoundScoreTests.film()), players = Players()
        let visit = try #require(show.flight.visits.first)
        while show.playback.time < visit.open + 0.05 {
            show.frame()
            players.take(show.last, show.conductor.score.cue, now: show.now)
        }
        #expect(players.plays.values.contains { $0.cue.end == nil })
        (players.desk, players.plays) = ({ var desk = players.desk; desk.clear(); return desk }(), [:])
        show.frame()
        players.take(show.last, show.conductor.score.cue, now: show.now)
        #expect(!players.plays.isEmpty && players.plays.values.allSatisfy { $0.cue.end != nil } && players.faults.isEmpty)
    }

    @Test("More beds than players: the rest is left out and counted once; what the app has no recording of is not begun")
    func full() {
        let cues = (0..<11).map { FilmSoundCue(id: $0, source: $0 == 10 ? .own(stop: 1) : .clip(.waves), group: .places, start: 0, end: 9, level: -30) }
        var orders = FilmSoundConductor.Orders(), desk = FilmSoundDesk()
        for cue in cues { orders.gains[cue.id] = 0.5 }
        for frame in 0..<3 {
            let commands = desk.commands(for: orders, cues: Array(cues.reversed()), now: Double(frame)) { if case .own = $0 { nil } else { 20 } }
            #expect(commands.count == (frame == 0 ? 8 : 0))
        }
        #expect(desk.sounds == 8 && desk.leftOut == 2)
    }

    @Test("Wireless headphones: every sound is decided for the picture that is shown when it is heard")
    func ahead() {
        let moment = FilmSoundConductor.Moment(now: 5, album: 2, film: 0).ahead(by: 0.2)
        #expect(moment.album == 2.2 && moment.film == 0 && moment.now == 5)
        #expect(FilmSoundConductor.Moment(now: 5, film: 3).ahead(by: 0.2).film == 3.2)
    }
}
