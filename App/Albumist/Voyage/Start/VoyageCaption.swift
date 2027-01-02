#if ALBUMIST_OWNER
import Foundation
import AlbumistCore

/// The words of the first opening, on a screen of 402 by 874 points: how large they are, and where they stand. The photos reach far down, and the words
/// stand under them in the dark: „Schrift weiter runter“ (Fuchs, 2 January 2027).
struct VoyageCaption {
    /// What the words under a trip's photo are made of.
    struct Words: Equatable {
        var place: String
        var when: String
    }

    /// The two that stand on the thread: the years, or the months of one year.
    struct Marks: Equatable {
        var old: String
        var new: String
        var size: Double
        /// So far from their middles the thread stays away.
        var halves: SIMD2<Double>
    }

    let stage: VoyageStage
    /// One point of the draft's screen. The small iPhone has less room under the photos.
    let unit: Double
    /// The person's text size, 1 is the usual one.
    let large: Double

    init(stage: VoyageStage, large: Double) {
        self.stage = stage
        unit = stage.unit
        self.large = min(max(large, 0.9), 1.4)
    }

    /// Where the photos end.
    var foot: Double { stage.top + stage.photo }
    /// How far down the letters stand: the place's name, under it the year; a year that hurries past; the line on which two of them stand.
    var name: Double { foot + (47 - 30 * (large - 1)) * unit }
    var under: Double { name + 45 * unit * large }
    var quick: (line: Double, size: Double) { (foot + 66 * unit, 64 * unit * large) }
    var line: Double { name + 61.5 * unit * large }
    var small: Double { 40 * unit * large }

    /// Where the older one and the newer one stand on it.
    var places: SIMD2<Double> { SIMD2(90, 314) * stage.width / 402 }

    /// A name on one line. The longest need two, and are as small as the smallest.
    func size(of text: String) -> Double { VoyageType.fitting(text, most: small, in: stage.width - 72 * unit) ?? small * 0.54 }

    func marks(_ old: VoyageTale.Photo, _ new: VoyageTale.Photo) -> Marks {
        let words = old.year == new.year ? [Self.month(old.month), Self.month(new.month)] : [String(old.year), String(new.year)], room = 0.39 * stage.width
        let size = words.map { VoyageType.fitting($0, most: 46 * unit * large, in: room) ?? 24 * unit * large }.min() ?? 0
        return Marks(old: words[0], new: words[1], size: size, halves: SIMD2(half(words[0], size), half(words[1], size)) + 4 * unit)
    }

    /// The line of the years: how high it lies, and where the words stand on it.
    func years(_ old: VoyageTale.Photo, _ new: VoyageTale.Photo) -> (line: Double, gaps: [ClosedRange<Double>]) {
        let halves = marks(old, new).halves
        return (line, [places.x - halves.x...places.x + halves.x, places.y - halves.y...places.y + halves.y])
    }

    /// Half the width of the words under a photo: the thread swings out around them.
    func half(_ photo: VoyageTale.Photo, of tale: VoyageTale, _ words: Words) -> Double {
        for part in tale.parts {
            switch part {
            case .quick(let photos) where photos.contains(photo): return half(String(photo.year), quick.size)
            case .calm(photo), .again(photo, _, _), .again(_, photo, _):
                return max(half(words.place, size(of: words.place)), half(String(photo.year), small))
            case .arrival(photo): return max(half(words.place, size(of: words.place)), half(words.when, size(of: words.when)))
            default: continue
            }
        }
        return 0
    }

    private func half(_ text: String, _ size: Double) -> Double {
        min(VoyageType.width(of: text, size: size) + VoyageType.close * size * Double(text.count), stage.width - 48) / 2
    }

    private static func month(_ number: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "de_DE")
        return calendar.standaloneMonthSymbols.indices.contains(number - 1) ? calendar.standaloneMonthSymbols[number - 1] : ""
    }
}
#endif
