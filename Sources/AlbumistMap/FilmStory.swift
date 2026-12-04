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

    /// The line comes once the photo is back in its place and goes before the landing (Fable: „höchstens eine Zeile“ at a
    /// time: never with the photo's caption).
    static let legLineDelay = 0.2
    static let legLineLead = 0.6
    static let legLineFade = 0.4

    /// The high point (Fable's version 2: „Ort 4, der Höhepunkt: Ruhe, großes Foto, 6 s, eine Zeile „Hier hast du die meisten
    /// Fotos gemacht““; version 1: „eine Sekunde Ruhe, dann blüht das Lieblingsfoto langsamer auf und steht 6 s“): a second
    /// more before the photo comes, its coming this much slower, and this long on the whole screen.
    static let highlightCalm = 1.0
    static let highlightSlower = 1.3
    static let highlightSeconds = 6.0

    /// The line in the flight at `t`: nil without lines (`legLines`), in the calm version, and outside a flight between
    /// two stops' photos.
    func legLine(at t: Double) -> FilmLegLine? {
        guard legLines, !calm, visits.count > 1 else { return nil }
        for from in visits.indices.dropLast() where !jumps.contains(where: { $0.from == from }) {
            let start = visits[from].closed + Self.legLineDelay, end = visits[from + 1].arrival - Self.legLineLead
            guard end - start >= 2 * Self.legLineFade, t > start, t < end else { continue }
            let opacity = Self.ramp(t, from: start, seconds: Self.legLineFade) * (1 - Self.ramp(t, from: end - Self.legLineFade, seconds: Self.legLineFade))
            return FilmLegLine(from: from, opacity: opacity)
        }
        return nil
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
}
