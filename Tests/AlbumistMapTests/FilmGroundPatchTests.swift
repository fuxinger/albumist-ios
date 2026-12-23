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

    @Test("It covers what shows at the screen's lower edge while the map changes, inside its soft edges, and stays small", arguments: lenses)
    func coversTheLowerEdge(lens: FilmLens) throws {
        let flight = FilmShowcaseTests.film(close: [], sights: [0, 3, 5], lens: lens), apple = flight.lens.apple
        for patch in flight.groundPatches() {
            let visit = flight.visits[patch.stop], plane = AzimuthalEquidistantProjection(center: patch.middle)
            let hard = patch.side / 2 * (1 - 2 * FilmGroundPatch.soft)
            var seen = 0.0
            for time in stride(from: visit.arrival, through: visit.arrival + 3.5, by: 1.0 / 30) {
                let camera = FilmShowcaseTests.shown(flight, patch.stop, time)
                guard patch.opacity(at: camera.distance) > 0 else { continue }
                seen = max(seen, patch.opacity(at: camera.distance))
                for across in [0.02, 0.25, 0.5, 0.75, 0.98] {
                    for down in [0.86, 0.93, 0.999] {
                        let ground = plane.project(try #require(apple.ground(x: apple.width * across, y: apple.height * down, camera: camera)))
                        #expect(abs(ground.x) < hard + 1 && abs(ground.y) < hard + 1, "\(patch.side) m: \(ground) at \(Int(camera.distance)) m")
                    }
                }
            }
            #expect(seen == 1)
            #expect(patch.shows.contains(visit.arrival - 2) && patch.shows.contains(visit.arrival + 1) && !patch.shows.contains(visit.shrink))
            #expect(patch.side < 380 && patch.pixels <= 2_400, "\(patch.side) m, \(patch.pixels) pixels")
        }
    }

    @Test("It shows only around the change: the map itself, which is sharper, before and after it")
    func showsOnlyAroundTheChange() {
        for patch in FilmShowcaseTests.film(close: [], sights: [0, 3, 5]).groundPatches() {
            #expect(patch.opacity(at: patch.change) == 1 && patch.opacity(at: patch.change * 0.9) == 1)
            #expect(patch.opacity(at: patch.change * 1.3) == 0 && patch.opacity(at: patch.change * 0.75) == 0)
            let steps = stride(from: 0.7, through: 1.3, by: 0.01).map { patch.opacity(at: patch.change * $0) }
            #expect(zip(steps, steps.dropFirst()).allSatisfy { abs($0 - $1) < 0.12 }, "it comes and goes softly")
        }
        // Measured over Siena.
        #expect(abs(FilmGroundPatch.change(at: 43.32, height: 874) - 1_102) < 1)
    }
}
