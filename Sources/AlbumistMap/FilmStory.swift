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
