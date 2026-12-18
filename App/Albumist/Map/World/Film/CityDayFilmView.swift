import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The film of one day in one town (`CityDayFilm`, film review 4.12.2026, probe 1 „Ein Tag in deinem Leben“; only in the
/// film demo, the app's films stay as they are until Fuchs decides). Each photo stands whole, edge to edge, on a soft and
/// dark copy of itself (`CityDayPlayer.soft`), so nothing of it is cut away and the words have their own ground below it;
/// the town's map, drawn and muted, without Apple's points of interest, shows where the day's photos were taken, each
/// spot once and joined by nothing; the page of the day gathers three photos with the day's numbers and the film's buttons.
struct CityDayFilmView: View {
    let town: String
    let film: CityDayFilm
    /// The photos the film shows, by their number in the day (`CityDayFilm.shown`).
    let images: [Int: UIImage]
    var onClose: () -> Void
    var onAgain: () -> Void
    /// Each frame's film time (the Mac proof's clock in the picture, `FilmPlayer.proofSpeed`).
    var onFrame: (@MainActor (Double) -> Void)?
    #if DEBUG
    var log: (@MainActor (String) -> Void)?
    #endif
    @State private var player: CityDayPlayer?
    @State private var pausedEarly = false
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
                             soft: player?.soft ?? [:], player: player, insets: insets, onClose: close, onAgain: again)
                CityDayControls(player: player, pageShown: frame.page, pausedEarly: pausedEarly,
                                onEarlyPause: { pausedEarly.toggle() }, onClose: close)
            }
            .background(Color.black)
            .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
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
    let player: CityDayPlayer?
    let insets: EdgeInsets
    let onClose: () -> Void
    let onAgain: () -> Void

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let region = film.region, let start = film.mapStart, time < mapGone {
                    CityDayMap(points: film.points, start: start, end: region, settled: frame.mapSettled, player: player)
                }
                Color.black.opacity(1 - frame.map)
                ForEach(frame.photos, id: \.photo) { layer in
                    CityDayPhoto(image: images[layer.photo], soft: soft[layer.photo])
                        .opacity(layer.opacity)
                        .offset(y: layer.rise * proxy.size.height)
                }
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

/// Top-right pause and close controls from the first frame on (`A6`), matching `TripFlightView`'s `FilmControls`.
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

/// A photo whole and edge to edge, a little above the middle, on its precomputed 112-px soft wash (`H6`).
private struct CityDayPhoto: View {
    let image: UIImage?
    let soft: UIImage?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let image {
                    if let soft {
                        Image(uiImage: soft)
                            .resizable()
                            .interpolation(.high)
                            .accessibilityIgnoresInvertColors()
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .overlay(Color.black.opacity(0.35))
                            .clipped()
                    } else {
                        FilmStyle.cover
                    }
                    Image(uiImage: image)
                        .resizable()
                        .accessibilityIgnoresInvertColors()
                        .scaledToFit()
                        .frame(maxWidth: proxy.size.width, maxHeight: proxy.size.height * 0.72)
                        .shadow(color: .black.opacity(0.35), radius: 18, y: 6)
                        .position(x: proxy.size.width / 2, y: proxy.size.height * 0.44)
                } else {
                    FilmStyle.cover
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private struct CityDayWords: View {
    let town: String
    let date: String
    let frame: CityDayFilm.Frame
    let below: CGFloat
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 34

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                .frame(height: 280 + below)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .opacity(max(frame.title, frame.wordsOpacity))
            ZStack(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: town)
                        .font(.system(size: size, weight: .semibold))
                    Text(verbatim: date)
                        .font(.title3)
                }
                .opacity(frame.title)
                if let word = frame.words {
                    Text(verbatim: CityDayTexts.word(word))
                        .font(.title2.weight(.medium))
                        .opacity(frame.wordsOpacity)
                }
            }
            .foregroundStyle(FilmStyle.warmWhite)
            .shadow(color: .black.opacity(0.55), radius: 6)
            .lineLimit(3)
            .minimumScaleFactor(0.55)
            .padding(.horizontal, 24)
            .padding(.bottom, below + 56)
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .allowsHitTesting(false)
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
            let content = VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: town).font(.system(size: size, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.6)
                    Text(verbatim: CityDayTexts.date(film)).font(.title3).lineLimit(2).minimumScaleFactor(0.7)
                }
                .padding(.trailing, 52)
                .foregroundStyle(FilmStyle.warmWhite)
                .accessibilityElement(children: .combine)
                VStack(spacing: gap) {
                    HStack(spacing: gap) {
                        ForEach(Array(photos.prefix(2).enumerated()), id: \.offset) { item in
                            pagePhoto(item.element, number: item.offset, width: (width - gap) / 2, height: (width - gap) / 2 * 0.78)
                        }
                    }
                    if photos.count > 2 {
                        pagePhoto(photos[2], number: 2, width: width, height: width * 0.62)
                    }
                }
                Text(verbatim: CityDayTexts.numbers(film))
                    .font(.headline).lineLimit(2).minimumScaleFactor(0.65)
                    .foregroundStyle(FilmStyle.warmWhite.opacity(0.9))
            }
            ZStack {
                FilmStyle.cover
                if let last = photos.last, let backdrop = soft[last] {
                    Image(uiImage: backdrop).resizable().interpolation(.high).accessibilityIgnoresInvertColors().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .opacity(0.45).clipped()
                }
                VStack(alignment: .leading, spacing: 16) {
                    ViewThatFits(in: .vertical) {
                        VStack(alignment: .leading, spacing: 0) {
                            content
                            Spacer(minLength: 16)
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
        return Group {
            if let image = images[photo] {
                Image(uiImage: image).resizable().accessibilityIgnoresInvertColors().scaledToFill()
            } else {
                FilmStyle.cover
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
        .scaleEffect(1.06 - 0.06 * own)
        .opacity(0.35 + 0.65 * own)
        .accessibilityHidden(true)
    }

    private static func ramp(_ value: Double, from start: Double, over seconds: Double = 0.5) -> Double {
        min(1, max(0, (value - start) / seconds))
    }
}
