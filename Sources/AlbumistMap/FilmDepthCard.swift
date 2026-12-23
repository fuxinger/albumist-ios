import Foundation

/// How the photo stands on the screen while it is alone at a landing that takes its time (`FilmShowcase`): its card, and, taken
/// apart (`FilmCutout`), the part of the photo in it, how far the subject comes out over the card's upper edge, and where the
/// place's name stands behind it.
public struct FilmDepthStage: Hashable, Sendable {
    /// The film's screen in points, and how far down its buttons reach.
    public struct Screen: Hashable, Sendable {
        public var width: Double
        public var height: Double
        public var controls: Double

        public init(width: Double, height: Double, controls: Double) {
            self.width = width
            self.height = height
            self.controls = controls
        }
    }

    public struct Name: Hashable, Sendable {
        /// From the top of the capitals to the line they stand on.
        public var frame: PhotoPair.Rect
        /// The font's size in points.
        public var size: Double
        /// The subject hides a bit of it.
        public var behind: Bool
        /// The sky in the card is darkened by this much then, for the letters to stand out from it.
        public var shade = 0.0
    }

    /// The words of a name: how many letters, how wide the font makes them and how high its capitals are at one point of size.
    public struct Words: Hashable, Sendable {
        public var letters: Int
        public var width: Double
        public var capital: Double

        public init(letters: Int, width: Double, capital: Double = 0.7) {
            self.letters = max(letters, 1)
            self.width = max(width, 0.1)
            self.capital = capital
        }
    }

    /// The photo swings (`FilmSwing`): it lies so much larger in the card, and the subject goes so far aside each way (a share of the
    /// photo's width).
    public struct Swing: Hashable, Sendable {
        public var zoom: Double
        public var aside: Double

        public init(zoom: Double, aside: Double) {
            self.zoom = zoom
            self.aside = aside
        }
    }

    public private(set) var card: PhotoPair.Rect
    /// In shares of the photo's width and height.
    public private(set) var window: PhotoPair.Rect
    public private(set) var pop: Double
    /// Behind the subject, or above the card where it finds no good place there; nil where even that is too narrow for it.
    public private(set) var name: Name?
    public private(set) var swing: Swing?

    static let widthShare = 0.79, widest = 340.0, heightShare = 0.44
    /// The card's upper edge, as a share of the screen's height; the name stands above it or reaches over it.
    static let topShare = 0.235
    /// The subject comes this far out of the card (of 874 points of screen height) if the photo has sky enough above it; less
    /// than `smallestPop` is not worth it.
    static let largestPop = 46.0, smallestPop = 12.0
    /// Not so far, or not at all, where the name would find no place otherwise.
    static let outs = [1, 0.65, 0]
    /// A subject this near the photo's upper edge is cut off there: it stays inside.
    static let cutOff = 0.02
    /// The card stays at least this high (a share of the screen's height) when the photo's upper end goes off for that.
    static let smallestHeight = 0.275
    static let nameOfCard = 0.93, largestName = 0.105, smallestName = 26.0, smallestBehind = 44.0
    /// How much of the name the subject hides: enough to stand behind it, and every letter can still be read.
    static let hides = 0.02...0.3, hidesBest = 0.14, hidesOfLetter = 0.66
    /// Large letters are three times as light as the sky behind them (WCAG 2.1, large text), which is darkened for that by at
    /// most `darkest`; a lighter sky (fog, snow) carries no name.
    static let nameLight = 0.9, nameContrast = 3.0, darkest = 0.34

    /// Where a photo stands by itself on this screen: under the room for the name, wide enough to be looked at.
    public static func room(width: Double, height: Double) -> PhotoPair.Rect {
        let wide = min(width * widthShare, widest)
        return PhotoPair.Rect(x: (width - wide) / 2, y: height * topShare, width: wide, height: height * heightShare)
    }

    /// The name above the card, between the film's buttons and the photo.
    public static func nameAbove(_ words: Words, on screen: Screen) -> Name? {
        let room = room(width: screen.width, height: screen.height), high = max(room.y - screen.controls, 0)
        let size = min(room.width / words.width, screen.height * largestName, high * 0.86 / words.capital)
        guard size >= smallestName else { return nil }
        let y = screen.controls + (high - size * words.capital) / 2
        return Name(frame: frame(words, size: size, y: y, on: screen), size: size, behind: false)
    }

    /// `focus`: what the photo is about, in shares. The subject comes as far out as leaves the name a place behind it.
    public init(cutout: FilmCutout, focus: (x: Double, y: Double), on screen: Screen, words: Words?, swing: Swing? = nil) {
        let stages = Self.outs.map { FilmDepthStage(cutout: cutout, focus: focus, on: screen, out: $0, swing: swing) }
        self = stages[0]
        guard let words else { return }
        for stage in stages {
            guard let name = stage.behind(words, cutout: cutout, on: screen) else { continue }
            self = stage
            self.name = name
            return
        }
        // Above the card nothing of the subject comes before it.
        guard let name = Self.nameAbove(words, on: screen) else { return }
        self = stages.first { $0.leaves(name, free: cutout) } ?? stages[0]
        self.name = name
    }

    private init(cutout: FilmCutout, focus: (x: Double, y: Double), on screen: Screen, out: Double, swing: Swing?) {
        self.swing = swing
        let aspect = Double(cutout.width) / Double(max(cutout.height, 1)), room = Self.room(width: screen.width, height: screen.height)
        // Upright photos fill the card's width, wide ones a card about as high as wide.
        // What swings needs some of the photo outside the card.
        let spare = swing.map { FilmSwing.spare($0.zoom) } ?? 0, edge = swing == nil ? 0 : FilmSwing.edge
        let across = min(max(1 / aspect, 0.05), 1 - 2 * spare), left = Self.left(cutout, share: across, focus: focus.x, spare: spare)
        let high = room.width / across / aspect
        let rise = Rise(high: high, reach: Self.largestPop * out * screen.height / 874, lowest: screen.height * Self.smallestHeight, edge: edge)
        let (top, pop) = Self.top(cutout, over: left...(left + across), aside: swing?.aside ?? 0, rise)
        self.pop = pop
        let share = min(room.height / high, 1 - top - edge)
        window = PhotoPair.Rect(x: left, y: top, width: across, height: share)
        card = PhotoPair.Rect(x: room.x, y: room.y, width: room.width, height: share * high)
        name = nil
    }

    /// Where the window over a wide photo begins: near what it is about, and away from whatever the photo's upper edge cuts off.
    private static func left(_ cutout: FilmCutout, share: Double, focus: Double, spare: Double) -> Double {
        guard share < 0.999 - 2 * spare else { return spare }
        func cost(_ left: Double) -> Double {
            let cut = (0..<24).filter { cutout.skyline(left + share * (Double($0) + 0.5) / 24) < cutOff }.count
            return abs(left + share / 2 - focus) * 0.6 + Double(cut) / 24
        }
        return (0...40).map { spare + Double($0) / 40 * (1 - share - 2 * spare) }.min { cost($0) < cost($1) } ?? spare
    }

    /// The whole photo's height on the card, how far the subject may come out, how high the card stays at least (all in points), and
    /// the share of the photo that has to go off its upper end while it swings.
    private struct Rise {
        var high: Double
        var reach: Double
        var lowest: Double
        var edge: Double
    }

    /// How much of the photo goes off its upper end (a share of its height), and how far the subject then comes out: as far as it
    /// may, as long as nothing at the card's sides would (it would end in the air there), nor what comes in there as the photo swings.
    private static func top(_ cutout: FilmCutout, over part: ClosedRange<Double>, aside: Double, _ rise: Rise) -> (top: Double, pop: Double) {
        let wide = part.upperBound - part.lowerBound, more = Int((aside / wide * 96).rounded(.up))
        let line = (-more..<96 + more).map { cutout.skyline(part.lowerBound + wide * (Double($0) + 0.5) / 96) }
        let peak = line.min() ?? 1, sides = min(line.prefix(7 + 2 * more).min() ?? 1, line.suffix(7 + 2 * more).min() ?? 1)
        let top = min(peak + rise.reach / rise.high, sides, 1 - rise.edge - rise.lowest / rise.high), out = (top - peak) * rise.high
        return peak >= cutOff && out >= smallestPop && top >= rise.edge ? (top, out) : (rise.edge, 0)
    }

    /// How much darker a sky of this lightness has to be behind the name.
    static func shade(_ light: Double) -> Double {
        max(1 - pow(((nameLight + 0.05) / nameContrast - 0.05) / max(light, 1e-6), 1 / 2.2), 0)
    }

    private static func frame(_ words: Words, size: Double, y: Double, on screen: Screen) -> PhotoPair.Rect {
        PhotoPair.Rect(x: (screen.width - words.width * size) / 2, y: y, width: words.width * size, height: size * words.capital)
    }

    /// The name's place behind the subject, all the time the photo is alone: as large as there is one.
    private func behind(_ words: Words, cutout: FilmCutout, on screen: Screen) -> Name? {
        let largest = min(card.width * Self.nameOfCard / words.width, screen.height * Self.largestName), moments = subjects(cutout)
        for size in [1, 0.88, 0.76].map({ $0 * largest }) where size >= Self.smallestBehind {
            if let name = behind(words, size: size, moments: moments, cutout: cutout, on: screen) { return name }
        }
        return nil
    }

    private func behind(_ words: Words, size: Double, moments: [PhotoPair.Rect], cutout: FilmCutout, on screen: Screen) -> Name? {
        var best: Name?, least = Double.infinity
        for y in stride(from: screen.controls, through: card.y + card.height * 0.5, by: 3) {
            let frame = Self.frame(words, size: size, y: y, on: screen)
            func share(_ y: Double) -> Double { window.y + (y - card.y) / card.height * window.height }
            let light = frame.maxY > card.y ? cutout.skyLight(share(max(y, card.y))...share(frame.maxY)) ?? 1 : 0, shade = Self.shade(light)
            guard shade <= Self.darkest else { continue }
            let hidden = moments.map { hidden(frame, letters: words.letters, by: cutout, lying: $0) }
            let shares = hidden.map { $0.reduce(0, +) / Double(words.letters) }
            guard shares.allSatisfy(Self.hides.contains), hidden.allSatisfy({ ($0.max() ?? 1) <= Self.hidesOfLetter }) else { continue }
            let off = shares.map { abs($0 - Self.hidesBest) }.max() ?? 1
            if off < least - 1e-9 { (best, least) = (Name(frame: frame, size: size, behind: true, shade: shade), off) }
        }
        return best
    }

    /// Where the subject's whole layer lies in the card at the beginning, the middle and the end of its time by itself.
    private func subjects(_ cutout: FilmCutout) -> [PhotoPair.Rect] {
        let aspect = Double(cutout.width) / Double(max(cutout.height, 1)), focus = (x: window.midX, y: window.midY)
        if let swing {
            let photo = FilmDepthLayers(stage: self, aspect: aspect, focus: focus, card: card, moment: .init(grown: 1, alone: 0.5, swing: 1)).subject
            return [-1.0, 0, 1].map { PhotoPair.Rect(x: photo.x + $0 * swing.aside * photo.width, y: photo.y, width: photo.width, height: photo.height) }
        }
        return [0.0, 0.5, 1].map { FilmDepthLayers(stage: self, aspect: aspect, focus: focus, card: card, moment: .init(grown: 1, alone: $0)).subject }
    }

    /// Whether nothing of the subject comes before `name`, which stands above the card.
    private func leaves(_ name: Name, free cutout: FilmCutout) -> Bool {
        pop == 0 || subjects(cutout).allSatisfy { hidden(name.frame, letters: 12, by: cutout, lying: $0).allSatisfy { $0 < 0.02 } }
    }

    /// The share of each letter in `frame` the subject hides, its whole layer lying at `layer` in the card.
    private func hidden(_ frame: PhotoPair.Rect, letters: Int, by cutout: FilmCutout, lying layer: PhotoPair.Rect) -> [Double] {
        let wide = frame.width / Double(letters)
        return (0..<letters).map { letter in
            let from = frame.x + wide * Double(letter), a = max(from, card.x), b = min(from + wide, card.maxX)
            guard b > a else { return 0 }
            func along(_ x: Double) -> Double { (x - card.x - layer.x) / layer.width }
            func down(_ y: Double) -> Double { (y - card.y - layer.y) / layer.height }
            return cutout.covered(x: along(a)...along(b), y: down(frame.y)...down(frame.maxY)) * (b - a) / wide
        }
    }
}

/// The two layers of the photo at one moment: where each whole layer lies, from the card's upper left corner, and how far the
/// subject may reach over the card's upper edge.
public struct FilmDepthLayers: Hashable, Sendable {
    /// Where the photo's time is.
    public struct Moment: Hashable, Sendable {
        /// How far it has come out of its place ...
        public var grown: Double
        /// ... the share of its time by itself ...
        public var alone: Double
        /// ... how far it has gone on into the fan, and how much larger the print is there (`FilmStopFanCard.scale`).
        public var spread: Double
        public var scale: Double
        /// Which way the subject goes against the ground behind it.
        public var toRight: Bool
        /// How much of its swing a photo with one has (`FilmSwing.pose`), and for how long it has been there, in seconds.
        public var swing: Double
        public var since: Double

        public init(grown: Double, alone: Double, spread: Double = 0, scale: Double = 1, toRight: Bool = true, swing: Double = 0, since: Double = 0) {
            self.grown = min(max(grown, 0), 1)
            self.alone = min(max(alone, 0), 1)
            self.spread = min(max(spread, 0), 1)
            self.scale = scale
            self.toRight = toRight
            self.swing = min(max(swing, 0), 1)
            self.since = max(since, 0)
        }

        /// How much of the depth there is.
        public var depth: Double { grown * (1 - spread) }
    }

    public var ground: PhotoPair.Rect
    public var subject: PhotoPair.Rect
    public var pop: Double

    /// The ground is this much larger at first and at the end, the subject grows by this much, both around the card's foot.
    static let groundFirst = 0.075, groundLast = 0.04, subjectFirst = 0.02, subjectGrows = 0.06
    /// They go aside by this share of what they are larger, so that no edge of a layer comes into the card.
    static let groundAside = 0.6, subjectAside = 0.9

    /// The most room over the card's upper edge the subject ever needs.
    public static func head(_ stage: FilmDepthStage) -> Double { stage.pop > 0 ? stage.pop * 1.35 + 14 : 0 }

    /// `card`: where the photo's card is now. `focus`: the photo's, as every other print is cut (the app's `CoverLoader`): in the
    /// fan the two layers lie exactly on each other and are the photo again.
    public init(stage: FilmDepthStage, aspect: Double, focus: (x: Double, y: Double), card: PhotoPair.Rect, moment: Moment) {
        let depth = moment.depth, way = (2 * moment.alone - 1) * (moment.toRight ? 1 : -1)
        let whole = Self.whole(stage: stage, aspect: aspect, focus: focus, card: card, moment: moment)
        pop = Self.head(stage) * FlightPace.smoothstep((depth - 0.3) / 0.7)
        guard stage.swing == nil else {
            // One picture: what lies how far away moves by itself in it.
            (ground, subject) = (whole, whole)
            return
        }
        let print = 1 + (moment.scale - 1) * moment.spread
        func layer(larger: Double, aside: Double) -> PhotoPair.Rect {
            // Around the middle of the card's foot: the ground under the subject stays where it is.
            let more = 1 + depth * larger, side = aside * depth * larger / 2 * card.width, foot = (x: card.width / 2, y: card.height)
            let near = PhotoPair.Rect(x: foot.x + (whole.x - foot.x) * more + side, y: foot.y + (whole.y - foot.y) * more,
                                      width: whole.width * more, height: whole.height * more)
            // In the fan as large as the other prints there, around the photo's focus.
            let x = focus.x * card.width, y = focus.y * card.height
            return PhotoPair.Rect(x: x + (near.x - x) * print, y: y + (near.y - y) * print, width: near.width * print, height: near.height * print)
        }
        ground = layer(larger: Self.groundFirst + (Self.groundLast - Self.groundFirst) * moment.alone, aside: -way * Self.groundAside)
        subject = layer(larger: Self.subjectFirst + Self.subjectGrows * moment.alone, aside: way * Self.subjectAside)
    }

    /// The whole photo as it lies in `card` without any depth: cut to the stage's window by itself, around its focus in the fan.
    private static func whole(stage: FilmDepthStage, aspect: Double, focus: (x: Double, y: Double), card: PhotoPair.Rect,
                              moment: Moment) -> PhotoPair.Rect {
        let depth = moment.depth
        func cover(_ card: PhotoPair.Rect) -> Double { max(card.width, card.height * aspect) }
        func mix(_ fan: Double, _ alone: Double) -> Double { fan + (alone - fan) * depth }
        let zoom = max(stage.card.width / max(stage.window.width, 1e-6) / max(cover(stage.card), 1e-6), 1)
        // While the photo swings, some of it stays outside the card at each side.
        let spare = stage.swing.map { FilmSwing.spare($0.zoom) * moment.swing } ?? 0, edge = stage.swing == nil ? 0 : FilmSwing.edge * moment.swing
        let width = max(cover(card) * mix(1, zoom), card.width / (1 - 2 * spare), card.height * aspect / (1 - 2 * edge)), height = width / max(aspect, 1e-6)
        let x = mix(focus.x, stage.window.midX), y = mix(focus.y, stage.window.midY)
        return PhotoPair.Rect(x: min(-spare * width, max(card.width - width * (1 - spare), card.width / 2 - x * width)),
                              y: min(-edge * height, max(card.height - height * (1 - edge), card.height / 2 - y * height)), width: width, height: height)
    }
}
