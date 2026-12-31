import SwiftUI
import AlbumistCore

/// At the top of „Zu Album“ while some of the photos picked are ignored: Albumist puts those in no album, which it says before the
/// preview, with the way back (Z826: the preview came with 0 photos and a grey button, and no word why).
struct IgnoredPhotosNote: View {
    @Environment(AppModel.self) private var model
    var photos: [AssetID]

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("\(photos.count) \(photos.count.formatted()) Fotos ignorierst du gerade. Albumist legt ignorierte Fotos in kein Album.")
                    .font(.subheadline)
                    .foregroundStyle(.noteText)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Nicht mehr ignorieren") { model.unignore(photos) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("addToAlbum.unignore")
            }
            .padding(.vertical, Theme.Spacing.xs)
        }
    }
}
