import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The big trip as the start page's stage (A204, Fuchs 23.12.2026: „So bauen“, E30-142): its photo from edge to edge under the clock, large
/// on it the place with one small line over it, and one white button. The rest of the page lies as a sheet with round corners over its foot
/// (`TravelStageSheet`). The photo is the button that opens the trip; a trip without a film has an arrow of Apple's glass instead of
/// "Film abspielen" (E30-137), the time stands over the place, not in its name (E30-138).
///
/// The words stand on a shade of the photo's own dark colour, as strong as this photo needs it (`TravelStageShade`), and the clock on a
/// veil (`TravelStageVeil`). At the accessibility sizes nothing lies on the photo: the words and the button stand under it on the page.
///
/// From "Film abspielen" on the page goes over into the film without a cut (`TravelStageFlight`): the film's album lies over the photo and
/// under the words, which only follow it.
struct TravelStageView: View {
    var hero: TravelHero
    /// The whole name, for VoiceOver and the film's button.
    var title: String
    var words: TripWords
    /// The trip's own cover candidates, the best first (`AppModel.proposalCoverIDs`); none while its preview is hidden.
    var covers: [AssetID]
    var hidesPreview: Bool
    var plays: Bool
    var badge: FilmBadge
    let stage: TravelStageState
    let flight: TravelStageFlight
    var onOpen: () -> Void
    var onPlay: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let largest = typeSize.isAccessibilitySize
        let height = stage.height(largest: largest)
        Group {
            if largest {
                VStack(alignment: .leading, spacing: 0) {
                    TravelStageRoom(height: height) {
                        opening { TravelStagePhotoView(stage: stage, flight: flight, height: height, hidesPreview: hidesPreview, words: nil) }
                            // Empty at these sizes, where the film fades in: only by its place the way knows that the page is there.
                            .overlay(alignment: .topLeading) { TravelStageSlotView(flight: flight).frame(width: stage.width, height: stage.screen.height) }
                            .overlay(alignment: .top) { TravelStageVeil(stage: stage, flight: flight) }
                    }
                    TravelStageLargeWords(hero: hero, title: title, words: words, plays: plays, locked: badge.isLocked, flight: flight,
                                          onOpen: onOpen, onPlay: tapped)
                }
            } else {
                TravelStageRoom(height: height) {
                    TravelStagePoster(hero: hero, title: title, words: words, plays: plays, locked: badge.isLocked, hidesPreview: hidesPreview,
                                      stage: stage, flight: flight, height: height, onPlay: tapped) { photo in opening { photo } }
                }
            }
        }
        .background { TravelStageSignsReader(stage: stage, height: height) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("startPage.hero")
        .task(id: wanted(height: height)) { await stage.load(wanted(height: height), moves: mayMove) }
        .onChange(of: Standing(photo: stage.title, trip: hero.trip, screen: stage.screen), initial: true) { _, now in
            flight.stands(now.photo, trip: now.trip, screen: now.screen)
        }
        .onChange(of: stage.run == nil, initial: true) { _, rests in flight.isAtRest = rests }
        .onChange(of: reduceMotion) { _, reduced in if reduced { stage.stop() } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { stage.stop() } }
        // Back in Albumist or on the page on a day on which it has not moved yet: the photo is there already.
        .task(id: scenePhase) { if scenePhase == .active, mayMove { await stage.movesAgain(wanted(height: height)) } }
        .onDisappear { stage.stop() }
    }

    /// What the film's way is told of the stage.
    private struct Standing: Equatable {
        var photo: TravelStagePhoto?
        var trip: AlbumistID
        var screen: CGSize
    }

    /// The photo moves only once a day, on the page in front, and never with Reduce Motion or at the largest text sizes, where it is low.
    /// At a launch the scene is not active yet when the page asks.
    private var mayMove: Bool {
        !reduceMotion && !typeSize.isAccessibilitySize && scenePhase != .background && model.isOnScreen && !flight.isBusy
            && (navigator.map { $0.showing && $0.path.isEmpty } ?? true) && TravelStageDay.isDue
    }

    private func wanted(height: Double) -> TravelStageState.Wanted {
        let photo = max(stage.photoHeight, 1)
        // The words are about 150 points high over their foot: no face may lie there.
        let words = (height - TravelStage.overlap - TravelStage.foot - 150) / photo
        return TravelStageState.Wanted(trip: hero.trip, candidates: covers, hidesPreview: hidesPreview,
                                       size: TravelStageLoader.Size(columns: Int((stage.width * displayScale).rounded()), foot: height / photo,
                                                                    words: typeSize.isAccessibilitySize ? 1 : words))
    }

    /// The photo is the button that opens the trip, behind the words (they let touches through to it).
    private func opening(@ViewBuilder _ photo: () -> some View) -> some View {
        Button {
            guard !flight.isBusy else { return }
            onOpen()
        } label: {
            photo().contentShape(Rectangle())
        }
        .buttonStyle(TravelStagePhotoStyle(onTouch: { stage.settle() }))
        .accessibilityLabel(Text(verbatim: Counted.join([TravelStageWords.line(hero, words), words.name].filter { !$0.isEmpty }, separator: ", ")))
        // Voice Control hears the name it shows, not the whole line.
        .accessibilityInputLabels([Text(verbatim: words.name)])
        .accessibilityHint(Text("Öffnet die Reise"))
        .accessibilityIdentifier("startPage.hero.open")
    }

    /// The title photo comes to rest first, quickly: the way into the film begins at the photo as it was taken.
    private func tapped() {
        guard !flight.isBusy else { return }
        stage.settle(within: 0.24)
        onPlay()
    }
}

/// The stage's place on the page. What stands on it is as wide as the screen was measured, but it never asks the page for that width: the page
/// is measured with what stands on it, and the two held one another at 402 points on a 375 wide iPhone, at the largest text for ever (Mac run
/// 51473533917, 24.12.2026).
private struct TravelStageRoom<Content: View>: View {
    var height: Double
    @ViewBuilder var content: Content

    var body: some View {
        Color.clear
            .frame(height: height)
            .overlay(alignment: .topLeading) { content }
    }
}

/// The photo with the words on it, up to the largest standard text size.
private struct TravelStagePoster<Opening: View>: View {
    var hero: TravelHero
    var title: String
    var words: TripWords
    var plays: Bool
    var locked: Bool
    var hidesPreview: Bool
    let stage: TravelStageState
    let flight: TravelStageFlight
    var height: Double
    var onPlay: () -> Void
    /// The photo as the button that opens the trip.
    @ViewBuilder var opening: (TravelStagePhotoView) -> Opening
    /// Where the line and the name stand on the stage, measured, for the shade under them.
    @State private var line = CGRect.zero
    @State private var name = CGRect.zero

    var body: some View {
        let width = stage.width
        let stands = TravelStageShade.Words(width: width, height: height, top: line.height > 0 ? line.minY : name.minY,
                                            lineFoot: line.height > 0 ? line.maxY : name.minY + 1, lineEnd: line.maxX,
                                            nameFoot: name.maxY, nameEnd: name.maxX)
        ZStack(alignment: .topLeading) {
            opening(TravelStagePhotoView(stage: stage, flight: flight, height: height, hidesPreview: hidesPreview, words: stands))
            // The film's album and the photo that grows back out of it: as large as the screen, under the words and the sheet.
            Color.clear
                .overlay(alignment: .topLeading) { TravelStageSlotView(flight: flight).frame(width: width, height: stage.screen.height) }
                .overlay(alignment: .topLeading) { TravelStageGrowthView(flight: flight).frame(width: width, height: stage.screen.height) }
                .allowsHitTesting(false)
            TravelStageShadeView(stage: stage, words: stands)
                .modifier(TravelStageFollows(flight: flight, height: height))
                .allowsHitTesting(false)
            TravelStageVeil(stage: stage, flight: flight)
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                TravelStageWords(hero: hero, words: words, width: width, line: $line, name: $name)
                    .allowsHitTesting(false)
                HStack(spacing: 0) {
                    if plays {
                        TravelStageButton(title: title, locked: locked, flight: flight, action: onPlay)
                    } else {
                        Spacer(minLength: 0)
                        TravelStageArrow()
                            .allowsHitTesting(false)
                    }
                }
                .padding(.top, 14)
            }
            .padding(.horizontal, TravelStage.side)
            .padding(.bottom, TravelStage.overlap + TravelStage.foot)
            .frame(width: width, height: height, alignment: .bottomLeading)
            .modifier(TravelStageFollows(flight: flight, height: height))
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .coordinateSpace(.named(TravelStageWords.space))
    }
}

/// The words, their shade and the button go before they meet the clock, and on the way into the film (`TravelStageFlight.words`).
private struct TravelStageFollows: ViewModifier {
    let flight: TravelStageFlight
    var height: Double

    func body(content: Content) -> some View {
        content
            .visualEffect { [height] content, proxy in
                content.opacity(TravelStage.scrolled(-proxy.frame(in: .global).minY, stage: height).words)
            }
            .opacity(flight.words)
    }
}

/// One small line, "Neueste Reise · Oktober 2024", and the place large under it.
struct TravelStageWords: View {
    nonisolated static let space = "travelStage"

    var hero: TravelHero
    var words: TripWords
    var width: Double
    @Binding var line: CGRect
    @Binding var name: CGRect
    @ScaledMetric(relativeTo: .headline) private var lineSize: CGFloat = 19

    var body: some View {
        let line = Self.line(hero, words), size = Self.size(words.name, width: width)
        VStack(alignment: .leading, spacing: 1) {
            if !line.isEmpty {
                Text(verbatim: line)
                    .font(.system(size: lineSize, weight: .semibold))
                    .tracking(-0.3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .onGeometryChange(for: CGRect.self) {
                        GeometryCycleWatch.noteTransform("TravelStageWords.line", $0.frame(in: .named(Self.space)))
                    } action: {
                        GeometryCycleWatch.note("TravelStageWords.line", $0)
                        self.line = $0
                    }
            }
            Text(verbatim: words.name)
                .font(.system(size: size.points, weight: .bold))
                .tracking(-0.02 * size.points)
                .lineLimit(size.lines)
                .minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGRect.self) {
                    GeometryCycleWatch.noteTransform("TravelStageWords.name", $0.frame(in: .named(Self.space)))
                } action: {
                    GeometryCycleWatch.note("TravelStageWords.name", $0)
                    self.name = $0
                }
        }
        .foregroundStyle(Color.white)
        .accessibilityHidden(true)
        .onChange(of: line.isEmpty) { _, isEmpty in if isEmpty { self.line = .zero } }
    }

    /// Over the newest trip "Neueste Reise" and its time; on the day it began years ago that ("Heute vor einem Jahr"); over the film offer
    /// the time alone, for why its trip was chosen is the app's sum (Fuchs 17.12.2026: „Wer soll das wissen?“).
    static func line(_ hero: TravelHero, _ words: TripWords) -> String {
        switch hero.reason {
        case .mostFavorites, .mostPhotos: words.when
        case .anniversary(let years): anniversary(years)
        case .newest: Counted.join([String(localized: "Neueste Reise"), words.when].filter { !$0.isEmpty })
        }
    }

    /// „Heute vor einem Jahr“, „Heute vor drei Jahren“: written out up to twelve, then in figures (as `FilmTexts.jump`).
    static func anniversary(_ years: Int) -> String {
        guard years > 1 else { return String(localized: "Heute vor einem Jahr") }
        let formatter = NumberFormatter()
        formatter.numberStyle = .spellOut
        formatter.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "de")
        let number = years <= 12 ? formatter.string(from: NSNumber(value: years)) ?? years.formatted() : years.formatted()
        let line = String(localized: "Heute vor \(number) Jahren")
        // In English the number stands first.
        return line.prefix(1).uppercased() + line.dropFirst()
    }

    /// As large as the name fits on one line, down to `TravelStage.nameSize`; from there on two lines, breaking between its words.
    static func size(_ name: String, width: Double) -> (points: Double, lines: Int) {
        let (largest, smallest) = TravelStage.nameSize(screen: width), room = width - 2 * TravelStage.side
        let font = UIFont.systemFont(ofSize: largest, weight: .bold)
        let wide = Double((name as NSString).size(withAttributes: [.font: font, .kern: -0.02 * largest]).width)
        guard wide > room else { return (largest, 1) }
        let fits = (largest * room / wide).rounded(.down)
        return fits >= smallest ? (fits, 1) : (smallest, 2)
    }
}

/// "Film abspielen", white on the photo, with the small lock while the film waits for the full version (`FilmPlayGlyph`).
private struct TravelStageButton: View {
    var title: String
    var locked: Bool
    let flight: TravelStageFlight
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label { Text("Film abspielen") } icon: { FilmPlayGlyph(locked: locked) }
                .font(.headline)
                .foregroundStyle(Color.black)
                .padding(.horizontal, 21)
                .frame(minHeight: Theme.buttonHeight)
                .background(Color.white, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(TravelStageButtonStyle(flight: flight))
        .modifier(TravelStagePlayWords(title: title, locked: locked))
    }
}

/// What VoiceOver and Voice Control hear of the film's button, the same on the photo and under it.
private struct TravelStagePlayWords: ViewModifier {
    var title: String
    var locked: Bool

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(locked ? Text("\(title) als Film abspielen, mit der Vollversion") : Text("\(title) als Film abspielen"))
            .accessibilityInputLabels([Text("Film abspielen"), Text("\(title) als Film abspielen")])
            .accessibilityIdentifier("startPage.hero.play")
    }
}

/// Pressed it stays small until the film is there: the tap was heard (`TravelStageFlight.isPressed`).
private struct TravelStageButtonStyle: ButtonStyle {
    let flight: TravelStageFlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let isDown = configuration.isPressed || flight.isPressed
        configuration.label
            .scaleEffect(isDown && !reduceMotion ? 0.95 : 1)
            .opacity(isDown ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: isDown)
    }
}

/// The photo does not change under the finger; the show ends at the touch.
private struct TravelStagePhotoStyle: ButtonStyle {
    var onTouch: @MainActor () -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, isPressed in if isPressed { onTouch() } }
    }
}

/// A sign that the photo opens the trip, no button of its own and nothing for VoiceOver, which hears the photo's: an arrow on clear glass, as
/// Apple has it over a photo.
private struct TravelStageArrow: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.headline)
            .foregroundStyle(Color.white)
            .frame(width: Theme.buttonHeight, height: Theme.buttonHeight)
            .glassEffect(.clear, in: .circle)
            .accessibilityHidden(true)
    }
}

/// At the accessibility sizes: under the photo, on the page's ground, the line, the name on two lines at most and the page's main button as wide
/// as the page. A trip without a film has "Reise ansehen" there: an arrow would be missed (A159, point 18).
private struct TravelStageLargeWords: View {
    var hero: TravelHero
    var title: String
    var words: TripWords
    var plays: Bool
    var locked: Bool
    let flight: TravelStageFlight
    var onOpen: () -> Void
    var onPlay: () -> Void

    var body: some View {
        let line = TravelStageWords.line(hero, words)
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            VStack(alignment: .leading, spacing: 0) {
                if !line.isEmpty {
                    Text(verbatim: line)
                        .font(.subheadline)
                        .foregroundStyle(.noteText)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
                Text(verbatim: words.name)
                    .font(.title.weight(.bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(true)
            mainButton
                .buttonStyle(CardActionButtonStyle())
                .environment(\.cardActionFillsWidth, true)
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var mainButton: some View {
        if plays {
            Button(action: onPlay) {
                // The symbol above the words at these sizes: beside it "abspielen" broke inside (A144, D-68).
                Label { Text("Film abspielen") } icon: { FilmPlayGlyph(locked: locked) }.labelStyle(WholeWordsLabelStyle())
            }
            .modifier(TravelStagePlayWords(title: title, locked: locked))
        } else {
            Button("Reise ansehen", action: onOpen)
                .accessibilityLabel(Text("„\(title)“ ansehen"))
                .accessibilityInputLabels([Text("Reise ansehen"), Text("„\(title)“ ansehen")])
                .accessibilityIdentifier("startPage.hero.look")
        }
    }
}
