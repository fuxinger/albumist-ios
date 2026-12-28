import SwiftUI
import AlbumistCore

/// At the accessibility sizes: under the photo, on the page's ground, the line, the name on two lines at most and the page's main button as wide
/// as the page. A trip without a film has "Reise ansehen" there: an arrow would be missed (A159, point 18).
struct TravelStageLargeWords: View {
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

/// What VoiceOver and Voice Control hear of the film's button, the same on the photo and under it.
struct TravelStagePlayWords: ViewModifier {
    var title: String
    var locked: Bool

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(locked ? Text("\(title) als Film abspielen, mit der Vollversion") : Text("\(title) als Film abspielen"))
            .accessibilityInputLabels([Text("Film abspielen"), Text("\(title) als Film abspielen")])
            .accessibilityIdentifier("startPage.hero.play")
    }
}
