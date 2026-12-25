import Foundation

/// All the sounds of one trip film and where its music heads: worked out from the film's own times (`TripFlight`, `TravelBookScore`,
/// `TravelBookFarewell`), which it never changes. The levels and distances are those of the accepted draft
/// (`5-ganzer-film-mit-geraeuschen.mp4`), read off its sound second by second.
public struct FilmSoundScore: Hashable, Sendable {
    /// What is heard at a stop.
    public struct Stop: Hashable, Sendable {
        public var scene: FilmSoundScene
        /// How many photos the film shows there: a card without a photo makes no sound.
        public var photos: Int
        /// The length of the user's own recording from there that may be played (`FilmOwnSound.Stretch`), if there is one.
        public var own: Double?

        public init(scene: FilmSoundScene, photos: Int, own: Double? = nil) {
            self.scene = scene
            self.photos = photos
            self.own = own
        }
    }

    /// The album the film begins with.
    public struct Album: Hashable, Sendable {
        public var score: TravelBookScore
        /// What the photos of each page call to mind, in the order the pages are seen: the first right one, the back of its leaf, and so on.
        public var pages: [FilmSoundScene?]
        /// The photos and letters that stand up on the paper country.
        public var prints: Int
        public var letters: Int

        public init(score: TravelBookScore, pages: [FilmSoundScene?], prints: Int, letters: Int) {
            self.score = score
            self.pages = pages
            self.prints = prints
            self.letters = letters
        }
    }

    /// A moment the music heads for.
    public struct Moment: Hashable, Sendable {
        public var clock: FilmSoundCue.Clock
        public var time: Double
        public var goal: FilmTune.Goal
    }

    /// In no order. A cue keeps its number when the film joins its album (`film`) and when a stop gets its own recording (`hear`).
    public private(set) var cues: [FilmSoundCue] = []
    public private(set) var moments: [Moment] = []
    /// Where the band comes in instead when a tap has skipped the album before its entrance: with the first place.
    public private(set) var skipped: Moment?
    /// The music's level on each clock (dB).
    public private(set) var albumMusic: [FilmSoundCue.Point] = []
    public private(set) var filmMusic: [FilmSoundCue.Point] = []
    /// The music is silent from here on the film's clock, while the album closes, and `closing` is when its last bars begin; nil: it goes through.
    public private(set) var silence: Double?
    public private(set) var closing: Double?
    /// When the album is left for the film (its own clock).
    public let cut: Double
    /// The film is worked out; until then the album plays without it.
    public private(set) var hasFilm = false
    private let album: Album?
    private var stops: [Place] = []

    /// One stop: when it is heard, and what.
    private struct Place: Hashable, Sendable {
        var visit: TripFlight.Visit
        var stop: Stop
        var sound: FilmAtmosphere
    }

    /// The album alone: it plays from the tap on, while the film is still worked out.
    public init(album: Album?) {
        self.album = album
        cut = album?.score.cut ?? 0
        guard let album else { return }
        cues = Self.numbered(Self.book(album) + Self.country(album), from: 0)
        albumMusic = Self.music(album.score)
        moments = [Moment(clock: .album, time: album.score.rises + 3.3 / album.score.pace, goal: .entrance)]
    }

    public init(flight: TripFlight, stops: [Stop], album: Album? = nil) {
        self.init(album: album)
        film(flight, stops: stops)
    }

    /// The film behind the album is worked out.
    public mutating func film(_ flight: TripFlight, stops heard: [Stop]) {
        guard !hasFilm else { return }
        hasFilm = true
        let sounds = Self.atmospheres(heard)
        stops = zip(flight.visits, zip(heard, sounds)).map { Place(visit: $0, stop: $1.0, sound: $1.1) }
        cues += stops.indices.flatMap { Self.place(stops[$0], index: $0) }
        cues += Self.numbered(Self.cards(flight, stops: heard), from: 2_000)
        if !flight.calm { cues += Self.numbered(Self.ways(flight) + Self.rise(flight), from: 3_000) }
        cues += Self.numbered(Self.end(flight, stops: heard, sounds: sounds), from: 4_000)
        moments = Self.moments(flight, album: album?.score)
        if album != nil { skipped = Self.moments(flight, album: nil).first }
        filmMusic = Self.music(flight, moments: moments.filter { $0.clock == .film && $0.goal == .entrance }.map(\.time))
        if let farewell = flight.farewell { (silence, closing) = (farewell + 6.75, farewell + Self.lastBars) }
    }

    /// When a stop is heard, on the film's clock; nil: there is no such stop.
    public func window(ofStop index: Int) -> ClosedRange<Double>? { stops.indices.contains(index) ? Self.window(stops[index].visit) : nil }

    /// A stop's own recording was listened to: `seconds` of it may be played.
    public mutating func hear(own seconds: Double, atStop index: Int) {
        guard stops.indices.contains(index) else { return }
        stops[index].stop.own = seconds
        let numbers = Self.numbers(ofStop: index)
        cues.removeAll { numbers.contains($0.id) }
        cues += Self.place(stops[index], index: index)
    }

    public func cue(_ id: FilmSoundCue.ID) -> FilmSoundCue? { cues.first { $0.id == id } }

    private static func numbered(_ cues: [FilmSoundCue], from first: Int) -> [FilmSoundCue] {
        cues.enumerated().map { index, cue in
            var cue = cue
            cue.id = first + index
            return cue
        }
    }

    /// Ten for each stop: its own recording, its beds and its bell.
    static func numbers(ofStop index: Int) -> Range<Int> { (10_000 + index * 10)..<(10_010 + index * 10) }

    /// Each stop's sound; bells ring at no two stops in a row.
    static func atmospheres(_ stops: [Stop]) -> [FilmAtmosphere] {
        var rang = false
        return stops.map { stop in
            let sound = FilmAtmosphere(stop.scene, bells: !rang)
            rang = sound.accent != nil
            return sound
        }
    }

    // MARK: The album

    private static func book(_ album: Album) -> [FilmSoundCue] {
        let score = album.score, opens = score.opens.lowerBound
        func once(_ sound: FilmSound, _ at: Double, _ level: Double, pan: Double = 0) -> FilmSoundCue {
            FilmSoundCue(source: .clip(sound), group: .book, clock: .album, start: max(at, 0), level: level, pan: pan)
        }
        var cues = [FilmSoundCue(source: .clip(.garden), group: .places, clock: .album, start: 0, end: score.rises + 0.2, level: -42,
                                 fadeIn: 1.2, fadeOut: 1.5)]
        if score.version == .long { cues.append(once(.hand, opens - 0.15, -36)) }
        cues += [once(.coverOpens, opens + 0.25, -29, pan: 0.2), once(.coverLies, opens + 1.12, -19, pan: -0.25)]
        let rustles: [FilmSound] = [.rustle1, .rustle2, .rustle3], pages: [FilmSound] = [.page1, .page2, .page3]
        for (index, turn) in score.turns.enumerated() {
            if score.version == .long { cues.append(once(rustles[index % 3], turn - 0.1, -31, pan: 0.35)) }
            cues.append(once(pages[index % 3], turn + 0.1, -20))
        }
        // The pages' photos call their places to mind, softly, as if out of the picture.
        guard score.version == .long else { return cues }
        var last: FilmSound?
        for (index, scene) in album.pages.enumerated() where index / 2 < score.leaves {
            guard let scene else { continue }
            let window = index.isMultiple(of: 2) ? score.rightPage(index / 2) : score.leftPage(index / 2)
            let sound = FilmAtmosphere(scene)
            guard !sound.isNeutral, let bed = sound.beds.first, bed.sound != last, window.upperBound <= score.rises + 0.5 else { continue }
            last = bed.sound
            cues.append(FilmSoundCue(source: .clip(bed.sound), group: .memory, clock: .album, start: window.lowerBound, end: window.upperBound + 0.4,
                                     level: min(bed.level, -33), fadeIn: 0.7, fadeOut: 0.7, pan: index.isMultiple(of: 2) ? 0.2 : -0.2))
        }
        return cues
    }

    /// The country rises out of the page, photos and letters stand up on it, and the camera dives into the clouds.
    private static func country(_ album: Album) -> [FilmSoundCue] {
        let score = album.score
        func at(_ land: Double) -> Double { score.rises + land / score.pace }
        func once(_ sound: FilmSound, _ land: Double, _ level: Double, _ group: FilmSoundCue.Group = .land, pan: Double = 0) -> FilmSoundCue {
            FilmSoundCue(source: .clip(sound), group: group, clock: .album, start: at(land), level: level, pan: pan)
        }
        var cues = [once(.rumble, -0.25, -23), once(.debris, -0.15, -30), once(.creak, 0, -28)]
        cues.append(FilmSoundCue(source: .clip(.wind), group: .places, clock: .album, start: at(0), end: at(5.8), level: -36, fadeIn: 1.2, fadeOut: 0.8))
        let sides = [0.6, -0.3, -0.1, 0.4]
        for index in 0..<min(album.prints, 6) {
            cues.append(once(index.isMultiple(of: 2) ? .pop1 : .pop2, 1.42 + Double(index) * 0.36, -27, pan: sides[index % 4]))
        }
        let letters = min(album.letters, 14), each = min(0.085, 0.7 / Double(max(letters, 1)))
        for index in 0..<letters {
            cues.append(once(.letter, 3.16 + Double(index) * each, -27, pan: -0.6 + 1.2 * Double(index) / Double(max(letters - 1, 1))))
        }
        cues.append(FilmSoundCue(source: .clip(.wind), group: .air, clock: .album, start: at(5.3), end: score.end + 0.6, level: -22, fadeIn: 1, fadeOut: 1.3,
                                 swell: [.init(time: at(5.3), level: -10), .init(time: at(6.4), level: -3), .init(time: at(7.3), level: 0),
                                         .init(time: score.cut, level: -5), .init(time: score.end + 0.6, level: -14)]))
        cues.append(once(.whoosh, 5.6, -25, .air))
        return cues
    }

    // MARK: The stops

    /// From when to when a stop is heard.
    static func window(_ visit: TripFlight.Visit) -> ClosedRange<Double> {
        if let pass = visit.pass { return (pass.lowerBound + 0.3)...(pass.upperBound + 2) }
        // The great landing is heard coming.
        return max(visit.arrival - (visit.show == nil ? 0.6 : 2.2), 0.1)...(visit.closed + 0.3)
    }

    private static func place(_ place: Place, index: Int) -> [FilmSoundCue] {
        let (visit, stop, sound) = (place.visit, place.stop, place.sound), window = window(visit), seconds = window.upperBound - window.lowerBound
        let numbers = numbers(ofStop: index)
        func bed(_ source: FilmSoundCue.Source, _ level: Double, number: Int, until end: Double? = nil) -> FilmSoundCue {
            FilmSoundCue(id: numbers.lowerBound + number, source: source, group: .places, start: window.lowerBound, end: end ?? window.upperBound,
                         level: level, fadeIn: min(1.5, seconds / 4), fadeOut: min(1.2, seconds / 4))
        }
        var cues: [FilmSoundCue] = [], under = 0.0
        if let own = stop.own, own >= FilmOwnSound.shortest {
            cues.append(bed(.own(stop: index), ownLevel, number: 0, until: window.lowerBound + min(own, seconds)))
            // What was really there needs nothing beside it, unless it is over long before the picture.
            if own >= seconds * 0.6 { return cues }
            under = -6
        }
        cues += sound.beds.enumerated().map { bed(.clip($1.sound), $1.level + under, number: 1 + $0) }
        if under == 0, let accent = sound.accent {
            cues.append(accent.sound.isBed ? bed(.clip(accent.sound), accent.level, number: 9)
                : FilmSoundCue(id: numbers.lowerBound + 9, source: .clip(accent.sound), group: .places, start: max(visit.arrival - 0.5, 0.1),
                               level: accent.level, pan: -0.35))
        }
        return cues
    }

    /// The level a stop's own recording is brought to.
    public static let ownLevel = -31.0

    private static func cards(_ flight: TripFlight, stops: [Stop]) -> [FilmSoundCue] {
        let clips: [FilmSound] = [.card1, .card2, .card3, .card4], sides = [-0.3, 0.3, 0.1, -0.1]
        return zip(flight.visits, stops).enumerated().flatMap { index, one -> [FilmSoundCue] in
            let (visit, stop) = one
            func card(_ at: Double, _ level: Double, _ number: Int) -> FilmSoundCue {
                let kind = (index + number) % 4
                return FilmSoundCue(source: .clip(clips[kind]), group: .photos, start: at, level: level, pan: sides[kind])
            }
            guard stop.photos > 0 else { return [] }
            if let pass = visit.pass { return [card(pass.lowerBound + 1, -27, 0), card(pass.upperBound + 0.2, -30, 2)] }
            var cues = [card(visit.open, -25, 0)]
            if !flight.calm {
                if stop.photos > 1 { cues.append(card(visit.fanStart, -25, 1)) }
                if stop.photos > 2 { cues.append(card(visit.fanStart + 0.2, -25, 2)) }
            }
            return cues + [card(visit.fall, -28, 3)]
        }
    }

    // MARK: On the way

    /// Between two stops: inside a car where the film follows a road, only air where nobody knows how the way was gone, or where it was flown.
    private static func ways(_ flight: TripFlight) -> [FilmSoundCue] {
        var cues: [FilmSoundCue] = [], cars = 0
        let passing: [FilmSound] = [.car1, .car2, .car3, .car4, .car5], offset = flight.home == nil ? 0 : 1
        for (index, pair) in zip(flight.visits, flight.visits.dropFirst()).enumerated() {
            let from = (pair.0.pass?.upperBound ?? pair.0.closed) + 0.4, to = (pair.1.pass?.lowerBound ?? pair.1.arrival) + 0.5
            guard to - from > 1.5 else { continue }
            let leg = index + offset, jumps = flight.jumps.contains { $0.from == index }
            let drives = !jumps && flight.route.legs.indices.contains(leg) && flight.route.legs[leg].road != nil
            cues.append(FilmSoundCue(source: .clip(drives ? .cabin : .wind), group: drives ? .way : .air, start: from, end: to, level: drives ? -34 : -33,
                                     fadeIn: min(1.8, (to - from) / 3), fadeOut: min(1.4, (to - from) / 3)))
            guard drives, to - from > 4 else { continue }
            cues.append(FilmSoundCue(source: .clip(passing[cars % 5]), group: .way, start: from - 0.2, level: -26, pan: cars.isMultiple(of: 2) ? 0.3 : -0.3))
            cars += 1
        }
        cues += flight.jumps.map { FilmSoundCue(source: .clip(.whoosh), group: .air, start: $0.start, level: -29) }
        return cues
    }

    /// High up over the whole trip.
    private static func rise(_ flight: TripFlight) -> [FilmSoundCue] {
        guard let last = flight.visits.last else { return [] }
        let from = (last.pass?.upperBound ?? last.fall) - 0.3, to = max(flight.farewell.map { $0 + 2.1 } ?? flight.endCardTime + 1, from + 3)
        func at(_ share: Double) -> Double { from + (to - from) * share }
        return [
            FilmSoundCue(source: .clip(.wind), group: .air, start: from, end: to, level: -24, fadeIn: 1.2, fadeOut: 1.6,
                         swell: [.init(time: from, level: -12), .init(time: at(0.15), level: -2), .init(time: at(0.25), level: 0),
                                 .init(time: at(0.4), level: -5), .init(time: at(0.78), level: -8), .init(time: at(0.9), level: -5),
                                 .init(time: to, level: -12)]),
            FilmSoundCue(source: .clip(.whoosh), group: .air, start: from + 0.35, level: -27)
        ]
    }
}
