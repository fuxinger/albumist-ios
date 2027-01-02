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
                let gap = next.suffix(8).filter { far($0, end) < 44 }.map { off($0, old) }.max() ?? 999, thick = abs(old[seam].width - end.width)
                let turns = (max(seam - 12, 2)..<min(seam + 12, old.count - 2)).map { turn(old[$0 - 1], old[$0], old[$0 + 1]) }.max() ?? 999
                // At first, at the screen's lower edge, the old one still sways a little: it comes to rest there within two tenths of a second.
                let most = time < scene.from + 0.15 ? 5.5 : 0.8
                #expect(gap < most && thick < most && turns < 24, "\(id), \(time - scene.from) s: \(gap) pt, \(thick) pt, \(turns)°")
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

    /// Thick silk that turns within its own thickness lies over itself, and its light makes a bright crease of that (Mac run 53279793058: at the lowest
    /// point of the first pull and of every loop). It goes round in bows all through the film. (At the very edge of the screen the next silk begins.)
    @Test(arguments: [moving, small]) func thickSilkIsNeverCreased(in film: VoyageFilm) {
        // Where thick silk moves: as the first photo is pulled, and from one photo to the next.
        let moves = [(1.2, 3.8)] + film.acts.filter { $0.scene.hangs > 0 }.map { ($0.scene.from, $0.scene.caught + 0.1) }
        let stage = film.stage, seen = (x: -8...(stage.width + 8), y: 0...(stage.height - 24))
        for time in moves.flatMap({ Array(stride(from: $0.0, through: $0.1, by: 1.0 / 12)) }) {
            for way in film.picture(now(time, on: stage)).threads.map(\.way.points) where way.count > 12 {
                var (long, turned, last, from) = ([0.0], [0.0], nil as Double?, 0), most = (turn: 0.0, at: way[0])
                for (one, next) in zip(way, way.dropFirst()) {
                    let heading = atan2(next.y - one.y, next.x - one.x), goes = far(one, next) > 1e-3
                    long.append(long[long.count - 1] + far(one, next))
                    turned.append(turned[turned.count - 1] + (goes ? remainder(heading - (last ?? heading), 2 * .pi) : 0))
                    if goes { last = heading }
                }
                for (index, point) in way.enumerated() {
                    while long[index] - long[from] > max(10, 1.2 * point.width) { from += 1 }
                    let isSeen = point.alpha > 0.2 && point.width > 6 && seen.x.contains(point.x) && seen.y.contains(point.y)
                    guard isSeen else { from = index + 1; continue }
                    // Thick silk may go round in a bow that is one and a half times as wide as itself; thin silk shows a corner sooner.
                    let turn = abs(turned[index] - turned[min(from, index)]) * (point.width > 10 ? 0.85 : 1)
                    if turn > most.turn { most = (turn, point) }
                }
                #expect(most.turn < 0.72, "\(stage.width) wide, \(time) s: it turns by \(most.turn) at \(most.at)")
            }
        }
    }

    /// The sentence ends where the app's letters have it, at every size of a screen.
    private func now(_ time: Double, on stage: VoyageStage) -> VoyageFilm.Now {
        VoyageFilm.Now(time: time, stop: SIMD2(stage.width * 0.79, stage.height * 0.403), years: (line: stage.line, gaps: [70...150, 250...330]))
    }

    /// How far a point lies beside a way.
    private func off(_ point: SilkPoint, _ way: [SilkPoint]) -> Double {
        zip(way, way.dropFirst()).map { one, next in
            let on = next.spot - one.spot, to = point.spot - one.spot
            let share = min(max((on * to).sum() / max((on * on).sum(), 1e-9), 0), 1), away = to - on * share
            return hypot(away.x, away.y)
        }.min() ?? 999
    }

    private func far(_ one: SilkPoint, _ other: SilkPoint) -> Double { hypot(one.x - other.x, one.y - other.y) }

    /// How much a way turns at one of its points, in degrees.
    private func turn(_ before: SilkPoint, _ here: SilkPoint, _ after: SilkPoint) -> Double {
        let one = here.spot - before.spot, other = after.spot - here.spot
        return abs(atan2(one.x * other.y - one.y * other.x, one.x * other.x + one.y * other.y)) * 180 / .pi
    }
}
