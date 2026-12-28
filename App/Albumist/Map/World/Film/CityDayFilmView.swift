import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The film of one day in one town: „Lichtbogen eines Tages“ (`CityDayFilm`, `Sprint C`).
/// Every photo stands 100 % uncut over its real astronomical solar colour wash (`CityDaySolarBackdrop`) with subtle
/// 2.5D spatial parallax (`CityDayPlayer.depth`); the town's muted map illuminates each photo spot in chronological
/// daylight order with zero invented route lines or camera flights; the closing page gathers three moments under the
/// day's solar arc (`CityDayPageArcHeader`).
struct CityDayFilmView: View {
    let town: String
    let film: CityDayFilm
    let images: [Int: UIImage]
    var onClose: () -> Void
    var onAgain: () -> Void
    var onFrame: (@MainActor (Double) -> Void)?
    #if DEBUG
    var log: (@MainActor (String) -> Void)?
    #endif
    @State private var player: CityDayPlayer?
    @State private var pausedEarly = false
    @State private var holdingInspect = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    init(
        town: String,
        film: CityDayFilm,
        images: [Int: UIImage],
        onClose: @escaping () -> Void = {},
        onAgain: @escaping () -> Void = {},
        onFrame: (@MainActor (Double) -> Void)? = nil
    ) {
        self.town = town
        self.film = film
        self.images = images
        self.onClose = onClose
        self.onAgain = onAgain
        self.onFrame = onFrame
    }

    var body: some View {
        let activeFilm = player?.activeFilm(reduceMotion: reduceMotion) ?? film.withCalm(film.calm || reduceMotion)
        let time = player?.time ?? 0
        let frame = activeFilm.frame(at: time)
        GeometryReader { outer in
            let insets = outer.safeAreaInsets
            ZStack {
                CityDayStage(town: town, film: activeFilm, frame: frame, time: time, images: images,
                             soft: player?.soft ?? [:], depths: player?.depth ?? [:], player: player,
                             insets: insets, onClose: close, onAgain: again)
                    .filmHoldToInspect(
                        enabled: scenePhase == .active && player != nil && !(player?.isFinished ?? true) && frame.page < 0.5,
                        isRunning: { player?.isRunning ?? false },
                        isHolding: $holdingInspect,
                        onPause: { player?.pause() },
                        onResume: { if scenePhase == .active { player?.resume() } }
                    )
                CityDayControls(player: player, pageShown: frame.page, pausedEarly: pausedEarly,
                                onEarlyPause: { pausedEarly.toggle() }, onClose: close)
                    .opacity(holdingInspect ? 0.18 : 1.0)
                    .animation(.easeOut(duration: 0.2), value: holdingInspect)
            }
            .background(Color.black)
            .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .keepsScreenAwake(while: player.map { $0.isRunning && !$0.isFinished } ?? false)
        .onAppear { startPlayer() }
        .onDisappear { player?.stop() }
        .onChange(of: scenePhase) {
            if scenePhase != .active {
                if let player { player.pause() } else { pausedEarly = true }
            }
        }
    }

    private func startPlayer() {
        guard player == nil else { return }
        let made = CityDayPlayer(film: film, images: images, reduceMotion: reduceMotion, onFrame: onFrame)
        #if DEBUG
        made.log = log
        #endif
        player = made
        made.start()
        if pausedEarly || scenePhase != .active { made.pause() }
    }

    private func close() {
        player?.stop()
        onClose()
    }

    private func again() {
        player?.stop()
        onAgain()
    }
}

private struct CityDayStage: View {
    let town: String
    let film: CityDayFilm
    let frame: CityDayFilm.Frame
    let time: Double
    let images: [Int: UIImage]
    let soft: [Int: UIImage]
    let depths: [Int: FilmDepthMap]
    let player: CityDayPlayer?
    let insets: EdgeInsets
    let onClose: () -> Void
    let onAgain: () -> Void

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let region = film.region, let start = film.mapStart, time < mapGone {
                    CityDayMap(points: film.points, pointGlows: frame.light.pointGlows, start: start, end: region,
                               settled: frame.mapSettled, player: player)
                    if frame.map > 0.001 {
                        CityDayMapSolarWash(solar: frame.light.solar, safeBottom: insets.bottom)
                            .opacity(frame.map)
                    }
                }
                Color.black.opacity(1 - frame.map)
                ForEach(frame.photos, id: \.photo) { layer in
                    let rawShift = frame.light.photoParallax[layer.photo] ?? 0
                    let sample = film.calm
                        ? .zero
                        : FilmParallaxSample(
                            x: rawShift * FilmParallaxSample.cityDayFactor,
                            y: -0.18 * abs(rawShift) * FilmParallaxSample.cityDayFactor,
                            envelope: layer.opacity
                        )
                    let hasDepth = !film.calm && depths[layer.photo] != nil
                    CityDayPhoto(image: images[layer.photo], soft: soft[layer.photo],
                                 depth: film.calm ? nil : depths[layer.photo],
                                 solar: frame.light.solar, parallax: sample)
                        .opacity(layer.opacity)
                        .offset(y: (hasDepth ? 0 : layer.rise) * proxy.size.height)
                }
                CityDayLightArcDial(summary: film.lightArc.summary, moment: frame.light, topInset: insets.top)
                CityDayWords(town: town, date: CityDayTexts.date(film), frame: frame, below: insets.bottom)
                if frame.page > 0 {
                    CityDayPage(town: town, film: film, settled: frame.pageSettled, images: images, soft: soft,
                                insets: insets, onClose: onClose, onAgain: onAgain)
                        .opacity(frame.page)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    private var mapGone: Double {
        (film.scenes.first { $0.scene == .map }?.end ?? 0) + 1
    }
}

private struct CityDayControls: View {
    let player: CityDayPlayer?
    let pageShown: Double
    let pausedEarly: Bool
    let onEarlyPause: () -> Void
    let onClose: () -> Void
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 44

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            if let player {
                if !player.isFinished && pageShown < 0.5 {
                    pauseButton(running: player.isRunning) {
                        if player.isRunning { player.pause() } else { player.resume() }
                    }
                }
            } else {
                pauseButton(running: !pausedEarly, action: onEarlyPause)
            }
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: side, height: side)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .background(.regularMaterial, in: Circle())
            .accessibilityLabel(Text("Schließen"))
            .accessibilityIdentifier("worldmap.cityfilm.close")
            .accessibilityShowsLargeContentViewer { Label("Schließen", systemImage: "xmark") }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func pauseButton(running: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: running ? "pause.fill" : "play.fill")
                .font(.body.weight(.semibold))
                .frame(width: side, height: side)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background(.regularMaterial, in: Circle())
        .accessibilityLabel(running ? Text("Anhalten") : Text("Fortsetzen"))
        .accessibilityIdentifier("worldmap.cityfilm.pause")
        .accessibilityShowsLargeContentViewer {
            if running { Label("Anhalten", systemImage: "pause.fill") } else { Label("Fortsetzen", systemImage: "play.fill") }
        }
    }
}

/// Displays a day photo 100 % uncut inside its exact aspect-fitted editorial print frame (`uSpan = 1, vSpan = 1`) over
/// `CityDaySolarBackdrop`, animating 2.5D spatial parallax when `depth` is available.
private struct CityDayPhoto: View {
    let image: UIImage?
    let soft: UIImage?
    let depth: FilmDepthMap?
    let solar: FilmSolar
    let parallax: FilmParallaxSample

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                CityDaySolarBackdrop(solar: solar, soft: soft)
                if let image {
                    let maxW = max(proxy.size.width - 20, 1)
                    let maxH = max(proxy.size.height * 0.72, 1)
                    let aspect = max(image.size.width / max(image.size.height, 1), 0.1)
                    let fitW = min(maxW, maxH * aspect)
                    let fitted = CGSize(width: fitW, height: max(fitW / aspect, 1))
                    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

                    Group {
                        if let depth {
                            FilmDepthPhotoRepresentable(image: image, depth: depth, targetPoints: fitted,
                                                        viewSize: fitted, scale: 1.0, anchor: .center, parallax: parallax)
                        } else {
                            Image(uiImage: image)
                                .resizable()
                                .interpolation(.high)
                                .accessibilityIgnoresInvertColors()
                                .scaledToFill()
                        }
                    }
                    .frame(width: fitted.width, height: fitted.height)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(FilmStyle.paper.opacity(0.38), lineWidth: 0.9))
                    .shadow(color: .black.opacity(0.42), radius: 18, y: 6)
                    .position(x: proxy.size.width / 2, y: proxy.size.height * 0.44)
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private struct CityDayPage: View {
    let town: String
    let film: CityDayFilm
    let settled: Double
    let images: [Int: UIImage]
    let soft: [Int: UIImage]
    let insets: EdgeInsets
    let onClose: () -> Void
    let onAgain: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 34

    private var photos: [Int] {
        for timed in film.scenes {
            if case .page(let photos) = timed.scene { return photos }
        }
        return []
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width - 40, gap: CGFloat = 12
            let topInset = max(insets.top + 28, 56)
            let content = VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: town)
                        .font(FilmStyle.editorialFont(size: size, weight: .semibold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                    Text(verbatim: CityDayTexts.date(film))
                        .font(.title3)
                        .monospacedDigit()
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
                .padding(.trailing, 52)
                .foregroundStyle(FilmStyle.warmWhite)
                .accessibilityElement(children: .combine)

                CityDayPageArcHeader(summary: film.lightArc.summary, settled: settled, calm: film.calm)

                VStack(spacing: gap) {
                    HStack(spacing: gap) {
                        ForEach(Array(photos.prefix(2).enumerated()), id: \.offset) { item in
                            pagePhoto(item.element, number: item.offset, width: (width - gap) / 2, height: (width - gap) / 2 * 0.78)
                        }
                    }
                    if photos.count > 2 {
                        pagePhoto(photos[2], number: 2, width: width, height: width * 0.60)
                    }
                }
                Text(verbatim: CityDayTexts.numbers(film))
                    .font(.headline)
                    .monospacedDigit()
                    .lineLimit(2)
                    .minimumScaleFactor(0.65)
                    .foregroundStyle(FilmStyle.warmWhite.opacity(0.9))
            }
            ZStack {
                CityDaySolarBackdrop(solar: film.lightArc.summary.lastSolar, soft: photos.last.flatMap { soft[$0] })
                VStack(alignment: .leading, spacing: 16) {
                    ViewThatFits(in: .vertical) {
                        VStack(alignment: .leading, spacing: 0) {
                            content
                            Spacer(minLength: 14)
                        }
                        ScrollView { content }.scrollBounceBehavior(.basedOnSize)
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: gap) { actionButtons }
                        VStack(spacing: gap) { actionButtons }
                    }
                    .opacity(film.calm ? 1 : Self.ramp(settled, from: 0.5))
                }
                .padding(.horizontal, 20)
                .padding(.top, topInset)
                .padding(.bottom, max(insets.bottom, 16) + 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder private var actionButtons: some View {
        Button(action: onAgain) { Text("Nochmal").lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity) }
            .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
            .tint(FilmStyle.warmWhite)
        Button(action: onClose) { Text("Fertig").lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.black).frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
            .tint(FilmStyle.warmWhite)
    }

    private func pagePhoto(_ photo: Int, number: Int, width: CGFloat, height: CGFloat) -> some View {
        let own = film.calm ? 1 : Self.ramp(settled, from: Double(number) * 0.15, over: 0.7)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Group {
            if let image = images[photo] {
                Image(uiImage: image).resizable().interpolation(.high).accessibilityIgnoresInvertColors().scaledToFill()
            } else {
                FilmStyle.cover
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(FilmStyle.paper.opacity(0.45), lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
        .scaleEffect(1.06 - 0.06 * own)
        .opacity(0.35 + 0.65 * own)
        .accessibilityHidden(true)
    }

    private static func ramp(_ value: Double, from start: Double, over seconds: Double = 0.5) -> Double {
        min(1, max(0, (value - start) / seconds))
    }
}
