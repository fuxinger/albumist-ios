import SwiftUI
import AlbumistCore
import AlbumistMap

/// The big trip, the start page's one main card with its one action (Entwurf A „Plakat“, Fuchs 21.12.2026, E30-100: „Es
/// wird Entwurf A“; E1 of A144, version 2): the film's title card on the page, the only place of the page with words on a
/// photo (a moment to show, CLAUDE.md, "Maßstab"). The photo 4:3 (D-16: photo, name and button above the tab bar when the
/// page opens, also on the iPhone SE); on it the time in the film's gold, the name large, the facts in small capitals and
/// "Film abspielen"; the free films' line under the photo, so the veil darkens only behind the words (M9). At large text the
/// photo grows as high as "Neueste Reise" and the words need (`TravelHero.posterAspect`). A trip without
/// a film (the map off, or all at one place) says "Reise ansehen" there, so the card always has its one button (A159,
/// point 2). "Neueste Reise" over the newest trip, nothing over the film offer: why its trip was chosen is the app's sum
/// (Fuchs 17.12.2026: „Warum eigentlich deine Reisen mit den meisten Lieblingsfotos? Wer soll das wissen?“).
///
/// At the accessibility sizes the name and the button come first and the photo under them (A159, point 18: „die Hauptaktion
/// … oben über dem Foto“), so the button is above the tab bar on the iPhone SE too; the name takes two lines at most
/// there, smaller where it is long: a third line pushed the button under the tab bar (second check 22.12.2026, M6).
struct TravelHeroCard: View {
    var hero: TravelHero
    var title: String
    /// Its time and facts (`StartTravel.words`).
    var words: TripWords
    var covers: [AssetID]
    var hidesPreview: Bool
    var plays: Bool
    /// The trip as the free films count it (`StartTravel.freeFilm`): the lock on "Film abspielen" while its film waits
    /// for the full version, and the line under it (`Purchases.filmBadge`, draft 1); the trip itself opens as always.
    var free: FreeFilm?
    var onOpen: () -> Void
    var onPlay: () -> Void
    @Environment(Purchases.self) private var purchases
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    /// The words over the photo with their padding, measured for the veil (`TravelHeroVeil`) and the photo's shape.
    @State private var wordsHeight: CGFloat = 0
    /// "Neueste Reise" with its padding, and the card's width, for the photo's shape (`TravelHero.posterAspect`).
    @State private var badgeHeight: CGFloat = 0
    @State private var width: CGFloat = 0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous)
        let badge = purchases.filmBadge(free, offer: hero.reason.isOffer)
        Group {
            if typeSize.isAccessibilitySize {
                largestText(badge)
                    .background(Theme.card)
                    .clipShape(shape)
                    .overlay { edge(shape) }
            } else {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    poster(badge)
                        .clipShape(shape)
                        .overlay { edge(shape) }
                    if plays {
                        footLine(badge)
                            .padding(.horizontal, Theme.Spacing.xs)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("startPage.hero")
    }

    /// The photo with the words and the button on it.
    private func poster(_ badge: FilmBadge) -> some View {
        let newestShows = !hero.reason.isOffer
        return photo(aspectRatio: TravelHero.posterAspect(width: width, words: wordsHeight, badge: newestShows ? badgeHeight : 0))
            .onGeometryChange(for: CGFloat.self) { GeometryCycleWatch.noteTransform("TravelHeroCard.width", $0.size.width) } action: {
                GeometryCycleWatch.note("TravelHeroCard.width", $0)
                width = $0
            }
            .overlay { TravelHeroVeil(wordsHeight: wordsHeight, padding: Theme.Spacing.l) }
            .overlay(alignment: .topLeading) {
                if newestShows { newestOnPhoto }
            }
            .overlay(alignment: .bottomLeading) { wordsOnPhoto(locked: badge.isLocked) }
    }

    /// The badge with its space over and beside it; the words bring the space under it with their own padding.
    private var newestOnPhoto: some View {
        newest
            .padding([.top, .leading], Theme.Spacing.m)
            .onGeometryChange(for: CGFloat.self) { GeometryCycleWatch.noteTransform("TravelHeroCard.badge", $0.size.height) } action: {
                GeometryCycleWatch.note("TravelHeroCard.badge", $0)
                badgeHeight = $0
            }
    }

    private func wordsOnPhoto(locked: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: 4) {
                when(words.when)
                name(onPhoto: true)
                facts(words.rest, onPhoto: true)
            }
            mainButton(onPhoto: true, locked: locked)
        }
        .padding(Theme.Spacing.l)
        .onGeometryChange(for: CGFloat.self) { GeometryCycleWatch.noteTransform("TravelHeroCard.words", $0.size.height) } action: {
            GeometryCycleWatch.note("TravelHeroCard.words", $0)
            wordsHeight = $0
        }
    }

    /// At the accessibility sizes: the name, the button, then the photo as a low strip, the free films and the facts.
    private func largestText(_ badge: FilmBadge) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                name(onPhoto: false)
                mainButton(onPhoto: false, locked: badge.isLocked)
            }
            .padding(Theme.Spacing.l)
            photo(aspectRatio: 2.5)
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                facts(words.line, onPhoto: false)
                if plays { footLine(badge) }
            }
            .padding(Theme.Spacing.l)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The photo is the button that opens the trip, behind the words (they let touches through to it).
    private func photo(aspectRatio: CGFloat) -> some View {
        Button(action: onOpen) {
            CoverPhoto(ids: covers, aspectRatio: aspectRatio, cornerRadius: 0, hidesPreview: hidesPreview,
                       placeholderSymbol: OrganizationArea.trips.symbol)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: Counted.join([title, words.when, words.rest].filter { !$0.isEmpty }, separator: ", ")))
        .accessibilityValue(hero.reason.isOffer ? Text(verbatim: "") : Text("Neueste Reise"))
        .accessibilityHint(Text("Öffnet die Reise"))
        .accessibilityIdentifier("startPage.hero.open")
    }

    /// "Neueste Reise", black on solid white (Apple's audit failed the black words through 10 % of the photo once, PR #102).
    /// A rounded rectangle, not a capsule, capped at AX1 as the cards' badges (A144, D-22).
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
        Text(verbatim: title)
            .font(onPhoto ? Font.largeTitle.weight(.bold) : Font.title.weight(.bold))
            .lineLimit(2)
            .minimumScaleFactor(onPhoto ? 0.7 : 0.6)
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

    /// The free films' line (draft 1), under the photo in the text's own size and colour, not as a small grey footnote
    /// (A144, D-65).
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

    /// The card's one action: the trip's film, or the trip itself where it has none.
    @ViewBuilder
    private func mainButton(onPhoto: Bool, locked: Bool) -> some View {
        if plays {
            button("Film abspielen", filmLocked: locked, onPhoto: onPhoto, action: onPlay)
                .accessibilityLabel(locked ? Text("\(title) als Film abspielen, mit der Vollversion") : Text("\(title) als Film abspielen"))
                .accessibilityInputLabels([Text("Film abspielen"), Text("\(title) als Film abspielen")])
                .accessibilityIdentifier("startPage.hero.play")
        } else {
            button("Reise ansehen", filmLocked: nil, onPhoto: onPhoto, action: onOpen)
                .accessibilityLabel(Text("„\(title)“ ansehen"))
                .accessibilityInputLabels([Text("Reise ansehen"), Text("„\(title)“ ansehen")])
                .accessibilityIdentifier("startPage.hero.look")
        }
    }

    /// White on the photo; under it tinted as the cards' buttons: at most one filled button per page (design rule 3), and
    /// what needs the user first keeps it. `filmLocked`: the play symbol before the words, with the small lock while the film
    /// waits for the full version (`FilmPlayGlyph`); nil without a film.
    @ViewBuilder
    private func button(_ words: LocalizedStringKey, filmLocked: Bool?, onPhoto: Bool, action: @escaping () -> Void) -> some View {
        if onPhoto {
            Button(action: action) {
                buttonLabel(words, filmLocked: filmLocked)
                    .font(.headline)
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, Theme.Spacing.l)
                    .frame(minHeight: Theme.buttonHeight)
                    .background(Color.white, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        } else {
            Button(action: action) {
                // The symbol above the words at these sizes: beside it "abspielen" broke inside (A144, D-68).
                buttonLabel(words, filmLocked: filmLocked).labelStyle(WholeWordsLabelStyle())
            }
            .buttonStyle(CardActionButtonStyle())
            .environment(\.cardActionFillsWidth, true)
        }
    }

    @ViewBuilder
    private func buttonLabel(_ words: LocalizedStringKey, filmLocked: Bool?) -> some View {
        if let filmLocked {
            Label { Text(words) } icon: { FilmPlayGlyph(locked: filmLocked) }
        } else {
            Text(words)
        }
    }
}
