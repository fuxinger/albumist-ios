import SwiftUI
import AlbumistCore

// Draft B „Reisebuch“ behind Fuchs' hidden switch „Entwurf (Test)“ (E30-84): the start page's cards and rows (`BookViews`
// has the colours, the collage and the buttons they are made of).

// MARK: The start page's parts

/// A trip in the book: three of its photos, under them its name in its colour and its one line on its band, and "▶" when
/// it plays as a film. The whole card is one button that opens the trip; the "▶" lies over it, never inside it.
struct JournalTripCard: View {
    var trip: BookTrip
    var palette: TripPalette
    /// 210 pt; 150 on a short screen (the iPhone SE), 140 at the accessibility sizes.
    var collage: CGFloat = 210
    /// The large photo's calm colour, for the book's palettes (`BookSections`).
    var tint: Binding<PhotoTint?>?
    var onOpen: () -> Void
    var onPlay: () -> Void
    @Environment(Purchases.self) private var purchases
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let colors = TripColors(palette: palette)
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous)
        let locked = purchases.filmBadge(trip.free).isLocked
        let large = typeSize.isAccessibilitySize
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 0) {
                TripCollage(ids: trip.photos, height: large ? 140 : collage, hidesPreview: trip.hidesPreview, tint: tint)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(verbatim: trip.title)
                        .font(.system(.title2, design: .serif, weight: .semibold))
                        .foregroundStyle(colors.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    FactsLine(line: trip.words.line)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.Spacing.l)
                // Room for the "▶" beside the words, under them at the accessibility sizes.
                .padding(large ? Edge.Set.bottom : Edge.Set.trailing, trip.plays ? (large ? 68 : 60) : 0)
            }
            .background(colors.band)
            .clipShape(shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: trip.title))
        .accessibilityValue(Text(verbatim: FactsLine.spoken(trip.words.line)))
        .accessibilityHint(Text("Öffnet die Reise"))
        .accessibilityIdentifier("book.card")
        .overlay(alignment: .bottomTrailing) {
            if trip.plays {
                JournalPlayButton(title: trip.title, colors: colors, locked: locked, action: onPlay)
                    .padding(Theme.Spacing.m)
            }
        }
    }
}

/// The film offer (A92) as a bookmark over the chapters: the trip's photo and name open the trip; under them "Film
/// abspielen" with words (version 3, FABLE-6); under the bookmark the free films' line (E30-21, E30-28). Without a line
/// of why (Fuchs 17.12.2026: „Wer soll das wissen?“).
struct FilmBookmark: View {
    var trip: BookTrip
    var palette: TripPalette
    var onOpen: () -> Void
    var onPlay: () -> Void
    @Environment(Purchases.self) private var purchases
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let photo: CGFloat = 64

    var body: some View {
        let colors = TripColors(palette: palette)
        let badge = purchases.filmBadge(trip.free, offer: true)
        let large = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Button(action: onOpen) {
                    Group {
                        if large {
                            // The photo stays, as a flat strip over the words (FABLE-18).
                            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                                CoverPhoto(ids: trip.photos, aspectRatio: 4, cornerRadius: Theme.Radius.tile, hidesPreview: trip.hidesPreview,
                                           placeholderSymbol: OrganizationArea.trips.symbol)
                                name(colors)
                            }
                        } else {
                            HStack(alignment: .center, spacing: Theme.Spacing.m) {
                                CoverPhoto(ids: trip.photos, aspectRatio: 1, cornerRadius: Theme.Radius.tile, hidesPreview: trip.hidesPreview,
                                           placeholderSymbol: OrganizationArea.trips.symbol)
                                    .frame(width: Self.photo, height: Self.photo)
                                name(colors)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: trip.title))
                .accessibilityHint(Text("Öffnet die Reise"))
                .accessibilityIdentifier("book.bookmark.trip")
                TripFilmButton(title: trip.title, colors: colors, locked: badge.isLocked, fullWidth: large, action: onPlay)
                    .padding(.leading, large ? 0 : Self.photo + Theme.Spacing.m)
                    .accessibilityIdentifier("startPage.hero.play")
            }
            .padding(Theme.Spacing.m)
            .background(colors.band, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            if let line = badge.line {
                line
                    .font(.footnote)
                    .foregroundStyle(Color.noteText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Theme.Spacing.xs)
                    .accessibilityIdentifier("startPage.hero.freeFilms")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("startPage.hero")
    }

    private func name(_ colors: TripColors) -> some View {
        Text(verbatim: trip.title)
            .font(.system(.title3, design: .serif, weight: .semibold))
            .foregroundStyle(colors.ink)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// With the free films played and no full version the offer waits for the unlock (`Purchases.mayOfferFilm`): no bookmark
/// then (it showed the newest trip twice, FABLE-5), but the line and a button with words.
struct LockedFilmsNote: View {
    @State private var unlocking = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Jede weitere Reise als Film gibt es mit der Vollversion.")
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Vollversion ansehen") { unlocking = true }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .accessibilityIdentifier("book.lockedFilms.unlock")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.l)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .sheet(isPresented: $unlocking) {
            UnlockSheet(reason: .film)
                .sheetSize(.short)
        }
    }
}

/// A row of the book in the app's card ("Alle 7 Reisen von 2025", an earlier year, the albums): its words, then the
/// chevron; the whole row opens it.
struct BookRow<Words: View, Accessory: View>: View {
    var minHeight: CGFloat = 52
    var action: () -> Void
    @ViewBuilder var words: Words
    @ViewBuilder var accessory: Accessory

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: Theme.Spacing.m) {
                words
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                accessory
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.noteText)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
            .frame(minHeight: minHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// An earlier year as one row: the year, its trips' names, what it holds and three of its covers; it opens the year as a
/// chapter of its own (version 3, FABLE-4).
struct YearRow: View {
    var chapter: TripBook.Chapter
    /// Its trips' names, newest first.
    var names: [String]
    /// The first cover candidates of its first three trips.
    var covers: [[AssetID]]
    var onOpen: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        BookRow(minHeight: 64, action: onOpen) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: String(chapter.year))
                    .font(.system(.title3, design: .serif, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(verbatim: shortNames)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                Text(verbatim: BookWords.summary(trips: chapter.trips.count, days: chapter.days))
                    .font(.footnote)
                    .foregroundStyle(Color.noteText)
            }
        } accessory: {
            if !typeSize.isAccessibilitySize {
                HStack(spacing: -12) {
                    ForEach(Array(covers.prefix(3).enumerated()), id: \.offset) { _, ids in
                        CoverPhoto(ids: ids, aspectRatio: 1, cornerRadius: 8, placeholderSymbol: OrganizationArea.trips.symbol)
                            .frame(width: 40, height: 40)
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.card, lineWidth: 2))
                    }
                }
                .accessibilityHidden(true)
            }
        }
        .accessibilityIdentifier("book.yearRow")
    }

    /// The trips' names without the year the row already says ("Roma, Lisboa").
    private var shortNames: String {
        names.map { $0.replacingOccurrences(of: " \(chapter.year)", with: "") }.joined(separator: ", ")
    }
}
