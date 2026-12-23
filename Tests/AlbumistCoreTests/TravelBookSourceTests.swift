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

    /// In recording 51295351566 the film's last picture lay black in the closing album: a copy of the map's view does not hold what the
    /// graphics chip draws. Apple's still does, and without one today's ending plays.
    @Test("The film's last picture is Apple's own still of the map, never a copy of the map's view")
    func lastPicture() throws {
        let still = try Self.code("TravelBookStill.swift"), farewell = try Self.code("TravelBookFarewellPlayer.swift")
        #expect(still.contains("flight.lens.still(of: flight.camera(at: flight.farewell ?? flight.duration))"))
        let whole = try #require(AppSource.body(of: "static func whole(_ ground: CGImage, of map: FilmMap) -> CGImage?", in: still))
        #expect(whole.contains("UIImage(cgImage: ground).draw(in: bounds)") && whole.contains("for view in [map.atmosphere, map.light] { view.drawHierarchy("))
        #expect(!farewell.contains("drawHierarchy") && !whole.contains("map.view.drawHierarchy"))
        let load = try #require(AppSource.body(of: "private func load(_ favourite: @MainActor (Int) -> UIImage?) async", in: farewell))
        let gives = try #require(load.range(of: "guard ground != nil else {")), ready = try #require(load.range(of: "(made, renderer, true)"))
        #expect(gives.upperBound < ready.lowerBound)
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
