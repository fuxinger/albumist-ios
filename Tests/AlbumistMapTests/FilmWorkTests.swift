import Foundation
import Testing
@testable import AlbumistMap

/// What the report says about the iPhone's work during the film (`FilmWork`), and when the swinging photo gets coarser (`FilmSwingPace`).
struct FilmWorkTests {
    private static let period = 1.0 / 60

    @Test("Each kind of picture has its own rate, hitches and share of the main thread; a pause does not count")
    func scenes() throws {
        var work = FilmWork(), now = 100.0
        func play(_ count: Int, every gap: Double, busy: Double, _ scene: FilmWorkMeasurement.Scene, swings: Bool = false) {
            for _ in 0..<count {
                work.wakes(at: now)
                work.frame(at: now, now: now + 0.0002, period: Self.period, scale: 3)
                work.shows(scene)
                if swings { work.swung(waited: 0.002) }
                work.rests(at: now + busy)
                now += gap
            }
        }
        play(120, every: 1.0 / 60, busy: 0.004, .map)
        play(60, every: 1.0 / 30, busy: 0.020, .ground)
        work.paused()
        now += 60
        play(1, every: 0.2, busy: 0.18, .photo)
        play(30, every: 1.0 / 60, busy: 0.002, .fan)
        play(30, every: 1.0 / 30, busy: 0.005, .fan, swings: true)
        play(1, every: 1, busy: 0, .photo)
        let line = work.measured.lines[0]
        #expect(line.contains("map 60 a second in 2.0 s, hitches 0, main thread 24 % (longest 4 ms)"), "\(line)")
        #expect(line.contains("ground 30 a second in 2.0 s, hitches 0, main thread 60 % (longest 20 ms)"), "\(line)")
        #expect(line.contains("photo 5 a second in 0.2 s, hitches 1, main thread 90 % (longest 180 ms)"), "\(line)")
        #expect(line.contains("; fan 60 a second in 0.5 s, hitches 0, main thread 12 %"), "\(line)")
        #expect(line.contains("swing 30 a second in 1.0 s, hitches 0, main thread 15 %"), "\(line)")
        #expect(line.hasSuffix("; coarser -"), "\(line)")
        #expect(work.measured.lines[1].hasPrefix("map film swing: pictures 30, on the graphics chip - ms (longest 0), waited for it 2.0 ms (longest 2)"))
        #expect(try JSONDecoder().decode(FilmWorkMeasurement.self, from: JSONEncoder().encode(work.measured)) == work.measured)
        #expect(work.measured.lines.count == 2, "no photo with depth stood there")
    }

    /// Fuchs' iPhone, 29.12.2026: 32 pictures a second at every photo, the main thread at 92 %, and nothing said that it only waited (Z769).
    @Test("The report says how long the main thread waited for the screen at a photo that does not swing")
    func waitsForTheScreen() throws {
        var work = FilmWork()
        for waited: Double in [0.02, 0.024, 0, -.infinity] { work.photoDrawn(waited: waited) }
        #expect(work.measured.lines.last == "map film photo: pictures 4, waited for the screen 11.0 ms (longest 24)", "\(work.measured.lines)")
        #expect(work.measured.pictures == 0 && work.measured.scenes.isEmpty, "it is not the photo that swings")
        // A measurement kept by a build before it has none.
        var kept = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(work.measured)) as? [String: Any])
        kept["still"] = nil
        let old = try JSONDecoder().decode(FilmWorkMeasurement.self, from: JSONSerialization.data(withJSONObject: kept))
        #expect(old.still == nil && old.lines.count == 2)
    }

    /// The swing drawn at `gap` seconds a frame while it takes the chip `chip` seconds at its full size; both follow the size where `follows`.
    private static func swing(_ frames: Int, gap: (Double) -> Double, chip: (Double) -> Double, scale: Double = 3, pace: inout FilmSwingPace) {
        for _ in 0..<frames {
            pace.took(chip(pace.share))
            pace.drew(gap: gap(pace.share), period: period, scale: scale)
        }
    }

    @Test("An iPhone that keeps up draws the swinging photo in full, however long it swings")
    func keepsUp() {
        var pace = FilmSwingPace()
        // Every third frame late: about 48 a second.
        var count = 0
        Self.swing(2_000, gap: { _ in
            count += 1
            return count.isMultiple(of: 3) ? Self.period * 2 : Self.period
        }, chip: { _ in 0.012 }, pace: &pace)
        #expect(pace.share == 1 && pace.steps == 0 && !pace.isOfNoUse)
    }

    @Test("Where the graphics chip does not keep up it gets coarser in at most two steps, never below two points for one, and stays there")
    func coarser() {
        var pace = FilmSwingPace()
        Self.swing(400, gap: { $0 < 0.7 ? Self.period : 2 * Self.period }, chip: { 0.02 * $0 * $0 }, pace: &pace)
        #expect(pace.isOfNoUse && pace.share == 1, "the first step did not help, so it is taken back")
        pace = FilmSwingPace()
        var count = 0
        Self.swing(400, gap: { share in
            count += 1
            let late = share == 1 ? true : share > 0.7 ? count % 5 < 3 : false
            return late ? 2 * Self.period : Self.period
        }, chip: { 0.02 * $0 * $0 }, pace: &pace)
        #expect(pace.share == 0.67 && pace.steps == 2 && !pace.isOfNoUse)
        // Two points of the picture for one of the app's: an iPhone SE has no more, so there it stays as it is.
        var small = FilmSwingPace()
        Self.swing(400, gap: { _ in 2 * Self.period }, chip: { _ in 0.02 }, scale: 2, pace: &small)
        #expect(small.share == 1 && small.steps == 0)
    }

    @Test("What the graphics chip does not hold up is not drawn coarser")
    func notTheChip() {
        var pace = FilmSwingPace()
        Self.swing(400, gap: { _ in 2 * Self.period }, chip: { _ in 0.003 }, pace: &pace)
        #expect(pace.share == 1 && pace.steps == 0 && !pace.isOfNoUse)
        // Nothing is known of the chip (the simulator does not say): in full.
        var unknown = FilmSwingPace()
        for _ in 0..<400 { unknown.drew(gap: 2 * Self.period, period: Self.period, scale: 3) }
        #expect(unknown.share == 1)
    }

    @Test("Damaged times do no harm")
    func damaged() {
        var work = FilmWork()
        for time in [Double.nan, .infinity, -.infinity, 1e300, -1e300, 0] {
            work.wakes(at: time)
            work.frame(at: time, now: time, period: Self.period, scale: 3)
            work.shows(.fan)
            work.swung(waited: time)
            work.took(chip: [time])
            work.rests(at: time)
        }
        #expect(work.measured.lines.count == 2)
    }
}
