import SwiftUI
import AlbumistMap

// The trip film's titles (`TripFlightView`): the title card at the start and the closing titles at the end, with the
// trip's numbers (`FilmFacts`).

/// The title card (Fuchs 2.12.2026: "Evtl mit ein paar coolen Start Infos"): the trip's time and its name from the
/// tap on, on the dark cover while the hidden map loads the first flight under it; the trip's numbers fade in and count
/// up once the screen runs smoothly (`FilmPlayer.isWarm`: on the Mac they stood at 0 while the map was built, then
/// jumped). When the map takes longer than the card, a thin line shows how far it is. It fades as the map shows
/// (`FilmFrame.title`).
struct FilmTitleCard: View {
    let request: FilmRequest
    let player: FilmPlayer?
    /// The numbers stand at their values from the start, as with Reduce Motion (the screen images).
    var numbersAtOnce = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var numbersShown = false
    @State private var counted = false

    var body: some View {
        let shown = player?.titleShown ?? 1
        if shown > 0 {
            let parts = FilmTitleText.parts(title: request.title, when: request.when)
            let still = reduceMotion || numbersAtOnce
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                FilmTitleLines(name: parts.name, when: parts.when)
                FilmFactsRow(facts: request.facts, counted: counted || still)
                    .opacity(numbersShown || still ? 1 : 0)
                FilmLoadingLine(share: player?.loaded ?? 0)
                    .opacity(player?.waitsForMap == true ? 1 : 0)
                    .animation(.easeInOut(duration: 0.4), value: player?.waitsForMap == true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Spacing.xl)
            // The largest sizes make the card taller than the screen (second check 2.12.2026, M4); its words are read
            // whole by VoiceOver, and the film's own buttons grow on their own (`FilmControls`).
            .dynamicTypeSize(...FilmStyle.largestType)
            .opacity(shown)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: FilmTexts.spokenTitle(name: parts.name, when: parts.when, facts: request.facts)))
            .accessibilityValue(player?.waitsForMap == true ? Text("Karte wird geladen") : Text(verbatim: ""))
            .accessibilityIdentifier("worldmap.film.title")
            .allowsHitTesting(false)
            .onChange(of: player?.isWarm == true, initial: true) { _, warm in
                guard warm, !reduceMotion, !counted else { return }
                withAnimation(.easeOut(duration: 0.35)) { numbersShown = true }
                withAnimation(.easeOut(duration: 1.4).delay(0.1)) { counted = true }
            }
        }
    }
}

/// The trip's time above its name, as on the title card and the closing titles.
private struct FilmTitleLines: View {
    let name: String
    let when: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let when {
                Text(verbatim: when)
                    .font(.subheadline.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(1.2)
                    .foregroundStyle(FilmStyle.warm)
                    .lineLimit(2)
            }
            Text(verbatim: name)
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(FilmStyle.warmWhite)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
        }
    }
}

/// The trip's numbers side by side: each large, its word small under it (`FilmFacts.shown`). In two rows or one under
/// the other when the text is large.
private struct FilmFactsRow: View {
    let facts: FilmFacts
    /// The numbers stand at their value; else at 0, and they count up when this changes in an animation.
    let counted: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let kinds = facts.shown
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 22) {
                ForEach(kinds, id: \.self) { item($0) }
            }
            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: Theme.Spacing.m) {
                ForEach(Array(stride(from: 0, to: kinds.count, by: 2)), id: \.self) { first in
                    GridRow {
                        item(kinds[first])
                        if first + 1 < kinds.count { item(kinds[first + 1]) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                ForEach(kinds, id: \.self) { item($0) }
            }
        }
    }

    private func item(_ kind: FilmFacts.Kind) -> some View {
        let value = facts.value(kind)
        return VStack(alignment: .leading, spacing: 2) {
            EmptyView()
                .modifier(FilmCountUp(kind: kind, value: counted ? Double(value) : 0))
                // A size smaller at the accessibility sizes: two numbers still stand side by side.
                .font((typeSize.isAccessibilitySize ? Font.title3 : Font.title).weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(FilmStyle.warmWhite)
            Text(verbatim: FilmTexts.factWord(kind, value))
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(FilmStyle.warmWhite.opacity(contrast == .increased ? 1 : 0.75))
        }
        .fixedSize()
    }
}

/// A number of the trip, counting up to its value frame by frame (an animatable modifier like `ShowArcFlight`).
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

/// How far the hidden map is under the title card: a thin warm line.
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

/// The closing titles (Fuchs 2.12.2026: "Da fehlt ein richtig schönes Ende"): under the whole trip, while the camera
/// glides on, the trip's time, name and numbers again, then "Nochmal" and "Fertig" (`FilmEndCard`).
struct FilmClosingTitles: View {
    let player: FilmPlayer
    let onClose: () -> Void
    let onAgain: () -> Void

    var body: some View {
        if player.endCard > 0 {
            FilmEndCard(title: player.title, when: player.when, facts: player.facts, buttons: player.endButtons, onClose: onClose,
                        onAgain: onAgain)
                .opacity(player.endCard)
        }
    }
}

/// The closing titles as they stand, the buttons faded in by `buttons` (0 ... 1). A dark band behind them keeps the text
/// readable over snow and sand, darker with Increase Contrast, and fades out above Apple's logo and legal link, which
/// nothing covers. At the accessibility sizes the text stops growing at `FilmStyle.largestType` and the band starts
/// lower, so the card fits under the film's buttons on the smallest iPhone (second check 2.12.2026, M4: about
/// 1,000 pt tall at the largest size, the time and name above the screen).
struct FilmEndCard: View {
    let title: String
    let when: String
    let facts: FilmFacts
    let buttons: Double
    let onClose: () -> Void
    let onAgain: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    /// VoiceOver moves to the closing titles when "Nochmal" and "Fertig" come, before the pause button goes: it reads the
    /// trip again, and the next swipe reaches the buttons (second check 2.12.2026, K2).
    @AccessibilityFocusState private var titlesFocused: Bool

    var body: some View {
        let parts = FilmTitleText.parts(title: title, when: when)
        let band = contrast == .increased ? 0.85 : 0.7
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                FilmTitleLines(name: parts.name, when: parts.when)
                FilmFactsRow(facts: facts, counted: true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: FilmTexts.spokenTitle(name: parts.name, when: parts.when, facts: facts)))
            .accessibilityIdentifier("worldmap.film.end")
            .accessibilityFocused($titlesFocused)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.s) {
                    again
                    done
                }
                VStack(spacing: Theme.Spacing.s) {
                    again
                    done
                }
            }
            .padding(.top, Theme.Spacing.s)
            .opacity(buttons)
            .allowsHitTesting(buttons > 0.5)
            .accessibilityHidden(buttons < 0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.top, typeSize.isAccessibilitySize ? 48 : 120)
        .background {
            LinearGradient(stops: [Gradient.Stop(color: .clear, location: 0),
                                   Gradient.Stop(color: .black.opacity(band), location: 0.4),
                                   Gradient.Stop(color: .black.opacity(band), location: 0.8),
                                   Gradient.Stop(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .horizontal)
                .allowsHitTesting(false)
        }
        // Above Apple's logo and legal link, which the map keeps at its bottom.
        .padding(.bottom, 44)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .dynamicTypeSize(...FilmStyle.largestType)
        .onChange(of: buttons >= 0.5) { _, shown in
            if shown { titlesFocused = true }
        }
    }

    // In the film's warm white, each as wide as half the row: in the Mac proof's recording the app's teal read poorly
    // on the dark band ("Nochmal" about 2.8:1, the white "Fertig" on teal about 2.1:1) and did not belong to the film.
    private var again: some View {
        Button(action: onAgain) {
            Text("Nochmal").frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
        .tint(FilmStyle.warmWhite)
        .accessibilityIdentifier("worldmap.film.again")
    }

    private var done: some View {
        Button(action: onClose) {
            Text("Fertig").foregroundStyle(.black).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
        .tint(FilmStyle.warmWhite)
        .accessibilityIdentifier("worldmap.film.done")
    }
}
