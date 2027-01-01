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

    private func seen(_ thread: VoyagePicture.Thread) -> ArraySlice<SilkPoint> { thread.way.points[thread.part ?? 0...thread.way.points.count - 1] }

    /// „Am nächsten Morgen: Sofort ist Rom da.“ The photo lies there in the dark at once, and the thread that runs in brings its light; in the end it is
    /// the page.
    @Test(arguments: [false, true]) func itArrivesAsThePageItThenIs(isCalm: Bool) throws {
        let row = isCalm ? Self.calm : Self.row, end = row.arriving(4, at: VoyageRow.arrives), page = row.picture(at: 4)
        #expect(end.shots == page.shots && end.shade == page.shade && end.threads.count == 1)
        let (one, other) = (end.threads[0], page.threads[0])
        #expect(zip(one.way.points, seen(other)).allSatisfy { far($0, $1) < 1e-6 && abs($0.width - $1.width) < 1e-6 && $0.hidden == $1.hidden })
        #expect(one.light == other.light && one.shadow == other.shadow && one.cover == other.cover)
        // The silk's fibres stand as they do on the page; otherwise it would flicker as the one goes over into the other.
        #expect(zip(one.way.points, seen(other)).allSatisfy { abs(remainder($0.turn - $1.turn, Double(SilkYarn.turns))) < 1e-6 })
        let begins = try #require(row.arriving(4, at: 0).shots.first)
        if isCalm {
            #expect(begins.solid == 0 && row.arriving(4, at: 0.25).threads[0].way.points.count == one.way.points.count)
        } else {
            #expect(begins.light > 1.2 && begins.place.z > 410 && row.arriving(4, at: 0.05).threads[0].way.points.isEmpty)
            let lengths = [0.2, 0.4, 0.6, 0.8, 1.0].map { row.arriving(4, at: $0).threads[0].way.length }
            #expect(zip(lengths, lengths.dropFirst()).allSatisfy { $0 < $1 })
        }
        #expect(row.arriving(77, at: 1) == VoyagePicture())
    }

    /// Fuchs 1.1.2027: „Die Fotos sollen auch nicht einfach da sein sondern vom Faden geholt werden.“ The light of the photo is where the thread's tip is,
    /// it never leaps from there, it only grows, and in the end it is the same everywhere.
    @Test func theThreadBringsThePhotosLight() throws {
        var before = try #require(Self.row.arriving(4, at: 0).shots.first).lamp
        #expect(before.w > 0.75 && before.z < 80, "all of the photo is there at once: \(before)")
        for step in 1...84 {
            let picture = Self.row.arriving(4, at: Double(step) / 60), shot = try #require(picture.shots.first)
            if shot.lamp.w > 0, let tip = picture.threads[0].way.points.last { #expect(hypot(tip.x - shot.lamp.x, tip.y - shot.lamp.y) < 1e-6) }
            if shot.lamp.w > 0.1 {
                #expect(hypot(shot.lamp.x - before.x, shot.lamp.y - before.y) < 45, "the light leaps at \(step)")
                #expect(shot.lamp.z > before.z * 0.995 && shot.lamp.w <= before.w)
            }
            before = shot.lamp
        }
        #expect(before.w == 0)
    }

    /// Whoever swipes at once does not wait for it, and sees no break: the photo, its light and the thread go on from where they were.
    @Test(arguments: [0.2, 0.45, 0.7, 1, 1.3]) func aFingerTakesItOverWithoutABreak(time: Double) throws {
        let before = Self.row.arriving(4, at: time)
        var row = Self.row
        row.goesOnArriving(4, at: time, isLate: false)
        let after = row.picture(at: 4).seen(through: row.lens(after: time)), one = try #require(before.shots.first), other = try #require(after.shots.first)
        #expect((0..<4).allSatisfy { abs(one.place[$0] - other.place[$0]) < 1e-6 } && one.light == other.light && one.soft == other.soft)
        #expect(hypot(one.lamp.x - other.lamp.x, one.lamp.y - other.lamp.y) < 8 && abs(one.lamp.z - other.lamp.z) < 1e-6 && one.lamp.w == other.lamp.w)
        let (its, whole) = (Array(before.threads[0].way.points), Array(seen(after.threads[0])))
        #expect(abs(its.count - whole.count) < 3)
        // What has come to rest already lies where it lies; near the tip it still swings.
        for index in stride(from: 0, to: max(min(its.count, whole.count) - 60, 1), by: 7) {
            #expect(far(its[index], whole[index]) < 9, "\(index) of \(whole.count) is \(far(its[index], whole[index])) away")
        }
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
