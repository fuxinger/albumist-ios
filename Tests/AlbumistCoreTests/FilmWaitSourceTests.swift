import Foundation
import Testing
import AlbumistTestSupport

/// What the second check of 23.12.2026 found where only the app's own code decides, read from its source: nothing but dark after the tap,
/// work that went on after closing, photos that came back dark after the app was left.
@Suite("Trip film: waiting, closing and leaving")
struct FilmWaitSourceTests {
    private static let film = "App/Albumist/Map/World/Film/"

    private static func code(_ name: String) throws -> String { AppSource.code(try AppSource.read(film + name)) }

    /// Up to 7 s of roads and photos from a slow network, and then the map: without the album the screen was only dark meanwhile.
    @Test("Without the album a sign shows that the film is worked out, until its map is there, and VoiceOver hears it from the tap on")
    func waitSign() throws {
        let layer = try Self.code("FilmColdOpenLayer.swift")
        #expect(layer.contains("if player?.waitsForMap ?? true { FilmWaitSign() }"))
        let sign = try #require(AppSource.body(of: "private struct FilmWaitSign: View", in: layer))
        #expect(sign.contains("ProgressView()") && sign.contains("static let after = Duration.milliseconds(800)"))
        for card in ["FilmOpeningCard.swift", "FilmTitles.swift", "FilmMidstCard.swift"] {
            let words = AppSource.code(try AppSource.read(Self.film + card), keepStrings: true)
            #expect(words.contains(".accessibilityValue(player?.waitsForMap ?? true ? Text(\"Karte wird geladen\")"), "\(card)")
        }
    }

    /// Where the film lands depends on Apple's answer about a place's streets in 3D, and the roads are asked for between these points
    /// (Z473, Z474; `FilmBigTripSourceTests`): one after the other, so each has its own short limit.
    @Test("The film waits for Apple's answers only so long")
    func waitsOnlySoLong() throws {
        let places = try Self.code("FilmSnapshotGround.swift"), roads = try Self.code("FilmRoads.swift")
        #expect(places.contains("static let hardTimeout: Duration = .milliseconds(650)") && places.contains("return Array(picked.prefix(1))"))
        #expect(roads.contains("static var hardTimeout: Duration = .seconds(4)"))
    }

    /// Two photos were still taken apart, and the depth model stayed in memory until the next film was over.
    @Test("Closed before its player is there, the film stops its photos itself")
    func closedEarly() throws {
        let prepare = try #require(AppSource.body(of: "private func prepare() async", in: try Self.code("TripFlightView.swift")))
        let made = try #require(prepare.range(of: "let pictures = FilmPictures(")), player = try #require(prepare.range(of: "let made = FilmPlayer("))
        let between = String(prepare[made.upperBound..<player.lowerBound])
        #expect(between.components(separatedBy: "return").count == 2, "every way out between the photos and the player has to stop them")
        let stops = try #require(between.range(of: "pictures.stopAll()")), leaves = try #require(between.range(of: "return"))
        #expect(stops.upperBound < leaves.lowerBound)
        let pictures = try Self.code("FilmPictures.swift")
        #expect(try #require(AppSource.body(of: "func stopAll()", in: pictures)).contains("releaseFinished(keepingLarge: nil)"))
        #expect(try #require(AppSource.body(of: "func releaseFinished(keepingLarge keptStop: Int? = nil)", in: pictures)).contains("endSwings()"))
    }

    /// iOS refuses the graphics chip's work in the background; the smaller sizes of a photo were then undefined, mostly black.
    @Test("A picture's smaller sizes count only once the chip has made them, in the film as in the album")
    func smallerSizes() throws {
        let made = try Self.code("FilmSmallerSizes.swift")
        let sizes = try #require(AppSource.body(of: "func withSmallerSizes(_ texture: any MTLTexture) -> (any MTLTexture)?", in: made))
        #expect(sizes.contains("commands.waitUntilCompleted()") && sizes.contains("if commands.status == .completed { return texture }"))
        #expect(sizes.contains("return texture.withoutSmallerSizes"))
        // Nowhere else on their own.
        let others = AppSource.swiftFiles(under: Self.film).filter { !$0.hasSuffix("FilmSmallerSizes.swift") }
        #expect(others.count > 60)
        for file in others { #expect(!(try AppSource.read(file)).contains("generateMipmaps(for:"), "\(file)") }
        #expect(try Self.code("FilmDepthMetal.swift").contains("return commandQueue.withSmallerSizes(texture)"))
        #expect(try Self.code("Book/TravelBookPress.swift").contains("queue.withSmallerSizes(texture)"))
        #expect(try Self.code("Book/TravelBookMachine.swift").contains("guard queue.isAnswering else"))
    }
}
