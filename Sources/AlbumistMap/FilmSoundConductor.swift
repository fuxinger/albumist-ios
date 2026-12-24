import Foundation

/// Turns the film's clocks into sound, picture by picture (`FilmSoundScore`, `FilmMusic`): the app calls `advance` with every frame and does what
/// it says. The sound has no clock of its own, so it can never run away from the picture: while the film waits for the map a place goes on
/// sounding, what was skipped is not heard, and nothing sounds twice.
public struct FilmSoundConductor: Sendable {
    /// One frame as the film shows it.
    public struct Moment: Hashable, Sendable {
        /// The screen's clock.
        public var now: Double
        /// The album's time (`TravelBookClock.time`) while it is there; nil: none, or over.
        public var album: Double?
        /// The film's time (`FilmTimeline.time`).
        public var film: Double
        /// The album or the film stands still until the map is there.
        public var isWaiting: Bool
        /// A tap has skipped the album.
        public var isSkipped: Bool
        /// A tap runs to the film's end.
        public var isHurried: Bool
        public var isFinished: Bool

        public init(now: Double, album: Double? = nil, film: Double, isWaiting: Bool = false, isSkipped: Bool = false, isHurried: Bool = false,
                    isFinished: Bool = false) {
            self.now = now
            self.album = album
            self.film = film
            self.isWaiting = isWaiting
            self.isSkipped = isSkipped
            self.isHurried = isHurried
            self.isFinished = isFinished
        }

        /// What is heard only `lead` seconds from now (wireless headphones take a while) is decided for the picture that is shown then.
        public func ahead(by lead: Double) -> Moment {
            var moment = self
            moment.album = album.map { $0 + lead }
            // Before the film has begun its clock stands.
            if film > 0 { moment.film = film + lead }
            return moment
        }
    }

    /// What the app does with one frame.
    public struct Orders: Hashable, Sendable {
        /// Sounds that begin now.
        public var starts: [FilmSoundCue] = []
        /// How loud every sound that plays is now, as a share of `FilmSoundCue.loudest` (0 ... 1). One that is not in it any more ends.
        public var gains: [FilmSoundCue.ID: Double] = [:]
        public var music: FilmMusic.Cut?
        /// The music's share of its own loudest (0 ... 1).
        public var musicGain = 0.0
        public var musicRate = 1.0
        /// Where in the recording the music is; nil: it has not begun.
        public var musicPosition: Double?
    }

    /// A sound that comes later than this is left out: a page that turned before a tap skipped the album.
    static let latest = 0.25
    /// Skipped sounds fade in this time.
    static let skipFade = 0.35
    /// The longest a sound that plays once can last (a car going by).
    static let longestOnce = 12.0

    public private(set) var score: FilmSoundScore
    public private(set) var music = FilmMusic()
    /// The entrances and the chord still to come.
    private var goals: ArraySlice<FilmSoundScore.Moment>
    /// A tap has skipped the album before the band came in.
    private var missesEntrance = false
    private var last: Double?
    /// The film's time in the last frame.
    private var film = -Double.infinity
    private var done: Set<FilmSoundCue.ID> = []
    /// Sounds that play once, and for how long they have.
    private var once: [FilmSoundCue.ID: Double] = [:]
    /// How much of the album's sounds is left after a skip, and of the film's after a tap at its end.
    private var albumShare = 1.0, filmShare = 1.0
    private var closed = false, ended = false

    public init(_ score: FilmSoundScore) {
        self.score = score
        goals = score.moments[...]
    }

    /// The film behind the album is worked out: its sounds join the album's, which plays already.
    public mutating func join(_ flight: TripFlight, stops: [FilmSoundScore.Stop]) {
        guard !score.hasFilm else { return }
        let known = score.moments.count
        score.film(flight, stops: stops)
        goals += score.moments.dropFirst(known)
        if missesEntrance { comeInLater() }
    }

    /// A stop's own recording may be played. False: too late, the film is there already.
    public mutating func hear(own seconds: Double, atStop index: Int) -> Bool {
        guard let window = score.window(ofStop: index), film < window.lowerBound - 0.1 else { return false }
        score.hear(own: seconds, atStop: index)
        return true
    }

    /// The band comes in with the first place instead, unless its next entrance is near anyway.
    private mutating func comeInLater() {
        guard let first = score.skipped else { return }
        if goals.first.map({ $0.time - first.time >= FilmSoundScore.nearest }) ?? true { goals = [first] + goals }
    }

    /// Pictures stop, so does the sound; the time until it goes on does not count.
    public mutating func pause() { last = nil }

    public mutating func advance(_ moment: Moment) -> Orders {
        // After a hitch the film goes on where it was; the music was heard meanwhile.
        let heard = max(moment.now - (last ?? moment.now), 0), step = min(heard, 1)
        last = moment.now
        film = moment.film
        var orders = Orders()
        if moment.isSkipped { albumShare = max(albumShare - step / Self.skipFade, 0) }
        if moment.isHurried { filmShare = max(filmShare - step / Self.skipFade, 0) }
        play(moment, step: step, into: &orders)
        play(moment, step: heard, music: &orders)
        orders.musicPosition = music.position
        return orders
    }

    // MARK: Sounds

    private mutating func play(_ moment: Moment, step: Double, into orders: inout Orders) {
        for (id, seconds) in once { once[id] = seconds + step < Self.longestOnce ? seconds + step : nil }
        for cue in score.cues {
            guard let time = cue.clock == .album ? moment.album : moment.film else {
                // The album is gone: only what sounds once may ring out.
                if once[cue.id] != nil { orders.gains[cue.id] = cue.gain(at: .infinity) * albumShare }
                continue
            }
            let share = cue.clock == .album ? albumShare : filmShare, isUnderWay = cue.clock == .album || moment.film > 0 || moment.album == nil
            guard time >= cue.start, isUnderWay else { continue }
            if cue.end == nil {
                if done.insert(cue.id).inserted, time - cue.start <= Self.latest, share > 0.5 {
                    once[cue.id] = 0
                    orders.starts.append(cue)
                }
                if once[cue.id] != nil, share > 0 { orders.gains[cue.id] = cue.gain(at: time) * share }
            } else {
                let gain = cue.gain(at: time) * share
                guard gain > 0 || (time < cue.end ?? 0 && share > 0) else { continue }
                if done.insert(cue.id).inserted { orders.starts.append(cue) }
                orders.gains[cue.id] = gain
            }
        }
    }

    // MARK: Music

    private mutating func play(_ moment: Moment, step: Double, music orders: inout Orders) {
        orders.musicGain = Self.share(level(moment)) * filmShare
        if moment.isHurried {
            // The film is at its end in a second: only the last chord, on the title.
            if moment.isFinished, !ended {
                ended = true
                orders.music = music.jump(to: FilmTune.chord)
            } else if !moment.isFinished || ended {
                _ = music.advance(by: step, to: nil, remaining: 0)
            }
            if ended { orders.musicGain = 1 }
            orders.musicRate = music.rate
            return
        }
        if let closing = score.closing, moment.film >= closing - FilmMusic.ahead, !closed {
            closed = true
            orders.music = music.jump(to: FilmTune.ending, after: max(closing - moment.film, 0), fadeOut: 0.01)
            orders.musicRate = music.rate
            return
        }
        if moment.isSkipped, goals.first?.clock == .album {
            goals.removeFirst()
            missesEntrance = true
            if score.hasFilm { comeInLater() }
        }
        guard score.hasFilm || !missesEntrance else {
            // Nobody knows yet when the first place comes: the quiet part goes on.
            let result = music.advance(by: step, to: .entrance, remaining: 60, isWaiting: true)
            (orders.music, orders.musicRate) = (result.cut, music.rate)
            return
        }
        let next = goals.first
        let result = music.advance(by: step, to: next?.goal, remaining: next.map { remaining($0, moment) } ?? 0, isWaiting: moment.isWaiting)
        if result.arrived { goals.removeFirst() }
        if result.cut == nil, music.position == nil { orders.musicGain = 0 }
        orders.music = result.cut
        orders.musicRate = music.rate
    }

    /// The film's seconds until `goal`, if nothing waits on the way.
    private func remaining(_ goal: FilmSoundScore.Moment, _ moment: Moment) -> Double {
        guard let album = moment.album else { return goal.time - moment.film }
        if goal.clock == .album { return goal.time - album }
        let left = max(score.cut - album, 0)
        return (moment.isSkipped ? min(left, TravelBookScore.skipSeconds / 2) : left) + goal.time - max(moment.film, 0)
    }

    private static func share(_ level: Double) -> Double { min(pow(10, (level - FilmSoundMix.loudestMusic) / 20), 1) }

    private func level(_ moment: Moment) -> Double {
        if let album = moment.album, album < score.cut { return FilmSoundCue.level(score.albumMusic, at: album) }
        return FilmSoundCue.level(score.filmMusic, at: moment.film)
    }
}

/// What the film's sound does with everything around it. It is an extra, never the reason somebody opens the app, so it behaves as Apple asks of
/// such sound (Human Interface Guidelines, „Playing audio“): silent with the silent switch, beside the user's own music, not in the background.
public enum FilmSoundRules {
    public enum Event: Hashable, Sendable {
        /// A call, an alarm or Siri takes the sound.
        case interrupted
        case headphonesUnplugged
        /// Another app begins or ends playing music.
        case otherMusic(plays: Bool)
        case leftApp
    }

    public enum Reaction: Hashable, Sendable {
        /// The film stands still until the user lets it go on: nothing starts to sound by itself in a silent room.
        case pauseFilm
        /// The film's band is silent, its other sounds go on beside the user's music.
        case musicOff, musicOn
        case nothing
    }

    /// `isOn`: the film's own switch for its sound.
    public static func reaction(to event: Event, isOn: Bool) -> Reaction {
        switch event {
        case .interrupted, .leftApp: .pauseFilm
        case .headphonesUnplugged: isOn ? .pauseFilm : .nothing
        case .otherMusic(let plays): plays ? .musicOff : .musicOn
        }
    }
}
