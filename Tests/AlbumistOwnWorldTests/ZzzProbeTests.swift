import Foundation
import Testing
import AlbumistCore
@testable import AlbumistVoyage

struct ZzzProbeTests {
    @Test func printCorners() throws {
        for lies in VoyageScenes.all.filter(\.rest.isFree) + VoyageScenes.five.prefix(4) {
            let plan = lies.plan, places = VoyageGlobeTests.places, number = lies.rest.isFree ? 7 : lies.number % 7
            let sky = VoyageGlobe.Sky(top: plan.height < 740 ? 20 : 62, height: plan.height)
            let still = VoyageGlobe(showing: places[number], width: plan.room.width, sky: sky), web = VoyageWeb(through: places, at: number)
            let page = VoyageRow.Page(number: lies.number, rest: lies.rest, photo: .init(name: "photo", shade: VoyageShade()))
            let row = VoyageRow(pages: [page], room: plan.room, isCalm: false)
            var worst = (0.0, 0.0, "")
            var line = ""
            for step in 0...100 {
                let share = Double(step) / 100
                let now = row.picture(at: Double(lies.number), VoyageSway(), VoyageRise(height: plan.height, way: plan.height * share),
                                      on: VoyageGround(globe: still.risen(from: still, share, away: -16), web: web, foot: sky.foot))
                let way = now.threads.last!.way.points
                var most = 0.0, at = 0
                for i in 1..<way.count - 1 where way[i].alpha > 0.05 {
                    let a = way[i].spot - way[i-1].spot, b = way[i+1].spot - way[i].spot
                    if hypot(a.x, a.y) < 0.3 || hypot(b.x, b.y) < 0.3 { continue }
                    let t = abs(remainder(atan2(b.y, b.x) - atan2(a.y, a.x), 2 * .pi))
                    if t > most { (most, at) = (t, i) }
                }
                let a = hypot(way[at].x - way[max(at-1,0)].x, way[at].y - way[max(at-1,0)].y), b = hypot(way[min(at+1,way.count-1)].x - way[at].x, way[min(at+1,way.count-1)].y - way[at].y)
                let text = String(format: "%.2f: %.2f at %d/%d (%.0f,%.0f) steps %.2f %.2f width %.2f alpha %.2f", share, most, at, way.count, way[at].x, way[at].y, a, b, way[at].width, way[at].alpha)
                if most > worst.0 { worst = (most, share, text) }
                if step % 10 == 0 { line += "\n      " + text }
            }
            print("CORNER \(lies.kind) \(lies.number) \(plan.height) free \(lies.rest.isFree) worst \(worst.2)" + (worst.0 > 0.3 ? line : ""))
        }
    }
}
