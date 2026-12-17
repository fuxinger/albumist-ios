import SwiftUI
import UIKit
import AlbumistCore

// Draft B „Reisebuch“ (A151, version 3; on main only behind Fuchs' hidden switch „Entwurf (Test)“, E30-84, 17.12.2026:
// „Ja nur Reisen und Reise seiten von beiden“): the trips as the chapters of a book, year by year; three photos of each
// trip instead of one; its name and its play button in a colour taken from its own photos (`TripPalette`, from DS-11's
// `PhotoTint`); words beside the photos, never on them; the film offer (A92) as a bookmark over the chapters; "Deine
// Welt" and the albums as the book's last chapters. The parts here are the probe's (branch `claude/mac-proof-entwurf-b`),
// with the user's own photos and trips instead of drawn ones; the start page is `BookSections`, the year `BookYearView`,
// the trip's page `ProposalDetailView` (its book parts).

// MARK: Colours

/// A trip's palette as SwiftUI colours, light and dark; with Increase Contrast the app's neutral cards and labels.
struct TripColors {
    var palette: TripPalette

    var band: Color { Self.dynamic(palette.bandLight, palette.bandDark, high: (TripPalette.neutral.bandLight, TripPalette.neutral.bandDark)) }
    var ink: Color { Self.dynamic(palette.inkLight, palette.inkDark, high: (TripPalette.neutral.inkLight, TripPalette.neutral.inkDark)) }

    private static func dynamic(_ light: SRGB, _ dark: SRGB, high: (SRGB, SRGB)) -> Color {
        Color(uiColor: UIColor { traits in
            let pair = traits.accessibilityContrast == .high ? high : (light, dark)
            let color = traits.userInterfaceStyle == .dark ? pair.1 : pair.0
            return UIColor(red: color.red, green: color.green, blue: color.blue, alpha: 1)
        })
    }
}

/// A trip as the book shows it, from the model and the start page's trips (`StartTravel`).
struct BookTrip: Identifiable {
    let proposal: AlbumProposal
    let title: String
    let words: TripWords
    /// Its cover's candidates, best first (`AppModel.proposalCoverIDs`): the collage's three photos.
    let photos: [AssetID]
    let hidesPreview: Bool
    /// It plays as a film (`StartTravel.plays`).
    let plays: Bool
    /// The trip as the free films count it.
    let free: FreeFilm?

    var id: AlbumistID { proposal.id }

    @MainActor
    init(_ proposal: AlbumProposal, model: AppModel) {
        let card = model.proposalCard(for: proposal)
        self.proposal = proposal
        title = card.title
        words = StartTravel.words(for: proposal, title: card.title)
        hidesPreview = card.hidesPreview
        photos = card.hidesPreview ? [] : model.proposalCoverIDs(for: proposal)
        plays = StartTravel.plays(proposal.id)
        free = StartTravel.freeFilm(proposal.id)
    }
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

/// Three photos of a trip: one large, two small beside it, with thin gaps, as a page of a photo book. The covers of the
/// trip's candidates (`CoverPhoto`: sharp, never a screenshot, a document or a sensitive photo); the large one's calm
/// colour into `tint` where the page asks for it (`coverTint`).
struct TripCollage: View {
    var ids: [AssetID]
    var height: CGFloat
    var hidesPreview = false
    var tint: Binding<PhotoTint?>?
    @State private var sharp = false

    var body: some View {
        let second = ids.count > 1 ? Array(ids.dropFirst(1)) : ids
        let third = ids.count > 2 ? Array(ids.dropFirst(2)) : second
        GeometryReader { proxy in
            let width = proxy.size.width
            let large = max(1, ((width - 2) * 0.64).rounded())
            let small = max(1, width - 2 - large)
            let half = max(1, (height - 2) / 2)
            HStack(spacing: 2) {
                largePhoto(width: large)
                VStack(spacing: 2) {
                    cover(second, width: small, height: half)
                    cover(third, width: small, height: half)
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private func cover(_ ids: [AssetID], width: CGFloat, height: CGFloat) -> some View {
        CoverPhoto(ids: ids, aspectRatio: width / max(height, 1), cornerRadius: 0, hidesPreview: hidesPreview,
                   placeholderSymbol: OrganizationArea.trips.symbol)
            .frame(width: width, height: height)
    }

    @ViewBuilder
    private func largePhoto(width: CGFloat) -> some View {
        let ratio = width / max(height, 1)
        let photo = CoverPhoto(ids: ids, aspectRatio: ratio, cornerRadius: 0, hidesPreview: hidesPreview,
                               placeholderSymbol: OrganizationArea.trips.symbol) { outcome in
            sharp = outcome == .sharp
        }
        .frame(width: width, height: height)
        if let tint {
            photo.coverTint(of: ids, aspectRatio: ratio, sharp: sharp, hidden: hidesPreview, into: tint)
        } else {
            photo
        }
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
    /// The symbol's room and the lock's circle, growing with the text (30 and 20 pt at the default size).
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 30
    @ScaledMetric(relativeTo: .caption2) private var lockSide: CGFloat = 20

    var body: some View {
        Button(action: action) {
            Image(systemName: "play.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(colors.ink)
                .frame(width: side, height: side)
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
                    .frame(width: lockSide, height: lockSide)
                    .background(colors.ink, in: Circle())
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel(locked ? Text("\(title) als Film abspielen, mit der Vollversion") : Text("\(title) als Film abspielen"))
        .accessibilityInputLabels([Text("Film abspielen"), Text("\(title) als Film abspielen")])
        .accessibilityIdentifier("book.card.play")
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
            Label { Text("Film abspielen") } icon: { FilmPlayGlyph(locked: locked) }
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
        .accessibilityInputLabels([Text("Film abspielen"), Text("\(title) als Film abspielen")])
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
/// in Fotos" alike (version 3, FABLE-21: one step below the page's title).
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

/// "3 Reisen · 9 Tage".
enum BookWords {
    static func summary(trips: Int, days: Int) -> String {
        Counted.join([String(localized: "\(trips) Reisen"), String(localized: "\(days) Tage")])
    }
}
