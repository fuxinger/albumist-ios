import SwiftUI
import UIKit
import AlbumistMap

struct FilmVeil: View {
    let player: FilmPlayer
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if player.veil > 0, let line = player.jumpLine {
            let increased = contrast == .increased
            let soft = player.flight.jumps.indices.contains(line.jump)
                ? player.pictures.soft[player.flight.jumps[line.jump].to] : nil
            FilmStyle.paper
                .overlay {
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
                            .monospacedDigit()
                            .foregroundStyle(increased ? FilmStyle.veilInkIncreased : FilmStyle.veilInk)
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .minimumScaleFactor(0.5)
                            .padding(.horizontal, Theme.Spacing.xl)
                            .opacity(min(line.opacity / player.veil, 1))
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

struct FilmPhotoLayer: View {
    let player: FilmPlayer
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { proxy in
            if let photo = player.motion.photo {
                Group {
                    if photo.pair > 0, let pair = player.flight.visits[photo.stop].pair, let whole = player.pictures.whole[photo.stop] {
                        stacked(photo, pair: pair, whole: whole, screen: proxy.size)
                    } else if photo.whole > 0, player.flight.wholeFirst == photo.stop, let whole = player.pictures.whole[photo.stop] {
                        wholeFirst(photo, whole: whole, screen: proxy.size)
                    } else if player.flight.edition == .journey,
                              photo.pair == 0,
                              player.pictures.montageCount(for: photo.stop) < 2,
                              player.pictures.presentation[photo.stop] == .editorialPrint,
                              let whole = player.pictures.whole[photo.stop] {
                        editorialPrint(photo, whole: whole, screen: proxy.size)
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
        let rect = Self.rect(photo, origin: player.motion.photoOrigin, screen: screen)
        let shape = RoundedRectangle(cornerRadius: FilmPictures.roundSide / 2 * (1 - photo.growth), style: .continuous)
        let isJourney = player.flight.edition == .journey
        let beat = isJourney ? player.motion.highlightBeat : nil
        let active = player.pictures.montageBeat(beat?.beatIndex ?? 0, for: photo.stop)
        let activeScale = beat?.beatScale ?? photo.scale
        let activeParallax = beat?.parallax ?? player.motion.parallax
        return ZStack {
            if let beat, let prevIdx = beat.previousIndex, beat.mix < 0.999 {
                let prev = player.pictures.montageBeat(prevIdx, for: photo.stop)
                FilmPhotoContent(image: prev.image, depth: isJourney ? prev.depth : nil, targetSize: screen,
                                 size: rect.size, scale: 1.036, scrim: 0, anchor: prev.focus,
                                 parallax: activeParallax.scaled(-0.6), bloom: photo.growth)
            }
            FilmPhotoContent(image: active.image, depth: isJourney ? active.depth : nil, targetSize: screen,
                             size: rect.size, scale: activeScale, scrim: 0,
                             anchor: isJourney ? active.focus : .center, parallax: activeParallax, bloom: photo.growth)
                .opacity(beat?.mix ?? 1.0)
        }
        .overlay { if photo.caption > 0.001 { FilmScrim().opacity(photo.caption) } }
        .clipShape(shape)
        .overlay(shape.stroke(FilmStyle.warmWhite.opacity(1 - photo.growth), lineWidth: 2))
        .shadow(color: .black.opacity(0.4 * (1 - photo.growth)), radius: 4 + 6 * photo.lift, y: 1 + 4 * photo.lift)
        .position(x: rect.midX, y: rect.midY)
    }

    /// Uncut warm-bordered editorial print over the photo's soft colour wash (`Sprint C`), automatically chosen for
    /// panoramas and wide group photos whose faces would otherwise be clipped by a portrait crop.
    private func editorialPrint(_ photo: FilmPhoto, whole: UIImage, screen: CGSize) -> some View {
        let middle = (x: Double(screen.width) / 2, y: Double(screen.height) / 2)
        let origin = player.motion.photoOrigin.map { (x: Double($0.x), y: Double($0.y)) } ?? middle
        let side = Double(FilmPictures.roundSide)
        let aspect = Double(whole.size.width / max(whole.size.height, 1))
        let stage = FilmPhotoStage(origin: origin, side: side, width: Double(screen.width), height: Double(screen.height))
        let targetPlace = FilmPhoto.wholePlace(aspect: aspect, width: Double(screen.width), height: Double(screen.height))
        let rawRect = FilmPhoto.frame(growth: photo.growth, lift: photo.lift, whole: 1.0, aspect: aspect, stage: stage)
        let hasNotes = player.captions.indices.contains(photo.stop) && !player.captions[photo.stop].note.isEmpty
        let desiredLift = (hasNotes ? 20.0 : 0.0) + (typeSize.isAccessibilitySize ? 24.0 : 0.0)
        let safeLift = min(desiredLift, max(targetPlace.y - Double(FilmStyle.controlsClearance) - 12.0, 0)) * photo.growth
        let rect = PhotoPair.Rect(x: rawRect.x, y: rawRect.y - safeLift, width: rawRect.width, height: rawRect.height)
        let grown = photo.growth
        let shape = RoundedRectangle(cornerRadius: PhotoPair.corner * grown + side / 2 * (1 - grown), style: .continuous)
        let cut = player.pictures.cutWindow[photo.stop] ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let inCut = player.pictures.focus[photo.stop] ?? .center
        let fullFocus = UnitPoint(x: cut.minX + inCut.x * cut.width, y: cut.minY + inCut.y * cut.height)
        let printParallax = player.motion.parallax.scaled(FilmParallaxSample.editorialPrintFactor)
        let gentleScale = 1 + (photo.scale - 1) * 0.45

        return FilmPhotoContent(image: whole, depth: player.pictures.depthWhole[photo.stop],
                                targetSize: CGSize(width: targetPlace.width, height: targetPlace.height),
                                size: CGSize(width: rect.width, height: rect.height), scale: gentleScale,
                                scrim: 0, anchor: fullFocus, parallax: printParallax, bloom: photo.growth)
        .clipShape(shape)
        .overlay(shape.strokeBorder(FilmStyle.paper, lineWidth: 2 + 1.25 * grown))
        .shadow(color: .black.opacity(0.36 * grown + 0.4 * (1 - grown)),
                radius: 4 + 6 * photo.lift + 12 * grown,
                y: 1 + 4 * photo.lift + 7 * grown)
        .position(x: rect.midX, y: rect.midY)
    }

    private func stacked(_ photo: FilmPhoto, pair: PhotoPair, whole: UIImage, screen: CGSize) -> some View {
        let middle = (x: Double(screen.width) / 2, y: Double(screen.height) / 2)
        let origin = player.motion.photoOrigin.map { (x: Double($0.x), y: Double($0.y)) } ?? middle
        let side = Double(FilmPictures.roundSide)
        let stage = FilmPhotoStage(origin: origin, side: side, width: Double(screen.width), height: Double(screen.height))
        let rect = pair.firstFrame(share: photo.pair, growth: photo.growth, stage: stage)
        let cut = player.pictures.cutWindow[photo.stop] ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let focus = player.pictures.focus[photo.stop] ?? .center
        let window = PhotoPair.window(
            aspect: Double(whole.size.width / max(whole.size.height, 1)),
            frameAspect: rect.width / max(rect.height, 1),
            from: (x: Double(cut.midX), y: Double(cut.midY)),
            share: photo.pair,
            scale: 1 + (photo.scale - 1) * (1 - photo.pair),
            focus: (x: Double(cut.minX + focus.x * cut.width), y: Double(cut.minY + focus.y * cut.height))
        )
        let printed = photo.pair * photo.growth
        let shape = RoundedRectangle(
            cornerRadius: PhotoPair.corner * photo.pair + (side / 2 - PhotoPair.corner * photo.pair) * (1 - photo.growth),
            style: .continuous
        )
        return FilmPrintContent(image: whole, window: window, size: CGSize(width: rect.width, height: rect.height))
            .overlay { FilmScrim().opacity(photo.caption * (1 - photo.pair)) }
            .clipShape(shape)
            .overlay(shape.strokeBorder(FilmStyle.warmWhite.opacity(max(printed, 1 - photo.growth)), lineWidth: 2 + 2 * printed))
            .shadow(color: .black.opacity(0.32 * printed + 0.4 * (1 - photo.growth)), radius: 4 + 10 * printed, y: 1 + 7 * printed)
            .position(x: rect.midX, y: rect.midY)
    }

    private func wholeFirst(_ photo: FilmPhoto, whole: UIImage, screen: CGSize) -> some View {
        let middle = (x: Double(screen.width) / 2, y: Double(screen.height) / 2)
        let origin = player.motion.photoOrigin.map { (x: Double($0.x), y: Double($0.y)) } ?? middle
        let side = Double(FilmPictures.roundSide)
        let aspect = Double(whole.size.width / max(whole.size.height, 1))
        let stage = FilmPhotoStage(origin: origin, side: side, width: Double(screen.width), height: Double(screen.height))
        let rect = FilmPhoto.frame(growth: photo.growth, lift: photo.lift, whole: photo.whole, aspect: aspect, stage: stage)
        let cut = player.pictures.cutWindow[photo.stop] ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let focus = player.pictures.focus[photo.stop] ?? .center
        let window = PhotoPair.window(
            aspect: aspect,
            frameAspect: rect.width / max(rect.height, 1),
            from: (x: Double(cut.midX), y: Double(cut.midY)),
            share: photo.whole,
            scale: 1 + (photo.scale - 1) * (1 - photo.whole),
            focus: (x: Double(cut.minX + focus.x * cut.width), y: Double(cut.minY + focus.y * cut.height))
        )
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

    static func rect(_ photo: FilmPhoto, origin: CGPoint?, screen: CGSize) -> CGRect {
        let point = origin ?? CGPoint(x: screen.width / 2, y: screen.height / 2)
        let stage = FilmPhotoStage(origin: (x: Double(point.x), y: Double(point.y)), side: Double(FilmPictures.roundSide),
                                   width: Double(screen.width), height: Double(screen.height))
        let frame = FilmPhoto.frame(growth: photo.growth, lift: photo.lift, stage: stage)
        return CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
    }
}

struct FilmSecondLayer: View {
    let player: FilmPlayer

    var body: some View {
        GeometryReader { proxy in
            if let second = player.motion.second, let image = player.pictures.second[second.stop] {
                let middle = (x: Double(proxy.size.width) / 2, y: Double(proxy.size.height) / 2)
                let origin = player.motion.photoOrigin.map { (x: Double($0.x), y: Double($0.y)) } ?? middle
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
                    .shadow(color: .black.opacity(0.45 * second.growth), radius: 14, y: 7)
                    .opacity(second.opacity)
                    .position(x: rect.midX, y: rect.midY)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct FilmNameScrim: View {
    let player: FilmPlayer

    var body: some View {
        let opacity = player.motion.captionOpacity
        if let stop = player.activePhotoStop, opacity > 0, player.flight.visits.indices.contains(stop) {
            let isStacked = player.flight.visits[stop].pair?.form == .stacked
            let isEditorialPrint = player.flight.visits[stop].pair == nil
                && player.flight.wholeFirst != stop
                && player.pictures.presentation[stop] == .editorialPrint
            if isStacked || isEditorialPrint {
                FilmScrim()
                    .opacity(opacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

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

struct FilmPhotoContent: View {
    let image: UIImage?
    var depth: FilmDepthMap? = nil
    var targetSize: CGSize = .zero
    let size: CGSize
    let scale: Double
    let scrim: Double
    var anchor: UnitPoint = .center
    var parallax: FilmParallaxSample = .zero
    var bloom: Double = 1.0

    var body: some View {
        Group {
            if let image {
                if let depth {
                    FilmDepthPhotoRepresentable(image: image, depth: depth,
                                                targetPoints: targetSize.width > 0 ? targetSize : size,
                                                viewSize: size, scale: scale, anchor: anchor, parallax: parallax,
                                                bloom: bloom)
                } else {
                    Image(uiImage: image)
                        .resizable()
                        .accessibilityIgnoresInvertColors()
                        .scaledToFill()
                        .scaleEffect(scale, anchor: anchor)
                }
            } else {
                Rectangle().fill(Color(white: 0.16))
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .overlay {
            if scrim > 0.001 {
                FilmScrim().opacity(scrim)
            }
        }
    }
}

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
