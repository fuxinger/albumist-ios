import SwiftUI
import AlbumistCore

/// The free films' line, the first on the sheet under the big trip (draft 1 of A95): small and grey, as Fuchs saw it in the draft (A204,
/// E30-142), in the text's own size, not a footnote (A144, D-65). Nothing where there is nothing to say (`FilmBadge`).
struct StartFreeFilmsLine: View {
    var badge: FilmBadge

    var body: some View {
        if let line = badge.line {
            line
                .font(.subheadline)
                .foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Theme.Spacing.l)
                .accessibilityIdentifier("startPage.hero.freeFilms")
        }
    }
}
