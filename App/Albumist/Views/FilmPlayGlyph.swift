import SwiftUI

/// The film's play symbol. A film that waits for the full version keeps it and gets a small lock at its corner (A159 point
/// 10, Fuchs 17.12.2026, E30-90): the lock in place of the play symbol read as if the whole trip were locked, while only its
/// film is; the trip, its photos and its albums stay open. For the words of a button ("Film abspielen", "Reise
/// abspielen"); a round button on a photo takes `FilmLockBadge` at its edge. VoiceOver hears it from the button ("… mit der
/// Vollversion").
struct FilmPlayGlyph: View {
    var locked: Bool

    var body: some View {
        Image(systemName: "play.fill")
            .overlay(alignment: .bottomTrailing) {
                if locked {
                    Image(systemName: "lock.fill")
                        .scaleEffect(0.62, anchor: .bottomTrailing)
                        .offset(x: 6, y: 3)
                }
            }
            .accessibilityHidden(true)
    }
}

/// The small lock at the edge of a round play button on a photo while the film waits for the full version (A159 point
/// 10): black on a white disc, readable on any photo, the play symbol stays as it is (as draft B's cards had it).
struct FilmLockBadge: View {
    @ScaledMetric(relativeTo: .caption2) private var side: CGFloat = 18

    var body: some View {
        let side = min(self.side, 26)
        Image(systemName: "lock.fill")
            .font(.system(size: side * 0.5, weight: .bold))
            .foregroundStyle(Color.black)
            .frame(width: side, height: side)
            .background(Color.white, in: Circle())
            .offset(x: side * 0.2, y: side * 0.2)
            .accessibilityHidden(true)
    }
}
