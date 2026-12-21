import SwiftUI
import UIKit
import AlbumistMap

struct FilmCaption: View {
    let player: FilmPlayer
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let opacity = player.motion.captionOpacity
        if let stop = player.activePhotoStop, opacity > 0, player.captions.indices.contains(stop) {
            let caption = player.captions[stop]
            let paired = player.flight.visits.indices.contains(stop) && player.flight.visits[stop].pair != nil
            let combined = player.flight.combined
            VStack(alignment: .leading, spacing: 4) {
                if combined {
                    FilmCaptionPlace(place: caption.place, width: CGFloat(player.flight.lens.width) - 2 * Theme.Spacing.xl)
                } else {
                    Text(verbatim: caption.place)
                        .font(.largeTitle.weight(.semibold))
                        .lineLimit(paired && typeSize.isAccessibilitySize ? 2 : 3)
                        .minimumScaleFactor(0.5)
                }
                if !caption.detail.isEmpty, combined || !(paired && typeSize.isAccessibilitySize) {
                    Text(verbatim: caption.detail)
                        .font(combined ? .subheadline.weight(.medium) : .body)
                        .monospacedDigit()
                        .tracking(combined ? 0.3 : 0)
                        .lineLimit(combined ? 1 : 2)
                        .minimumScaleFactor(0.5)
                }
                ForEach(caption.note, id: \.self) { line in
                    Text(verbatim: line)
                        .font(.body)
                        .monospacedDigit()
                        .lineLimit(3)
                        .minimumScaleFactor(0.55)
                }
            }
            .foregroundStyle(FilmStyle.warmWhite)
            .shadow(color: .black.opacity(0.35), radius: 8, y: 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.bottom, 40)
            .opacity(opacity)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        }
    }
}

private struct FilmCaptionPlace: View {
    let place: String
    let width: CGFloat
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 34

    var body: some View {
        Text(verbatim: place)
            .font(FilmStyle.editorialFont(size: Self.fitted(place, size: size, width: width), weight: .semibold))
            .lineLimit(3)
            .minimumScaleFactor(0.6)
    }

    static func fitted(_ place: String, size: CGFloat, width: CGFloat) -> CGFloat {
        let font = FilmStyle.editorialUIFont(size: size, weight: .semibold)
        let longest = place.split(whereSeparator: \.isWhitespace)
            .map { (String($0) as NSString).size(withAttributes: [.font: font]).width }
            .max() ?? 0
        let room = width * 0.97
        return longest > room && longest > 0 ? max(size * room / longest, 1) : size
    }
}
