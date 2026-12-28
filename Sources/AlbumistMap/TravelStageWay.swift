import Foundation

/// The way from the start page's stage into a trip's film and back again (A204, E30-142), as the page has it: its words, its sheet, its bars,
/// the photo that grows back, and how much of the film's screen is seen. The album goes its own way at the same time (`TravelBookClock`).
///
/// It runs from picture to picture (`advance`) and can be sent back at any moment: every phase begins with what is seen just then and ends with the
/// film alone or with the whole page. All times are those of the accepted draft (`startseite-buehne-2026-12-23/seite/buehne.js`, `buehne.css`), in
/// seconds.
public struct TravelStageWay: Hashable, Sendable {
    public enum Phase: String, Hashable, Sendable, CaseIterable {
        /// The page as without a film.
        case rest
        /// The photo becomes the album's cover, the page makes room.
        case into
        /// The film has the screen.
        case film
        /// Closed while the cover was still shut: the photo goes back the way it came.
        case back
        /// Closed later: the whole page lies under the film, and only the film fades.
        case fade
        /// After the closing titles: the photo grows out of their row into the stage.
        case grow
    }

    /// What is seen at one moment.
    public struct Parts: Hashable, Sendable {
        /// The words, the button and their shade: 1 as they stand on the stage.
        public var words = 1.0
        /// How far the page's sheet is down: 1 under the screen's lower edge.
        public var sheet = 0.0
        /// The tab bar, the gear and the veil under the clock are away.
        public var hidesBars = false
        /// The film's screen: 1 all of it, 0 nothing.
        public var film = 0.0
        /// The film's own buttons.
        public var buttons = 0.0
        /// The film's screen in the colour of the album's table: the closed album goes into it before the page is seen, never the same photo twice.
        public var table = 0.0
        /// The closing titles, over the last picture.
        public var titles = 0.0
        /// How far the photo has grown back into the stage, and how much of it is seen; nil: it does not.
        public var growth: Growth?

        public init() {}
    }

    public struct Growth: Hashable, Sendable {
        public var share: Double
        public var opacity: Double
    }

    /// Nothing travels: the film's screen fades in and out over the page (Reduce Motion, heat, little memory, the largest type).
    public let isCalm: Bool
    public private(set) var phase = Phase.rest
    /// Since the phase began.
    public private(set) var time = 0.0
    /// What was seen as it began.
    private var from = Parts()
    /// The way back: how long the album needs for its own part.
    private var rewinds = 0.0
    private var isOverTable = false

    /// The album goes over from the page into the film's screen here: the sheet is gone by then, and nothing of the page is left over it.
    public static let over = 0.6
    /// Closed before this moment of the album's way (in the draft's seconds) it goes back the way it came, so many times as fast.
    public static let turns = 2.05
    public static let backwards = 1.5
    /// The page's own parts.
    static let wordsGo = 0.24, sheetGoes = 0.52, sheetComes = 0.54, sheetReturns = 0.8, wordsCome = 0.22
    static let buttonsAfter = 0.9, table = 0.17, fades = 0.34, grows = 1.0, calmly = 0.35
    /// After a hitch it goes on where it was, as the album does.
    static let longestStep = TravelBookClock.longestStep

    public init(isCalm: Bool) { self.isCalm = isCalm }

    // MARK: What happens

    /// "Film abspielen": from the page at rest alone.
    public mutating func begin() {
        guard phase == .rest else { return }
        enter(.into)
    }

    /// What happens in each picture before the way begins, while the film's screen lies over the page unseen.
    public enum BeforeIt: Hashable, Sendable {
        case waits, begins
        /// There is no album after all: the film fades in.
        case fades
        /// The film has the screen at once (`settle`).
        case isSkipped
    }

    /// The way begins with the album's first picture (`isShown`). `isHeld`: the album is paused, as the app was not in front when the film
    /// came. Its first picture comes only once the user lets it go on, with a button on the screen that waited for that picture: the page
    /// lay there and answered no tap (Z607). `waits`: the pictures waited for it so far; no page is locked for ever.
    public static func beforeIt(isOver: Bool, isShown: Bool, isHeld: Bool, waits: Int) -> BeforeIt {
        if isOver { return .fades }
        if isShown { return .begins }
        return isHeld || waits > longestWait ? .isSkipped : .waits
    }

    /// Two seconds at 120 pictures a second, four at 60.
    static let longestWait = 240

    /// Closed while the cover was still shut. `way`: how far the album is on its own way, in the draft's seconds.
    public mutating func turnBack(way: Double) {
        guard phase == .into || phase == .film else { return }
        guard !isCalm else { return leave(overTable: false) }
        enter(.back)
        rewinds = min(max(way, 0), Self.turns) / Self.backwards
    }

    /// Closed anywhere else. `overTable`: the closed album lies there, with the photo on it.
    public mutating func leave(overTable: Bool) {
        // Before the album went over there is no film's screen yet that could fade.
        if phase == .into, !isCalm { return turnBack(way: 0) }
        guard phase == .into || phase == .film else { return }
        enter(.fade)
        isOverTable = overTable && !isCalm
    }

    /// "Fertig" under the closing row, whose middle photo is the stage's.
    public mutating func growBack() {
        guard phase == .film else { return }
        guard !isCalm else { return leave(overTable: false) }
        enter(.grow)
    }

    /// The app left the screen, or something went wrong: nothing stays halfway.
    public mutating func settle() {
        switch phase {
        case .rest, .film: return
        case .into: (phase, time) = (.film, Self.buttonsAfter)
        case .back, .fade, .grow: (phase, time) = (.rest, 0)
        }
    }

    /// The film's screen went away without a word (its trip is gone, the map was switched off).
    public mutating func reset() { (phase, time) = (.rest, 0) }

    private mutating func enter(_ next: Phase) {
        from = parts
        (phase, time) = (next, 0)
    }

    public mutating func advance(by step: Double) {
        guard phase != .rest else { return }
        time += min(max(step, 0), Self.longestStep)
        guard time >= length else { return }
        switch phase {
        // The film's buttons go on coming.
        case .into: phase = .film
        case .film: time = length
        case .rest, .back, .fade, .grow: (phase, time) = (.rest, 0)
        }
    }

    /// How long the phase takes.
    public var length: Double {
        switch phase {
        case .rest: 0
        case .into: isCalm ? Self.calmly : Self.over
        case .film: isCalm ? Self.calmly + 0.2 : Self.buttonsAfter + 0.2
        case .back: max(rewinds, sheetStarts + Self.sheetComes, sheetStarts + 0.3 + Self.wordsCome)
        case .fade: (isOverTable ? Self.table : 0) + (isCalm ? Self.calmly : Self.fades)
        case .grow: Self.grows
        }
    }

    /// Nothing moves any more until something happens.
    public var isStill: Bool { phase == .rest || (phase == .film && time >= length) }

    /// On the way back the sheet comes so late that it lies there together with the photo.
    private var sheetStarts: Double { max(rewinds - 0.56, 0) }

    // MARK: What is seen

    public var parts: Parts {
        var parts = Parts()
        switch phase {
        case .rest: break
        case .into, .film: into(&parts)
        case .back: back(&parts)
        case .fade:
            let begins = isOverTable ? Self.table : 0
            parts.table = isOverTable ? min(time / Self.table, 1) : 0
            parts.film = from.film * (1 - FlightPace.smoothstep((time - begins) / (length - begins)))
            parts.buttons = from.buttons * max(1 - time / 0.15, 0)
            parts.titles = from.titles
        case .grow: grow(&parts)
        }
        return parts
    }

    private func into(_ parts: inout Parts) {
        if isCalm {
            // The page stays under the film as it is.
            parts.film = phase == .film ? 1 : FlightPace.smoothstep(time / Self.calmly)
            parts.buttons = phase == .film ? 1 : 0
        } else {
            parts.words = 1 - TravelBook.smooth(0, Self.wordsGo, time)
            parts.sheet = Self.falls.at(time / Self.sheetGoes)
            parts.hidesBars = true
            parts.film = phase == .film ? 1 : 0
            parts.buttons = phase == .film ? TravelBook.smooth(Self.buttonsAfter, Self.buttonsAfter + 0.2, time) : 0
        }
        parts.titles = 1
    }

    private func back(_ parts: inout Parts) {
        let starts = sheetStarts
        parts.sheet = from.sheet * (1 - Self.rises.at((time - starts) / Self.sheetComes))
        parts.words = from.words + (1 - from.words) * TravelBook.smooth(starts + 0.3, starts + 0.3 + Self.wordsCome, time)
        parts.hidesBars = from.hidesBars && time < starts
    }

    private func grow(_ parts: inout Parts) {
        parts.sheet = from.sheet * (1 - Self.rises.at((time - 0.16) / Self.sheetReturns))
        parts.words = from.words + (1 - from.words) * TravelBook.smooth(0.55, 0.55 + Self.wordsCome, time)
        parts.hidesBars = from.hidesBars && time < 0.16
        parts.titles = max(1 - time / 0.3, 0)
        parts.growth = Growth(share: Self.swells.at(time / Self.grows), opacity: min(time / 0.11, 1))
    }

    /// The draft's curves (`cubic-bezier`): the sheet going, coming, and the photo growing.
    static let falls = Curve(0.55, 0, 0.75, 0.4), rises = Curve(0.2, 0.8, 0.2, 1), swells = Curve(0.45, 0.05, 0.12, 1)

    /// A curve as CSS writes it: from (0, 0) to (1, 1) with two points between.
    struct Curve: Hashable, Sendable {
        let x1: Double, y1: Double, x2: Double, y2: Double

        init(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) { (self.x1, self.y1, self.x2, self.y2) = (x1, y1, x2, y2) }

        private static func on(_ a: Double, _ b: Double, _ t: Double) -> Double { ((1 + 3 * a - 3 * b) * t + 3 * b - 6 * a) * t * t + 3 * a * t }

        func at(_ share: Double) -> Double {
            guard share > 0 else { return 0 }
            guard share < 1 else { return 1 }
            var low = 0.0, high = 1.0
            for _ in 0..<40 {
                let middle = (low + high) / 2
                if Self.on(x1, x2, middle) < share { low = middle } else { high = middle }
            }
            return Self.on(y1, y2, (low + high) / 2)
        }
    }

    // MARK: The photo that grows

    /// Where a photo lies on the screen, in points.
    public struct Place: Hashable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double
        public var corner: Double
    }

    /// The photo on its way from the closing row to the stage: its middle, its size, and how round its corners are. At the end it lies point for
    /// point where the stage has it.
    public static func place(_ share: Double, from print: TravelBookFarewell.Landing, photo: TravelBookCover.Photo, width: Double) -> Place {
        let tall = width * Double(photo.rows) / Double(photo.columns)
        func mix(_ a: Double, _ b: Double) -> Double { share >= 1 ? b : TravelBook.mix(a, b, max(share, 0)) }
        return Place(x: mix(print.x, width / 2), y: mix(print.y, tall / 2), width: mix(print.width, width), height: mix(print.height, tall),
                     corner: mix(TravelBookFarewell.corner, 0))
    }
}
