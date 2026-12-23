import SwiftUI
import AlbumistCore

/// Every album Albumist created or extended ("Alle 12" beside "Von Albumist" in the tab "Alben",
/// design 5C), newest change first, as photo tiles like the shelf above it. Each one can be undone
/// from its long press or from "…" in the album (decision 17.11.): Albumist removes only the
/// photos it added itself and deletes an album only if it created it and nothing else is in it
/// (`albumUndo`).
struct ManagedAlbumsView: View {
    @Environment(AppModel.self) private var model
    @State private var viewing: PhotoViewer.Start?
    @State private var undoing: ManagedAlbumState?

    var body: some View {
        let albums = AlbumTabSections(inventory: model.inventory, managed: model.managedAlbums, history: model.history,
                                      undone: model.undonePlans).albumistAlbums
        Group {
            if albums.isEmpty {
                ContentUnavailableView("Noch keine Alben", systemImage: "rectangle.stack",
                                       description: Text("Hier erscheinen Alben, die Albumist angelegt oder ergänzt hat."))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                        AlbumGrid {
                            ForEach(albums) { album in
                                AlbumTile(album: album.collection, managed: album.state,
                                          viewPhotos: { viewing = $0 }, undo: { undoing = $0 })
                            }
                        }
                        footer
                    }
                    .padding(.vertical, Theme.Spacing.l)
                }
            }
        }
        .background(Theme.background)
        // Also albums Albumist only added to (design review N9): "Von Albumist" as above the shelf.
        .navigationTitle("Von Albumist")
        .navigationBarTitleDisplayMode(.inline)
        .albumUndo($undoing)
        .fullScreenCover(item: $viewing) { start in
            PhotoViewer(ids: start.ids, current: start.id, showsInfo: true)
        }
    }

    /// Where the albums are in Photos (iOS opens Photos, not one album). How to undo one needs no sentence: each album
    /// shows "Rückgängig" (A159 point 7).
    private var footer: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Self.place(root: model.settings.rootFolderTitle)
        }
        .font(.footnote)
        .foregroundStyle(.noteText)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Theme.Spacing.l)
    }

    /// Where Albumist's new albums are in Photos: at the top level, or in the folder set for them
    /// (`root`, the settings' folder for new albums).
    static func place(root: String) -> Text {
        let root = root.trimmingCharacters(in: .whitespaces)
        return root.isEmpty ? Text("Neue Alben liegen in Fotos unter Sammlungen › Alben.")
                            : Text("Neue Alben liegen in Fotos im Ordner „\(root)“.")
    }
}

extension View {
    /// "Rückgängig machen" for one of Albumist's albums on this screen: set `asked` to the
    /// album's record (the long press on its tile, "…" in the album), and `AlbumUndo` takes it
    /// from there.
    func albumUndo(_ asked: Binding<ManagedAlbumState?>) -> some View {
        modifier(AlbumUndo(asked: asked))
    }
}

/// The undo of one album of Albumist's, the same wherever it is offered (decision 5C: "an jedem
/// Album"; 17.11.: "…" in the album, the long press as a shortcut). At the tap, without a question
/// of Albumist's own and without a preview (Fuchs 22.12.2026, E30-118): the menu's line says
/// before what it does (`AlbumUndoMenuItem`, a line on the album's page). First the photo access is asked for (as every undo
/// button does, second look at S2); the removal is made from what Photos holds then, so an album
/// the user put photos into meanwhile stays with them. While it runs and an album goes, a note
/// says that iOS asks (review 18.11., P3-07). What did not work is said (`AppMessage`), never
/// taken for done. Once the removal ran, the suggestions behind the album are not offered again.
struct AlbumUndo: ViewModifier {
    @Binding var asked: ManagedAlbumState?
    @Environment(AppModel.self) private var model
    /// The removal that runs, from the tap until it ended; a second tap meanwhile does nothing.
    @State private var running = false
    /// It deletes the album or a folder: the note says that iOS asks.
    @State private var deletes = false
    @State private var nothingToDo = false

    func body(content: Content) -> some View {
        content
            .onChange(of: asked) { _, state in
                guard let state else { return }
                asked = nil
                start(state)
            }
            .safeAreaInset(edge: .bottom) {
                if running && deletes { iOSAsksNote }
            }
            .animation(.calmSnappy, value: running && deletes)
            .alert("Nichts zu tun", isPresented: $nothingToDo) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Die Fotos von Albumist sind schon nicht mehr in diesem Album.")
            }
    }

    /// That iOS asks before the album goes, in the panel the other undo notes use. Only while the
    /// removal runs and without a button, so its text is not capped (`PinnedBarSourceTests`).
    private var iOSAsksNote: some View {
        DeleteQuestionNote.text(albums: 1)
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
            .floatingPanel(cornerRadius: 22)
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.bottom, Theme.Spacing.s)
            .motionAwareTransition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// Makes the removal from what Photos holds now (`AppModel.removalPlan`, after the check for
    /// changes the user made there) and runs it; "Nichts zu tun" when nothing of Albumist's is
    /// left in the album.
    private func start(_ state: ManagedAlbumState) {
        guard !running else { return }
        running = true
        Task {
            defer { running = false; deletes = false }
            guard await model.changesHaveFullAccess() else { return }
            guard let removal = await model.removalPlan(for: state) else {
                if model.message == nil { nothingToDo = true }
                return
            }
            deletes = removal.deletesCollections
            guard await model.undoAlbum(removal, title: state.lastKnownTitle) else { return }
            for source in state.allSourceIDs { await model.forgetProposal(source) }
        }
    }
}
