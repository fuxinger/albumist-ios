import AlbumistTestSupport
import Foundation
import Testing
@testable import AlbumistCore

/// The outline of the photos in a grid (A229): round where the photos end, not where the row would.
@Suite("The outline of a block of photo tiles")
struct TileBlockTests {
    /// The small and the large iPhone with the grids' margins: three columns each.
    static let widths = [343.0, 370.0]

    @Test(arguments: widths) func aSinglePhotoIsRoundOnAllSides(_ width: Double) throws {
        let part = try #require(TileBlock(count: 1, width: width, minimum: 96, spacing: 3).parts.first)
        #expect(part.roundsTop && part.roundsBottomLeft && part.roundsBottomRight && part.top == 0)
        #expect(abs(part.width - (width - 6) / 3) < 0.001 && abs(part.bottom - part.width) < 0.001, "one square: \(part)")
    }

    @Test(arguments: widths) func wholeRowsAreOneBlock(_ width: Double) {
        let parts = TileBlock(count: 6, width: width, minimum: 96, spacing: 3).parts
        #expect(parts.count == 1 && parts[0].width == width && parts[0].roundsBottomLeft && parts[0].roundsBottomRight)
        #expect(abs(parts[0].bottom - (2 * (width - 6) / 3 + 3)) < 0.001)
    }

    @Test func aRowThatIsNotFullEndsWithItsLastPhoto() {
        let parts = TileBlock(count: 5, width: 343, minimum: 96, spacing: 3).parts, side = 337.0 / 3
        #expect(parts.count == 2 && parts[0].width == 343 && abs(parts[1].width - (2 * side + 3)) < 0.001)
        #expect(parts[0].roundsTop && !parts[0].roundsBottomLeft && parts[0].roundsBottomRight, "the last row goes on at the left")
        #expect(!parts[1].roundsTop && parts[1].roundsBottomLeft && parts[1].roundsBottomRight)
        #expect(parts[1].top == parts[0].bottom && abs(parts[1].bottom - (2 * side + 3)) < 0.001, "no gap between the parts")
    }

    @Test func aWideGridAndNoneAtAll() {
        #expect(TileBlock(count: 0, width: 343, minimum: 96, spacing: 3).parts.isEmpty)
        #expect(TileBlock(count: 3, width: 0, minimum: 96, spacing: 3).parts.isEmpty)
        #expect(TileBlock(count: 2, width: 60, minimum: 96, spacing: 3).parts.map(\.width) == [60], "one column narrower than its minimum")
        // On its side the large iPhone has eight columns.
        #expect(TileBlock(count: 9, width: 842, minimum: 96, spacing: 3).parts.count == 2)
    }

    /// From edge to edge: three columns on every iPhone held upright, and the row ends where the screen does.
    @Test(arguments: [(320.0, 3), (375, 3), (402, 3), (440, 3), (667, 4), (874, 6)]) func fromEdgeToEdge(width: Double, count: Int) throws {
        let columns = try #require(PhotoColumns(across: width))
        #expect(columns.count == count && abs(columns.side * Double(count) + PhotoColumns.gap * Double(count - 1) - width) < 1e-9)
        #expect(PhotoColumns(across: 0) == nil)
    }

    /// Every grid of plain photo tiles has this outline.
    @Test func theAppsPhotoGridsHaveIt() throws {
        for file in ["SearchView.swift", "AlbumsView.swift", "CountryPhotosView.swift"] {
            let code = AppSource.code(try AppSource.read("App/Albumist/Views/\(file)"))
            let grids = code.components(separatedBy: "PhotoTileGrid(").count - 1
            #expect(grids > 0 && !code.contains("GridItem(.adaptive(minimum: 96)"), "\(file): \(grids)")
        }
    }
}
