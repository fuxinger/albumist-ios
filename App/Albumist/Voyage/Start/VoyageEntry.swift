#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore

/// The pages the new start page opens itself (A299).
struct VoyageEntry: Hashable {
    enum Place: Hashable { case search, albums, unsorted, settings }

    var place: Place
    /// The magnifier it comes out of and goes back into; not part of which page it is.
    var zoom: Namespace.ID?

    static let source = "voyage.search"

    static func == (a: Self, b: Self) -> Bool { a.place == b.place }
    func hash(into hasher: inout Hasher) { hasher.combine(place) }

    @MainActor @ViewBuilder
    var destination: some View {
        switch place {
        case .search:
            if let zoom { VoyageSearch().navigationTransition(.zoom(sourceID: Self.source, in: zoom)) } else { VoyageSearch() }
        case .albums: VoyageAlbums()
        case .unsorted: LibraryView()
        case .settings: VoyageSettings()
        }
    }
}

/// What the pages of the new start page know of each other.
@MainActor @Observable
final class VoyageBackdrop {
    /// The photo the person came from, small and soft: the ground of the search.
    var photo: CGImage?
    /// What is taken of the screen below, a note with „Rückgängig“ included (`VoyageFootMeasure`).
    var foot = 0.0
    /// The trip the search was asked for: the thread fetches it (`VoyageStart`).
    var wanted: AlbumistID?
    /// Where the photos come from; the tests give their own.
    @ObservationIgnored let photos: any CoverSource

    init(photos: any CoverSource = ThumbnailCache.shared) { self.photos = photos }
}

/// Today's page „Alben“ with everything that belongs to them: the suggestions have a row there as „Verlauf und Rückgängig“ has, and „Unsortiert“ a
/// button.
private struct VoyageAlbums: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator: Navigator?

    var body: some View {
        AlbumsView()
            .environment(\.albumIdeas, model.voyageOpenAlbums)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Navigator.push(.voyage(VoyageEntry(place: .unsorted)), on: navigator) } label: { Text(verbatim: "Unsortiert") }
                        .accessibilityIdentifier("voyage.unsorted")
                }
            }
    }
}
#endif
