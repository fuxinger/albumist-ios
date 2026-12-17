import SwiftUI
import AlbumistCore
import AlbumistMap

/// Draft A „Plakat“ (E1/E2 of A144, version 2; behind Fuchs' hidden switch „Entwurf (Test)“, E30-84): the big trip as the
/// film's title card on the page. The photo 4:3 (D-16: photo, name and "Film abspielen" above the tab bar when the page
/// opens, also on the iPhone SE); on it the time in the film's gold, the name large, the facts in small capitals and "Film
/// abspielen"; the free films' line under the photo, so the veil darkens only behind the words (M9). "Neueste Reise" over
/// the newest trip, nothing over the film offer (Fuchs 17.12.2026: „Wer soll das wissen?“). At the accessibility sizes a
/// low strip of the photo, then the name, at once "Film abspielen", the free films and the facts (M3). The same card's
/// values as today's (`TravelHeroCard`), the same identifiers for the UI tests.
struct PosterHeroCard: View {
    var card: TravelHeroCard
    @Environment(Purchases.self) private var purchases
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    /// The words over the photo with their padding, measured for the veil (`TravelHeroVeil`).
    @State private var wordsHeight: CGFloat = 0

    private var words: TripWords { StartTravel.words(for: card.proposal, title: card.title) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous)
        let badge = purchases.filmBadge(card.free, offer: card.hero.reason.isOffer)
        let words = self.words
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) {
                    photo(aspectRatio: 4, words: words)
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        name(onPhoto: false)
                        if card.plays {
                            playButton(onPhoto: false, locked: badge.isLocked)
                            footLine(badge)
                        }
                        facts(words.line, onPhoto: false)
                    }
                    .padding(Theme.Spacing.l)
                }
                .background(Theme.card)
                .clipShape(shape)
                .overlay { edge(shape) }
            } else {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    photo(aspectRatio: 4.0 / 3.0, words: words)
                        .overlay { TravelHeroVeil(wordsHeight: wordsHeight) }
                        .overlay(alignment: .topLeading) {
                            if !card.hero.reason.isOffer { newest.padding(Theme.Spacing.m) }
                        }
                        .overlay(alignment: .bottomLeading) {
                            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                                VStack(alignment: .leading, spacing: 4) {
                                    when(words.when)
                                    name(onPhoto: true)
                                    facts(words.rest, onPhoto: true)
                                }
                                if card.plays {
                                    playButton(onPhoto: true, locked: badge.isLocked)
                                }
                            }
                            .padding(Theme.Spacing.l)
                            .onGeometryChange(for: CGFloat.self) { GeometryCycleWatch.noteTransform("PosterHeroCard.words", $0.size.height) } action: {
                                GeometryCycleWatch.note("PosterHeroCard.words", $0)
                                wordsHeight = $0
                            }
                        }
                        .clipShape(shape)
                        .overlay { edge(shape) }
                    if card.plays {
                        footLine(badge)
                            .padding(.horizontal, Theme.Spacing.xs)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("startPage.hero")
    }

    /// The photo is the button that opens the trip, behind the words (they let touches through to it).
    private func photo(aspectRatio: CGFloat, words: TripWords) -> some View {
        Button(action: card.onOpen) {
            CoverPhoto(ids: card.covers, aspectRatio: aspectRatio, cornerRadius: 0, hidesPreview: card.hidesPreview,
                       placeholderSymbol: OrganizationArea.trips.symbol)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: Counted.join([card.title, words.when, words.rest].filter { !$0.isEmpty }, separator: ", ")))
        .accessibilityValue(card.hero.reason.isOffer ? Text(verbatim: "") : Text("Neueste Reise"))
        .accessibilityHint(Text("Öffnet die Reise"))
        .accessibilityIdentifier("startPage.hero.open")
    }

    /// "Neueste Reise", black on solid white as today's badge, capped at AX1.
    private var newest: some View {
        Text("Neueste Reise")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.black)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .fixedSize(horizontal: false, vertical: true)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityHidden(true)
    }

    /// Increase Contrast: an edge around the card (as `Card`).
    @ViewBuilder
    private func edge(_ shape: RoundedRectangle) -> some View {
        if contrast == .increased {
            shape.strokeBorder(Color(uiColor: .separator), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    /// The time in the film's gold above the name, as the film's title card has it.
    @ViewBuilder
    private func when(_ when: String) -> some View {
        if !when.isEmpty {
            Text(verbatim: when)
                .font(.subheadline.weight(.semibold))
                .textCase(.uppercase)
                .tracking(1.2)
                .foregroundStyle(FilmStyle.warm)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityHidden(true)
        }
    }

    private func name(onPhoto: Bool) -> some View {
        Text(verbatim: card.title)
            .font(onPhoto ? Font.largeTitle.weight(.bold) : Font.title.weight(.bold))
            .lineLimit(onPhoto ? 2 : nil)
            .minimumScaleFactor(onPhoto ? 0.7 : 1)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(onPhoto ? FilmStyle.warmWhite : Color.primary)
            .accessibilityHidden(true)
    }

    /// The one line of facts (M6): on the photo in the film's small capitals, under it with the time first.
    @ViewBuilder
    private func facts(_ words: String, onPhoto: Bool) -> some View {
        if !words.isEmpty {
            Text(verbatim: words)
                .font(onPhoto ? Font.footnote.weight(.semibold) : Font.subheadline)
                .textCase(onPhoto ? Text.Case.uppercase : nil)
                .tracking(onPhoto ? 0.8 : 0)
                .foregroundStyle(onPhoto ? FilmStyle.warmWhite : Color.noteText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
        }
    }

    /// The free films' line (draft 1), under the photo in the text's own size and colour.
    @ViewBuilder
    private func footLine(_ badge: FilmBadge) -> some View {
        if let line = badge.line {
            line
                .font(.subheadline)
                .foregroundStyle(Color.primary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("startPage.hero.freeFilms")
        }
    }

    /// "Film abspielen": white on the photo, tinted under it; with the lock when the film waits for the full version.
    @ViewBuilder
    private func playButton(onPhoto: Bool, locked: Bool) -> some View {
        let symbol = locked ? "lock.fill" : "play.fill"
        let spoken = locked ? Text("\(card.title) als Film abspielen, mit der Vollversion") : Text("\(card.title) als Film abspielen")
        if onPhoto {
            Button(action: card.onPlay) {
                Label("Film abspielen", systemImage: symbol)
                    .font(.headline)
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, Theme.Spacing.l)
                    .frame(minHeight: 46)
                    .background(Color.white, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(spoken)
            .accessibilityInputLabels([Text("Film abspielen"), Text("\(card.title) als Film abspielen")])
            .accessibilityIdentifier("startPage.hero.play")
        } else {
            Button(action: card.onPlay) {
                Label("Film abspielen", systemImage: symbol).labelStyle(WholeWordsLabelStyle())
            }
            .buttonStyle(CardActionButtonStyle())
            .environment(\.cardActionFillsWidth, true)
            .accessibilityLabel(spoken)
            .accessibilityInputLabels([Text("Film abspielen"), Text("\(card.title) als Film abspielen")])
            .accessibilityIdentifier("startPage.hero.play")
        }
    }
}

extension TravelHeroCard {
    /// Today's big trip, or draft A's title card behind Fuchs' hidden switch „Entwurf (Test)“ (E30-84), with the same values.
    @ViewBuilder var drafted: some View {
        if DesignDraftStore.shared.current == .a {
            PosterHeroCard(card: self)
        } else {
            self
        }
    }
}
