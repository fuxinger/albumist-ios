import SwiftUI

/// Draft A „Plakat“ behind Fuchs' hidden switch „Entwurf (Test)“ (E30-84; A144 E1, version 2, D-1): the bar of a trip's page.
/// "Film abspielen" is the page's one filled button where the trip plays as a film; the album's button keeps its words and
/// its way ("Album anlegen" makes it at once with its banner, an album of the user's changes only through the preview), calm
/// beside it, both as wide as each other while their words fit, else one above the other, the film first (`TripBarLayout`).
/// Above them where the album stands. A trip without a film has the album's button alone, filled. "Nicht jetzt" is in the
/// page's menu.
struct PosterTripBar: View {
    var albumWord: Text
    /// What VoiceOver hears: the album the button acts on with its words, or what runs.
    var spokenAlbum: Text
    var albumEnabled: Bool
    /// The trip is an album in Photos already.
    var inPhotos: Bool
    var plays: Bool
    var title: String
    var onAlbum: () -> Void
    var onPlay: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if !inPhotos {
                Label("Noch kein Album in Fotos", systemImage: "rectangle.stack.badge.plus")
                    .font(.footnote)
                    .foregroundStyle(.noteText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("proposal.albumState")
            }
            if plays {
                TripBarLayout(spacing: Theme.Spacing.s, stacks: typeSize.isAccessibilitySize) {
                    album
                        .buttonStyle(SecondaryButtonStyle())
                    film
                }
            } else {
                album
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
    }

    private var album: some View {
        Button(action: onAlbum) {
            albumWord.lineLimit(1)
        }
        .disabled(!albumEnabled)
        .accessibilityLabel(spokenAlbum)
        .accessibilityShowsLargeContentViewer { albumWord }
        .accessibilityIdentifier("proposal.create")
    }

    /// "Film abspielen", as on the start page (version 2, K1).
    private var film: some View {
        Button(action: onPlay) {
            Label("Film abspielen", systemImage: "play.fill").lineLimit(1)
        }
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityLabel(Text("\(title) als Film abspielen"))
        .accessibilityInputLabels([Text("Film abspielen")])
        .accessibilityShowsLargeContentViewer { Text("Film abspielen") }
        .accessibilitySortPriority(1)
        .accessibilityIdentifier("proposal.play")
    }
}

/// Draft A (version 2, M1): "▶" in the middle of a trip's photo plays its film, as the bar's "Film abspielen" (VoiceOver has
/// that one; the photo is hidden from it). It grows with the text (64 pt at the default size).
struct PosterCoverPlay: View {
    var onPlay: () -> Void
    @ScaledMetric(relativeTo: .title2) private var side: CGFloat = 64

    var body: some View {
        Button(action: onPlay) {
            Image(systemName: "play.fill")
                .font(.title2.weight(.bold))
                .foregroundStyle(Color.white)
                .frame(width: side, height: side)
                .background(Color.black.opacity(0.55), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.6), lineWidth: 1.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("proposal.cover.play")
    }
}

/// Draft A „Plakat“ behind Fuchs' hidden switch „Entwurf (Test)“ (E30-84; A144 E1, version 2, M8): a trip's two buttons
/// side by side at equal widths while both words fit on one line, else (and at the accessibility sizes) one above the other
/// with the second, the film, on top.
struct TripBarLayout: Layout {
    var spacing: CGFloat
    var stacks: Bool

    private func sideBySide(_ width: CGFloat, _ subviews: Subviews) -> Bool {
        guard !stacks, subviews.count == 2, width.isFinite else { return false }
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
