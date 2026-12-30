import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// What the picture of one trip says and shows, laid out once (A68, draft „Reise als Bild teilen“, Fuchs „So bauen“ 23.12.2026, E30-135): the
/// preview, the small tile and the finished file draw the same.
struct TripSharePage: Sendable {
    /// "Toskana", on one line or two.
    var title: TripPictureWords.Title
    /// "Italien · September 2025".
    var kicker: String
    /// "9 Tage", "6 Orte", "312 Fotos".
    var numbers: [Number]
    /// The route or the outline under a photo, and on the picture without one.
    var underPhoto: TripPictureDrawing
    var alone: TripPictureDrawing
    /// The name with its time, and what the way shows, for VoiceOver.
    var spoken: String

    struct Number: Sendable, Hashable {
        var number: String
        var word: String
    }

    var hasDrawing: Bool { !underPhoto.dots.isEmpty }
}

/// A photo on the picture: the image as it lies on the iPhone, what was seen in it, and which part shows.
struct TripSharePhoto {
    var id: AssetID
    var image: UIImage
    var ground: TripPictureGround
    var crop: TripPicturePhoto
}

/// The picture itself, 405 by 540 points. The same for everybody: never larger text, never dark, never bold because the iPhone is set so.
struct TripShareCard: View {
    var page: TripSharePage
    var photo: TripSharePhoto?
    /// How much of the line is drawn, 0 ... 1: the preview draws it once.
    var drawn = 1.0

    static let size = CGSize(width: TripPictureLayout.width, height: TripPictureLayout.height)

    var body: some View {
        // The numbers stand in a row under the name without a photo, and under a photo without a route.
        let inRow = photo == nil || !page.hasDrawing
        let block = TripPictureLayout.block(hasDrawing: page.hasDrawing || photo == nil)
        // Where the name ends: right over the block, or over the row of numbers.
        let titleEnd = photo == nil ? TripPictureLayout.height - TripPictureLayout.rowTop : TripPictureLayout.height - block - 6
        ZStack(alignment: .topLeading) {
            if let photo {
                TripShareGround(photo: photo, block: TripPictureLayout.height - block, title: page.title.height)
            } else {
                RadialGradient(stops: [.init(color: Color(red: 0.114, green: 0.271, blue: 0.314), location: 0),
                                       .init(color: Color(red: 0.063, green: 0.137, blue: 0.165), location: 0.7),
                                       .init(color: Color(red: 0.047, green: 0.102, blue: 0.125), location: 1)],
                               center: UnitPoint(x: 0.6, y: 0.28), startRadius: 0, endRadius: 460)
            }
            TripPictureLine(drawing: photo == nil ? page.alone : page.underPhoto, drawn: drawn)
            words.offset(x: TripPictureLayout.margin, y: titleEnd - page.title.height - TripPictureLayout.kicker)
            numbers(inRow: inRow).offset(x: TripPictureLayout.margin, y: inRow ? TripPictureLayout.height - 44 - 41 : 366)
            mark.frame(width: Self.size.width - TripPictureLayout.margin, height: Self.size.height - 15, alignment: .bottomTrailing)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .clipped()
        .foregroundStyle(FilmStyle.warmWhite)
        .environment(\.colorScheme, .light)
        .environment(\.legibilityWeight, .regular)
        .environment(\.layoutDirection, .leftToRight)
        .dynamicTypeSize(.large)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: TripShareFonts.capitals(page.kicker))
                .font(Font(TripShareFonts.kicker)).tracking(TripShareFonts.kickerTracking)
                .foregroundStyle(FilmStyle.warm)
                .frame(height: 18)
                .padding(.bottom, TripPictureLayout.kicker - 18)
            ForEach(Array(page.title.lines.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line)
                    .font(Font(TripShareFonts.title(page.title.size)))
                    .frame(height: page.title.size * 1.06)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func numbers(inRow: Bool) -> some View {
        let layout = inRow ? AnyLayout(HStackLayout(alignment: .top, spacing: 30)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
        return layout {
            ForEach(page.numbers, id: \.self) { item in
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: item.number)
                        .font(.system(size: 25, weight: .semibold)).monospacedDigit().tracking(-0.25)
                        .frame(height: 27)
                    Text(verbatim: TripShareFonts.capitals(item.word))
                        .font(.system(size: 10.5, weight: .semibold)).tracking(0.95)
                        .opacity(0.82)
                        .frame(height: 14)
                }
                .lineLimit(1)
                .fixedSize()
            }
        }
    }

    private var mark: some View {
        HStack(spacing: 6) {
            AppIconImage(side: 16)
            Text(verbatim: "Albumist").font(.system(size: 12, weight: .semibold))
        }
        .opacity(0.85)
    }
}

/// The photo in the upper part, its lower edge going over into a dark tone of its own.
private struct TripShareGround: View {
    var photo: TripSharePhoto
    /// Where the numbers begin.
    var block: Double
    var title: Double

    var body: some View {
        let tone = Color(red: photo.ground.red, green: photo.ground.green, blue: photo.ground.blue)
        let start = TripPictureGround.veilStart(block: block, title: title), high = TripPictureLayout.height - start
        ZStack(alignment: .topLeading) {
            tone
            Color.clear
                .frame(width: TripPictureLayout.width, height: block + 36)
                .overlay(alignment: .topLeading) {
                    Image(uiImage: photo.image)
                        .resizable()
                        .interpolation(.high)
                        .accessibilityIgnoresInvertColors()
                        .frame(width: photo.crop.width, height: photo.crop.height)
                        .offset(x: photo.crop.x, y: photo.crop.y)
                }
                .clipped()
            LinearGradient(stops: TripPictureGround.veil(title: title).map { .init(color: tone.opacity($0.opacity), location: min(1, $0.location / high)) },
                           startPoint: .top, endPoint: .bottom)
                .frame(height: high)
                .offset(y: start)
        }
    }
}

/// The fonts of the picture, the same for measuring and for drawing.
enum TripShareFonts {
    static let kickerTracking = 1.3
    static var kicker: UIFont { .systemFont(ofSize: 13, weight: .semibold) }
    static func title(_ size: Double) -> UIFont { FilmStyle.editorialUIFont(size: size, weight: .bold) }
    static func name(_ size: Double) -> UIFont { .systemFont(ofSize: size, weight: .semibold) }

    static func capitals(_ text: String) -> String { text.uppercased(with: .current) }

    static func width(_ text: String, _ font: UIFont, tracking: Double = 0) -> Double {
        (text as NSString).size(withAttributes: [.font: font, .kern: tracking]).width.rounded(.up)
    }

    /// Where a word may be divided, in the app's language.
    static func divisions(of word: String) -> [String.Index] {
        let language = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "de") as CFLocale
        guard CFStringIsHyphenationAvailableForLocale(language) else { return [] }
        let text = word as NSString
        var places: [String.Index] = [], end = text.length
        while end > 0 {
            let place = CFStringGetHyphenationLocationBeforeIndex(text as CFString, end, CFRange(location: 0, length: text.length), 0, language, nil)
            guard place != kCFNotFound, place > 0, place < end else { break }
            if let index = Range(NSRange(location: 0, length: place), in: word)?.upperBound { places.append(index) }
            end = place
        }
        return places
    }
}
