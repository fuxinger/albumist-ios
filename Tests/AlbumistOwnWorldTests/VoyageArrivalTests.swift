import Foundation
import Testing
@testable import AlbumistVoyage

/// The first picture of a day: how the start page comes, and a photo that comes later than its page (A299).
struct VoyageArrivalTests {
    private static let row = VoyageScenes.pages
    private static var calm: VoyageRow {
        var made = row
        made.isCalm = true
        return made
    }

    private func far(_ one: SilkPoint, _ other: SilkPoint) -> Double { hypot(one.x - other.x, one.y - other.y) }

    /// What is drawn of a thread.
    private func seen(_ thread: VoyagePicture.Thread) -> ArraySlice<SilkPoint> { thread.way.points[thread.part ?? 0...thread.way.points.count - 1] }

    private func arriving(at time: Double, of row: VoyageRow = Self.row) -> VoyagePicture { row.arriving(4, VoyageArrival(time: time, isCalm: row.isCalm)) }

    /// „Am nächsten Morgen: Sofort ist Rom da.“ The photo lies there in the dark at once, and in the end it is the page.
    @Test(arguments: [false, true]) func itArrivesAsThePageItThenIs(isCalm: Bool) throws {
        let row = isCalm ? Self.calm : Self.row, end = arriving(at: VoyageArrival.takes, of: row), page = row.picture(at: 4)
        #expect(end.shots == page.shots && end.shade == page.shade && end.threads.count == 1)
        let (one, other) = (end.threads[0], page.threads[0]), rest = seen(other), its = one.way.points[one.way.points.indices.suffix(rest.count)]
        #expect(zip(its, rest).allSatisfy { far($0, $1) < 1e-6 && abs($0.width - $1.width) < 1e-6 && $0.hidden == $1.hidden })
        #expect(one.light == other.light && one.shadow == other.shadow && one.cover == other.cover)
        // The silk's fibres stand as they do on the page; otherwise it would flicker as the one goes over into the other.
        #expect(zip(its, rest).allSatisfy { abs(remainder($0.turn - $1.turn, Double(SilkYarn.turns))) < 1e-6 })
        let begins = try #require(arriving(at: 0, of: row).shots.first)
        if isCalm {
            let half = arriving(at: 0.25, of: row)
            #expect(begins.solid == 0 && half.threads[0].solid == 0.5 && half.shots[0].place == page.shots[0].place)
        } else {
            #expect(begins.light > 1.2 && begins.lamp.w > 0.75)
        }
        #expect(row.arriving(77, VoyageArrival(time: 1)) == VoyagePicture())
    }

    /// Fuchs 1.1.2027: „Die Fotos sollen auch nicht einfach da sein sondern vom Faden geholt werden.“ The photo waits in the dark until the thread that
    /// runs in from the screen's edge has it; then it is pulled tight, and the photo comes.
    @Test(arguments: [0, 2, 4]) func theThreadPullsThePhotoHere(number: Int) throws {
        func picture(_ time: Double) -> VoyagePicture { Self.row.arriving(number, VoyageArrival(time: time)) }
        let waits = try #require(picture(0).shots.first), rest = Self.row.picture(at: Double(number)), lies = seen(rest.threads[0])
        #expect(waits.place.z < 0.8 * 402 && waits.place.x > 50, "it is here already")
        var before = waits, isHere = false
        for step in 1...120 {
            let time = Double(step) / 60, now = picture(time), shot = try #require(now.shots.first)
            if time < VoyageArrival.caught { #expect(shot.place == waits.place, "it moves before the thread has it") }
            #expect(abs(shot.place.z - before.place.z) < 12, "it leaps at \(time)")
            if shot.place.x <= 0 { isHere = true }
            let isWhole = shot.place.x < 1e-6 && shot.place.y < 1e-6 && shot.place.x + shot.place.z > 402 - 1e-6
            #expect(!isHere || isWhole, "its sides come back at \(time)")
            // As long as one sees its sides they melt into the dark.
            if shot.place.x > 1 { #expect(shot.edges.x > 6 * min(shot.place.x, 15) && shot.whole == 0, "a hard box at \(time)") }
            if time > 0.15 {
                let first = try #require(now.threads[0].way.points.first)
                #expect(first.x < 0, "the silk begins on the screen at \(time): \(first.x)")
            }
            before = shot
        }
        #expect(isHere && picture(1).shots[0].place.x <= 0, "it takes more than half a second")
        // Tight, then loose in its bow again, a little further than it lies.
        let size = picture(VoyageArrival.caught + 0.1).shots[0].place.z / 402, tight = picture(VoyageArrival.caught + 0.1).threads[0].way
        let way = SilkWay(points: Array(tight.points.suffix(lies.count))).length / size, loose = SilkWay(points: Array(lies)).length
        #expect(way < loose - 0.3 * (loose - 402) || loose < 440, "\(way) of \(loose) points: nobody pulls")
        #expect(VoyageArrival(time: VoyageArrival.caught + 0.1).pull > 0.8)
        #expect(stride(from: 0.8, to: 1.7, by: 0.01).contains { VoyageArrival(time: $0).pull < -0.1 }, "it does not swing")
    }

    /// Whoever has only one trip sees the thread come in from the edge as well.
    @Test func theOnlyTripsThreadComesFromTheEdgeToo() throws {
        let row = VoyageRow(pages: [Self.row.pages[4]].map { page in
            var made = page
            made.number = 0
            return made
        }, room: Self.row.room)
        for time in [0.3, 0.5, 0.7] { #expect(try #require(row.arriving(0, VoyageArrival(time: time)).threads[0].way.points.first).x < 0) }
        let way = row.arriving(0, VoyageArrival(time: 0.5)).threads[0].way.points
        #expect(zip(way, way.dropFirst()).allSatisfy { far($0, $1) < 9 && abs($0.turn - $1.turn) < 1 }, "it is torn where the page begins")
    }

    /// The light of the photo is where the thread's tip is, it never leaps from there, it only grows, and in the end it is the same everywhere.
    @Test func theThreadBringsThePhotosLight() throws {
        var before = try #require(arriving(at: 0).shots.first).lamp
        #expect(before.w > 0.75 && before.z < 80, "all of the photo is there at once: \(before)")
        for step in 1...102 {
            let picture = arriving(at: Double(step) / 60), shot = try #require(picture.shots.first)
            if shot.lamp.w > 0, let tip = picture.threads[0].way.points[...(picture.threads[0].part?.upperBound ?? 0)].last {
                #expect(hypot(tip.x - shot.lamp.x, tip.y - shot.lamp.y) < 1e-6)
            }
            if shot.lamp.w > 0.1 {
                #expect(hypot(shot.lamp.x - before.x, shot.lamp.y - before.y) < 60, "the light leaps at \(step)")
                #expect(shot.lamp.z > before.z * 0.995 && shot.lamp.w <= before.w)
            }
            before = shot.lamp
        }
        #expect(before.w == 0)
    }

    /// Whoever swipes at once does not wait for it, and sees no break: the photo, its light and the thread go on from where they were, and no other photo
    /// is suddenly there.
    @Test(arguments: [0.2, 0.45, 0.62, 0.8, 1, 1.3]) func aFingerTakesItOverWithoutABreak(time: Double) throws {
        let before = arriving(at: time), next = VoyageArrival(time: time + 3.0 / 60)
        var row = Self.row, sway = VoyageSway()
        sway.isPulled(by: VoyageArrival(time: time))
        sway.goesOn(by: 1.0 / 60, place: 3.99, speed: -0.6, way: 0.01 * row.room.step, touch: SIMD2(200, 400))
        row.goesOnArriving(4, next)
        let after = row.coming(row.picture(at: 3.99, sway), next)
        let one = try #require(before.shots.first), other = try #require(after.shots.first { $0.photo == one.photo })
        #expect((0..<4).allSatisfy { abs(one.place[$0] - other.place[$0]) < 62 } && abs(one.light - other.light) < 0.1 && abs(one.soft - other.soft) < 0.25)
        let beside = try #require(after.shots.first { $0.photo != one.photo })
        #expect(time > VoyageArrival.caught || beside.light == 0, "the photo beside it is there at once")
        // The silk slides along its own way as it is pulled, so each point is measured to the silk as it lies a picture later.
        let its = Array(before.threads[0].way.points[...(before.threads[0].part?.upperBound ?? 0)].suffix(400)), then = after.threads.flatMap(seen)
        let most = stride(from: 0, to: its.count, by: 5).map { index in then.map { far(its[index], $0) }.min() ?? 999 }.max() ?? 999
        #expect(most < 14, "the silk leaps by \(most)")
    }

    /// A photo that comes later than its page is not simply there either: its light spreads from where the thread is nearest.
    @Test func aLatePhotoComesOutOfTheDark() throws {
        var row = Self.row
        func shot(_ seen: Double) throws -> VoyagePicture.Shot {
            row.pages[2].seen = seen
            return try #require(row.picture(at: 2).shots.first { $0.photo == row.pages[2].photo?.name })
        }
        #expect(try shot(0).light == 0 && shot(0.1).light > 0 && shot(1) == Self.row.picture(at: 2).shots[0])
        #expect(try SIMD2(shot(0.5).lamp.x, shot(0.5).lamp.y) == row.pages[2].rest.lamp && shot(0.5).lamp.w > 0.3)
    }
}
