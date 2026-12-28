import Testing
@testable import AlbumistMap

/// When the trip film plays with its album and its swinging photos (Z570).
@Suite struct FilmPowerTests {
    @Test(arguments: [(0, true), (1, true), (2, false), (3, false)]) func heat(state: Int, isCool: Bool) {
        #expect(FilmPower.isCool(state) == isCool)
        #expect(FilmPower.albumObstacle(heat: state, left: 0) == (isCool ? nil : "warm"))
    }

    @Test func littleMemory() {
        #expect(FilmPower.albumObstacle(heat: 0, left: FilmPower.leastMemory) == "memory")
        #expect(FilmPower.albumObstacle(heat: 0, left: FilmPower.leastMemory + 1) == nil)
        #expect(FilmPower.albumObstacle(heat: 3, left: 1) == "warm")
    }
}
