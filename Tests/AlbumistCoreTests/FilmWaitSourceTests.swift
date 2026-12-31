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
        let places = try Self.code("FilmLookAroundProbe.swift"), roads = try Self.code("FilmRoads.swift")
        #expect(places.contains("static let hardTimeout: Duration = .milliseconds(650)") && places.contains("return Array(picked.prefix(1))"))
        #expect(roads.contains("static var hardTimeout: Duration = .seconds(4)"))
    }

    /// Z558: on its own the line's Metal layer reached the screen a frame before or after the pictures of the ground and the stops, which
    /// Core Animation moves, whenever the iPhone hitched: the line jumped beside its road. Apple's way for a layer that shows with the
    /// others: committed, scheduled, then handed to the transaction, never by the command buffer itself.
    @Test("The light line comes to the screen in the same frame as the ground it lies on")
    func lineWithItsGround() throws {
        let light = try Self.code("FilmLight.swift")
        #expect(light.contains("ml.presentsWithTransaction = true") && light.contains("ml.maximumDrawableCount = 3"))
        let draws = try #require(AppSource.body(of: "private func renderMetal(vertices: [FilmLightVertex], winding: Int = 0, photos: [CGRect])", in: light))
        let steps = try ["commandBuffer.commit()", "commandBuffer.waitUntilScheduled()", "drawable.present()"]
            .map { try #require(draws.range(of: $0)).lowerBound }
        #expect(steps == steps.sorted())
        // So does the photo that swings in its card.
        #expect(try Self.code("FilmSwingMetal.swift").contains("made.presentsWithTransaction = true"))
        // The report hears of each frame, and of the time the line waited.
        #expect(try Self.code("FilmPlayer.swift").contains("map.light.waited = { [weak gauge] in gauge?.lineDrawn(waited: $0) }"))
    }

    /// Z769: the photo with depth had only two pictures to draw into, so the main thread waited in every frame until the screen let one go: 32
    /// pictures a second at each photo on Fuchs' iPhone, 60 in the flights and at the photo that swings, whose layer has the usual three.
    @Test("No layer of the film has fewer than three pictures to draw into, and the report hears how long a photo waited for one")
    func threePictures() throws {
        for file in AppSource.swiftFiles(under: Self.film) {
            let counts = AppSource.code(try AppSource.read(file)).components(separatedBy: "maximumDrawableCount = ").dropFirst()
            #expect(counts.allSatisfy { $0.hasPrefix("3\n") }, "\(file)")
        }
        let photo = try Self.code("FilmDepthMetal.swift"), layers = try Self.code("FilmPhotoLayers.swift")
        #expect(photo.contains("gauge?.photoDrawn(waited: CACurrentMediaTime() - asked)"))
        #expect(layers.components(separatedBy: "gauge: player.gauge)").count == 4 && layers.contains("gauge: gauge)"))
    }

    /// Z557: a memory warning threw away all the pictures of the ground, and every later flight of that film showed Apple's map alone.
    @Test("The pictures of the ground outlast a memory warning, and one with a piece missing is asked for once more")
    func groundStays() throws {
        let ground = try Self.code("FilmSnapshotGround.swift")
        #expect(ground.contains("owner: self) { $0.makeRoom() }") && !ground.contains("owner: self) { $0.clear() }"))
        let room = try #require(AppSource.body(of: "private func makeRoom()", in: ground))
        #expect(room.contains("pictures.values.allSatisfy(\\.isAside) else { return clear() }") && room.contains("follow(time)"))
        let open = try #require(AppSource.body(of: "private func isOpen(_ index: Int) -> Bool", in: ground))
        #expect(open.contains("pictures[index]?.isPatchy != false") && open.contains("asked[index, default: 0] < 2"))
        #expect(ground.contains("own.blank = drawn ? 0 : FilmGroundBlank.share("))
        let notes = try #require(AppSource.body(of: "func noteForReport(_ frame: FilmFrame, at screen: Double)", in: try Self.code("FilmGauge.swift")))
        #expect(notes.contains("frame.mapShows") && notes.contains("isDrawn: map.isDrawn") && notes.contains("spots: map.lineSpots(frame)"))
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
        // Changed places only renew sizes that were waited for before (`TravelBookPress.again` after `draft`).
        let renews = try #require(AppSource.body(of: "func renewSmallerSizes(of texture: any MTLTexture)", in: made))
        #expect(renews.contains("generateMipmaps(for: texture)") && made.components(separatedBy: "generateMipmaps(for:").count == 3)
        let callers = try AppSource.swiftFiles(under: "App/Albumist").filter { try AppSource.read($0).contains(".renewSmallerSizes(") }
        #expect(callers.map { $0.split(separator: "/").last } == ["TravelBookPress.swift"], "\(callers)")
        // Nowhere else on their own.
        let others = AppSource.swiftFiles(under: Self.film).filter { !$0.hasSuffix("FilmSmallerSizes.swift") }
        #expect(others.count > 60)
        for file in others { #expect(!(try AppSource.read(file)).contains("generateMipmaps(for:"), "\(file)") }
        #expect(try Self.code("FilmDepthMetal.swift").contains("return commandQueue.withSmallerSizes(texture)"))
        #expect(try Self.code("Book/TravelBookPress.swift").contains("queue.withSmallerSizes(texture)"))
        #expect(try Self.code("Book/TravelBookMachine.swift").contains("guard queue.isAnswering else"))
    }
}
