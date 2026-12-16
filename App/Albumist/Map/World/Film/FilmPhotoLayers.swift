import MapKit
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

// The trip film's layers between the map and its titles (`FilmStage`): a time jump's veil, the stop's photo and its
// second, the wash under the place's name, and the place and its day on the photo.

/// A time jump's veil over the map (Fable's idea 3: „ein weicher, heller Schleier im Ton der Reise …, darin die Zeile
/// „Zwei Tage später · 900 km““): warm paper with the next stop's photo showing through as a soft wash of its colours
/// (`FilmPictures.soft`, the tone the film already covers the map with under a photo), and the line in the middle.
/// VoiceOver hears the line as an announcement (`FilmPlayer.announceJump`).
struct FilmVeil: View {
    let player: FilmPlayer
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if let line = player.jumpLine, player.veil > 0, player.flight.jumps.indices.contains(line.jump) {
            let increased = contrast == .increased
            let soft = player.pictures.soft[player.flight.jumps[line.jump].to]
            ZStack {
                FilmStyle.paper
                if let soft {
                    Image(uiImage: soft)
                        .resizable()
                        .interpolation(.high)
                        .accessibilityIgnoresInvertColors()
                        .scaledToFill()
                        .opacity(increased ? FilmStyle.veilToneIncreased : FilmStyle.veilTone)
                }
                if player.jumpWords.indices.contains(line.jump) {
                    Text(verbatim: player.jumpWords[line.jump])
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(increased ? FilmStyle.veilInkIncreased : FilmStyle.veilInk)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, Theme.Spacing.xl)
                        // The line's share of the veil: the whole veil fades with `veil` below.
                        .opacity(min(line.opacity / player.veil, 1))
                        .dynamicTypeSize(...FilmStyle.largestType)
                }
            }
            .clipped()
            .opacity(player.veil)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// The stop's photo, from its round marker on the map to the whole screen and back (`FilmPhoto.growth`). Stacked with
/// a second photo (Fable's idea 5), it goes from the whole screen to a print above the second and shows whole there.
struct FilmPhotoLayer: View {
    let player: FilmPlayer

    var body: some View {
        GeometryReader { proxy in
            if let photo = player.photo {
                Group {
                    if photo.pair > 0, let pair = player.flight.visits[photo.stop].pair, let whole = player.pictures.whole[photo.stop] {
                        stacked(photo, pair: pair, whole: whole, screen: proxy.size)
                    } else if photo.whole > 0, let whole = player.pictures.whole[photo.stop] {
                        wholeFirst(photo, whole: whole, screen: proxy.size)
                    } else {
                        single(photo, screen: proxy.size)
                    }
                }
                .opacity(photo.opacity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Foto"))
                .accessibilityValue(Text(verbatim: caption(photo.stop)))
                .accessibilityIdentifier("worldmap.film.station")
            }
        }
        .allowsHitTesting(false)
    }

    private func single(_ photo: FilmPhoto, screen: CGSize) -> some View {
        let rect = Self.rect(photo, origin: player.photoOrigin, screen: screen)
        let shape = RoundedRectangle(cornerRadius: FilmPictures.roundSide / 2 * (1 - photo.growth), style: .continuous)
        // The new film comes closer to where the eye goes first; today's film to the photo's middle.
        let anchor: UnitPoint = player.flight.edition == .journey ? player.pictures.focus[photo.stop] ?? .center : .center
        return FilmPhotoContent(image: player.pictures.large[photo.stop], size: rect.size, scale: photo.scale, scrim: photo.caption,
                                anchor: anchor)
            .clipShape(shape)
            .overlay(shape.stroke(FilmStyle.warmWhite.opacity(1 - photo.growth), lineWidth: 2))
            // Lifted above its place (two beats), the small card casts a softer shadow farther down.
            .shadow(color: .black.opacity(0.4 * (1 - photo.growth)), radius: 4 + 6 * photo.lift, y: 1 + 4 * photo.lift)
            .position(x: rect.midX, y: rect.midY)
    }

    /// The first of two landscape photos: its whole photo (`FilmPictures.whole`), at first exactly the screen's cut
    /// (`large`, its window `cutWindow`) and as near as it came, then more of it as its frame takes its own shape.
    private func stacked(_ photo: FilmPhoto, pair: PhotoPair, whole: UIImage, screen: CGSize) -> some View {
        let middle = (x: Double(screen.width) / 2, y: Double(screen.height) / 2)
        let origin = player.photoOrigin.map { (x: Double($0.x), y: Double($0.y)) } ?? middle
        let side = Double(FilmPictures.roundSide)
        let stage = FilmPhotoStage(origin: origin, side: side, width: Double(screen.width), height: Double(screen.height))
        let rect = pair.firstFrame(share: photo.pair, growth: photo.growth, stage: stage)
        let cut = player.pictures.cutWindow[photo.stop] ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let focus = player.pictures.focus[photo.stop] ?? .center
        let window = PhotoPair.window(aspect: Double(whole.size.width / max(whole.size.height, 1)), frameAspect: rect.width / max(rect.height, 1),
                                      from: (x: Double(cut.midX), y: Double(cut.midY)), share: photo.pair,
                                      scale: 1 + (photo.scale - 1) * (1 - photo.pair),
                                      focus: (x: Double(cut.minX + focus.x * cut.width), y: Double(cut.minY + focus.y * cut.height)))
        let printed = photo.pair * photo.growth
        let shape = RoundedRectangle(cornerRadius: PhotoPair.corner * photo.pair + (side / 2 - PhotoPair.corner * photo.pair) * (1 - photo.growth),
                                     style: .continuous)
        return FilmPrintContent(image: whole, window: window, size: CGSize(width: rect.width, height: rect.height))
            .overlay {
                // Where the whole screen showed it, the name's dark wash; as a print the name stands under it (`FilmNameScrim`).
                FilmScrim().opacity(photo.caption * (1 - photo.pair))
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(FilmStyle.warmWhite.opacity(max(printed, 1 - photo.growth)), lineWidth: 2 + 2 * printed))
            .shadow(color: .black.opacity(0.32 * printed + 0.4 * (1 - photo.growth)), radius: 4 + 10 * printed, y: 1 + 7 * printed)
            .position(x: rect.midX, y: rect.midY)
    }

    /// Fable's version 2, Ort 1 (T1d): the whole photo (`FilmPictures.whole`) grows out of its place into the middle of
    /// the screen and stands there uncut over its soft tone (`FilmBackdrop`), then pushes on to the screen's cut (`large`,
    /// its window `cutWindow`). Filling the screen, it is every other photo again (`single`), as sharp as they are.
    private func wholeFirst(_ photo: FilmPhoto, whole: UIImage, screen: CGSize) -> some View {
        let middle = (x: Double(screen.width) / 2, y: Double(screen.height) / 2)
        let origin = player.photoOrigin.map { (x: Double($0.x), y: Double($0.y)) } ?? middle
        let side = Double(FilmPictures.roundSide)
        let aspect = Double(whole.size.width / max(whole.size.height, 1))
        let stage = FilmPhotoStage(origin: origin, side: side, width: Double(screen.width), height: Double(screen.height))
        let rect = FilmPhoto.frame(growth: photo.growth, lift: photo.lift, whole: photo.whole, aspect: aspect, stage: stage)
        let cut = player.pictures.cutWindow[photo.stop] ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let focus = player.pictures.focus[photo.stop] ?? .center
        let window = PhotoPair.window(aspect: aspect, frameAspect: rect.width / max(rect.height, 1), from: (x: Double(cut.midX), y: Double(cut.midY)),
                                      share: photo.whole, scale: 1 + (photo.scale - 1) * (1 - photo.whole),
                                      focus: (x: Double(cut.minX + focus.x * cut.width), y: Double(cut.minY + focus.y * cut.height)))
        // Standing whole, it has a print's corners and a soft shadow on its tone; filling the screen, neither.
        let standing = photo.whole * photo.growth
        let shape = RoundedRectangle(cornerRadius: PhotoPair.corner * standing + side / 2 * (1 - photo.growth), style: .continuous)
        return FilmPrintContent(image: whole, window: window, size: CGSize(width: rect.width, height: rect.height))
            .overlay { FilmScrim().opacity(photo.caption) }
            .clipShape(shape)
            .overlay(shape.stroke(FilmStyle.warmWhite.opacity(1 - photo.growth), lineWidth: 2))
            .shadow(color: .black.opacity(0.32 * standing + 0.4 * (1 - photo.growth)), radius: 4 + 6 * photo.lift + 10 * standing,
                    y: 1 + 4 * photo.lift + 7 * standing)
            .position(x: rect.midX, y: rect.midY)
    }

    private func caption(_ stop: Int) -> String {
        player.captions.indices.contains(stop) ? player.captions[stop].spoken : ""
    }

    /// The photo's frame (`FilmPhoto.frame`): the round marker's square at `origin` at growth 0, the whole screen at 1,
    /// lifted above its place as two beats' small card.
    static func rect(_ photo: FilmPhoto, origin: CGPoint?, screen: CGSize) -> CGRect {
        let point = origin ?? CGPoint(x: screen.width / 2, y: screen.height / 2)
        let stage = FilmPhotoStage(origin: (x: Double(point.x), y: Double(point.y)), side: Double(FilmPictures.roundSide),
                                   width: Double(screen.width), height: Double(screen.height))
        let frame = FilmPhoto.frame(growth: photo.growth, lift: photo.lift, stage: stage)
        return CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
    }
}

/// The second photo of a stop with two (Fable's idea 5): a slightly smaller print with a fine light border and a soft
/// shadow, gliding in over the first and going back into the stop's point before it (`FilmSecondPhoto`). The place's
/// element (`FilmPhotoLayer`) speaks for both.
struct FilmSecondLayer: View {
    let player: FilmPlayer

    var body: some View {
        GeometryReader { proxy in
            if let second = player.second, let image = player.pictures.second[second.stop] {
                let middle = (x: Double(proxy.size.width) / 2, y: Double(proxy.size.height) / 2)
                let origin = player.photoOrigin.map { (x: Double($0.x), y: Double($0.y)) } ?? middle
                let side = Double(FilmPictures.roundSide)
                let stage = FilmPhotoStage(origin: origin, side: side, width: Double(proxy.size.width), height: Double(proxy.size.height))
                let rect = second.pair.secondFrame(slide: second.slide, growth: second.growth, stage: stage)
                let shape = RoundedRectangle(cornerRadius: PhotoPair.corner + (side / 2 - PhotoPair.corner) * (1 - second.growth),
                                             style: .continuous)
                let window = PhotoPair.window(aspect: Double(image.size.width / max(image.size.height, 1)),
                                              frameAspect: rect.width / max(rect.height, 1), from: (x: 0.5, y: 0.5), share: 1)
                FilmPrintContent(image: image, window: window, size: CGSize(width: rect.width, height: rect.height))
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(FilmStyle.warmWhite, lineWidth: 2 + (PhotoPair.border - 2) * second.growth))
                    .shadow(color: .black.opacity(0.32 * second.growth), radius: 14, y: 8)
                    .position(x: rect.midX, y: rect.midY)
                    .opacity(second.opacity)
                    .accessibilityHidden(true)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The name's dark wash at the bottom of the screen under two stacked photos: the name stays as readable as on a photo
/// filling the screen. It lies under the photos, so it darkens only the soft wash around them, and it is there at once:
/// the first photo hides it until it moves up (its own wash goes as it moves, `FilmPhotoLayer.stacked`).
struct FilmNameScrim: View {
    let player: FilmPlayer

    var body: some View {
        if let photo = player.photo, photo.caption > 0, player.flight.visits[photo.stop].pair?.form == .stacked {
            FilmScrim()
                .opacity(photo.caption)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// A photo showing `window` of itself (shares of its width and height, the frame's own shape: `PhotoPair.window`) in a
/// frame of `size`.
private struct FilmPrintContent: View {
    let image: UIImage
    let window: PhotoPair.Rect
    let size: CGSize

    var body: some View {
        let width = size.width / CGFloat(max(window.width, 1e-6))
        let height = size.height / CGFloat(max(window.height, 1e-6))
        Image(uiImage: image)
            .resizable()
            .interpolation(.high)
            .accessibilityIgnoresInvertColors()
            .frame(width: width, height: height)
            .offset(x: -CGFloat(window.x) * width, y: -CGFloat(window.y) * height)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
    }
}

/// The dark wash under the place's name (`FilmPhotoContent`). Over a white photo the name keeps at least 3:1 where it
/// starts (large text) and the day under it 7:1; with Increase Contrast the name 5:1 (second check 2.12.2026, K10). At
/// the accessibility sizes the name takes up to three lines and starts near the middle (the largest size on a small
/// iPhone: from about 42 % of the height), so the wash starts higher and is darker: at least 4.5:1 over a white photo
/// from 40 % of the height down (contrast audit 4.12.2026: "Reykjavík" at 64 % of the height had 0.49 of the wash over
/// bright leaves and failed twice; the same values as main's fix in PR #95, Z114).
private struct FilmScrim: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let increased = contrast == .increased
        let stops = typeSize.isAccessibilitySize
            ? [Gradient.Stop(color: .clear, location: 0.1),
               Gradient.Stop(color: .black.opacity(increased ? 0.7 : 0.55), location: 0.35),
               Gradient.Stop(color: .black.opacity(increased ? 0.85 : 0.75), location: 0.6)]
            : [Gradient.Stop(color: .clear, location: 0.35),
               Gradient.Stop(color: .black.opacity(increased ? 0.6 : 0.45), location: 0.6),
               Gradient.Stop(color: .black.opacity(increased ? 0.8 : 0.7), location: 0.85)]
        LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }
}

private struct FilmPhotoContent: View {
    let image: UIImage?
    let size: CGSize
    let scale: Double
    /// How much of the dark wash under the place's name shows (0 ... 1). Over a white photo the name keeps at least 3:1
    /// where it starts (large text) and the day under it 7:1; with Increase Contrast the name 5:1 (second check
    /// 2.12.2026, K10). At the accessibility sizes the name takes up to three lines and starts near the middle (the
    /// largest size on a small iPhone: from about 42 % of the height), so the wash starts higher and is darker: at
    /// least 4.5:1 over a white photo from 40 % of the height down (contrast audit 4.12.2026: "Reykjavík" at 64 % of
    /// the height had 0.49 of the wash over bright leaves and failed twice).
    let scrim: Double
    /// Where the photo comes closer to: where the eye goes first in it (`FilmPictures.focus`).
    var anchor: UnitPoint = .center

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .accessibilityIgnoresInvertColors()
                    .scaledToFill()
                    .scaleEffect(scale, anchor: anchor)
            } else {
                Rectangle().fill(Color(white: 0.16))
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .overlay { FilmScrim().opacity(scrim) }
    }
}

/// The place and its day on the photo, bottom left; large text wraps and shrinks a little, never cut (S-39). At a stop
/// with two photos (Fable's idea 5, risk „bei größter Schrift nur ein Bildtext“) it keeps under the lower one: it grows
/// only as far as the film's other words (`FilmStyle.largestType`), and from the larger accessibility sizes on it is the
/// place alone (blind check 3.12.2026: at the largest size the place and its day ran over the lower photo).
struct FilmCaption: View {
    let player: FilmPlayer
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let photo = player.photo, photo.caption > 0, player.captions.indices.contains(photo.stop) {
            let caption = player.captions[photo.stop]
            let paired = player.flight.visits.indices.contains(photo.stop) && player.flight.visits[photo.stop].pair != nil
            let combined = player.flight.combined
            VStack(alignment: .leading, spacing: 4) {
                if combined {
                    FilmCaptionPlace(place: caption.place, width: CGFloat(player.flight.lens.width) - 2 * Theme.Spacing.xl)
                } else {
                    Text(verbatim: caption.place)
                        .font(.largeTitle.weight(.semibold))
                        .lineLimit(3)
                        .minimumScaleFactor(0.6)
                }
                if !caption.detail.isEmpty, combined || !(paired && typeSize.isAccessibilitySize) {
                    // The combined film: the date on one line (film review 4.12.2026, „Datum einzeilig“).
                    Text(verbatim: caption.detail)
                        .font(.body)
                        .lineLimit(combined ? 1 : 2)
                        .minimumScaleFactor(combined ? 0.5 : 0.7)
                }
                ForEach(caption.note, id: \.self) { line in
                    Text(verbatim: line)
                        .font(.body)
                        .lineLimit(3)
                        .minimumScaleFactor(0.7)
                }
            }
            // The combined film grows with the text at every size, two photos too (film review 4.12.2026: „kein Deckel bei
            // AX1“, Apple's larger text sizes).
            .dynamicTypeSize(...(paired && !combined ? FilmStyle.largestType : DynamicTypeSize.accessibility5))
            .foregroundStyle(FilmStyle.warmWhite)
            .shadow(color: .black.opacity(0.35), radius: 8, y: 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.bottom, 40)
            .opacity(photo.caption)
            // The photo's element says it (`FilmPhotoLayer`).
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        }
    }
}

/// The combined film's place on the photo (film review 4.12.2026, „Ortsname nie mitten im Wort trennen (eigene Zeile, dort
/// höchstens leicht verkleinern)“): as large as the caption's place, smaller only as far as its longest word needs to fit
/// on one line of `width` points, so a long name wraps between its words, never inside one.
private struct FilmCaptionPlace: View {
    let place: String
    let width: CGFloat
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 34

    var body: some View {
        Text(verbatim: place)
            .font(.system(size: Self.fitted(place, size: size, width: width), weight: .semibold))
            .lineLimit(3)
            // More than three lines even so: all of it a little smaller, still never inside a word.
            .minimumScaleFactor(0.6)
    }

    /// `size`, or smaller so the longest word of `place` takes at most `width` points (a little room kept).
    static func fitted(_ place: String, size: CGFloat, width: CGFloat) -> CGFloat {
        let font = UIFont.systemFont(ofSize: size, weight: .semibold)
        let longest = place.split(whereSeparator: \.isWhitespace)
            .map { (String($0) as NSString).size(withAttributes: [.font: font]).width }
            .max() ?? 0
        let room = width * 0.97
        return longest > room && longest > 0 ? max(size * room / longest, 1) : size
    }
}
