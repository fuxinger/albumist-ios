import Foundation

/// Where the film's cameras stand over the double page, and what the trip's name looks like on it.
extension TravelBookSheet {
    /// The camera of Apple's map as the album's: `below` is how far under the middle of a screen `height` points tall Apple shows the point
    /// it looks at (`FilmLens.below`).
    public func landing(_ camera: FilmCamera, below: Double, height: Double) -> TravelBookOpening.Landing {
        let at = point(camera.center), apple = tan(FilmLens.appleFieldOfView / 2 * .pi / 180) / tan(TravelBookView.draftLens / 2 * .pi / 180)
        return TravelBookOpening.Landing(x: at.x, z: at.z, distance: camera.distance / metresPerPoint(z: at.z) * apple, tilt: camera.pitch,
                                         turn: -FilmCamera.turn(from: 0, to: camera.heading), below: below * 874 / max(height, 1))
    }

    /// The finer pictures of the first place: squares around it, each about 1.7 times finer than the one before, down to what Apple's map
    /// shows as the film begins (the last one is as wide as the screen's height sees there). None where the page itself is fine enough.
    public static func sides(for landing: TravelBookOpening.Landing) -> [Double] {
        let least = max(landing.distance * 0.4, 0.5), most = 164.6
        guard least < most / 1.3 else { return [] }
        let steps = min(max(Int((log(most / least) / log(1.72)).rounded(.up)), 1), 6)
        return (0...steps).map { most * pow(least / most, Double($0) / Double(steps)) }.prefix(7).map { $0 }
    }
}

public enum TravelBookName {
    /// The name in one line, or in two where one would get too small: `width` gives a line's width for letters one point high.
    public static func lines(_ name: String, width: (String) -> Double) -> [String] {
        let words = name.split(whereSeparator: \.isWhitespace).map(String.init), whole = words.joined(separator: " ")
        guard words.count > 1, width(whole) * TravelBookCountry.smallestLine > TravelBookCountry.nameRoom else { return whole.isEmpty ? [] : [whole] }
        let cuts = (1..<words.count).map { cut in [words[..<cut].joined(separator: " "), words[cut...].joined(separator: " ")] }
        return cuts.min { a, b in (a.map(width).max() ?? 0) < (b.map(width).max() ?? 0) } ?? [whole]
    }

    /// The pieces of paper a line is cut into: its letters. A script whose letters join or change with their neighbours stays whole.
    public static func pieces(_ line: String) -> [String] {
        line.unicodeScalars.allSatisfy(standsAlone) ? line.map(String.init) : [line]
    }

    private static func standsAlone(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        // Latin, Greek and Cyrillic, their marks and punctuation; Georgian; kana, Chinese characters and Korean syllables.
        case 0x20...0x52F, 0x10A0...0x10FF, 0x1E00...0x206F, 0x20A0...0x214F, 0x3000...0x30FF, 0x3400...0x9FFF, 0xAC00...0xD7A3, 0xFF00...0xFFEF: true
        default: false
        }
    }
}
