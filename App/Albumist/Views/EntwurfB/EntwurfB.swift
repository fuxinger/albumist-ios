import SwiftUI
import UIKit
import AlbumistCore

// Draft B of the design initiative (A151, Fuchs 16.12.2026: „noch einen weiteren. Komplett anderen Design Vorschlag.
// Perfekt ausgearbeitet“; probe branch `claude/mac-proof-entwurf-b` only, never on main). The "Reisebuch": the trips as the
// chapters of a book, year by year; three photos of each trip instead of one; its name and its play button in a colour
// taken from its own photos (`TripPalette`, from DS-11's `PhotoTint`); words beside the photos, never on them; the film
// offer (A92) as a bookmark over the chapters; "Deine Welt" and the albums after the trips. The trip's page reads top to
// bottom: its photos, its name, the film, its days as chapters, and at its end the album.

// MARK: Colours

/// A trip's palette as SwiftUI colours, light and dark; with Increase Contrast the app's neutral cards and labels.
struct TripColors {
    var palette: TripPalette

    var band: Color { Self.dynamic(palette.bandLight, palette.bandDark, high: (TripPalette.neutral.bandLight, TripPalette.neutral.bandDark)) }
    var ink: Color { Self.dynamic(palette.inkLight, palette.inkDark, high: (TripPalette.neutral.inkLight, TripPalette.neutral.inkDark)) }
    /// The film's ground (always dark) and its small words.
    var deep: Color { Color(uiColor: UIColor(srgb: palette.deep)) }
    var deepInk: Color { Color(uiColor: UIColor(srgb: palette.deepInk)) }

    private static func dynamic(_ light: SRGB, _ dark: SRGB, high: (SRGB, SRGB)) -> Color {
        Color(uiColor: UIColor { traits in
            let pair = traits.accessibilityContrast == .high ? high : (light, dark)
            return UIColor(srgb: traits.userInterfaceStyle == .dark ? pair.1 : pair.0)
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
    let palette: TripPalette
    let free: FreeFilm?
}

/// One year of the book: its number, what it holds ("2 Reisen · 7 Tage") and its trips, newest first.
struct DraftChapter: Identifiable {
    let year: Int
    let summary: String
    let trips: [DraftTrip]
    var id: Int { year }
}

// MARK: Photos

/// One photo filled into its frame. The drafts' drawn photos come at once (`ThumbnailCache.designPictures`); without
/// them a quiet ground.
struct DraftPhoto: View {
    var id: AssetID?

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
        .accessibilityHidden(true)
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

// MARK: Buttons

/// "▶" in the trip's colour on its band: tinted, not filled (DS-04b: buttons on cards are tinted), at least 44 pt.
struct TripInkPlayButton: View {
    var title: String
    var colors: TripColors
    var locked: Bool
    var action: () -> Void
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 44

    var body: some View {
        Button(action: action) {
            Image(systemName: locked ? "lock.fill" : "play.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(colors.ink)
                .frame(width: min(max(side, 44), 60), height: min(max(side, 44), 60))
                .background(colors.ink.opacity(0.12), in: Circle())
                .overlay(Circle().strokeBorder(colors.ink.opacity(0.4), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(locked ? Text("\(title) als Film abspielen, mit der Vollversion") : Text("\(title) als Film abspielen"))
        .accessibilityIdentifier("entwurfB.card.play")
    }
}

/// The page's one filled button, in the trip's ink with its band's colour for the words (both keep 4.8:1).
struct TripInkCapsule: View {
    var word: LocalizedStringKey
    var symbol: String?
    var colors: TripColors
    var fullWidth = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let symbol {
                    Label(word, systemImage: symbol)
                        .lineLimit(2)
                } else {
                    Text(word)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(colors.band)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Theme.Spacing.l)
            .frame(minHeight: 48)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(colors.ink, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// The bookmark's "▶": filled in the trip's ink with its band's colour for the symbol (the page's one filled button), 52 pt.
struct TripInkRoundButton: View {
    var locked: Bool
    var colors: TripColors
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: locked ? "lock.fill" : "play.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(colors.band)
                .frame(width: 52, height: 52)
                .background(colors.ink, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: The start page

/// A year as a chapter: its number large in Apple's serif, a hairline, and what the year holds.
struct YearChapter: View {
    var year: Int
    var summary: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .center, spacing: Theme.Spacing.m) {
                Text(verbatim: String(year))
                    .font(.system(.largeTitle, design: .serif, weight: .regular))
                    .foregroundStyle(.primary)
                Rectangle()
                    .fill(Color.primary.opacity(0.2))
                    .frame(height: 1)
            }
            Text(verbatim: summary)
                .font(.subheadline)
                .foregroundStyle(Color.noteText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("entwurfB.year")
    }
}

/// A trip in the book: three of its photos, under them its name in its colour and its one line on its band, and "▶".
struct JournalTripCard: View {
    var trip: DraftTrip
    /// 210 pt; 150 on a short screen (version 2: on the iPhone SE the first trip's name lay under the tab bar), 140 at the
    /// accessibility sizes.
    var collage: CGFloat = 210
    var onOpen: () -> Void
    var onPlay: () -> Void
    @Environment(Purchases.self) private var purchases
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let colors = TripColors(palette: trip.palette)
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous)
        let locked = purchases.filmBadge(trip.free).isLocked
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.m))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.m))
        VStack(alignment: .leading, spacing: 0) {
            TripCollage(ids: trip.photos, height: typeSize.isAccessibilitySize ? 140 : collage)
            layout {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(verbatim: trip.title)
                        .font(.system(.title2, design: .serif, weight: .semibold))
                        .foregroundStyle(colors.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: trip.line)
                        .font(.subheadline)
                        .foregroundStyle(Color.noteText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: trip.title))
                .accessibilityValue(Text(verbatim: trip.line))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onOpen() }
                .accessibilityIdentifier("entwurfB.card")
                TripInkPlayButton(title: trip.title, colors: colors, locked: locked, action: onPlay)
            }
            .padding(Theme.Spacing.l)
        }
        .background(colors.band)
        .clipShape(shape)
        .contentShape(shape)
        .onTapGesture(perform: onOpen)
    }
}

/// The film offer (A92) as a bookmark over the chapters: the trip's photo, why it is offered, its name, and the page's one
/// filled button; under it the free films' line (E30-21, E30-28).
struct FilmBookmark: View {
    var trip: DraftTrip
    var reason: Text
    var isOffer: Bool
    var onOpen: () -> Void
    var onPlay: () -> Void
    @Environment(Purchases.self) private var purchases
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let colors = TripColors(palette: trip.palette)
        let badge = purchases.filmBadge(trip.free, offer: isOffer)
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                        words(colors)
                        play(colors, locked: badge.isLocked, fullWidth: true)
                    }
                } else {
                    HStack(spacing: Theme.Spacing.m) {
                        DraftPhoto(id: trip.photos.first)
                            .frame(width: 60, height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                        words(colors)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        play(colors, locked: badge.isLocked, fullWidth: false)
                    }
                }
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
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: trip.title)
                .font(.system(.title3, design: .serif, weight: .semibold))
                .foregroundStyle(colors.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onOpen() }
        .accessibilityIdentifier("entwurfB.bookmark.trip")
    }

    /// Version 2: beside the words a filled round "▶" (the word "Abspielen" broke into "Abspie-len" on both iPhones); at the
    /// accessibility sizes the word alone across the card, without the symbol, so it stays one word.
    @ViewBuilder
    private func play(_ colors: TripColors, locked: Bool, fullWidth: Bool) -> some View {
        Group {
            if fullWidth {
                TripInkCapsule(word: "Abspielen", symbol: locked ? "lock.fill" : nil, colors: colors, fullWidth: true, action: onPlay)
            } else {
                TripInkRoundButton(locked: locked, colors: colors, action: onPlay)
            }
        }
        .accessibilityLabel(locked ? Text("\(trip.title) als Film abspielen, mit der Vollversion") : Text("\(trip.title) als Film abspielen"))
        .accessibilityIdentifier("entwurfB.bookmark.play")
    }
}

/// After the chapters: "Deine Welt" and the albums in Photos as calm rows (the albums are an extra that is not neglected,
/// E30-17).
struct AlbumsAppendix: View {
    var firstAlbums: Int
    var suggestions: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            StartSectionHeader(title: Text("Alben in Fotos"))
            VStack(spacing: 0) {
                row(symbol: "rectangle.stack.badge.plus", title: Text("Deine ersten Alben"),
                    detail: Text("\(firstAlbums) Alben kostenlos anlegen"))
                Divider().padding(.leading, 56)
                row(symbol: "square.grid.2x2", title: Text("Alle Vorschläge"), detail: Text("\(suggestions) Vorschläge"))
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        }
    }

    private func row(symbol: String, title: Text, detail: Text) -> some View {
        Button {} label: {
            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    title.font(.body).foregroundStyle(.primary)
                    detail.font(.subheadline).foregroundStyle(Color.noteText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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

/// The start page "Reisen" as a book: the bookmark, the years as chapters with their trips newest first, then the world
/// and the albums. The gear stays where it is today (the one way to the settings).
struct EntwurfBStartPage: View {
    var bookmark: DraftTrip?
    var reason: Text
    var isOffer: Bool
    var chapters: [DraftChapter]
    var firstAlbums: Int
    var suggestions: Int
    /// The page is shorter than 700 pt (the iPhone SE): the trips' photos lower, so the first trip's name is on the first
    /// screen (version 2).
    @State private var short = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                if let bookmark {
                    FilmBookmark(trip: bookmark, reason: reason, isOffer: isOffer, onOpen: {}, onPlay: {})
                }
                ForEach(chapters) { chapter in
                    VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                        YearChapter(year: chapter.year, summary: chapter.summary)
                        ForEach(chapter.trips) { trip in
                            JournalTripCard(trip: trip, collage: short ? 150 : 210, onOpen: {}, onPlay: {})
                        }
                    }
                }
                // The tile has its own header "Deine Welt" (version 1 said it twice).
                StartWorldTile(onOpen: {})
                AlbumsAppendix(firstAlbums: firstAlbums, suggestions: suggestions)
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.top, Theme.Spacing.s)
            .padding(.bottom, Theme.Spacing.xl)
        }
        .onGeometryChange(for: Bool.self) { $0.size.height < 700 } action: { short = $0 }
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

/// A day as a chapter of the trip: its number large in the trip's ink, its date and how many photos; then its photos, the
/// first across the page and the others two by two.
struct DayChapter: View {
    var number: Int
    var day: PhotoDay
    var colors: TripColors

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(alignment: .center, spacing: Theme.Spacing.m) {
                Text(verbatim: number.formatted())
                    .font(.system(.largeTitle, design: .serif, weight: .regular))
                    .foregroundStyle(colors.ink)
                    .frame(minWidth: 36, alignment: .leading)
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
            .accessibilityLabel(Text("Tag \(number), \(day.title), \(day.countText)"))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("entwurfB.day")
            if let first = day.ids.first {
                DraftPhoto(id: first)
                    .aspectRatio(3.0 / 2.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
            }
            // Two by two; an odd last photo across the page, never alone in half a row (version 2).
            let rest = Array(day.ids.dropFirst())
            let paired = rest.count.isMultiple(of: 2) ? rest : Array(rest.dropLast())
            if !paired.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                    ForEach(paired, id: \.self) { id in
                        DraftPhoto(id: id)
                            .aspectRatio(1, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                    }
                }
            }
            if paired.count < rest.count, let last = rest.last {
                DraftPhoto(id: last)
                    .aspectRatio(3.0 / 2.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
            }
        }
    }
}

/// A trip's page read from top to bottom: its photos, its name and its one line, the film, its days as chapters, and at its
/// end the album ("Ende der Reise"). The ground is the photo's own calm colour (DS-11), as on the page today.
struct EntwurfBTripPage: View {
    var trip: DraftTrip
    var days: [PhotoDay]
    var albumMade = false
    var onPlay: () -> Void = {}
    var onCreate: () -> Void = {}
    @Environment(Purchases.self) private var purchases
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let colors = TripColors(palette: trip.palette)
        let locked = purchases.filmBadge(trip.free).isLocked
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    // Version 2: 160 pt at the accessibility sizes, so "Film abspielen" is on the iPhone SE's first screen.
                    TripCollage(ids: trip.photos, height: typeSize.isAccessibilitySize ? 160 : 300)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous))
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        Text(verbatim: trip.title)
                            .font(.system(.largeTitle, design: .serif, weight: .semibold))
                            .foregroundStyle(colors.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        Text(verbatim: trip.line)
                            .font(.subheadline)
                            .foregroundStyle(Color.noteText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    TripInkCapsule(word: "Film abspielen", symbol: locked ? "lock.fill" : "play.fill", colors: colors,
                                   fullWidth: typeSize.isAccessibilitySize, action: onPlay)
                        .accessibilityLabel(locked ? Text("\(trip.title) als Film abspielen, mit der Vollversion")
                                            : Text("\(trip.title) als Film abspielen"))
                        .accessibilityIdentifier("entwurfB.trip.play")
                }
                ForEach(days.indices, id: \.self) { index in
                    DayChapter(number: index + 1, day: days[index], colors: colors)
                }
                ending(colors)
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.top, Theme.Spacing.s)
            .padding(.bottom, Theme.Spacing.xl)
        }
        .background(PhotoTintGround.color(trip.tint))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Auswählen") {}
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Album anlegen", systemImage: "rectangle.stack.badge.plus") {}
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Weitere Aktionen")
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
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
            Text(albumMade ? "Als Album in Fotos" : "Noch kein Album in Fotos")
                .font(.subheadline)
                .foregroundStyle(Color.noteText)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("entwurfB.trip.albumState")
            Button(action: onCreate) {
                Text(albumMade ? "Album ansehen" : "Album anlegen")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(colors.ink)
                    .padding(.horizontal, Theme.Spacing.xl)
                    .frame(minHeight: 48)
                    .overlay(Capsule().strokeBorder(colors.ink, lineWidth: 1.5))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("entwurfB.trip.create")
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Spacing.l)
    }
}

// MARK: The film's first and last card

/// The film's first card as a book's title page: on the deep colour of the trip's photos, its time in small capitals, its
/// name large in the serif, a short rule and its facts (with "Bewegung reduzieren" as it stands; the film keeps its own
/// motion otherwise).
struct EntwurfBFilmTitle: View {
    var trip: DraftTrip

    var body: some View {
        let colors = TripColors(palette: trip.palette)
        VStack(spacing: Theme.Spacing.m) {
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
                .fixedSize(horizontal: false, vertical: true)
            Rectangle()
                .fill(colors.deepInk)
                .frame(width: 48, height: 1.5)
            Text(verbatim: trip.rest)
                .font(.system(.title3, design: .serif, weight: .regular))
                .italic()
                .foregroundStyle(Color.white.opacity(0.88))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(colors.deep.ignoresSafeArea())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("entwurfB.film.title")
    }
}

/// The film's last card: the trip's three photos as a page of the book, "Ende der Reise", its name and line, and the
/// album as the next step (A97): "Album anlegen" opens the trip's page as the preview (as draft A), "Album ansehen" once it
/// is made; "Nochmal" and "Fertig" beside each other.
struct EntwurfBFilmEnd: View {
    var trip: DraftTrip
    var albumWord: LocalizedStringKey

    var body: some View {
        let colors = TripColors(palette: trip.palette)
        VStack(spacing: Theme.Spacing.l) {
            Spacer(minLength: Theme.Spacing.l)
            TripCollage(ids: trip.photos, height: 220)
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
                Text(verbatim: trip.line)
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.82))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Theme.Spacing.l)
            Button {} label: {
                Text(albumWord)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(colors.deep)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(colors.deepInk, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("entwurfB.film.album")
            HStack(spacing: Theme.Spacing.xl) {
                Button("Nochmal") {}
                Button("Fertig") {}
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.white)
            .buttonStyle(.plain)
            .frame(minHeight: 44)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.bottom, Theme.Spacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(colors.deep.ignoresSafeArea())
    }
}
