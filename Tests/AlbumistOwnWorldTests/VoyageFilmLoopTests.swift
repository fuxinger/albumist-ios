import Foundation
import Testing
@testable import AlbumistVoyage

/// From one photo to the next (A299): one thread between both, and nobody sees that it is drawn in two pieces.
extension VoyageFilmTests {
    /// The draft's picture of two photos (`j1`): one thread comes out of the old one, hangs in a wide loop under both and goes up into the next one.
    @Test("Between two photos that are looked at in calm the silk hangs in a loop, and both hang on it")
    func bothPhotosHangOnOneThread() throws {
        let hung = Self.moving.acts.filter { $0.scene.hangs > 0 }
        #expect(hung.map(\.scene.photo.id) == ["7", "8", "6"])
        for act in hung {
            let scene = act.scene, id = "photo \(scene.photo.id)"
            var seen = 0
            for time in stride(from: scene.from + 0.02, to: scene.caught, by: 1.0 / 60) {
                let threads = Self.moving.picture(now(time)).threads, old = try #require(threads.dropLast().last).way.points
                let next = try #require(threads.last).way.points
                guard next.count > 20, let end = next.last, end.y < 888, let seam = old.indices.min(by: { far(old[$0], end) < far(old[$1], end) })
                else { continue }
                // They meet, equally thick, and go on into each other: no gap and no corner.
                let gap = next.suffix(8).map { one in old.map { far($0, one) }.min() ?? 999 }.max() ?? 999, thick = abs(old[seam].width - end.width)
                let turns = (max(seam - 12, 2)..<min(seam + 12, old.count - 2)).map { turn(old[$0 - 1], old[$0], old[$0 + 1]) }.max() ?? 999
                #expect(gap < 0.8 && thick < 0.8 && turns < 24, "\(id), \(time - scene.from) s: \(gap) pt, \(thick) pt, \(turns)°")
                seen += 1
            }
            #expect(seen > 40, "\(id): \(seen)")
            // It hangs there, all of it on the screen, and both photos are seen, one above the other and at the other side.
            let hangs = Self.moving.picture(now(scene.caught - 0.3)), low = hangs.threads.suffix(2).flatMap(\.way.points).map(\.y).max() ?? 999
            #expect(low > 700 && low < 790 && hangs.shots.count == 2, "\(id): it hangs down to \(low)")
            let middles = hangs.shots.map { SIMD2($0.place.x + $0.place.z / 2, $0.place.y + $0.place.w / 2) }, apart = middles[1] - middles[0]
            #expect(hangs.shots[0].light > 1 && hangs.shots[1].light > 0.3 && abs(apart.x) > 110 && apart.y > 180, "\(id): \(middles)")
            // Then it is pulled down out of the screen.
            let foot = try #require(Self.moving.picture(now(scene.caught + 0.02)).threads.last?.way.points.last)
            #expect(foot.y > 900, "\(id): it comes from \(foot.spot)")
        }
    }

    private func far(_ one: SilkPoint, _ other: SilkPoint) -> Double { hypot(one.x - other.x, one.y - other.y) }

    /// How much a way turns at one of its points, in degrees.
    private func turn(_ before: SilkPoint, _ here: SilkPoint, _ after: SilkPoint) -> Double {
        let one = here.spot - before.spot, other = after.spot - here.spot
        return abs(atan2(one.x * other.y - one.y * other.x, one.x * other.x + one.y * other.y)) * 180 / .pi
    }
}
