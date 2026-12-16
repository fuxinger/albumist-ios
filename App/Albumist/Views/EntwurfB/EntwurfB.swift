import SwiftUI
import UIKit
import AlbumistCore

// Draft B of the design initiative (A151, Fuchs 16.12.2026: „noch einen weiteren. Komplett anderen Design Vorschlag.
// Perfekt ausgearbeitet“; probe branch `claude/mac-proof-entwurf-b` only, never on main). The "Reisebuch": the trips as the
// chapters of a book, year by year; three photos of each trip instead of one; its name and its play button in a colour
// taken from its own photos (`TripPalette`, from DS-11's `PhotoTint`); words beside the photos, never on them; the film
// offer (A92) as a bookmark over the chapters; "Deine Welt" and the albums as the book's last chapters. The trip's page
// reads top to bottom: its photos, its name, the film and the album, its days as chapters, and at its end the album again.
//
// Version 3 answers the blind critique (Fable, 16.12.2026): the album's step and its state at the top of the trip's page
// (FABLE-1, FABLE-10), at most five photos a day with "Alle … Fotos ansehen" (FABLE-1), the newest year as large cards and
// the earlier years as rows (FABLE-4), no bookmark once the free films are played (FABLE-5), "Film abspielen" with words
// (FABLE-6, FABLE-20), Apple's button styles (FABLE-15), the photos for VoiceOver (FABLE-8), the film's first and last card
// with a photo and their motion (FABLE-9, FABLE-19), Increase Contrast alike on all four screens (FABLE-17).

// MARK: Colours

/// A trip's palette as SwiftUI colours, light and dark; with Increase Contrast the app's neutral cards and labels.
struct TripColors {
    var palette: TripPalette

    var band: Color { Self.dynamic(palette.bandLight, palette.bandDark, high: (TripPalette.neutral.bandLight, TripPalette.neutral.bandDark)) }
    var ink: Color { Self.dynamic(palette.inkLight, palette.inkDark, high: (TripPalette.neutral.inkLight, TripPalette.neutral.inkDark)) }
    /// The film's ground (always dark) and its small words; with Increase Contrast black and white, as the other three
    /// screens drop the trip's colour then (version 3, FABLE-17).
    var deep: Color { Self.film(palette.deep, high: SRGB(red: 0, green: 0, blue: 0)) }
    var deepInk: Color { Self.film(palette.deepInk, high: SRGB(red: 1, green: 1, blue: 1)) }

    private static func dynamic(_ light: SRGB, _ dark: SRGB, high: (SRGB, SRGB)) -> Color {
        Color(uiColor: UIColor { traits in
            let pair = traits.accessibilityContrast == .high ? high : (light, dark)
            return UIColor(srgb: traits.userInterfaceStyle == .dark ? pair.1 : pair.0)
        })
    }

    private static func film(_ color: SRGB, high: SRGB) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(srgb: traits.accessibilityContrast == .high ? high : color)
        })
    }
}

private extension UIColor {
    convenience init(srgb: SRGB) {
        self.init(red: srgb.red, green: srgb.green, blue: srgb.blue, alpha: 1)
    }
}

// MARK: One trip as the draft shows it

/// What the draft's views show of a trip, worked out by the caller (the image tests) from the app's model.
struct DraftTrip: Identifiable {
    let id: AlbumistID
    let title: String
    /// Its time ("Oktober"; the year only where the name does not say it) and the rest of its one line of facts.
    let when: String
    let rest: String
    /// The one line: time · days · places · photos (as draft A, critique M6).
    let line: String
    /// Three of its photos, the cover first.
    let photos: [AssetID]
    let tint: PhotoTint?
    /// Its colour; two trips beside each other in the book never share one (version 3, `TripPalette.from(_:after:)`).
    var palette: TripPalette
    let free: FreeFilm?
}

/// One year of the book: its number, what it holds ("2 Reisen · 7 Tage") and its trips, newest first.
struct DraftChapter: Identifiable {
    let year: Int
    let summary: String
    let trips: [DraftTrip]
    var id: Int { year }
}

/// One day of a trip as the draft shows it (version 3: worked out by the image tests, also for a trip of 1.284 photos).
struct DraftDay: Identifiable {
    let number: Int
    /// "Donnerstag, 3. Oktober" and "4 Fotos".
    let title: String
    let countText: String
    let ids: [AssetID]
    /// The photos taken upright (in the app: the asset's pixel size): a day that begins with one shows it upright (FABLE-14).
    var upright: Set<AssetID> = []
    var id: Int { number }
}

// MARK: Words

/// A trip's one line of facts. The dots never begin a line (a fixed space before each), at the accessibility sizes each
/// fact on a line of its own without dots, and VoiceOver hears commas (version 3, FABLE-12, FABLE-20).
struct FactsLine: View {
    var line: String
    var font: Font = .subheadline
    var color: Color = .noteText
    var centered = false
    @Environment(\.dynamicTypeSize) private var typeSize

    static func parts(_ line: String) -> [String] {
        line.components(separatedBy: " · ").filter { !$0.isEmpty }
    }

    /// The line as VoiceOver reads it.
    static func spoken(_ line: String) -> String {
        parts(line).joined(separator: ", ")
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: centered ? .center : .leading, spacing: 2) {
                    ForEach(Array(Self.parts(line).enumerated()), id: \.offset) { _, part in
                        Text(verbatim: part)
                    }
                }
            } else {
                Text(verbatim: line.replacingOccurrences(of: " · ", with: "\u{00A0}· "))
            }
        }
        .font(font)
        .foregroundStyle(color)
        .multilineTextAlignment(centered ? .center : .leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: Self.spoken(line)))
    }
}

// MARK: Photos

/// One photo filled into its frame. The drafts' drawn photos come at once (`ThumbnailCache.designPictures`); without
/// them a quiet ground.
struct DraftPhoto: View {
    var id: AssetID?
    /// Hidden from VoiceOver where the words around it say what it shows; a day's photos are elements of their own (FABLE-8).
    var decorative = true

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            Group {
                if let id, size.width > 1, size.height > 1, let image = Self.drawn(id, size) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color(uiColor: .tertiarySystemFill)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .accessibilityHidden(decorative)
    }

    @MainActor private static var kept: [String: UIImage] = [:]

    @MainActor static func drawn(_ id: AssetID, _ size: CGSize) -> UIImage? {
        guard let draw = ThumbnailCache.designPictures else { return nil }
        let key = "\(id.rawValue)-\(Int(size.width))x\(Int(size.height))"
        if let image = kept[key] { return image }
        let image = draw(id, CGSize(width: size.width * 2, height: size.height * 2))
        kept[key] = image
        return image
    }
}

/// Three photos of a trip: one large, two small beside it, with thin gaps, as a page of a photo book.
struct TripCollage: View {
    var ids: [AssetID]
    var height: CGFloat

    var body: some View {
        let first = ids.first
        let second = ids.count > 1 ? ids[1] : first
        let third = ids.count > 2 ? ids[2] : second
        GeometryReader { proxy in
            let width = proxy.size.width
            let large = ((width - 2) * 0.64).rounded()
            let half = (height - 2) / 2
            HStack(spacing: 2) {
                DraftPhoto(id: first)
                    .frame(width: large, height: height)
                VStack(spacing: 2) {
                    DraftPhoto(id: second)
                        .frame(width: max(0, width - 2 - large), height: half)
                    DraftPhoto(id: third)
                        .frame(width: max(0, width - 2 - large), height: half)
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

// MARK: Buttons (version 3: Apple's styles, FABLE-15)

/// The cards' "▶": Apple's bordered round button in the trip's colour; with the free films played a small lock on it, never
/// a lock alone (FABLE-5).
struct JournalPlayButton: View {
    var title: String
    var colors: TripColors
    var locked: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "play.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(colors.ink)
                .frame(width: 30, height: 30)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .tint(colors.ink)
        .overlay(alignment: .bottomTrailing) {
            if locked {
                Image(systemName: "lock.fill")
                    .font(.caption2.weight(.bold))
                    .imageScale(.small)
                    .foregroundStyle(colors.band)
                    .frame(width: 20, height: 20)
                    .background(colors.ink, in: Circle())
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel(locked ? Text("\(title) als Film abspielen, mit der Vollversion") : Text("\(title) als Film abspielen"))
        .accessibilityIdentifier("entwurfB.card.play")
    }
}

/// The page's one filled button: Apple's prominent capsule in the trip's ink, its words in the band's colour (both keep
/// 4.8:1, `TripPalette.passes`). "Film abspielen" wherever the film has words (FABLE-20).
struct TripFilmButton: View {
    var title: String
    var colors: TripColors
    var locked: Bool
    var fullWidth = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Film abspielen", systemImage: locked ? "lock.fill" : "play.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(colors.band)
                .multilineTextAlignment(.center)
                .frame(maxWidth: fullWidth ? .infinity : nil)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(colors.ink)
        .accessibilityLabel(locked ? Text("\(title) als Film abspielen, mit der Vollversion") : Text("\(title) als Film abspielen"))
    }
}

/// The second step beside it: Apple's bordered capsule in the trip's colour ("Album anlegen", "Alle … Fotos ansehen").
struct TripTintedButton: View {
    var word: Text
    var colors: TripColors
    var fullWidth = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            word
                .font(.body.weight(.semibold))
                .foregroundStyle(colors.ink)
                .multilineTextAlignment(.center)
                .frame(maxWidth: fullWidth ? .infinity : nil)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(colors.ink)
    }
}

// MARK: Headings

/// A heading in the book's form: words in Apple's serif and a hairline; the years, "Frühere Jahre", "Deine Welt" and "Alben
/// in Fotos" alike (version 3, FABLE-21: one step below the page's title, no switch back to other headings).
struct JournalHeading: View {
    var title: Text
    var summary: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .center, spacing: Theme.Spacing.m) {
                title
                    .font(.system(.title, design: .serif, weight: .regular))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Rectangle()
                    .fill(Color.primary.opacity(0.2))
                    .frame(height: 1)
            }
            if let summary {
                Text(verbatim: summary)
                    .font(.subheadline)
                    .foregroundStyle(Color.noteText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: The start page

/// A trip in the book: three of its photos, under them its name in its colour and its one line on its band, and "▶". The
/// whole card is one button that opens the trip (with its pressed state, FABLE-15); the "▶" lies over it, never inside it.
struct JournalTripCard: View {
    var trip: DraftTrip
    /// 210 pt; 150 on a short screen (the iPhone SE), 140 at the accessibility sizes.
    var collage: CGFloat = 210
    var onOpen: () -> Void
    var onPlay: () -> Void
    @Environment(Purchases.self) private var purchases
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let colors = TripColors(palette: trip.palette)
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous)
        let locked = purchases.filmBadge(trip.free).isLocked
        let large = typeSize.isAccessibilitySize
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 0) {
                TripCollage(ids: trip.photos, height: large ? 140 : collage)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(verbatim: trip.title)
                        .font(.system(.title2, design: .serif, weight: .semibold))
                        .foregroundStyle(colors.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    FactsLine(line: trip.line)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.Spacing.l)
                // Room for the "▶" beside the words, under them at the accessibility sizes.
                .padding(large ? Edge.Set.bottom : Edge.Set.trailing, large ? 68 : 60)
            }
            .background(colors.band)
            .clipShape(shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: trip.title))
        .accessibilityValue(Text(verbatim: FactsLine.spoken(trip.line)))
        .accessibilityIdentifier("entwurfB.card")
        .overlay(alignment: .bottomTrailing) {
            JournalPlayButton(title: trip.title, colors: colors, locked: locked, action: onPlay)
                .padding(Theme.Spacing.m)
        }
    }
}

/// The film offer (A92) as a bookmark over the chapters: the trip's photo, why it is offered and its name open the trip;
/// under them "Film abspielen" with words (version 3, FABLE-6); under the bookmark the free films' line (E30-21, E30-28).
struct FilmBookmark: View {
    var trip: DraftTrip
    var reason: Text
    var isOffer: Bool
    var onOpen: () -> Void
    var onPlay: () -> Void
    @Environment(Purchases.self) private var purchases
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let photo: CGFloat = 64

    var body: some View {
        let colors = TripColors(palette: trip.palette)
        let badge = purchases.filmBadge(trip.free, offer: isOffer)
        let large = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Button(action: onOpen) {
                    Group {
                        if large {
                            // The photo stays, as a flat strip over the words (FABLE-18).
                            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                                DraftPhoto(id: trip.photos.first)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 96)
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                                words(colors)
                            }
                        } else {
                            HStack(alignment: .center, spacing: Theme.Spacing.m) {
                                DraftPhoto(id: trip.photos.first)
                                    .frame(width: Self.photo, height: Self.photo)
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                                words(colors)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("entwurfB.bookmark.trip")
                TripFilmButton(title: trip.title, colors: colors, locked: badge.isLocked, fullWidth: large, action: onPlay)
                    .padding(.leading, large ? 0 : Self.photo + Theme.Spacing.m)
                    .accessibilityIdentifier("entwurfB.bookmark.play")
            }
            .padding(Theme.Spacing.m)
            .background(colors.band, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            if let line = badge.line {
                line
                    .font(.footnote)
                    .foregroundStyle(Color.noteText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Theme.Spacing.xs)
                    .accessibilityIdentifier("entwurfB.bookmark.freeFilms")
            }
        }
    }

    private func words(_ colors: TripColors) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            reason
                .font(.footnote)
                .foregroundStyle(Color.noteText)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: trip.title)
                .font(.system(.title3, design: .serif, weight: .semibold))
                .foregroundStyle(colors.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// With the three free films played and no full version the offer waits for the unlock (`Purchases.mayOfferFilm`): no
/// bookmark then (it showed the newest trip twice, FABLE-5), but the line and a button with words.
struct LockedFilmsNote: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Jede weitere Reise als Film gibt es mit der Vollversion.")
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("entwurfB.bookmark.freeFilms")
            Button("Vollversion ansehen") {}
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .accessibilityIdentifier("entwurfB.bookmark.play")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.l)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    }
}

/// The rest of the newest year as one row ("Alle 7 Reisen von 2025"), so the page stays short (version 3, FABLE-4).
struct MoreTripsRow: View {
    var count: Int
    var year: Int

    var body: some View {
        Button {} label: {
            HStack(spacing: Theme.Spacing.m) {
                Text("Alle \(count) Reisen von \(String(year))")
                    .font(.body)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.noteText)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .accessibilityIdentifier("entwurfB.moreTrips")
    }
}

/// An earlier year as one row: the year, its trips' names, what it holds and three of its covers; it opens the year as a
/// chapter of its own (version 3, FABLE-4).
struct YearRow: View {
    var chapter: DraftChapter
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button {} label: {
            HStack(alignment: .center, spacing: Theme.Spacing.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: String(chapter.year))
                        .font(.system(.title3, design: .serif, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(verbatim: names)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    Text(verbatim: chapter.summary)
                        .font(.footnote)
                        .foregroundStyle(Color.noteText)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.isAccessibilitySize {
                    covers
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.noteText)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("entwurfB.yearRow")
    }

    /// The trips' names without the year the row already says ("Roma, Lisboa").
    private var names: String {
        chapter.trips.map { $0.title.replacingOccurrences(of: " \(chapter.year)", with: "") }.joined(separator: ", ")
    }

    private var covers: some View {
        HStack(spacing: -12) {
            ForEach(Array(chapter.trips.prefix(3).enumerated()), id: \.offset) { _, trip in
                DraftPhoto(id: trip.photos.first)
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.card, lineWidth: 2))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The albums in Photos as the book's last chapter, as calm rows (the albums are an extra that is not neglected, E30-17).
struct AlbumsAppendix: View {
    var firstAlbums: Int
    var suggestions: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            JournalHeading(title: Text("Alben in Fotos"))
            // The promise, as the start page says it today (version 3, FABLE-10).
            Text("Du siehst vorher jedes Album und kannst alles rückgängig machen.")
                .font(.subheadline)
                .foregroundStyle(Color.noteText)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                row(symbol: "rectangle.stack.badge.plus", title: Text("Deine ersten Alben"),
                    detail: Text("\(firstAlbums) Alben kostenlos anlegen"))
                Divider().padding(.leading, 56)
                // "Album-Vorschläge" and their number beside it, not the word twice (FABLE-20).
                row(symbol: "square.grid.2x2", title: Text("Album-Vorschläge"), value: suggestions.formatted())
            }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        }
    }

    private func row(symbol: String, title: Text, detail: Text? = nil, value: String? = nil) -> some View {
        Button {} label: {
            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    title.font(.body).foregroundStyle(.primary)
                    if let detail {
                        detail.font(.subheadline).foregroundStyle(Color.noteText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let value {
                    Text(verbatim: value)
                        .font(.body)
                        .foregroundStyle(Color.noteText)
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.noteText)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The start page "Reisen" as a book: the bookmark, the newest year with its trips as large cards (three at most, then one
/// row for the rest), the earlier years as rows, then the world and the albums. The gear stays where it is today (the one
/// way to the settings).
struct EntwurfBStartPage: View {
    var bookmark: DraftTrip?
    var reason: Text
    var isOffer: Bool
    var chapters: [DraftChapter]
    var firstAlbums: Int
    var suggestions: Int
    /// The device's screen is short (the iPhone SE): the trips' photos lower, so the first trip's name is on the first screen.
    /// Taken from the device, not from the page, so the page's long picture shows the same cards (version 3, FABLE-11).
    var shortScreen = false
    @Environment(Purchases.self) private var purchases

    /// How many trips of the newest year show as large cards (FABLE-4).
    static let largeCards = 3

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                // The bookmark only as the film offer: the newest trip alone is the first card below it already (FABLE-5).
                if !purchases.mayOfferFilm {
                    LockedFilmsNote()
                } else if let bookmark, isOffer {
                    FilmBookmark(trip: bookmark, reason: reason, isOffer: isOffer, onOpen: {}, onPlay: {})
                }
                if let newest = chapters.first {
                    VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                        JournalHeading(title: Text(verbatim: String(newest.year)), summary: newest.summary)
                            .accessibilityIdentifier("entwurfB.year")
                        ForEach(newest.trips.prefix(Self.largeCards)) { trip in
                            JournalTripCard(trip: trip, collage: shortScreen ? 150 : 210, onOpen: {}, onPlay: {})
                        }
                        if newest.trips.count > Self.largeCards {
                            MoreTripsRow(count: newest.trips.count, year: newest.year)
                        }
                    }
                }
                if chapters.count > 1 {
                    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                        JournalHeading(title: Text("Frühere Jahre"))
                        VStack(spacing: 0) {
                            ForEach(Array(chapters.dropFirst().enumerated()), id: \.element.id) { index, chapter in
                                if index > 0 {
                                    Divider().padding(.leading, Theme.Spacing.l)
                                }
                                YearRow(chapter: chapter)
                            }
                        }
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    }
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    JournalHeading(title: Text("Deine Welt"))
                        .accessibilityIdentifier("entwurfB.world")
                    StartWorldTile(showsHeader: false, onOpen: {})
                }
                AlbumsAppendix(firstAlbums: firstAlbums, suggestions: suggestions)
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.top, Theme.Spacing.s)
            .padding(.bottom, Theme.Spacing.xl)
        }
        .background(Theme.background)
        .navigationTitle("Reisen")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {} label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Einstellungen")
                .accessibilityIdentifier("overview.settings")
            }
        }
    }
}

// MARK: The trip's page

/// Whether the trip is an album in Photos yet, where it goes and that every change can be undone; once made, "Als Album in
/// Fotos" and "Rückgängig machen" (version 3, FABLE-10).
struct AlbumState: View {
    var destination: String
    var made: Bool
    var centered = false
    var onUndo: () -> Void = {}

    var body: some View {
        Group {
            if made {
                VStack(alignment: centered ? .center : .leading, spacing: Theme.Spacing.s) {
                    Label("Als Album in Fotos", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("entwurfB.albumState")
                    Button("Rückgängig machen", action: onUndo)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.large)
                        .accessibilityIdentifier("entwurfB.undo")
                }
            } else {
                VStack(alignment: centered ? .center : .leading, spacing: 2) {
                    Text(verbatim: destination)
                    Text("Jede Änderung lässt sich rückgängig machen.")
                }
                .font(.footnote)
                .foregroundStyle(Color.noteText)
                .multilineTextAlignment(centered ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("entwurfB.albumState")
            }
        }
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    }
}

/// A day as a chapter of the trip: "Tag" and its number in the trip's ink, its date and how many photos; then at most five
/// photos (the first across the page, upright when it was taken upright; the others two by two) and "Alle … Fotos ansehen"
/// (version 3, FABLE-1, FABLE-14). Every photo is an element for VoiceOver (FABLE-8).
struct DayChapter: View {
    var day: DraftDay
    var colors: TripColors
    /// The photos of the trip's collage: the day begins with another one where it can (FABLE-14).
    var collage: Set<AssetID>

    static let shown = 5

    var body: some View {
        let lead = day.ids.first { !collage.contains($0) } ?? day.ids.first
        let others = Array(day.ids.filter { $0 != lead }.prefix(Self.shown - 1))
        let paired = others.count.isMultiple(of: 2) ? others : Array(others.dropLast())
        let total = day.ids.count
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            header
            if let lead {
                photo(lead, index: 1, of: total)
                    .aspectRatio(day.upright.contains(lead) ? 4.0 / 5.0 : 3.0 / 2.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
            }
            if !paired.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                    ForEach(Array(paired.enumerated()), id: \.element) { offset, id in
                        photo(id, index: offset + 2, of: total)
                            .aspectRatio(1, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                    }
                }
            }
            // An odd last photo across the page, never alone in half a row.
            if paired.count < others.count, let last = others.last {
                photo(last, index: others.count + 1, of: total)
                    .aspectRatio(3.0 / 2.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
            }
            if total > Self.shown {
                TripTintedButton(word: Text("Alle \(total) Fotos ansehen"), colors: colors) {}
                    .accessibilityIdentifier("entwurfB.day.all")
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Tag")
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(1)
                Text(verbatim: day.number.formatted())
                    .font(.system(.largeTitle, design: .serif, weight: .regular))
            }
            .foregroundStyle(colors.ink)
            .frame(minWidth: 40, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: day.title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: day.countText)
                    .font(.subheadline)
                    .foregroundStyle(Color.noteText)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Tag \(day.number), \(day.title), \(day.countText)"))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("entwurfB.day")
    }

    /// A photo as VoiceOver finds it: "Foto 2 von 6", an image that opens large (in the app with its time and place,
    /// `AssetThumbnail`).
    private func photo(_ id: AssetID, index: Int, of total: Int) -> some View {
        DraftPhoto(id: id, decorative: false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Foto \(index) von \(total)"))
            .accessibilityAddTraits([.isImage, .isButton])
            .accessibilityAction {}
            .accessibilityIdentifier("entwurfB.photo")
    }
}

/// A trip's page read from top to bottom: its photos, its name and its one line, "Film abspielen" and "Album anlegen" with
/// where the album goes, its days as chapters, and at its end the album again ("Ende der Reise"). The ground is the
/// photo's own calm colour (DS-11), as on the page today. Once its name is scrolled away the bar carries it (FABLE-16).
struct EntwurfBTripPage: View {
    var trip: DraftTrip
    var days: [DraftDay]
    /// Where the album goes, in the page's words today ("Kommt als neues Album in „Reisen › Italien“").
    var destination: String
    var albumMade = false
    /// Opens at the trip's end (the picture of "Ende der Reise" with the name in the bar).
    var startAtEnd = false
    var onPlay: () -> Void = {}
    var onCreate: () -> Void = {}
    @Environment(Purchases.self) private var purchases
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var pastTitle = false

    var body: some View {
        let colors = TripColors(palette: trip.palette)
        let locked = purchases.filmBadge(trip.free).isLocked
        let large = typeSize.isAccessibilitySize
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    TripCollage(ids: trip.photos, height: large ? 160 : 300)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous))
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        Text(verbatim: trip.title)
                            .font(.system(.largeTitle, design: .serif, weight: .semibold))
                            .foregroundStyle(colors.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        FactsLine(line: trip.line)
                    }
                    actions(colors, locked: locked, large: large)
                    AlbumState(destination: destination, made: albumMade)
                }
                ForEach(days) { day in
                    DayChapter(day: day, colors: colors, collage: Set(trip.photos))
                }
                ending(colors)
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.top, Theme.Spacing.s)
            .padding(.bottom, Theme.Spacing.xl)
        }
        .defaultScrollAnchor(startAtEnd ? UnitPoint.bottom : UnitPoint.top)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            GeometryCycleWatch.noteTransform("EntwurfBTripPage.pastTitle",
                                             geometry.contentOffset.y + geometry.contentInsets.top > (large ? 300 : 380))
        } action: { _, past in
            GeometryCycleWatch.note("EntwurfBTripPage.pastTitle", past)
            pastTitle = past
        }
        .background(PhotoTintGround.color(trip.tint))
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(verbatim: trip.title)
                    .font(.headline)
                    .opacity(pastTitle ? 1 : 0)
                    .accessibilityHidden(!pastTitle)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Auswählen") {}
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                menu
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// "Film abspielen" and "Album anlegen" side by side, one under the other where they do not fit (FABLE-1).
    @ViewBuilder
    private func actions(_ colors: TripColors, locked: Bool, large: Bool) -> some View {
        if large {
            VStack(spacing: Theme.Spacing.s) {
                film(colors, locked: locked, full: true)
                album(colors, full: true)
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.s) {
                    film(colors, locked: locked, full: false)
                    album(colors, full: false)
                }
                VStack(spacing: Theme.Spacing.s) {
                    film(colors, locked: locked, full: true)
                    album(colors, full: true)
                }
            }
        }
    }

    private func film(_ colors: TripColors, locked: Bool, full: Bool) -> some View {
        TripFilmButton(title: trip.title, colors: colors, locked: locked, fullWidth: full, action: onPlay)
            .accessibilityIdentifier("entwurfB.trip.play")
    }

    private func album(_ colors: TripColors, full: Bool) -> some View {
        TripTintedButton(word: albumMade ? Text("Album ansehen") : Text("Album anlegen"), colors: colors, fullWidth: full, action: onCreate)
            .accessibilityIdentifier("entwurfB.trip.album")
    }

    /// Everything today's page can do, in the menu (FABLE-7): the album, "Anpassen" (its name and folder), names to choose
    /// from, splitting or joining the trip, and "Nicht jetzt".
    private var menu: some View {
        Menu {
            Section {
                if albumMade {
                    Button("Album ansehen", systemImage: "rectangle.stack") {}
                } else {
                    Button("Album anlegen", systemImage: "rectangle.stack.badge.plus") {}
                }
            }
            Section {
                Button("Anpassen", systemImage: "slider.horizontal.3") {}
                Button("Namen vorschlagen", systemImage: "text.badge.star") {}
                Button("Reise aufteilen oder zusammenlegen", systemImage: "scissors") {}
            }
            Section {
                Button("Nicht jetzt", systemImage: "clock") {}
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Weitere Aktionen")
    }

    /// The trip's end: "Ende der Reise", a short rule in its colour, whether it is an album in Photos yet, and the album.
    private func ending(_ colors: TripColors) -> some View {
        VStack(spacing: Theme.Spacing.m) {
            Text("Ende der Reise")
                .font(.system(.title3, design: .serif, weight: .regular))
                .italic()
                .foregroundStyle(colors.ink)
                .accessibilityAddTraits(.isHeader)
            Rectangle()
                .fill(colors.ink.opacity(0.6))
                .frame(width: 40, height: 1)
                .accessibilityHidden(true)
            if albumMade {
                AlbumState(destination: destination, made: true, centered: true)
            } else {
                Text("Noch kein Album in Fotos")
                    .font(.subheadline)
                    .foregroundStyle(Color.noteText)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("entwurfB.trip.albumState")
                TripTintedButton(word: Text("Album anlegen"), colors: colors, action: onCreate)
                    .accessibilityIdentifier("entwurfB.trip.create")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Spacing.l)
    }
}

// MARK: The film's first and last card

/// The film's first card as a book's title page on the deep colour of the trip's photos: its time in small capitals, its
/// name large in the serif, its facts and a short rule, out of which its first photo grows; then that photo fills the
/// screen as the film's first picture (version 3, FABLE-9). `progress` runs 0 (the title page alone), 1 (the photo has
/// grown; the card at rest), 2 (the photo fills the screen). With "Bewegung reduzieren" nothing grows: the photo fades in,
/// and the film's first picture fades over the page.
struct EntwurfBFilmTitle: View {
    var trip: DraftTrip
    var progress: CGFloat = 1
    /// "Bewegung reduzieren" for the pictures of the draft; nil: the system's setting.
    var calm: Bool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let colors = TripColors(palette: trip.palette)
        let still = calm ?? reduceMotion
        let grow = min(max(progress, 0), 1)
        let fill = min(max(progress - 1, 0), 1)
        let photoHeight: CGFloat = typeSize.isAccessibilitySize ? 150 : 260
        ZStack {
            colors.deep.ignoresSafeArea()
            VStack(spacing: Theme.Spacing.m) {
                Spacer(minLength: Theme.Spacing.l)
                if !trip.when.isEmpty {
                    Text(verbatim: trip.when)
                        .font(.footnote.weight(.semibold))
                        .textCase(.uppercase)
                        .tracking(2)
                        .foregroundStyle(colors.deepInk)
                }
                Text(verbatim: trip.title)
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
                FactsLine(line: trip.rest, font: .system(.title3, design: .serif, weight: .regular).italic(),
                          color: Color.white.opacity(0.88), centered: true)
                Rectangle()
                    .fill(colors.deepInk)
                    .frame(width: 48, height: 1.5)
                    .accessibilityHidden(true)
                // The first photo grows downwards out of the rule (or fades in).
                DraftPhoto(id: trip.photos.first)
                    .frame(maxWidth: .infinity)
                    .frame(height: photoHeight)
                    .mask(alignment: .top) {
                        Rectangle().frame(height: photoHeight * (still ? 1 : grow))
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                    .opacity(still ? grow : 1)
                Spacer(minLength: Theme.Spacing.l)
            }
            .padding(.horizontal, Theme.Spacing.xl)
            .opacity(1 - fill)
            // The film's first picture over the whole screen, settling from a little closer (calm: only fading in).
            DraftPhoto(id: trip.photos.first)
                .ignoresSafeArea()
                .scaleEffect(still ? 1 : 1.12 - 0.12 * fill)
                .opacity(fill)
                .allowsHitTesting(false)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("entwurfB.film.title")
    }
}

/// The film's last card: the film's last picture (the trip's last photo) settles into a page of the book, large, with
/// "Ende der Reise", its name and line, then the album as the next step (A97) with where it goes and that it can be
/// undone, and "Nochmal" and "Fertig" as two buttons of their own (version 3, FABLE-2, FABLE-9, FABLE-10, FABLE-19).
/// `progress` runs 0 (the last picture over the whole screen) to 1 (the page at rest). At the accessibility sizes the
/// page scrolls, its photo lower.
struct EntwurfBFilmEnd: View {
    var trip: DraftTrip
    var lastPhoto: AssetID?
    var destination: String
    var albumMade = false
    var progress: CGFloat = 1
    var calm: Bool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let colors = TripColors(palette: trip.palette)
        let still = calm ?? reduceMotion
        let settle = min(max(progress, 0), 1)
        let large = typeSize.isAccessibilitySize
        ZStack {
            colors.deep.ignoresSafeArea()
            Group {
                if large {
                    ScrollView {
                        page(colors, large: true)
                    }
                } else {
                    page(colors, large: false)
                }
            }
            .opacity(settle)
            DraftPhoto(id: lastPhoto ?? trip.photos.first)
                .ignoresSafeArea()
                .scaleEffect(still ? 1 : 1 - 0.08 * settle)
                .opacity(1 - settle)
                .allowsHitTesting(false)
        }
        .environment(\.colorScheme, .dark)
    }

    private func page(_ colors: TripColors, large: Bool) -> some View {
        VStack(spacing: Theme.Spacing.l) {
            DraftPhoto(id: lastPhoto ?? trip.photos.first)
                .frame(maxWidth: .infinity)
                .frame(minHeight: large ? CGFloat(160) : CGFloat(180), maxHeight: large ? CGFloat(160) : CGFloat.infinity)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous))
            VStack(spacing: Theme.Spacing.s) {
                Text("Ende der Reise")
                    .font(.system(.title3, design: .serif, weight: .regular))
                    .italic()
                    .foregroundStyle(colors.deepInk)
                Text(verbatim: trip.title)
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                FactsLine(line: trip.line, color: Color.white.opacity(0.82), centered: true)
            }
            .accessibilityElement(children: .combine)
            VStack(spacing: Theme.Spacing.s) {
                Button {} label: {
                    Group {
                        if albumMade {
                            Text("Album ansehen")
                        } else {
                            Text("Album anlegen")
                        }
                    }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(colors.deep)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(colors.deepInk)
                .accessibilityIdentifier("entwurfB.film.album")
                // On the film's deep colour its "Rückgängig machen" in white, as "Nochmal" and "Fertig".
                AlbumState(destination: destination, made: albumMade, centered: true)
                    .tint(Color.white)
            }
            // Side by side, one under the other at the accessibility sizes (a word of its own never breaks, FABLE-3).
            let both = large ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s)) : AnyLayout(HStackLayout(spacing: Theme.Spacing.m))
            both {
                Button {} label: {
                    Text("Nochmal").frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("entwurfB.film.again")
                Button {} label: {
                    Text("Fertig").frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("entwurfB.film.done")
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.white)
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(Color.white)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.l)
    }
}
