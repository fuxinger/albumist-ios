import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The film's sounds sit where they sat in the film Fuchs heard and took („Ja für resevideo“, 24.12.2026): the times and levels below are read
/// off that draft's sound (`5-ganzer-film-mit-geraeuschen.mp4`), not off this code.
@Suite("Trip film: the sound plan is the accepted draft's")
struct FilmSoundScoreTests {
    /// The recorded trip as it was flown there: two places passed with a postcard, the great landing last.
    static func film(calm: Bool = false, stops: [TripFlight.Stop] = FilmFingerprint.tuscany, album: Bool = true, passing: Set<Int> = [2, 4],
                     roads: [[GeoCoordinate]]? = nil) -> TripFlight {
        let ways = roads ?? zip(stops, stops.dropFirst()).map { road($0.0.coordinate, $0.1.coordinate) }
        return TripFlight(stops: stops, home: nil, lens: AppleMap.pro, calm: calm, bloom: .tightBeats, opening: album ? .album : .signature,
                          ending: album ? .album : .lightRun, titles: AppleMap.pro.height * 0.62, legLines: true,
                          highlight: stops.count > 5 ? 5 : nil, lineupPhotos: true, ride: true, passing: stops.count > 4 ? passing : [],
                          combined: true, roads: ways, edition: .journey)
    }

    /// A road with a bend between two places.
    static func road(_ a: GeoCoordinate, _ b: GeoCoordinate) -> [GeoCoordinate] {
        (0...20).map { step in
            let share = Double(step) / 20, bend = sin(share * .pi) * 0.01
            return GeoCoordinate(latitude: a.latitude + (b.latitude - a.latitude) * share + bend, longitude: a.longitude + (b.longitude - a.longitude) * share)
        }
    }

    static let motifs: [[FilmMotif]] = [[.green, .church], [.green], [.green], [.city, .church], [.green], [.city]]

    static func stops(_ flight: TripFlight, own: [Int: Double] = [:]) -> [FilmSoundScore.Stop] {
        flight.stops.enumerated().map { index, stop in
            let motifs = motifs[index % motifs.count]
            let scene = FilmSoundScene(coordinate: stop.coordinate, altitude: stop.height, taken: FilmSoundPlaceTests.date(9, 9.5, day: 12 + index),
                                       motifs: Dictionary(uniqueKeysWithValues: motifs.map { ($0, 0.6) }))
            return FilmSoundScore.Stop(scene: scene, photos: 3, own: own[index])
        }
    }

    static let long = FilmSoundScore.Album(score: TravelBookScore(version: .long, leaves: 3),
                                           pages: [nil, nil, FilmSoundScene(coordinate: FilmSoundPlaceTests.hamburg, motifs: [.sea: 1])], prints: 4, letters: 7)

    static func score(_ flight: TripFlight, album: FilmSoundScore.Album? = long, own: [Int: Double] = [:]) -> FilmSoundScore {
        FilmSoundScore(flight: flight, stops: stops(flight, own: own), album: flight.opening == .album ? album : nil)
    }

    static func starts(_ score: FilmSoundScore, _ sounds: Set<FilmSound>, _ clock: FilmSoundCue.Clock = .film) -> [FilmSoundCue] {
        score.cues.filter { cue in
            if case .clip(let sound) = cue.source { return sounds.contains(sound) && cue.clock == clock }
            return false
        }.sorted { $0.start < $1.start }
    }

    @Test("The album: hand, cover, three leaves, the land that rises, its photos and letters, the dive")
    func album() {
        let score = Self.score(Self.film())
        func check(_ sounds: Set<FilmSound>, at times: [Double], level: Double, within: Double = 0.1) {
            let found = Self.starts(score, sounds, .album)
            #expect(found.count == times.count, "\(sounds): \(found.map(\.start))")
            for (cue, time) in zip(found, times) { #expect(abs(cue.start - time) <= within && cue.level == level, "\(sounds) at \(cue.start), draft \(time)") }
        }
        check([.hand], at: [1.75], level: -36)
        check([.coverOpens], at: [2.15], level: -29)
        check([.coverLies], at: [3.02], level: -19)
        check([.rustle1, .rustle2, .rustle3], at: [5.5, 10.56, 15.6], level: -31)
        check([.page1, .page2, .page3], at: [5.7, 10.76, 15.8], level: -20, within: 0.13)
        check([.rumble], at: [17.35], level: -23)
        check([.debris], at: [17.45], level: -30)
        check([.creak], at: [17.6], level: -28)
        check([.pop1, .pop2], at: [19.02, 19.37, 19.92, 20.22], level: -27, within: 0.2)
        check([.letter], at: (0..<7).map { 20.76 + Double($0) * 0.085 }, level: -27)
        check([.whoosh], at: [23.2], level: -25)
        check([.waves], at: [8.4], level: -33, within: 0.4)
        #expect(score.moments.first == FilmSoundScore.Moment(clock: .album, time: 17.6 + 3.3, goal: .entrance), "the band comes in at 20.9 s")
    }

    @Test("The first stop, the drive on, and the end sit where the draft has them")
    func film() throws {
        let flight = Self.film(), score = Self.score(flight), farewell = try #require(flight.farewell)
        let cards = Self.starts(score, [.card1, .card2, .card3, .card4]).map(\.start)
        // The draft's film second is its video's second less 25.5 s (the album).
        for (found, draft) in zip(cards, [26.85, 28.3, 28.5]) { #expect(abs(found - (draft - 25.5)) < 0.15, "card at \(found), draft \(draft - 25.5)") }
        let cabin = try #require(Self.starts(score, [.cabin]).first), end = try #require(cabin.end)
        #expect(abs(cabin.start - (34.4 - 25.5)) < 0.2 && abs(end - (41.2 - 25.5)) < 0.3 && cabin.level == -34, "\(cabin.start) ... \(end)")
        // Its farewell began at 107.3 s of the video.
        let close: [(sound: FilmSound, video: Double)] = [(.hand, 112.0), (.coverCloses, 112.3), (.coverShuts, 113.17), (.papers1, 115.1),
                                                          (.papers2, 116.1), (.papers3, 116.9), (.wings, 116.3), (.doves, 117.9)]
        for ((sound, video), level) in zip(close, [-37.0, -23, -17, -29, -23, -27, -25, -29]) {
            let cue = try #require(Self.starts(score, [sound]).last)
            #expect(abs(cue.start - farewell - (video - 107.3)) < 0.1 && cue.level == level, "\(sound) at \(cue.start - farewell)")
        }
        // The favourite photos that come back: the film has five of them, the draft had six.
        let landings = Self.starts(score, [.pop2]).suffix(flight.editorialFinale.selectedStops.count)
        #expect(landings.count == 5 && abs((landings.first?.start ?? 0) - farewell - 13.12) < 0.05)
        let closing = try #require(score.closing), silence = try #require(score.silence)
        #expect(abs(closing + 5.92 - farewell - (121.2 - 107.3)) < 0.1, "the last chord")
        #expect(silence < closing && FilmSoundCue.level(score.filmMusic, at: (silence + closing) / 2) <= -50, "quiet while the album falls shut")
        #expect(farewell + TravelBookFarewell.closes.upperBound - 0.2 < silence)
    }

    @Test("The band comes in a second time with the name of the trip's great place")
    func greatPlace() throws {
        let flight = Self.film(), score = Self.score(flight), great = try #require(flight.highlight)
        let film = score.moments.filter { $0.clock == .film }
        #expect(film.count == 1 && film[0].goal == .entrance && abs(film[0].time - flight.visits[great].arrival - 0.55) < 0.01)
        #expect(FilmSoundCue.level(score.filmMusic, at: film[0].time) == -7 && FilmSoundCue.level(score.filmMusic, at: flight.visits[0].full) < -15)
    }

    @Test("Cars only where the film follows a road; elsewhere only air, and a jump over a long way has no engine")
    func ways() {
        let straight = Self.film(roads: []), score = Self.score(straight)
        #expect(Self.starts(score, [.cabin, .car1, .car2, .car3, .car4, .car5]).isEmpty && !Self.starts(score, [.wind]).isEmpty)
        let far = FilmFingerprint.tuscany.prefix(2) + [TripFlight.Stop(coordinate: GeoCoordinate(latitude: 40.7, longitude: -74))]
        let flown = Self.film(stops: Array(far), roads: []), sound = Self.score(flown)
        #expect(!flown.jumps.isEmpty && Self.starts(sound, [.cabin]).isEmpty && Self.starts(sound, [.whoosh]).count >= 2)
    }

    @Test("The user's own recording is heard instead of the typical sound, a short one over it")
    func own() throws {
        let flight = Self.film(), score = Self.score(flight, own: [0: 12, 1: 3])
        func cues(_ stop: Int) -> [FilmSoundCue] {
            let window = FilmSoundScore.window(flight.visits[stop])
            return score.cues.filter { $0.group == .places && $0.clock == .film && $0.start >= window.lowerBound - 0.01 && $0.start < window.upperBound }
        }
        #expect(cues(0).count == 1 && cues(0).first?.source == .own(stop: 0) && cues(0).first?.level == FilmSoundScore.ownLevel)
        let second = cues(1), recording = try #require(second.first { $0.source == .own(stop: 1) })
        #expect(second.count >= 2 && abs((recording.end ?? 0) - recording.start - 3) < 1e-9)
        let typical = try #require(FilmSoundScore.atmospheres(Self.stops(flight))[1].beds.first?.level)
        #expect(second.contains { $0.source != .own(stop: 1) && $0.level == typical - 6 })
        #expect(!Self.score(flight, own: [0: 0.8]).cues.contains { $0.source == .own(stop: 0) })
    }

    @Test("With Reduce Motion the film has its places and photos, no flights and no album")
    func calm() {
        let flight = Self.film(calm: true), score = Self.score(flight)
        #expect(Self.starts(score, [.whoosh, .cabin, .coverShuts, .papers2]).isEmpty && !score.cues.isEmpty && score.closing == nil)
        #expect(score.cues.allSatisfy { $0.clock == .film } && score.moments.last?.goal == .chord)
        #expect(score.moments.last.map { $0.time <= flight.duration && $0.time > flight.endCardTime } == true)
    }

    @Test("The short album is quicker and has no pages of other trips")
    func short() {
        let book = TravelBookScore(version: .short, leaves: 3)
        let sea = FilmSoundScene(coordinate: FilmSoundPlaceTests.hamburg, motifs: [.sea: 1])
        let score = Self.score(Self.film(), album: .init(score: book, pages: [sea], prints: 3, letters: 5)), own = score.cues.filter { $0.clock == .album }
        #expect(!own.contains { $0.group == .memory } && own.allSatisfy { $0.start < book.end })
        #expect(score.moments.first.map { $0.time > 5 && $0.time < book.cut } == true)
    }

    @Test("Trips of one to thirty places, each with and without the album: every sound inside its film, never two entrances close together",
          arguments: [1, 2, 3, 6, 14, 30])
    func lengths(count: Int) {
        let base = FilmFingerprint.tuscany
        let stops = (0..<count).map { index in
            var stop = base[index % base.count]
            stop.coordinate.latitude += Double(index / base.count) * 0.6
            return stop
        }
        for album in [true, false] {
            let flight = Self.film(stops: stops, album: album, passing: [2, 4]), score = Self.score(flight)
            #expect(Set(score.cues.map(\.id)).count == score.cues.count)
            for cue in score.cues {
                let end = cue.clock == .film ? flight.duration : score.cut + 2
                #expect(cue.start >= 0 && cue.start < end && (cue.end ?? .infinity) > cue.start && cue.level <= -17 && abs(cue.pan) <= 1, "\(cue)")
            }
            let times = score.moments.map { $0.clock == .album ? $0.time - score.cut : $0.time }
            let entrances = score.moments.count { $0.goal == .entrance }
            #expect(zip(times.prefix(entrances), times.prefix(entrances).dropFirst()).allSatisfy { $1 - $0 >= FilmSoundScore.nearest }, "\(times)")
            #expect(times == times.sorted() && (count < 2 || times.count == entrances || times[entrances] - times[entrances - 1] > 8), "\(times)")
            #expect(!times.isEmpty && zip(times, times.dropFirst()).allSatisfy { $1 - $0 < 130 }, "\(times)")
            for points in [score.filmMusic, score.albumMusic] { #expect(zip(points, points.dropFirst()).allSatisfy { $0.time < $1.time }) }
        }
    }

    @Test("A trip without photos and one without places make no card sound and do not fail")
    func empty() {
        let flight = Self.film(), bare = flight.stops.map { FilmSoundScore.Stop(scene: FilmSoundScene(coordinate: $0.coordinate), photos: 0) }
        #expect(Self.starts(FilmSoundScore(flight: flight, stops: bare), [.card1, .card2, .card3, .card4]).isEmpty)
        let none = TripFlight(stops: [], home: nil, lens: AppleMap.pro, edition: .journey)
        #expect(FilmSoundScore(flight: none, stops: []).cues.isEmpty)
    }
}
