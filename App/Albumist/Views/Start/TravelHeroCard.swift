import SwiftUI
import AlbumistCore
import AlbumistMap

/// The big trip, the start page's one main card with its one action (Entwurf A „Plakat“, Fuchs 21.12.2026, E30-100: „Es
/// wird Entwurf A“; E1 of A144, version 2): the film's title card on the page, the only place of the page with words on a
/// photo (a moment to show, CLAUDE.md, "Maßstab"). The photo 4:3 (D-16: photo, name and button above the tab bar when the
/// page opens, also on the iPhone SE); on it one small line in the film's gold, "Neueste Reise · Oktober 2024", the place
/// large, the facts in small capitals and "Film abspielen"; the free films' line under the photo, so the veil darkens only
/// behind the words (M9). At large text the photo grows as high as the words need (`TravelHero.posterAspect`).
///
/// The whole photo opens the trip. A trip without a film (the map off, or all at one place) has no button beside it: a small
/// arrow of Apple's glass says so (Fuchs 23.12.2026, E30-137, instead of "Reise ansehen" of A159, point 2: „Aktuell kämpfen
/// zwei massive reinweiße Pillen … auf demselben Foto um Aufmerksamkeit“; "Neueste Reise" was the other one). The time stands
/// over the place, not in its name (E30-138, `TripWords.name`); a name the user gave stays whole. "Neueste Reise" over the
/// newest trip, nothing over the film offer: why its trip was chosen is the app's sum (Fuchs 17.12.2026: „Warum eigentlich
/// deine Reisen mit den meisten Lieblingsfotos? Wer soll das wissen?“).
///
/// At the accessibility sizes the name and the button come first and the photo under them (A159, point 18: „die Hauptaktion
/// … oben über dem Foto“), so the button is above the tab bar on the iPhone SE too, "Reise ansehen" as well: an arrow would
/// be missed there. The name takes two lines at most there, smaller where it is long: a third line pushed the button under
/// the tab bar (second check 22.12.2026, M6).
struct TravelHeroCard: View {
    var hero: TravelHero
    /// The whole name, for VoiceOver and the film's button.
    var title: String
    /// The place alone, its time and its facts (`StartTravel.words`).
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
    /// The card's width, for the photo's shape (`TravelHero.posterAspect`).
    @State private var width: CGFloat = 0
    @ScaledMetric(relativeTo: .subheadline) private var arrowSide: CGFloat = 36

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
        photo(aspectRatio: TravelHero.posterAspect(width: width, words: wordsHeight))
            .environment(\.photoPlace, .underWords)
            .onGeometryChange(for: CGFloat.self) { GeometryCycleWatch.noteTransform("TravelHeroCard.width", $0.size.width) } action: {
                GeometryCycleWatch.note("TravelHeroCard.width", $0)
                width = $0
            }
            .overlay { TravelHeroVeil(wordsHeight: wordsHeight, padding: Theme.Spacing.l) }
            .overlay(alignment: .bottomLeading) { wordsOnPhoto(locked: badge.isLocked) }
    }

    /// The words let touches through to the photo, the button that opens the trip; only "Film abspielen" takes its own.
    private func wordsOnPhoto(locked: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: 4) {
                newestAndWhen
                HStack(alignment: .bottom, spacing: Theme.Spacing.m) {
                    VStack(alignment: .leading, spacing: 4) {
                        name(onPhoto: true)
                        facts(words.rest, onPhoto: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !plays { arrow }
                }
            }
            .allowsHitTesting(false)
            if plays { mainButton(onPhoto: true, locked: locked) }
        }
        .padding(Theme.Spacing.l)
        .onGeometryChange(for: CGFloat.self) { GeometryCycleWatch.noteTransform("TravelHeroCard.words", $0.size.height) } action: {
            GeometryCycleWatch.note("TravelHeroCard.words", $0)
            wordsHeight = $0
        }
    }

    /// A sign that the photo opens the trip, no button of its own and nothing for VoiceOver, which hears the photo's: an arrow
    /// on clear glass, as Apple has it over a photo (white on it stands on the veil).
    private var arrow: some View {
        Image(systemName: "chevron.right")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.white)
            .frame(width: arrowSide, height: arrowSide)
            .glassEffect(.clear, in: .circle)
            .accessibilityHidden(true)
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
        .accessibilityLabel(Text(verbatim: Counted.join([title, words.whenBesideTitle, words.rest].filter { !$0.isEmpty }, separator: ", ")))
        .accessibilityValue(hero.reason.isOffer ? Text(verbatim: "") : Text("Neueste Reise"))
        // Voice Control hears the name it shows, not the whole line.
        .accessibilityInputLabels([Text(verbatim: words.name)])
        .accessibilityHint(Text("Öffnet die Reise"))
        .accessibilityIdentifier("startPage.hero.open")
    }

    /// Increase Contrast: an edge around the card (as `Card`).
    @ViewBuilder
    private func edge(_ shape: RoundedRectangle) -> some View {
        if contrast == .increased {
            shape.strokeBorder(Color(uiColor: .separator), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    /// The small line over the place in the film's gold: "Neueste Reise · Oktober 2024", over the film offer the time alone. Where
    /// both do not fit beside each other (large text, a trip over two months) the time stands under "Neueste Reise".
    @ViewBuilder
    private var newestAndWhen: some View {
        let parts = [hero.reason.isOffer ? "" : String(localized: "Neueste Reise"), words.when].filter { !$0.isEmpty }
        if !parts.isEmpty {
            ViewThatFits(in: .horizontal) {
                Text(verbatim: Counted.join(parts)).lineLimit(1)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(parts, id: \.self) { part in
                        Text(verbatim: part).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
            }
            .font(.footnote.weight(.semibold))
            .textCase(.uppercase)
            .tracking(0.8)
            .foregroundStyle(FilmStyle.warm)
            .accessibilityHidden(true)
        }
    }

    private func name(onPhoto: Bool) -> some View {
        Text(verbatim: words.name)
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

    /// The card's one button: the trip's film, or at the accessibility sizes the trip itself where it has none (on the photo an
    /// arrow says it, `wordsOnPhoto`).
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
