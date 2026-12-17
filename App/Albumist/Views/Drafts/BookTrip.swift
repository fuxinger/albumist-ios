import SwiftUI
import AlbumistCore

// Draft B „Reisebuch“ behind Fuchs' hidden switch „Entwurf (Test)“ (E30-84): a trip's page as a chapter of the book (A151,
// version 3). `ProposalDetailView` keeps everything else of the page (its menu, its questions, picking photos, the
// preview before an album is made); these are the parts it shows instead of its cover, its header, its grid and its bar.

/// The top of a trip's page: three of its photos, its name in the serif and in the trip's colour, its one line, "Film
/// abspielen" and the album's button side by side (one above the other where they do not fit), and where the album stands.
/// The page's ground and the trip's colour come from the collage's large photo (`tint`, DS-11's `PhotoTint`).
struct BookTripTop: View {
    var title: String
    var line: String
    var coverIDs: [AssetID]
    var hidesPreview: Bool
    @Binding var tint: PhotoTint?
    /// The trip plays as a film (`StartTravel.plays`), and how the free films count it.
    var plays: Bool
    var free: FreeFilm?
    /// None without full access (`ProposalDetailView.bookAlbum`).
    var album: BookAlbumButton?
    var state: BookAlbumState
    /// Where the bar ends: the name scrolled under it goes into the bar (`onPastTitle`).
    var barBottom: CGFloat
    var onPastTitle: (Bool) -> Void
    var onPlay: () -> Void
    @Environment(Purchases.self) private var purchases
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let colors = TripColors(palette: TripPalette.from(tint))
        let large = typeSize.isAccessibilitySize
        let barBottom = self.barBottom
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            TripCollage(ids: coverIDs, height: large ? 160 : 300, hidesPreview: hidesPreview, tint: $tint)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous))
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text(verbatim: title)
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .foregroundStyle(colors.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .onGeometryChange(for: Bool.self) { proxy in
                        GeometryCycleWatch.noteTransform("BookTripTop.pastTitle", proxy.frame(in: .scrollView).maxY < barBottom)
                    } action: { gone in
                        GeometryCycleWatch.note("BookTripTop.pastTitle", gone)
                        onPastTitle(gone)
                    }
                FactsLine(line: line)
            }
            buttons(colors, locked: purchases.filmBadge(free).isLocked, large: large)
            state
        }
    }

    /// "Film abspielen" and the album's button side by side, one under the other where they do not fit (FABLE-1).
    @ViewBuilder
    private func buttons(_ colors: TripColors, locked: Bool, large: Bool) -> some View {
        if large {
            VStack(spacing: Theme.Spacing.s) {
                film(colors, locked: locked, full: true)
                album?.button(colors, full: true)
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.s) {
                    film(colors, locked: locked, full: false)
                    album?.button(colors, full: false)
                }
                VStack(spacing: Theme.Spacing.s) {
                    film(colors, locked: locked, full: true)
                    album?.button(colors, full: true)
                }
            }
        }
    }

    @ViewBuilder
    private func film(_ colors: TripColors, locked: Bool, full: Bool) -> some View {
        if plays {
            TripFilmButton(title: title, colors: colors, locked: locked, fullWidth: full, action: onPlay)
                .accessibilityIdentifier("book.trip.play")
        }
    }
}

/// The album's button of a trip's page in the trip's colour: the words of today's filled button ("Album anlegen", "12 Fotos
/// ergänzen", "Namen eingeben"), what runs while it works, "Album ansehen" once Albumist made it. Main actor: its button
/// hands the action to a view.
@MainActor
struct BookAlbumButton {
    var word: Text
    var enabled: Bool
    var action: () -> Void

    func button(_ colors: TripColors, full: Bool, identifier: String = "book.trip.album") -> some View {
        TripTintedButton(word: word, colors: colors, fullWidth: full, action: action)
            .disabled(!enabled)
            .accessibilityIdentifier(identifier)
    }
}

/// Where the trip's album stands, under its buttons and at its end: "Als Album in Fotos" and "Rückgängig machen" once
/// Albumist made it; else where it goes and that every change can be taken back. A trip that went meanwhile says so.
struct BookAlbumState: View {
    var destination: String
    var made: Bool
    var stale: Bool
    var centered = false
    var identifier = "book.trip.albumState"
    var onUndo: () -> Void

    var body: some View {
        Group {
            if made {
                VStack(alignment: centered ? .center : .leading, spacing: Theme.Spacing.s) {
                    Label("Als Album in Fotos", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Button("Rückgängig machen", action: onUndo)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.large)
                        .accessibilityIdentifier("book.trip.undo")
                }
            } else if stale {
                Label("Dieser Vorschlag ist schon erledigt oder nicht mehr aktuell.", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.noteText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("proposal.notCurrent")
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
            }
        }
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        .accessibilityIdentifier(identifier)
    }
}

/// The trip's days as the book's chapters (version 3, FABLE-1, FABLE-14), then its end: each day with "Tag" and its number
/// in the trip's colour, its date and how many photos, at most five photos (`DayPhotoLayout`) and "Alle … Fotos ansehen",
/// which shows the rest in place. A tap opens a photo large, the trip's others to swipe through (`PhotoViewer`).
struct BookDays: View {
    var days: [PhotoDay]
    var colors: TripColors
    var collage: Set<AssetID>
    /// The photos do not open while the album is made (its preview would be pushed under them).
    var disabled: Bool
    var ending: BookTripEnd
    @State private var all: Set<Int> = []
    @State private var viewing: PhotoViewer.Start?

    var body: some View {
        let numbers = TripBook.dayNumbers(days.map(\.day))
        LazyVStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                BookDay(number: numbers[index], day: day, colors: colors,
                        layout: DayPhotoLayout.make(day.ids, avoiding: collage, all: all.contains(day.id)),
                        disabled: disabled, open: open, showAll: { all.insert(day.id) })
            }
            ending
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.xl)
        .fullScreenCover(item: $viewing) { start in
            PhotoViewer(ids: start.ids, current: start.id, showsInfo: true)
        }
    }

    /// The photo large, the trip's others in the page's order to swipe through.
    private func open(_ id: AssetID) {
        let order = days.flatMap { DayPhotoLayout.make($0.ids, avoiding: collage, all: true).ordered }
        viewing = PhotoViewer.Start(id: id, ids: order)
    }
}

/// One day of the book: its heading, its first photo across the page, the next ones two by two, an odd last one across the
/// page, never alone in half a row; with "Alle … Fotos ansehen" the rest three in a row, as in Photos. VoiceOver hears each
/// photo as "Foto 2 von 6", an image that opens (FABLE-8).
private struct BookDay: View {
    var number: Int?
    var day: PhotoDay
    var colors: TripColors
    var layout: DayPhotoLayout
    var disabled: Bool
    var open: (AssetID) -> Void
    var showAll: () -> Void

    var body: some View {
        let order = layout.ordered
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            heading
            if let lead = layout.lead {
                photo(lead, in: order, wide: true)
            }
            if !layout.pairs.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 2), spacing: 4) {
                    ForEach(layout.pairs, id: \.self) { id in
                        photo(id, in: order, wide: false)
                    }
                }
            }
            if let wide = layout.wide {
                photo(wide, in: order, wide: true)
            }
            if !layout.rest.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
                    ForEach(layout.rest, id: \.self) { id in
                        photo(id, in: order, wide: false, small: true)
                    }
                }
            }
            if layout.offersAll {
                TripTintedButton(word: Text("Alle \(layout.total) \(layout.total.formatted()) Fotos ansehen"), colors: colors, action: showAll)
                    .accessibilityIdentifier("book.day.all")
            }
        }
    }

    private var heading: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.m) {
            if let number {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Tag")
                        .font(.caption.weight(.semibold))
                        .textCase(.uppercase)
                        .tracking(1)
                    Text(verbatim: number.formatted())
                        .font(.system(.largeTitle, design: .serif, weight: .regular))
                }
                .foregroundStyle(colors.ink)
                .frame(minWidth: 40, alignment: .leading)
            }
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
        .accessibilityLabel(spokenHeading)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("book.day")
    }

    private var spokenHeading: Text {
        guard let number else { return Text(verbatim: "\(day.title), \(day.countText)") }
        return Text("Tag \(number), \(day.title), \(day.countText)")
    }

    /// A photo across the page (3:2, sharp or a calm surface, never a big blurry one: `CoverPhoto`) or a square tile.
    private func photo(_ id: AssetID, in order: [AssetID], wide: Bool, small: Bool = false) -> some View {
        Button {
            open(id)
        } label: {
            if wide {
                CoverPhoto(ids: [id], aspectRatio: 3.0 / 2.0, cornerRadius: Theme.Radius.tile, hidesPreview: false,
                           placeholderSymbol: OrganizationArea.trips.symbol)
            } else {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay { GeometryReader { AssetThumbnail(id: id, side: $0.size.width) } }
                    .clipShape(RoundedRectangle(cornerRadius: small ? 2 : Theme.Radius.tile, style: .continuous))
            }
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Foto \((order.firstIndex(of: id) ?? 0) + 1) von \(layout.total)"))
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("book.photo")
    }
}

/// The trip's end: "Ende der Reise", a short rule in its colour, and the album, as it stands.
struct BookTripEnd: View {
    var colors: TripColors
    var made: Bool
    /// None without full access (`ProposalDetailView.bookAlbum`).
    var album: BookAlbumButton?
    var state: BookAlbumState

    var body: some View {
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
            if made {
                state
            } else {
                Text("Noch kein Album in Fotos")
                    .font(.subheadline)
                    .foregroundStyle(Color.noteText)
                    .multilineTextAlignment(.center)
                album?.button(colors, full: false, identifier: "book.trip.create")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Spacing.l)
    }
}
