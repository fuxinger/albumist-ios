import Foundation
import Testing
@testable import AlbumistOwnerWidget

/// What the movement test of the window widget remembers from tap to tap, and what it says under the bars (A213, E30-181).
struct WidgetTapRecordTests {
    static let start = Date(timeIntervalSince1970: 1_798_000_000)
    static let fine = WidgetTapRecord.Conditions(reducesMotion: false, savesPower: false, system: "27.2")

    /// A record of one process, after `change`.
    static func record(_ change: (inout WidgetTapRecord) -> Void = { _ in }) -> WidgetTapRecord {
        var record = WidgetTapRecord()
        record.processStarted()
        change(&record)
        return record
    }

    @Test func aTapOpensAndTheNextOneCloses() {
        let record = Self.record { $0.tapped(.window, open: true, at: Self.start) }
        #expect(record.window.isOpen && record.window.taps == 1)
        #expect(record.bars == .init(), "each widget has a tap of its own")
        var next = record
        next.tapped(.window, open: false, at: Self.start + 3)
        #expect(!next.window.isOpen && next.window.taps == 2)
    }

    /// Two quick taps on the same picture promise the same: the shade does not turn round on its way.
    @Test func aSecondTapOnTheSamePictureChangesNothing() {
        let once = Self.record { $0.tapped(.bars, open: true, at: Self.start) }
        var twice = once
        twice.tapped(.bars, open: true, at: Self.start + 0.2)
        #expect(twice == once)
    }

    @Test func theTimeRunsFromTheTapToTheLastPicture() {
        let record = Self.record {
            $0.tapped(.window, open: true, at: Self.start)
            $0.loading(.window, memory: nil)
            $0.drew(.window, at: Self.start + 0.1)
            $0.drew(.window, at: Self.start + 0.345)
        }
        #expect(WidgetTapRecord.told(record.window.seconds) == "0,35 s" || WidgetTapRecord.told(record.window.seconds) == "0,34 s")
        #expect(!record.window.isLoading)
    }

    /// iOS draws a widget anew for other reasons too, an hour after the tap, or with a clock that was set back.
    @Test(arguments: [3_600, -5.0])
    func aPictureForAnotherReasonIsNoTime(_ later: Double) {
        let record = Self.record {
            $0.tapped(.window, open: true, at: Self.start)
            $0.drew(.window, at: Self.start + 0.2)
            $0.drew(.window, at: Self.start + later)
        }
        #expect(WidgetTapRecord.told(record.window.seconds) == "0,20 s")
        #expect(Self.record { $0.drew(.bars, at: Self.start) }.bars.seconds == nil, "drawn without any tap")
    }

    /// A new tap forgets the time of the one before: an old number never stands for a tap that was not drawn.
    @Test func aNewTapHasNoTimeYet() {
        let record = Self.record {
            $0.tapped(.window, open: true, at: Self.start)
            $0.drew(.window, at: Self.start + 0.2)
            $0.tapped(.window, open: false, at: Self.start + 3)
        }
        #expect(record.window.seconds == nil)
    }

    /// As iOS does it, four times: the lines are written before the bars are drawn, so they show the time of the tap before. The first proof on a
    /// Mac (run 52252340536) showed "–" after every tap, because the tap had just forgotten that time.
    @Test func theBarsShowTheTimeOfTheTapBefore() {
        var record = Self.record(), told: [String] = []
        for tap in 1...4 {
            let start = Self.start + 5 * Double(tap)
            record.tapped(.bars, open: tap % 2 == 1, at: start)
            record.loading(.bars, memory: nil)
            told.append(record.lines(Self.fine)[0])
            record.drew(.bars, at: start + 0.1 * Double(tap))
        }
        let bars = told.map { $0.split(separator: " · ")[1] }
        #expect(bars == ["Balken –, 1 Tipps", "Balken 0,10 s, 2 Tipps", "Balken 0,20 s, 3 Tipps", "Balken 0,30 s, 4 Tipps"])
        #expect(record.lines(Self.fine)[0].hasSuffix("Balken 0,40 s, 4 Tipps"), "loaded again without a tap: its own time")
    }

    /// A tap whose picture never came leaves no time behind, neither for itself nor the one of the tap before it.
    @Test func aTapThatWasNeverDrawnHasNoTime() {
        let record = Self.record {
            $0.tapped(.bars, open: true, at: Self.start)
            $0.drew(.bars, at: Self.start + 0.2)
            $0.tapped(.bars, open: false, at: Self.start + 3)
            $0.tapped(.bars, open: true, at: Self.start + 6)
        }
        #expect(record.lines(Self.fine)[0].hasSuffix("Balken –, 3 Tipps"))
    }

    @Test func aProcessThatEndedWhileLoadingIsCounted() {
        var record = Self.record {
            $0.loading(.window, memory: nil)
            $0.loading(.bars, memory: nil)
            $0.drew(.bars, at: Self.start)
        }
        record.processStarted()
        #expect((record.starts, record.brokenOff) == (2, 1))
        record.processStarted()
        #expect((record.starts, record.brokenOff) == (3, 1), "an ordinary end is no break")
    }

    /// Both widgets broken off at once, and a file that says nothing.
    @Test func bothAtOnceAndAnEmptyFile() throws {
        var record = Self.record {
            $0.loading(.window, memory: nil)
            $0.loading(.bars, memory: nil)
        }
        record.processStarted()
        #expect(record.brokenOff == 2)
        #expect((try? JSONDecoder().decode(WidgetTapRecord.self, from: Data())) == nil)
        #expect(try JSONDecoder().decode(WidgetTapRecord.self, from: JSONEncoder().encode(record)) == record)
    }

    @Test func theHighestMemoryStays() {
        let record = Self.record {
            $0.loading(.window, memory: .init(highest: 21, limit: 30))
            $0.loading(.window, memory: .init(highest: 14, limit: nil))
        }
        #expect(record.highest == 21 && record.limit == 30 && record.window.loads == 2)
    }

    @Test func whatStandsUnderTheBars() {
        #expect(Self.record().lines(Self.fine) == [
            "Fenster –, 0 Tipps · Balken –, 0 Tipps",
            "Speicher höchstens 0 MB · 0 mal geladen, 1 Starts, 0 abgebrochen",
            "Bewegung reduzieren aus · Stromsparen aus · iOS 27.2",
        ])
        let record = Self.record {
            $0.tapped(.window, open: true, at: Self.start)
            $0.loading(.window, memory: .init(highest: 18, limit: 30))
            $0.drew(.window, at: Self.start + 1.25)
        }
        #expect(Array(record.lines(Self.fine).prefix(2)) == [
            "Fenster 1,25 s, 1 Tipps · Balken –, 0 Tipps",
            "Speicher höchstens 18 von 30 MB · 1 mal geladen, 1 Starts, 0 abgebrochen",
        ])
    }

    /// With one of the two settings on iOS moves nothing, and the recording would answer the wrong question.
    @Test(arguments: [(true, false, "Bewegung reduzieren ist an: So zählt der Test nicht"), (false, true, "Stromsparen ist an: So zählt der Test nicht"),
                      (true, true, "Bewegung reduzieren und Stromsparen ist an: So zählt der Test nicht")])
    func aSettingThatStopsEveryMovementIsNamed(_ reducesMotion: Bool, _ savesPower: Bool, _ warning: String) {
        let conditions = WidgetTapRecord.Conditions(reducesMotion: reducesMotion, savesPower: savesPower, system: "27.2")
        #expect(WidgetTapRecord.warning(conditions) == warning)
        #expect(Self.record().lines(conditions).last == warning)
        #expect(WidgetTapRecord.warning(Self.fine) == nil)
    }
}
