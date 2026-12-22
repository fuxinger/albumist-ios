import Foundation

/// What a country's stamp is drawn from (draft 3, E30-109): lines and words in points on the stamp's own area
/// (`PassportStamp.size`), the origin at the top left, before it is tilted. The app only strokes and writes them, so the
/// passport's page, the card of a new country and a shared picture show the same stamp.
public struct StampDrawing: Sendable, Equatable {
    public struct Point: Sendable, Equatable {
        public var x: Double
        public var y: Double

        public init(_ x: Double, _ y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// A line through `points`, closed for a frame.
    public struct Line: Sendable, Equatable {
        public var points: [Point]
        public var width: Double
        public var isClosed: Bool
        public var isDashed = false
    }

    public enum Placement: Sendable, Equatable {
        /// Its middle at `x`, its baseline at `y`, pressed together to `width` when it is longer.
        case straight(x: Double, y: Double, width: Double)
        /// Its middle at the top (or the bottom) of an ellipse, its baseline on it, along at most `length` points.
        case arc(center: Point, radiusX: Double, radiusY: Double, atTop: Bool, length: Double)
    }

    public struct Words: Sendable, Equatable {
        public var text: String
        public var size: Double
        public var tracking: Double
        public var placement: Placement
    }

    /// The words of one stamp, in the app's language.
    public struct Texts: Sendable, Equatable {
        /// „EINREISE“, or „TRANSIT“ where it was only a change of planes.
        public var arrival: String
        public var country: String
        /// „MAI“.
        public var month: String
        public var year: String
        /// The country's number, on the ticket alone, with „LAND“ over and „NR.“ under it.
        public var number: String
        public var numberTitle: String
        public var numberNote: String

        public init(arrival: String, country: String, month: String, year: String, number: String, numberTitle: String, numberNote: String) {
            self.arrival = arrival
            self.country = country
            self.month = month
            self.year = year
            self.number = number
            self.numberTitle = numberTitle
            self.numberNote = numberNote
        }
    }

    /// A letter's place on an arc: where the middle of its baseline stands, and how far it is turned, in radians.
    public struct LetterPlace: Sendable, Equatable {
        public var x: Double
        public var y: Double
        public var angle: Double

        public init(x: Double, y: Double, angle: Double) {
            (self.x, self.y, self.angle) = (x, y, angle)
        }
    }

    public var lines: [Line]
    public var words: [Words]
    /// Where the country's outline stands and how wide it may be: on the round stamp alone.
    public var outline: (center: Point, side: Double)?

    public static func == (left: StampDrawing, right: StampDrawing) -> Bool {
        left.lines == right.lines && left.words == right.words && left.outline?.center == right.outline?.center
            && left.outline?.side == right.outline?.side
    }
}

extension StampDrawing.Placement {
    /// Where the letters stand whose middles lie `offsets` points right of the words' middle, measured along the ellipse: evenly
    /// spaced also where it bends more. Empty for straight words.
    public func letterPlaces(at offsets: [Double]) -> [StampDrawing.LetterPlace] {
        guard case .arc(let center, let radiusX, let radiusY, let atTop, _) = self else { return [] }
        return offsets.map { offset in
            // From the top clockwise, from the bottom against it: both read from left to right.
            let way = atTop ? 1.0 : -1.0, steps = 48
            var angle = atTop ? -Double.pi / 2 : Double.pi / 2
            for _ in 0..<steps {
                angle += way * offset / Double(steps) / hypot(radiusX * sin(angle), radiusY * cos(angle))
            }
            return StampDrawing.LetterPlace(x: center.x + radiusX * cos(angle), y: center.y + radiusY * sin(angle),
                                            angle: atan2(way * radiusY * cos(angle), -way * radiusX * sin(angle)))
        }
    }

    /// How words `natural` points long are fitted into their place: pressed together like on a rubber stamp down to 72 percent,
    /// what is still too long is written smaller.
    public func fit(natural: Double) -> (across: Double, size: Double) {
        let room = switch self {
        case .straight(_, _, let width): width
        case .arc(_, _, _, _, let length): length
        }
        guard natural > room, natural > 0 else { return (1, 1) }
        let whole = room / natural
        return whole >= 0.72 ? (whole, 1) : (0.72, whole / 0.72)
    }
}

extension PassportStamp {
    /// The stamp with `texts`. Its lines are a little uneven, as rubber on paper; how, hangs on the country (`seed`).
    public func drawing(_ texts: StampDrawing.Texts, seed: String) -> StampDrawing {
        var drawing = switch form {
        case .circle: Self.circle(texts)
        case .rectangle: Self.rectangle(texts)
        case .oval: Self.oval(texts)
        case .octagon: Self.octagon(texts)
        case .ticket: Self.ticket(texts)
        }
        let phase = Double(seed.uppercased().unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 628 }) / 100
        for index in drawing.lines.indices { drawing.lines[index].points = drawing.lines[index].points.map { Self.uneven($0, phase: phase) } }
        return drawing
    }

    /// At most one point off, in long waves: the lines of a frame stay beside each other.
    private static func uneven(_ point: StampDrawing.Point, phase: Double) -> StampDrawing.Point {
        StampDrawing.Point(point.x + 0.55 * sin(point.y / 9 + phase) + 0.35 * sin(point.x / 5 + 2 * phase),
                           point.y + 0.55 * sin(point.x / 10 + 1.7 * phase) + 0.35 * sin(point.y / 6 + phase))
    }

    // MARK: The five forms, as in the draft

    private static func circle(_ texts: StampDrawing.Texts) -> StampDrawing {
        let middle = StampDrawing.Point(64, 64)
        return StampDrawing(
            lines: [ellipse(middle, 60, 60, width: 3.3), ellipse(middle, 44.5, 44.5, width: 1.3)],
            words: [word(texts.country, 11.5, tracking: 1.7, arc(middle, 48, 48, top: true)),
                    word("★ \(texts.arrival) ★", 11.5, tracking: 1.4, arc(middle, 56.5, 56.5, top: false)),
                    word(texts.year, 25, tracking: 0.5, .straight(x: 64, y: 81, width: 76)),
                    word(texts.month, 11.5, tracking: 1.4, .straight(x: 64, y: 96.5, width: 56))],
            outline: (StampDrawing.Point(64, 44), 26))
    }

    private static func rectangle(_ texts: StampDrawing.Texts) -> StampDrawing {
        StampDrawing(
            lines: [box(in: (150, 96), inset: 3, corner: 9, width: 3.3), box(in: (150, 96), inset: 9.5, corner: 5, width: 1.2),
                    line(from: (22, 55.5), to: (128, 55.5), width: 1.1)],
            words: [word(texts.arrival, 11.5, tracking: 1.6, .straight(x: 75, y: 27, width: 118)),
                    word(texts.country, 17, tracking: 1, .straight(x: 75, y: 47, width: 118)),
                    word("\(texts.month) \(texts.year)", 21, tracking: 1, .straight(x: 75, y: 79, width: 118))])
    }

    private static func oval(_ texts: StampDrawing.Texts) -> StampDrawing {
        // The words keep a point of air to both lines (the draft's stood on the outer one).
        let middle = StampDrawing.Point(75, 52)
        return StampDrawing(
            lines: [ellipse(middle, 72, 49, width: 3.3), ellipse(middle, 59.5, 36.5, width: 1.2)],
            words: [word(texts.country, 11.5, tracking: 1.2, arc(middle, 61, 38.3, top: true)),
                    word(texts.arrival, 11.5, tracking: 1.4, arc(middle, 69.2, 46.3, top: false)),
                    word(texts.year, 24, tracking: 0.5, .straight(x: 75, y: 59, width: 90)),
                    word(texts.month, 11.5, tracking: 1.4, .straight(x: 75, y: 75.5, width: 60))])
    }

    private static func octagon(_ texts: StampDrawing.Texts) -> StampDrawing {
        func ring(_ radius: Double, width: Double) -> StampDrawing.Line {
            let corners = (0..<8).map { index -> StampDrawing.Point in
                let angle = Double.pi / 8 + Double(index) * .pi / 4
                return StampDrawing.Point(62 + radius * cos(angle), 62 + radius * sin(angle))
            }
            return StampDrawing.Line(points: Array(along(corners + [corners[0]]).dropLast()), width: width, isClosed: true)
        }
        return StampDrawing(
            lines: [ring(60, width: 3.3), ring(50, width: 1.2), line(from: (30, 63), to: (94, 63), width: 1)],
            words: [word(texts.arrival, 11.5, tracking: 0.8, .straight(x: 62, y: 36, width: 62)),
                    word(texts.country, 14.5, tracking: 0.8, .straight(x: 62, y: 55, width: 88)),
                    word(texts.year, 24, tracking: 0.5, .straight(x: 62, y: 84, width: 84)),
                    word(texts.month, 11.5, tracking: 1.4, .straight(x: 62, y: 98.5, width: 56))])
    }

    private static func ticket(_ texts: StampDrawing.Texts) -> StampDrawing {
        var tear = line(from: (112, 10), to: (112, 82), width: 1.2)
        tear.isDashed = true
        return StampDrawing(
            lines: [box(in: (156, 92), inset: 3, corner: 10, width: 3.3), tear],
            words: [word(texts.arrival, 11.5, tracking: 1.2, .straight(x: 57, y: 27, width: 88)),
                    word(texts.country, 21, tracking: 1, .straight(x: 57, y: 52, width: 88)),
                    word("\(texts.month) \(texts.year)", 14, tracking: 1, .straight(x: 57, y: 74, width: 88)),
                    word(texts.numberTitle, 11.5, tracking: 0.4, .straight(x: 133, y: 33, width: 34)),
                    word(texts.number, 26, tracking: 0, .straight(x: 133, y: 62, width: 34)),
                    word(texts.numberNote, 11.5, tracking: 0.4, .straight(x: 133, y: 78, width: 34))].filter { !$0.text.isEmpty })
    }

    // MARK: Parts

    private static func word(_ text: String, _ size: Double, tracking: Double, _ placement: StampDrawing.Placement) -> StampDrawing.Words {
        StampDrawing.Words(text: text, size: size, tracking: tracking, placement: placement)
    }

    /// Words along the upper or lower part of an ellipse: at most 150 degrees of it, so they never meet.
    private static func arc(_ center: StampDrawing.Point, _ radiusX: Double, _ radiusY: Double, top: Bool) -> StampDrawing.Placement {
        .arc(center: center, radiusX: radiusX, radiusY: radiusY, atTop: top, length: (radiusX + radiusY) / 2 * .pi * 150 / 180)
    }

    private static func ellipse(_ center: StampDrawing.Point, _ radiusX: Double, _ radiusY: Double, width: Double) -> StampDrawing.Line {
        let points = (0..<72).map { step -> StampDrawing.Point in
            let angle = Double(step) * .pi / 36
            return StampDrawing.Point(center.x + radiusX * cos(angle), center.y + radiusY * sin(angle))
        }
        return StampDrawing.Line(points: points, width: width, isClosed: true)
    }

    /// A frame with round corners, `inset` from the stamp's edge.
    private static func box(in size: (width: Double, height: Double), inset: Double, corner: Double, width stroke: Double) -> StampDrawing.Line {
        var points: [StampDrawing.Point] = []
        let (near, right, bottom) = (inset + corner, size.width - inset - corner, size.height - inset - corner)
        let centers = [(right, bottom), (near, bottom), (near, near), (right, near)]
        for (index, center) in centers.enumerated() {
            for step in 0...6 {
                let angle = (Double(index) + Double(step) / 6) * .pi / 2
                points.append(StampDrawing.Point(center.0 + corner * cos(angle), center.1 + corner * sin(angle)))
            }
        }
        return StampDrawing.Line(points: Array(along(points + [points[0]]).dropLast()), width: stroke, isClosed: true)
    }

    private static func line(from start: (Double, Double), to end: (Double, Double), width: Double) -> StampDrawing.Line {
        StampDrawing.Line(points: along([StampDrawing.Point(start.0, start.1), StampDrawing.Point(end.0, end.1)]), width: width, isClosed: false)
    }

    /// The same way with a point at least every four points, so that a long straight side bends a little too.
    private static func along(_ corners: [StampDrawing.Point]) -> [StampDrawing.Point] {
        guard let first = corners.first else { return [] }
        var points = [first]
        for (start, end) in zip(corners, corners.dropFirst()) {
            let steps = max(1, Int((hypot(end.x - start.x, end.y - start.y) / 4).rounded(.up)))
            for step in 1...steps {
                let share = Double(step) / Double(steps)
                points.append(StampDrawing.Point(start.x + (end.x - start.x) * share, start.y + (end.y - start.y) * share))
            }
        }
        return points
    }
}
