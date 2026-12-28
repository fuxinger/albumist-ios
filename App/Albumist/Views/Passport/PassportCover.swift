import SwiftUI

/// The passport's cover (A197, „Auf dem Tisch“, E30-145): green cloth, words, frame and world map pressed in gold, drawn as on the start page's
/// table (`tools/tile_pictures.py`), so the book taken from there stays the same. In the book and in the moment of a new country.
struct PassportCover: View {
    var body: some View {
        Image("PassportCover" + (PassportStyle.words.language == .german ? "De" : "En"))
            .resizable()
            // A picture: no negative with Smart Invert.
            .accessibilityIgnoresInvertColors()
            .accessibilityLabel(Text("Reisepass, geschlossen"))
    }
}
