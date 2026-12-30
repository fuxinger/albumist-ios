import SwiftUI
import AlbumistMap

struct FilmTitleCard: View {
    let request: FilmRequest
    let player: FilmPlayer?
    var numbersAtOnce = false
    var editorial = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var numbersShown = false
    @State private var counted = false

    var body: some View {
        let shown = player?.titleShown ?? 1
        if shown > 0 {
            let parts = FilmTitleText.parts(title: request.title, when: request.when)
            let still = reduceMotion || numbersAtOnce
            let lines = FilmTitleLines(name: parts.name, when: parts.when, editorial: editorial)
            let loading = FilmLoadingLine(share: player?.loaded ?? 0)
                .opacity(player?.waitsForMap == true ? 1 : 0)
                .animation(.easeInOut(duration: 0.4), value: player?.waitsForMap == true)
            let fullContent = VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                lines
                FilmFactsRow(facts: request.facts, counted: counted || still)
                    .opacity(numbersShown || still ? 1 : 0)
                loading
            }
            ViewThatFits(in: .vertical) {
                fullContent
                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    lines
                    loading
                }
                ScrollView { fullContent }
                    .scrollBounceBehavior(.basedOnSize)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: FilmTexts.spokenTitle(name: parts.name, when: parts.when, facts: request.facts)))
            .accessibilityValue(player?.waitsForMap ?? true ? Text("Karte wird geladen") : Text(verbatim: ""))
            .accessibilityIdentifier("worldmap.film.title")
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.vertical, FilmStyle.controlsClearance)
            .opacity(shown)
            .allowsHitTesting(false)
            .onChange(of: player?.isWarm == true, initial: true) { _, warm in
                guard warm, !reduceMotion, !counted else { return }
                withAnimation(.easeOut(duration: 0.35)) { numbersShown = true }
                withAnimation(.easeOut(duration: 1.4).delay(0.1)) { counted = true }
            }
        }
    }
}

private struct FilmTitleLines: View {
    let name: String
    let when: String?
    var rows: [Double] = [1, 1]
    var editorial = false

    var body: some View {
        let time = rows.first ?? 1, named = rows.count > 1 ? rows[1] : 1
        VStack(alignment: .leading, spacing: 6) {
            if let when {
                Text(verbatim: when)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .textCase(.uppercase)
                    .tracking(1.2)
                    .foregroundStyle(FilmStyle.warm)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .opacity(time)
                    .offset(y: FilmEndCard.rising(time))
            }
            Text(verbatim: name)
                .font(editorial ? FilmStyle.editorialTitle(.largeTitle, weight: .bold) : .largeTitle.weight(.bold))
                .foregroundStyle(FilmStyle.warmWhite)
                .lineLimit(3)
                .minimumScaleFactor(0.55)
                .opacity(named)
                .offset(y: FilmEndCard.rising(named))
        }
    }
}

private struct FilmFactsRow: View {
    let facts: FilmFacts
    let counted: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let kinds = facts.shown
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 22) {
                ForEach(kinds, id: \.self) { item($0, allowWrap: false) }
            }
            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: Theme.Spacing.m) {
                ForEach(Array(stride(from: 0, to: kinds.count, by: 2)), id: \.self) { first in
                    GridRow {
                        item(kinds[first], allowWrap: false)
                        if first + 1 < kinds.count { item(kinds[first + 1], allowWrap: false) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                ForEach(kinds, id: \.self) { item($0, allowWrap: true) }
            }
        }
    }

    private func item(_ kind: FilmFacts.Kind, allowWrap: Bool) -> some View {
        let value = facts.value(kind)
        return VStack(alignment: .leading, spacing: 2) {
            EmptyView()
                .modifier(FilmCountUp(kind: kind, value: counted ? Double(value) : 0))
                .font((typeSize.isAccessibilitySize ? Font.title3 : Font.title).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(FilmStyle.warmWhite)
            Text(verbatim: FilmTexts.factWord(kind, value))
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .tracking(0.8)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(FilmStyle.warmWhite.opacity(contrast == .increased ? 1 : 0.75))
        }
        .fixedSize(horizontal: !allowWrap, vertical: true)
    }
}

private struct FilmCountUp: ViewModifier, Animatable {
    let kind: FilmFacts.Kind
    var value: Double

    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    func body(content: Content) -> some View {
        Text(verbatim: FilmTexts.factNumber(kind, Int(value.rounded())))
    }
}

private struct FilmLoadingLine: View {
    let share: Double

    var body: some View {
        Capsule()
            .fill(FilmStyle.warmWhite.opacity(0.18))
            .frame(width: 160, height: 3)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(FilmStyle.warm)
                    .frame(width: 160 * min(max(share, 0.04), 1), height: 3)
                    .animation(.easeOut(duration: 0.3), value: share)
            }
            .accessibilityHidden(true)
    }
}

struct FilmClosingTitles: View {
    let player: FilmPlayer
    let onClose: () -> Void
    let onAgain: () -> Void
    var onShare: (() -> Void)?

    var body: some View {
        if player.endCard > 0 {
            FilmEndCard(title: player.title, when: player.when, facts: player.facts, buttons: player.endButtons, rows: player.endRows,
                        album: player.flight.ending.runsLight, cover: player.isInAlbum ? 1 : player.lineup.finalPhoto, onShare: onShare,
                        onClose: onClose, onAgain: onAgain)
                .opacity(player.endCard)
        }
    }
}

/// The closing titles as they stand, scaling across all Dynamic Type sizes (`A7`): when accessibility text outgrows the
/// lower portion of a small screen, `words` switches cleanly to its `ScrollView` so the finale map above and the buttons
/// below both keep their room.
struct FilmEndCard: View {
    let title: String
    let when: String
    let facts: FilmFacts
    let buttons: Double
    var rows: [Double] = [1, 1, 1]
    var album = false
    var cover = 0.0
    /// The trip as a picture (A68); nil where there is no trip to share.
    var onShare: (() -> Void)?
    let onClose: () -> Void
    let onAgain: () -> Void
    var onAlbum: (() -> Void)?
    var onBand: ((CGFloat) -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    @AccessibilityFocusState private var titlesFocused: Bool

    var body: some View {
        let parts = FilmTitleText.parts(title: title, when: when)
        let band = contrast == .increased ? 0.85 : 0.7
        let fade = typeSize.isAccessibilitySize ? FilmStyle.controlsClearance : 120
        let words = VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            FilmTitleLines(name: parts.name, when: parts.when, rows: Array(rows.prefix(2)), editorial: album)
            FilmFactsRow(facts: facts, counted: true)
                .opacity(rows.count > 2 ? rows[2] : 1)
                .offset(y: Self.rising(rows.count > 2 ? rows[2] : 1))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        GeometryReader { proxy in
            let maxWordsHeight = max(proxy.size.height * 0.34, 120)
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                ViewThatFits(in: .vertical) {
                    words
                    ScrollView { words }
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollIndicatorsFlash(onAppear: true)
                }
                .frame(maxHeight: typeSize.isAccessibilitySize ? maxWordsHeight : nil)
                .clipped()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: FilmTexts.spokenTitle(name: parts.name, when: parts.when, facts: facts)))
                .accessibilityIdentifier("worldmap.film.end")
                .accessibilityFocused($titlesFocused)
                VStack(spacing: Theme.Spacing.s) {
                    if album, let onAlbum { albumButton(onAlbum) }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Theme.Spacing.s) { choices }
                        VStack(spacing: Theme.Spacing.s) { choices }
                    }
                }
                .padding(.top, Theme.Spacing.s)
                .opacity(buttons)
                .allowsHitTesting(buttons > 0.5)
                .accessibilityHidden(buttons < 0.5)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.top, fade)
            .padding(.bottom, FilmEndBand.ending)
            .background {
                FilmEndBand(fade: fade, opacity: band, cover: cover)
                    .ignoresSafeArea(edges: .horizontal)
                    .allowsHitTesting(false)
            }
            .modifier(FilmBandWatch(onBand: onBand))
            .padding(.bottom, 44)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
        }
        .onChange(of: buttons >= 0.5) { _, shown in
            if shown { titlesFocused = true }
        }
    }

    @ViewBuilder private var choices: some View {
        again
        if let onShare {
            Button(action: onShare) { Self.word("Bild teilen") }
                .buttonStyle(.bordered).buttonBorderShape(.capsule)
                .tint(FilmStyle.warmWhite)
                .accessibilityIdentifier("worldmap.film.share")
        }
        done
    }

    /// As high as the system's large buttons, with less room beside the words: three stand side by side on a small iPhone too (A68).
    private static func word(_ text: LocalizedStringKey) -> some View {
        Text(text).lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: .infinity, minHeight: 36)
    }

    private var again: some View {
        Button(action: onAgain) { Self.word("Nochmal") }
            .buttonStyle(.bordered).buttonBorderShape(.capsule)
            .tint(FilmStyle.warmWhite)
            .accessibilityIdentifier("worldmap.film.again")
    }

    private var showsAlbum: Bool { album && onAlbum != nil }

    @ViewBuilder private var done: some View {
        if showsAlbum {
            Button(action: onClose) { Self.word("Fertig") }
                .buttonStyle(.bordered).buttonBorderShape(.capsule)
                .tint(FilmStyle.warmWhite)
                .accessibilityIdentifier("worldmap.film.done")
        } else {
            Button(action: onClose) { Self.word("Fertig").foregroundStyle(.black) }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                .tint(FilmStyle.warmWhite)
                .accessibilityIdentifier("worldmap.film.done")
        }
    }

    private func albumButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("Album ansehen").lineLimit(1).minimumScaleFactor(0.65).foregroundStyle(.black).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
        .tint(FilmStyle.warmWhite)
        .accessibilityIdentifier("worldmap.film.album")
    }

    static func rising(_ shown: Double) -> CGFloat { CGFloat(8 * (1 - shown)) }
}

private struct FilmBandWatch: ViewModifier {
    let onBand: ((CGFloat) -> Void)?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let onBand {
            content.onGeometryChange(for: CGFloat.self) { GeometryCycleWatch.noteTransform("FilmEndCard.band", $0.frame(in: .global).minY) } action: {
                GeometryCycleWatch.note("FilmEndCard.band", $0)
                onBand($0)
            }
        } else {
            content
        }
    }
}

private struct FilmEndBand: View {
    static let ending: CGFloat = Theme.Spacing.m
    static let below: CGFloat = 200
    let fade: CGFloat
    let opacity: Double
    var cover = 0.0

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(stops: [0, 0.156, 0.5, 0.844, 1].enumerated().map { index, share in
                Gradient.Stop(color: .black.opacity(opacity * share), location: Double(index) / 4)
            }, startPoint: .top, endPoint: .bottom)
            .frame(height: fade)
            Color.black.opacity(opacity)
            LinearGradient(colors: [.black.opacity(opacity), .black.opacity(opacity * cover)], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.ending)
        }
        .overlay(alignment: .bottom) {
            if cover > 0 {
                Color.black.opacity(opacity * cover)
                    .frame(height: Self.below)
                    .offset(y: Self.below)
            }
        }
    }
}
