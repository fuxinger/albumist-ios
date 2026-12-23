import Foundation
import Testing
import AlbumistTestSupport

/// The album around the trip film (A185) where only the app's own code decides: what it draws the film's last picture from, and how long it
/// waits for Apple's picture of the country. What it draws is worked out and tested in `AlbumistMapTests` (`TravelBook...`).
@Suite("Reisealbum: the app's part")
struct TravelBookSourceTests {
    private static func code(_ name: String) throws -> String {
        AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/Book/" + name))
    }

    /// In recordings 51295351566 and 51310716013 the film's last picture lay black in the closing album: a copy of a view (`drawHierarchy`) does
    /// not hold what the graphics chip draws, first the map, then the light, which even blacked out the still below it. Apple's still does, with
    /// everything on it drawn layer by layer (`TravelBookStillTests` on the Mac), and without one today's ending plays.
    @Test("The film's last picture is Apple's own still of the map, and nothing in the film copies a view from the screen")
    func lastPicture() throws {
        let still = try Self.code("TravelBookStill.swift"), farewell = try Self.code("TravelBookFarewellPlayer.swift")
        #expect(still.contains("flight.lens.still(of: flight.camera(at: flight.farewell ?? flight.duration))"))
        let whole = try #require(AppSource.body(of: "static func whole(_ ground: CGImage, of map: FilmMap) -> CGImage?", in: still))
        #expect(whole.contains("sky: map.atmosphere.layer") && whole.contains("map.light.cachedDots.solid"))
        for file in try AppSource.swiftFiles(under: "App/Albumist/Map/World/Film") {
            #expect(!AppSource.code(try AppSource.read(file)).contains("drawHierarchy"), "\(file)")
        }
        let load = try #require(AppSource.body(of: "private func load(_ favourite: @MainActor (Int) -> UIImage?) async", in: farewell))
        let black = try #require(load.range(of: "if let found = ground, TravelBookStill.isBlack(found) == true { ground = nil }"))
        let gives = try #require(load.range(of: "guard ground != nil else {")), ready = try #require(load.range(of: "(made, renderer, true)"))
        #expect(black.upperBound < gives.lowerBound && gives.upperBound < ready.lowerBound)
        // The proof tells a picture nobody could read from a good one.
        #expect(farewell.contains("TravelBookStill.isBlack(picture) == false ? 0 : 1"))
    }

    /// In the same recording the land rose white: Apple's picture took longer than the nine seconds it was given.
    @Test("The country waits for Apple's picture and stands in paper meanwhile; the album is told once that is settled, whichever way")
    func country() throws {
        let player = try Self.code("TravelBookPlayer+Country.swift"), land = try Self.code("TravelBookLand.swift")
        #expect(land.contains("static let patience = Duration.seconds(3), timeLimit = Duration.seconds(30)"))
        let load = try #require(AppSource.body(of: "func loadLand()", in: player))
        let paper = try #require(load.range(of: "await self?.make(parts, colours: nil, machine)"))
        let picture = try #require(load.range(of: "if let image = await picture"))
        let settled = try #require(load.range(of: "landIsReady = true"))
        #expect(paper.upperBound < picture.lowerBound && picture.upperBound < settled.lowerBound)
        #expect(player.components(separatedBy: "landIsReady = true").count == 2, "the paper alone must not let the album go on")
        // A country that comes after its page opened is only for the end.
        let show = try #require(AppSource.body(of: ["private func show("], in: player))
        #expect(show.contains("guard clock.time <= clock.score.holds + 0.1"))
    }
}
