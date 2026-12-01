import Foundation
import Testing
@testable import AlbumistCore

/// U-04 (decision Fuchs 29.11.2026): after a run, the result names where the new albums are, down
/// to their folder ("Sammlungen › Alben › Reisen › 2024"); with albums in several folders, the
/// topmost one they share.
@Suite("Where the new albums are (U-04)")
struct NewAlbumsFolderTests {
    func album(_ title: String, _ path: [String], new: Bool = true) -> PlannedAlbumPreview {
        PlannedAlbumPreview(id: .planned(title), title: title, folderPath: path, addedCount: 1, isNew: new, coverAssetID: nil, sourceID: nil)
    }

    @Test func oneFolderForAll() {
        let albums = [album("Rom", ["Reisen", "2024"]), album("Lissabon", ["Reisen", "2024"])]
        #expect(PlannedAlbumPreview.commonFolder(ofNew: albums) == ["Reisen", "2024"])
    }

    @Test func severalFoldersGiveTheTopmostTheyShare() {
        let albums = [album("Rom", ["Reisen", "2024"]), album("Split", ["Reisen", "2021"])]
        #expect(PlannedAlbumPreview.commonFolder(ofNew: albums) == ["Reisen"])
    }

    @Test func noSharedFolderGivesNone() {
        let albums = [album("Rom", ["Reisen", "2024"]), album("Hunde", ["Themen"])]
        #expect(PlannedAlbumPreview.commonFolder(ofNew: albums).isEmpty)
        #expect(PlannedAlbumPreview.commonFolder(ofNew: [album("Rom", [])]).isEmpty)
        #expect(PlannedAlbumPreview.commonFolder(ofNew: []).isEmpty)
    }

    @Test func extendedAlbumsDoNotCount() {
        let albums = [album("Rom", ["Reisen", "2024"]), album("Alt", ["Eigene"], new: false)]
        #expect(PlannedAlbumPreview.commonFolder(ofNew: albums) == ["Reisen", "2024"])
    }

    /// A folder named like a prefix of another is not the same folder.
    @Test func foldersCompareByWholeName() {
        let albums = [album("A", ["Reisen 2024"]), album("B", ["Reisen"])]
        #expect(PlannedAlbumPreview.commonFolder(ofNew: albums).isEmpty)
    }
}
