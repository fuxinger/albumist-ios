import SwiftUI
import AlbumistCore

/// The bar of a trip's page (Entwurf A „Plakat“, Fuchs 21.12.2026, E30-100; A144 E1, version 2, D-1). "Film abspielen" is
/// the page's one filled button where the trip plays as a film; the album's button is calm beside it, both as wide as each
/// other while their words fit, else one above the other, the film first (`TripBarLayout`). Above them where the album
/// stands. A trip without a film has the album's button alone, filled. "Nicht jetzt" is in the page's menu. The film's
/// button shows the lock where a tap shows the purchase sheet, as everywhere (BEFUNDE Z150).
///
/// At the accessibility sizes a trip that plays keeps only the film in the bar, as every suggestion's bar keeps only its
/// main button there (UI run 44852630315: two of them took 267 of the small iPhone's 667 points, and the page opened
/// without the album's name; A159, point 18): the album stands in the page then (`TripPageAlbum.inPage`).
struct TripPageBar: View {
    var album: TripPageAlbum
    var plays: Bool
    /// The trip as the free films count it (`StartTravel.freeFilm`).
    var free: FreeFilm?
    var title: String
    var onPlay: () -> Void
    @Environment(Purchases.self) private var purchases
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if plays && typeSize.isAccessibilitySize {
            film
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                TripAlbumState(album: album)
                if plays {
                    TripBarLayout(spacing: Theme.Spacing.s) {
                        TripAlbumButton(album: album)
                            .buttonStyle(SecondaryButtonStyle())
                        film
                    }
                    .environment(\.sideBySideButtons, true)
                } else {
                    TripAlbumButton(album: album)
                        .buttonStyle(PrimaryButtonStyle())
                }
            }
        }
    }

    /// "Film abspielen", as on the start page (version 2, K1), with the lock where a tap shows the purchase sheet.
    private var film: some View {
        let locked = purchases.filmBadge(free).isLocked
        return Button(action: onPlay) {
            Label { Text("Film abspielen") } icon: { FilmPlayGlyph(locked: locked) }
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .multilineTextAlignment(.center)
        }
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityLabel(locked ? Text("\(title) als Film abspielen, mit der Vollversion") : Text("\(title) als Film abspielen"))
        .accessibilityInputLabels([Text("Film abspielen")])
        .accessibilityShowsLargeContentViewer { Text("Film abspielen") }
        .accessibilitySortPriority(1)
        .accessibilityIdentifier("proposal.play")
    }
}

/// The album of a trip's page: its button keeps its words and its way ("Album anlegen" makes it at once with its banner, an
/// album of the user's changes only through the preview).
struct TripPageAlbum {
    var word: Text
    /// What VoiceOver hears: the album the button acts on with its words, or what runs.
    var spoken: Text
    /// The button's own words, which Voice Control knows it by also while something runs.
    var named: Text
    /// The preview comes first: the arrow says so (A159, point 20).
    var opensPreview = false
    var enabled: Bool
    /// Where the album stands ("Noch kein Album in Fotos", or what happens to the user's own one,
    /// `ProposalDetailText.albumState`); nil once the trip is an album in Photos.
    var state: String?
    var action: () -> Void

    /// In the page under the trip's words, where the bar keeps only the film (`TripPageBar`).
    @MainActor var inPage: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            TripAlbumState(album: self)
            TripAlbumButton(album: self)
                .buttonStyle(SecondaryButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Where the album stands, over its button, until every photo is in it.
private struct TripAlbumState: View {
    var album: TripPageAlbum

    var body: some View {
        if let state = album.state {
            Label(state, systemImage: "rectangle.stack.badge.plus")
                .font(.footnote)
                .foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("proposal.albumState")
        }
    }
}

/// The album's button; at the accessibility sizes the words wrap instead of being cut.
private struct TripAlbumButton: View {
    var album: TripPageAlbum
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: album.action) {
            HStack(spacing: Theme.Spacing.xs) {
                album.word
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    .multilineTextAlignment(.center)
                if album.opensPreview {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
        }
        .disabled(!album.enabled)
        .accessibilityLabel(album.spoken)
        .accessibilityInputLabels([album.named, album.spoken])
        .accessibilityShowsLargeContentViewer { album.word }
        .accessibilityIdentifier("proposal.create")
    }
}

/// "▶" in the middle of a trip's photo plays its film, as the bar's "Film abspielen" (VoiceOver has
/// that one; the photo is hidden from it), with the lock where a tap shows the purchase sheet. It grows with the text (64 pt
/// at the default size, at most 96, so the photo's low strip at the accessibility sizes still shows round it).
struct TripCoverPlay: View {
    /// The trip as the free films count it (`StartTravel.freeFilm`).
    var free: FreeFilm?
    var onPlay: () -> Void
    @Environment(Purchases.self) private var purchases
    @ScaledMetric(relativeTo: .title2) private var side: CGFloat = 64
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Button(action: onPlay) {
            Image(systemName: "play.fill")
                .font(.title2.weight(.bold))
                .foregroundStyle(Color.white)
                .frame(width: min(side, 96), height: min(side, 96))
                // The photo around it may show its own light, brighter than the sign's white (A194).
                .background(Theme.OnPhoto.circle(on: PhotoLightNow.shared.light(at: .pageCover, contrast: contrast)), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.6), lineWidth: 1.5))
                // The lock at the play symbol's edge, not in its place (A159 point 10).
                .overlay(alignment: .bottomTrailing) { if purchases.filmBadge(free).isLocked { FilmLockBadge() } }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("proposal.cover.play")
    }
}

extension EnvironmentValues {
    /// Two buttons share a row (`TripBarLayout`): less room beside their words (12 pt), so both fit at the default size (design
    /// review 22.12.2026, Z336: "Film abspielen" stood over "Album anlegen" on the iPhone 18 Pro).
    @Entry var sideBySideButtons = false
}

/// A trip's two buttons side by side at equal widths while both words fit on one line, else one above the other with the
/// second, the film, on top (A144 E1, version 2, M8).
struct TripBarLayout: Layout {
    var spacing: CGFloat

    private func sideBySide(_ width: CGFloat, _ subviews: Subviews) -> Bool {
        guard subviews.count == 2, width.isFinite else { return false }
        let half = (width - spacing) / 2
        return subviews.allSatisfy { $0.sizeThatFits(.unspecified).width <= half }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let ideal = subviews.map { $0.sizeThatFits(.unspecified).width }.reduce(spacing, +)
        let width = proposal.width.map { $0.isFinite ? $0 : ideal } ?? ideal
        if sideBySide(width, subviews) {
            let half = ProposedViewSize(width: (width - spacing) / 2, height: nil)
            return CGSize(width: width, height: subviews.map { $0.sizeThatFits(half).height }.max() ?? 0)
        }
        let full = ProposedViewSize(width: width, height: nil)
        return CGSize(width: width, height: subviews.map { $0.sizeThatFits(full).height }.reduce(spacing, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        if sideBySide(bounds.width, subviews) {
            let half = (bounds.width - spacing) / 2
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
                              proposal: ProposedViewSize(width: half, height: bounds.height))
            subviews[1].place(at: CGPoint(x: bounds.minX + half + spacing, y: bounds.midY), anchor: .leading,
                              proposal: ProposedViewSize(width: half, height: bounds.height))
            return
        }
        let full = ProposedViewSize(width: bounds.width, height: nil)
        let top = subviews[1].sizeThatFits(full).height
        subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY), anchor: .topLeading, proposal: full)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY + top + spacing), anchor: .topLeading, proposal: full)
    }
}
