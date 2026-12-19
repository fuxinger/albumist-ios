import Foundation
import AlbumistCore

/// Fable's idea 8 „Zwischentitel und Ankunft aus den eigenen Daten“ in a flight (FABLE-IDEEN.md, Phase 2, Schritt 4: „Im
/// Flug steht unten klein „Am nächsten Morgen · 84 km““; version 2: „unten „Tag 3 · 84 km““, „„Zwei Tage später““):
/// one small line at the bottom while the camera flies from stop `from` to the next. The app words it from the trip's own
/// days and the way (`FilmTexts.legLine`); a time jump says it in its veil instead (`FilmJumpLine`).
public struct FilmLegLine: Hashable, Sendable {
    public var from: Int
    public var opacity: Double
}

extension TripFlight {
    // MARK: Lines in the flights (Fable's idea 8) and the high point (Fable's version 2, Ort 4)

    /// The line comes once no photo lying on the map will run through it (`legLineStart`) and goes before the landing
    /// (Fable: „höchstens eine Zeile“ at a time: never with the photo's caption) ...
    static let legLineLead = 0.6
    static let legLineFade = 0.4
    /// ... and stands at least this long, or not at all.
    static let legLineShortest = 2.0
    /// Its band, in points up from the picture's lower edge (`FilmLegLineView` puts its text 40 points up, with a soft
    /// light around it), and the room a round photo lying on the map keeps from it, for Apple's name of the place by it.
    static let legLineBand = 20.0...90.0
    static let legLineRoom = 10.0

    /// The high point (Fable's version 2: „Ort 4, der Höhepunkt: Ruhe, großes Foto, 6 s, eine Zeile „Hier hast du die meisten
    /// Fotos gemacht““; version 1: „eine Sekunde Ruhe, dann blüht das Lieblingsfoto langsamer auf und steht 6 s“): a second
    /// more before the photo comes, its coming this much slower, and this long on the whole screen.
    static let highlightCalm = 1.0
    static let highlightSlower = 1.3
    static let highlightSeconds = 6.0
    /// The combined film's high point (film review 4.12.2026: „0,8 s Ruhe, langsameres Aufblühen, 5 s Foto“; a second
    /// more that nobody sees only makes it longer).
    static let combinedHighCalm = 0.8
    static let combinedHighSeconds = 5.6
    /// With the largest text each landing's caption stands this much longer (film review 4.12.2026: „der Bildtext steht
    /// bei Bedienungshilfen-Größen länger“).
    static let longerCaption = 1.0

    /// The line in the flight at `t`: nil without lines (`legLines`), in the calm version, and outside a flight's chosen
    /// crossing-free window between two stops' photos.
    func legLine(at t: Double) -> FilmLegLine? {
        guard legLines, !calm, visits.count > 1 else { return nil }
        let step = 1.0 / 30
        for from in visits.indices.dropLast() {
            guard legLineStarts.indices.contains(from), let start = legLineStarts[from] else { continue }
            let maxEnd = visits[from + 1].arrival - Self.legLineLead(before: from + 1, visits: visits, jumps: jumps, named: namesLandings)
            guard t > start, t < maxEnd else { continue }
            let scanLimit = min(maxEnd, t + Self.legLineFade + step)
            var end = maxEnd
            var sample = start
            while sample < scanLimit {
                if Self.legLineCrossed(leaving: from, stops: stops, lens: lens, camera: camera(at: sample)) {
                    end = sample
                    break
                }
                sample += step
            }
            guard t < end else { continue }
            let opacity = Self.ramp(t, from: start, seconds: Self.legLineFade)
                * (1 - Self.ramp(t, from: end - Self.legLineFade, seconds: Self.legLineFade))
            return FilmLegLine(from: from, opacity: opacity)
        }
        return nil
    }

    /// When the line in the flight from stop `leaving` may come: the start of the longest contiguous crossing-free
    /// window (`legLineWindow`) during which no round photo of a visited stop (`0...leaving`) lies in `legLineBand`,
    /// from the photo back in its place on (blind critique 4.12.2026: at every departure the photo of the place left
    /// behind, with Apple's name for the place by it, ran through the line). Nil where no contiguous free window lasts
    /// at least `legLineShortest`. `lead`: how long before the next landing the line goes (`legLineLead(before:)`).
    static func legLineStart(leaving: Int, stops: [Stop], visits: [Visit], lens: FilmLens, lead: Double = legLineLead,
                             camera: (Double) -> FilmCamera) -> Double? {
        legLineWindow(leaving: leaving, stops: stops, visits: visits, lens: lens, lead: lead, camera: camera)?.lowerBound
    }

    /// The longest contiguous time window in `[visits[leaving].closed, visits[leaving + 1].arrival - lead]` during which
    /// no round photo of a visited stop (`0...leaving`) crosses `legLineBand`, provided it lasts at least
    /// `legLineShortest`; nil otherwise. A brief re-entry late in a curving flight (such as a U-turn via intermediate
    /// places) ends the earlier window cleanly instead of discarding it.
    static func legLineWindow(leaving: Int, stops: [Stop], visits: [Visit], lens: FilmLens, lead: Double = legLineLead,
                              camera: (Double) -> FilmCamera) -> ClosedRange<Double>? {
        guard visits.indices.contains(leaving + 1) else { return nil }
        let first = visits[leaving].closed, end = visits[leaving + 1].arrival - lead
        guard end - first >= legLineShortest else { return nil }
        let step = 1.0 / 30
        var best: ClosedRange<Double>?
        var bestLength = 0.0
        var currentStart = first
        var t = first
        while t < end {
            if legLineCrossed(leaving: leaving, stops: stops, lens: lens, camera: camera(t)) {
                let length = t - currentStart
                if length >= legLineShortest, length > bestLength {
                    best = currentStart...t
                    bestLength = length
                }
                currentStart = t + step
            }
            t += step
        }
        let tailLength = end - currentStart
        if tailLength >= legLineShortest, tailLength > bestLength {
            best = currentStart...end
        }
        return best
    }

    /// Whether any visited stop (`0...leaving`) projects into `legLineBand` (including marker radius and `legLineRoom`).
    static func legLineCrossed(leaving: Int, stops: [Stop], lens: FilmLens, camera view: FilmCamera) -> Bool {
        let top = lens.height - legLineBand.upperBound, bottom = lens.height - legLineBand.lowerBound
        let reach = roundSide / 2 + legLineRoom
        return stops.indices.prefix(leaving + 1).contains { index in
            guard let point = lens.project(stops[index].coordinate, camera: view) else { return false }
            return point.y + reach > top && point.y - reach < bottom && point.x + reach > 0 && point.x - reach < lens.width
        }
    }

    /// A time of the photo's bloom after the landing (`PhotoBloom.times`): at the high point a second later and slower.
    static func bloomTime(_ time: Double, highlight: Bool) -> Double {
        highlight ? highlightCalm + time * highlightSlower : time
    }
}

/// Fable's version 2 „Reisemagazin“ („Reiseflug zu Ort 2; die Linie nimmt den Farbton des nächsten Fotos an“): whose
/// photos' tones the line's glow has at a moment, `share` of the way from `from`'s to `to`'s (`TripFlight.lineTone`).
public struct FilmLineTone: Hashable, Sendable {
    public var from: Int
    public var to: Int
    public var share: Double
}

extension TripFlight {
    /// The line takes on the next photo's tone over this share of the flight, from the photo back in its place on.
    static let lineToneShare = 0.6

    /// The line's tone at `t`: its stop's photo's while the camera is there (and before the first flight), in a flight
    /// going over from the photo it leaves to the next one, the last photo's after it. Without stops none.
    public func lineTone(at t: Double) -> FilmLineTone? {
        if combined { return coveredTone(at: t) }
        guard let last = visits.indices.last else { return nil }
        for from in visits.indices.dropLast() {
            let start = visits[from].closed, end = visits[from + 1].arrival
            guard t < end else { continue }
            guard t > start else { return FilmLineTone(from: from, to: from, share: 1) }
            return FilmLineTone(from: from, to: from + 1, share: Self.ramp(t, from: start, seconds: (end - start) * Self.lineToneShare))
        }
        return FilmLineTone(from: last, to: last, share: 1)
    }
}

/// A photo's tone for the line (Fable's version 2): the hue its coloured parts lean to, as a share of the colour circle
/// from red. A photo with too little colour has none, and the line stays warm there.
public enum FilmTone {
    /// Pixels darker or greyer than this do not count.
    static let darkest = 0.15
    static let greyest = 0.1
    /// A photo whose coloured parts weigh less than this per pixel, or whose colours cancel out to less than this share
    /// of their weight (blue sky over orange roofs in equal parts), has no tone.
    static let least = 0.01
    static let together = 0.2

    /// `rgba`: the photo, small, four bytes a pixel (red, green, blue, and one not read). Each pixel counts by its
    /// saturation squared times its brightness, so the photo's vivid parts set its tone, not its grey ones.
    public static func hue(rgba: [UInt8]) -> Double? {
        var x = 0.0, y = 0.0, total = 0.0, count = 0
        var index = 0
        while index + 3 < rgba.count {
            let red = Double(rgba[index]) / 255, green = Double(rgba[index + 1]) / 255, blue = Double(rgba[index + 2]) / 255
            index += 4
            count += 1
            let high = max(red, green, blue), spread = high - min(red, green, blue)
            guard high >= darkest, spread / high >= greyest else { continue }
            let saturation = spread / high
            var hue = high == red ? (green - blue) / spread : high == green ? 2 + (blue - red) / spread : 4 + (red - green) / spread
            hue = (hue / 6).truncatingRemainder(dividingBy: 1)
            if hue < 0 { hue += 1 }
            let weight = saturation * saturation * high
            x += weight * cos(2 * .pi * hue)
            y += weight * sin(2 * .pi * hue)
            total += weight
        }
        guard count > 0, total / Double(count) >= least, (x * x + y * y).squareRoot() / total >= together else { return nil }
        let hue = atan2(y, x) / (2 * .pi)
        return hue < 0 ? hue + 1 : hue
    }

    /// `share` (0 ... 1) of the way from hue `from` to hue `to` along the shorter arc of the colour circle `[0, 1)`.
    /// Keeps saturation intact instead of turning grey halfway through like linear RGB mixing.
    public static func blendHue(from a: Double, to b: Double, share: Double) -> Double {
        let s = min(max(share, 0), 1)
        let start = a.truncatingRemainder(dividingBy: 1), end = b.truncatingRemainder(dividingBy: 1)
        let from = start < 0 ? start + 1 : start, to = end < 0 ? end + 1 : end
        var delta = to - from
        if delta > 0.5 { delta -= 1 } else if delta < -0.5 { delta += 1 }
        let mixed = (from + delta * s).truncatingRemainder(dividingBy: 1)
        return mixed < 0 ? mixed + 1 : mixed
    }
}
