import Testing
@testable import AlbumistCore

/// The photos of "Deine ersten Alben" (A159, point 1; rule P1-R3 of E30-92: „Zahl seiner Alben = Zahl seiner Titelbilder“).
@Suite("Starter covers")
struct StarterCoversTests {
    static func ids(_ names: String...) -> [AssetID] { names.map { AssetID($0) } }

    /// A trip and its country with the same best photo: the country shows its next one, and no photo stands twice.
    @Test func noPhotoShowsTwice() {
        let tiles = StarterCovers.make([Self.ids("a", "b"), Self.ids("a", "c", "b"), Self.ids("c", "d")])
        #expect(tiles.map(\.first) == Self.ids("a", "c", "d"))
        #expect(tiles[1] == Self.ids("c", "b"), "its next ones follow for a photo that is not sharp")
    }

    /// As many tiles as albums: an album whose every photo shows already keeps its own, one without any its placeholder.
    @Test func oneTilePerAlbum() {
        let tiles = StarterCovers.make([Self.ids("a"), Self.ids("a"), [], Self.ids("b")])
        #expect(tiles == [Self.ids("a"), Self.ids("a"), [], Self.ids("b")])
        #expect(StarterCovers.make([]).isEmpty)
    }

    /// Up to four albums stand around one large photo; from five on two even rows with every album in them.
    @Test func theRowsHoldEveryAlbum() {
        for count in 0...4 { #expect(StarterCovers.rows(count) == nil) }
        #expect(StarterCovers.rows(5) == [3, 2])
        #expect(StarterCovers.rows(8) == [4, 4])
        #expect(StarterCovers.rows(9) == [5, 4])
        #expect(StarterCovers.rows(StartPage.starterSetMaximum) == [5, 5])
        for count in 5...StartPage.starterSetMaximum { #expect(StarterCovers.rows(count)?.reduce(0, +) == count) }
    }
}
