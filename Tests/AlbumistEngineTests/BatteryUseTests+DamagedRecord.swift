import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore

/// BEFUNDE Z84, second review: the battery numbers are kept on the iPhone too (`BatteryLog`), and a damaged one neither
/// stops the diagnostic report nor ends the app, as an overflowing `+` or an `Int(_:)` of a `Double` beyond `Int` would
/// (a stored stretch ending far in the future ended the app in `detail`).
extension BatteryUseTests {
    @Test func aDamagedRecordNeitherStopsTheReportNorEndsTheApp() throws {
        var farAway = Self.stretch(from: 0.90, to: 0.86, photos: Int.max)
        farAway.end = Date(timeIntervalSince1970: 1e30)
        let background = Self.stretch(.background, from: 0.80, to: 0.77, photos: Int.max, minutes: 30)
        var record = BatteryRecord()
        // Two leave the list into the totals, one stays: both ways add up.
        record.append([farAway, background, Self.stretch(from: 0.77, to: 0.75, photos: 10)], keeping: 1)
        #expect(record.earlier == 2)
        let use = BatteryUse(record)
        #expect(use.all.photos == Int.max && use.foreground.photos == Int.max && use.background.photos == Int.max)
        #expect(use.detail.contains("counted 3 (foreground 2, background 1)"), "\(use.detail)")
        #expect(use.detail.contains("minutes counted foreground ?, background 30; last: fg 77→75 % 10 photos 10 min"), "\(use.detail)")
        // A level far beyond 100 % and a stretch ending far away, among the last stretches of the line.
        var odd = Self.stretch(from: 1e300, to: -1e300, photos: 1)
        odd.end = Date(timeIntervalSince1970: 1e30)
        let line = BatteryUse([odd]).detail
        #expect(line.contains("fg ?→? % 1 photos ? min"), "\(line)")
        // The number in the user's language says something for any drop.
        for drop in [Double.infinity, 2e302, -1e300, .nan] {
            #expect(!BatteryUse.number(drop, locale: Locale(identifier: "de_DE")).isEmpty)
        }
        // As the app reads it back from its own storage.
        let stored = try JSONDecoder().decode(BatteryRecord.self, from: JSONEncoder().encode(record))
        #expect(BatteryUse(stored).detail == use.detail)
    }

    /// The open stretch is kept between launches as well: a damaged count in it (below 0, photos at `Int.max`) counts
    /// nothing more, and nothing overflows while the analysis goes on.
    @Test func aDamagedTrackerCountsNothingMoreAndGoesOn() throws {
        var tracker = BatteryStretchTracker()
        _ = tracker.observe(Self.seen(0, completed: 100, Self.device(0.8)))
        _ = tracker.observe(Self.seen(1, completed: 100, Self.device(0.8)))
        var stored = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(tracker)) as? [String: Any])
        var open = try #require(stored["open"] as? [String: Any])
        #expect(open["completed"] as? Int == 100)
        open["completed"] = Int.min
        var stretch = try #require(open["stretch"] as? [String: Any])
        stretch["photos"] = Int.max
        open["stretch"] = stretch
        stored["open"] = open
        var damaged = try JSONDecoder().decode(BatteryStretchTracker.self, from: JSONSerialization.data(withJSONObject: stored))
        #expect(damaged.open?.completed == Int.min && damaged.open?.stretch.photos == Int.max)
        #expect(damaged.observe(Self.seen(2, completed: 150, Self.device(0.8))).isEmpty)
        #expect(damaged.observe(Self.seen(3, completed: 200, Self.device(0.8))).isEmpty)
        let ended = damaged.observe(Self.seen(4, analysing: false, completed: 200, Self.device(0.79)))
        #expect(ended.map(\.photos) == [Int.max])
    }
}
