import SwiftUI
import UIKit
import AlbumistMap

/// The parts of a pin on the map (`WorldMapPin`), in points: the pin draws itself with them, and `WorldMapPinMeasure`
/// counts its size with them, so the two never drift apart.
enum WorldMapPinLayout {
    /// A world region or a country: a capsule with a round photo and its name.
    static let capsulePhoto: CGFloat = 34
    static let capsuleSpacing: CGFloat = 8
    static let capsuleLeading: CGFloat = 5
    static let capsuleTrailing: CGFloat = 12
    /// Every pin is a button of at least 44 points.
    static let minimumSide: CGFloat = 44
    /// A trip or a place: a round photo (or a group's number) with its name under it.
    static let circle: CGFloat = 46
    static let circleSpacing: CGFloat = 3
    static let captionHorizontal: CGFloat = 7
    static let captionVertical: CGFloat = 2
    static let captionMaxWidth: CGFloat = 140
}

/// How large a pin of the map is on screen, for `MapPins.onScreen`, which groups the pins whose marks would cover each
/// other (Fuchs' iPhone, 4.12.2026: a group's name covered a region's pin; the old grouping kept only the pins' middles
/// 44 points apart, while their names are 120 to 180 points wide). Counted from the pin's own parts
/// (`WorldMapPinLayout`), its text as large as the pin's, which stops growing at the largest normal text size.
/// Widths are kept per text: the map groups its pins anew after every move.
final class WorldMapPinMeasure {
    private var category: UIContentSizeCategory?
    private var nameFont = UIFont.systemFont(ofSize: 15, weight: .semibold)
    private var captionFont = UIFont.systemFont(ofSize: 12, weight: .semibold)
    private var widths: [String: Double] = [:]

    /// The size of `pin`'s mark standing for `members` pins with `total` as their counts added up, at the text size `typeSize`.
    func size(_ pin: MapPin, members: Int, total: Int, typeSize: DynamicTypeSize) -> (width: Double, height: Double) {
        useFonts(for: typeSize)
        let text = WorldMapPinText.shownName(of: pin, members: members, total: total)
        typealias Parts = WorldMapPinLayout
        switch pin.level {
        case .worldRegion, .country:
            let parts = Double(Parts.capsuleLeading + Parts.capsulePhoto + Parts.capsuleSpacing + Parts.capsuleTrailing)
            return (parts + width(of: text, caption: false), Double(max(Parts.minimumSide, ceil(nameFont.lineHeight))))
        case .trip, .place:
            let caption = min(width(of: text, caption: true) + Double(2 * Parts.captionHorizontal), Double(Parts.captionMaxWidth))
            let height = Parts.circle + Parts.circleSpacing + ceil(captionFont.lineHeight) + 2 * Parts.captionVertical
            return (max(Double(Parts.circle), caption), Double(height))
        }
    }

    /// The pin's fonts as SwiftUI sets them: subheadline and caption, semibold, capped at the largest normal size.
    private func useFonts(for typeSize: DynamicTypeSize) {
        let category = UIContentSizeCategory(min(typeSize, .xxxLarge))
        guard category != self.category else { return }
        self.category = category
        widths = [:]
        let traits = UITraitCollection(preferredContentSizeCategory: category)
        nameFont = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits).pointSize, weight: .semibold)
        captionFont = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: .caption1, compatibleWith: traits).pointSize, weight: .semibold)
    }

    private func width(of text: String, caption: Bool) -> Double {
        let key = (caption ? "c|" : "n|") + text
        if let known = widths[key] { return known }
        let font = caption ? captionFont : nameFont
        // One point more than the text: SwiftUI rounds its text up to whole points.
        let measured = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 1
        widths[key] = measured
        return measured
    }
}
