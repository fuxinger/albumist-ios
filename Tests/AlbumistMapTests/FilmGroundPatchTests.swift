import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The picture of the ground under the screen's lower edge where the camera goes on down over a sight (`FilmGroundPatch`).
@Suite("Trip film: Apple's still picture lies where its map may show grey on the way down")
struct FilmGroundPatchTests {
    static let lenses = [AppleMap.pro, FilmLens(width: 440, height: 956, below: 14), FilmGroundPicturesTests.small]

    @Test("One for every sight and the high point, none where Apple has houses in 3D, none in today's film")
    func places() {
        let flight = FilmShowcaseTests.film(close: [1], sights: [0, 5])
        #expect(flight.groundPatches().map(\.stop) == [0, 3, 5])
        #expect(FilmShowcaseTests.film(close: [3], sights: []).groundPatches().isEmpty)
    }

    @Test("It covers what shows at the screen's lower edge on the whole way down, inside its soft edges, and stays small", arguments: lenses)
    func coversTheLowerEdge(lens: FilmLens) throws {
        let flight = FilmShowcaseTests.film(close: [], sights: [0, 3, 5], lens: lens), apple = flight.lens.apple
        for patch in flight.groundPatches() {
            let visit = flight.visits[patch.stop], plane = AzimuthalEquidistantProjection(center: patch.middle)
            let hard = patch.side / 2 * (1 - 2 * FilmGroundPatch.soft)
            for time in stride(from: visit.arrival, through: visit.arrival + 3.5, by: 1.0 / 30) {
                let camera = FilmShowcaseTests.shown(flight, patch.stop, time)
                for across in [0.02, 0.25, 0.5, 0.75, 0.98] {
                    for down in [0.82, 0.93, 0.999] {
                        let ground = plane.project(try #require(apple.ground(x: apple.width * across, y: apple.height * down, camera: camera)))
                        #expect(abs(ground.x) < hard + 1 && abs(ground.y) < hard + 1, "\(patch.side) m: \(ground) at \(Int(camera.distance)) m")
                    }
                }
            }
            #expect(patch.shows.contains(visit.arrival - 2) && patch.shows.contains(visit.arrival + 1) && !patch.shows.contains(visit.shrink))
            #expect(patch.side < 560 && patch.pixels <= 2_400, "\(patch.side) m, \(patch.pixels) pixels")
        }
    }
}
