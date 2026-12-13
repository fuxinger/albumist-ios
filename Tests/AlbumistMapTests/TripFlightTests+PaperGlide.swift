import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The blind check of beginning A („Sichtbares Rutschen auf dem Papier“) and Mac run 47227838491: placed on the map
/// while the paper still stands whole, the paper's line glides there slowly enough not to be seen moving.
@Suite("Trip flight: beginning A's line while the paper stands")
struct TripFlightPaperGlideTests {
    @Test("While the paper stands whole, the line glides in 1.5 s, at most a tenth of a point a frame, and keeps that pace")
    func paperLineGlidesSlowly() throws {
        let lens = try #require(TripFlightOpeningTests.film().paperRoute)
        let map = try #require(lens.placed(lens.points.map { FilmPaperRoute.Point(x: $0.x + 0.4, y: $0.y + 6.4) }))
        // While the paper stands whole, the same glide takes `standing` seconds: half way at half that time, there after it.
        var slow = FilmPaperGlide()
        _ = slow.route(to: lens, now: 0, slowly: true)
        _ = slow.route(to: map, now: 1, slowly: true)
        let slowMiddle = slow.route(to: map, now: 1 + FilmPaperGlide.standing / 2, slowly: true)
        #expect(abs(slowMiddle.farthest(from: lens) - map.farthest(from: lens) / 2) < 1e-9)
        #expect(slow.route(to: map, now: 1 + FilmPaperGlide.standing - 0.01) != map && slow.route(to: map, now: 1 + FilmPaperGlide.standing) == map)
        // At 60 frames a second, 6.4 points take more than a second: never more than a tenth of a point a frame.
        var crawl = FilmPaperGlide(), before = lens, step = 0.0
        _ = crawl.route(to: lens, now: 0, slowly: true)
        for frame in 0...Int(FilmPaperGlide.standing * 60) {
            let shown = crawl.route(to: map, now: 1 + Double(frame) / 60, slowly: true)
            step = max(step, shown.farthest(from: before))
            before = shown
        }
        #expect(before == map && step < 0.15)
        // A glide begun slowly stays slow as the paper begins to go: no jump when the paper starts to fade.
        var carried = FilmPaperGlide()
        _ = carried.route(to: lens, now: 0, slowly: true)
        _ = carried.route(to: map, now: 1, slowly: true)
        #expect(carried.route(to: map, now: 1 + FilmPaperGlide.standing / 2, slowly: false) == slowMiddle)
    }
}
