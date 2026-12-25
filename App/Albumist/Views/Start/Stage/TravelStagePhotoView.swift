import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The stage's photo: the title photo at rest, over it the seconds in which it moves (`TravelStageShowView`), and behind the words the same
/// photo a little out of focus. It goes along with the page more slowly than the sheet, and grows from its upper edge when the page is pulled
/// down, so nothing opens over it. Until a photo is there, and where none is sharp on this iPhone, a calm ground (`TravelStageGround`).
struct TravelStagePhotoView: View {
    let stage: TravelStageState
    let flight: TravelStageFlight
    /// The stage's height; the photo is a little higher and goes on under the sheet.
    var height: Double
    var hidesPreview: Bool
    /// Nil where no words stand on it.
    var words: TravelStageShade.Words?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // Words under the photo, not on it: nothing of it goes on under them, also not while the page is scrolled.
        let width = stage.width, isLow = words == nil, whole = isLow ? height : stage.photoHeight
        ZStack(alignment: .top) {
            if hidesPreview {
                HiddenCoverPreview()
            } else if isLow {
                CoverPlaceholder(colors: stage.ground ?? [], symbol: stage.ground == nil ? nil : OrganizationArea.trips.symbol)
            } else {
                // Without the covers' sign: it stood behind the trip's name.
                TravelStageGroundView(ground: TravelStageGround(of: stage, isDark: scheme == .dark))
            }
            if let title = stage.title, !hidesPreview {
                Image(decorative: title.picture, scale: 1)
                    .resizable()
                    .accessibilityIgnoresInvertColors()
                    .frame(width: width, height: stage.photoHeight)
                    .transition(.opacity)
                    .id(title.id)
                TravelStageLight(stage: stage, flight: flight, title: title, size: CGSize(width: width, height: stage.photoHeight))
                TravelStageTiltView(stage: stage, title: title, size: CGSize(width: width, height: stage.photoHeight))
                TravelStageShowView(stage: stage, size: CGSize(width: width, height: stage.photoHeight))
                if let words {
                    TravelStageSoftView(stage: stage, words: words)
                        .modifier(TravelStageSoftFollows(flight: flight))
                }
            }
        }
        .animation(CoverPhoto.fade, value: stage.title?.id)
        .frame(width: width, height: whole, alignment: .top)
        .clipped()
        .visualEffect { [height] content, proxy in
            let way = -proxy.frame(in: .global).minY, now = TravelStage.scrolled(way, stage: height)
            return content
                .scaleEffect(now.photoGrows, anchor: .top)
                .offset(y: way <= 0 ? way : isLow ? 0 : way - now.photoUp)
        }
        // Under the sheet the photo goes on; the page's own measure is the stage.
        .frame(width: width, height: height, alignment: .top)
        .accessibilityHidden(true)
    }
}

/// The title photo in its own light (HDR, A194), over it at rest in the very same cut (`BrightCopy`): softened, for words stand on it. The
/// moving seconds and the film have ordinary pictures, so it goes before the way into the film begins.
private struct TravelStageLight: View {
    let stage: TravelStageState
    let flight: TravelStageFlight
    var title: TravelStagePhoto
    var size: CGSize

    var body: some View {
        let isAway = flight.isPressed || flight.isBusy
        BrightCopy(id: title.id, ordinary: title.whole, size: size, density: title.closer, place: .underWords,
                   isWanted: stage.run == nil && !isAway) { bright in
            let whole = CGSize(width: size.width / title.window.width, height: size.height / title.window.height)
            Image(uiImage: bright)
                .resizable()
                .accessibilityIgnoresInvertColors()
                .frame(width: whole.width, height: whole.height)
                .offset(x: -title.window.minX * whole.width, y: -title.window.minY * whole.height)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .clipped()
                // The shade under the words stands up to it (`TravelStageShade`).
                .onAppear { stage.lit = title.id }
                .onDisappear { if stage.lit == title.id { stage.lit = nil } }
                // A tilt draws the photo anew, as bright as this.
                .onChange(of: ObjectIdentifier(bright), initial: true) { stage.tilt.shines(bright) }
                .onDisappear { stage.tilt.shines(nil) }
        }
        .opacity(isAway ? 0 : 1)
        .animation(.easeOut(duration: 0.2), value: isAway)
    }
}

private struct TravelStageSoftFollows: ViewModifier {
    let flight: TravelStageFlight
    func body(content: Content) -> some View { content.opacity(flight.words) }
}

/// The photo behind the words, out of focus: fine things there do not run through the letters.
private struct TravelStageSoftView: View {
    let stage: TravelStageState
    var words: TravelStageShade.Words

    var body: some View {
        let height = stage.photoHeight, from = max(words.top - 60, 0) / height, to = min((words.top + 60) / height, 1)
        ZStack {
            ForEach(Array(stage.photos.enumerated()), id: \.element.id) { index, photo in
                if let soft = photo.soft {
                    Image(decorative: soft, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .accessibilityIgnoresInvertColors()
                        .frame(width: stage.width * photo.softer.width, height: height * photo.softer.height)
                        .modifier(TravelStageSoftTilts(stage: stage, photo: photo, size: CGSize(width: stage.width, height: height)))
                        .modifier(TravelStageSeen(isSeen: index == stage.main))
                }
            }
        }
        .frame(width: stage.width, height: height)
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: from), .init(color: .black.opacity(0.6), location: to)], startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
    }
}

/// The dark ground under the words, from the photo that is seen now.
struct TravelStageShadeView: View {
    let stage: TravelStageState
    var words: TravelStageShade.Words
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let increased = contrast == .increased
        ZStack {
            if stage.photos.isEmpty, let look = TravelStageGround(of: stage, isDark: scheme == .dark).look {
                layer(TravelStageShade(look, words: words, increased: increased))
            }
            ForEach(Array(stage.photos.enumerated()), id: \.element.id) { index, photo in
                layer(TravelStageShade(photo.look, words: words, increased: increased, light: stage.light(of: photo)))
                    .animation(.easeInOut(duration: 0.4), value: stage.lit)
                    .modifier(TravelStageSeen(isSeen: index == stage.main))
            }
        }
        .frame(width: words.width, height: words.height)
        .accessibilityHidden(true)
    }

    private func layer(_ shade: TravelStageShade) -> some View {
        let tint = Color(.sRGB, red: shade.tint.x, green: shade.tint.y, blue: shade.tint.z)
        let stops = shade.stops.map { Gradient.Stop(color: tint.opacity($0.opacity), location: $0.location) }
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }
}

extension TravelStageGround {
    @MainActor
    init(of stage: TravelStageState, isDark: Bool) {
        self.init(preview: (stage.ground ?? []).map { color in
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
            UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: nil)
            return SIMD3(Double(red), Double(green), Double(blue))
        }, isDark: isDark)
    }
}

private struct TravelStageGroundView: View {
    var ground: TravelStageGround

    var body: some View {
        MeshGradient(width: 2, height: 2, points: [[0, 0], [1, 0], [0, 1], [1, 1]],
                     colors: ground.corners.map { Color(.sRGB, red: $0.x, green: $0.y, blue: $0.z) })
    }
}

/// Tells the page whether the clock and the gear are black or white on the photo that is seen now, and how strong their veil is
/// (`TravelStageShade`).
struct TravelStageSignsReader: View {
    let stage: TravelStageState
    var height: Double
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let photo = stage.photos.indices.contains(stage.main) ? stage.photos[stage.main] : nil
        let look = photo?.look ?? TravelStageGround(of: stage, isDark: scheme == .dark).look
        // Only the sky counts here, not where the words stand.
        let words = TravelStageShade.Words(width: stage.width, height: height, top: 0, lineFoot: 0, lineEnd: 0, nameFoot: 0, nameEnd: 0)
        let shade = look.map {
            TravelStageShade($0, words: words, increased: contrast == .increased, light: photo.map(stage.light(of:)) ?? .standard)
        }
        Color.clear
            .onChange(of: shade.map { TravelStageState.Signs(isDark: $0.hasDarkSigns, veil: $0.veil) }, initial: true) { _, signs in
                if let signs { stage.signs = signs }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The next photo's ground comes in over the last one's, which goes only then: between the two the words never lose theirs.
private struct TravelStageSeen: ViewModifier {
    var isSeen: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isSeen ? 1 : 0)
            .animation(isSeen ? .easeOut(duration: 0.3) : .easeOut(duration: 0.3).delay(0.3), value: isSeen)
    }
}

/// The veil under the clock, the signs beside it and the gear: light under black signs, dark under white ones, only as strong as the photo
/// needs it. While words and photos pass under the clock it is dark, whatever the photo is like. It stands with the screen, not with the page.
struct TravelStageVeil: View {
    let stage: TravelStageState
    let flight: TravelStageFlight

    var body: some View {
        let isDark = stage.signs.isDark && !stage.isMoving, strength = stage.isMoving ? max(stage.signs.veil, 0.55) : stage.signs.veil
        let ground = isDark ? Color.white : Color.black
        LinearGradient(stops: [.init(color: ground.opacity(strength), location: 0), .init(color: ground.opacity(0.7 * strength), location: 0.45),
                               .init(color: ground.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(width: stage.width, height: 116)
            .opacity(stage.showsBar || flight.hidesBars ? 0 : 1)
            .animation(.easeOut(duration: 0.3), value: stage.isMoving)
            .animation(.easeOut(duration: 0.3), value: stage.signs)
            .animation(.easeOut(duration: 0.3), value: stage.showsBar)
            .visualEffect { content, proxy in content.offset(y: -proxy.frame(in: .global).minY) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
