import Foundation
import Testing
import AlbumistCore
import AlbumistTestSupport

/// What the diagnostic report says of the overnight runs (Z491).
@Suite("The overnight runs in the diagnostic report")
struct NightRunLogTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static func stamp(_ date: Date) -> String { "t+\(Int(date.timeIntervalSince(start)))" }

    @Test func aRunSaysHowLongItHadAndWhatItLeftOpen() {
        var log = NightRunLog()
        #expect(log.lines(stamp: Self.stamp) == ["night runs none"])
        log.begin(at: Self.start)
        // Two passes in one night: the lookups add up, what is open is the last one's.
        log.pass(lookups: 300, throttled: true, open: 3_400, askedInVain: 2_900, stopped: nil)
        log.pass(lookups: 12, throttled: false, open: 3_347, askedInVain: 2_980, stopped: nil)
        log.end(at: Self.start.addingTimeInterval(14 * 60), succeeded: true, heldByPause: false, device: "heat nominal")
        #expect(log.lines(stamp: Self.stamp) == [
            "night runs 1",
            "night run t+0, 14 min, finished, lookups 312, throttled false, towns open 3347, of them asked in vain 2980, heat nominal",
        ])
    }

    /// Each way a night can end is told from the others: that is what the report could not say.
    @Test func everyEndIsTold() {
        func outcome(_ change: (inout NightRunLog) -> Void, succeeded: Bool, held: Bool = false) -> String? {
            var log = NightRunLog()
            log.begin(at: Self.start)
            change(&log)
            log.end(at: Self.start.addingTimeInterval(40), succeeded: succeeded, heldByPause: held, device: "-")
            return log.runs.last?.outcome
        }
        let pass = { (stopped: String?) in { (log: inout NightRunLog) in
            log.pass(lookups: 1, throttled: false, open: 5, askedInVain: 0, stopped: stopped)
        } }
        #expect(outcome(pass(nil), succeeded: true) == "finished")
        #expect(outcome({ _ in }, succeeded: true, held: true) == "held by the user's Pause")
        #expect(outcome(pass("thermal"), succeeded: false) == "stopped thermal")
        #expect(outcome(pass(nil), succeeded: false) == "cut off")
        #expect(outcome({ _ in }, succeeded: false) == "not started or cut off")
        // iOS ended the app during the run: it never came to its end.
        var log = NightRunLog()
        log.begin(at: Self.start)
        #expect(log.lines(stamp: Self.stamp).last == "night run t+0, no end, lookups 0, throttled false, towns open ?, "
            + "of them asked in vain ?, -")
        // The next night does not finish the one before.
        log.begin(at: Self.start.addingTimeInterval(86_400))
        log.end(at: Self.start.addingTimeInterval(86_440), succeeded: true, heldByPause: false, device: "-")
        #expect(log.runs.map { $0.ended == nil } == [true, false])
        #expect(log.lines(stamp: Self.stamp)[1].hasPrefix("night run t+86400, 40 s, finished"))
    }

    /// A pass of a run in the app, or of a night that has ended, changes nothing.
    @Test func onlyTheNightInProgressTakesCounts() {
        var log = NightRunLog()
        log.pass(lookups: 9, throttled: false, open: 9, askedInVain: 9, stopped: nil)
        log.end(at: Self.start, succeeded: true, heldByPause: false, device: "-")
        #expect(log.runs.isEmpty)
        log.begin(at: Self.start)
        log.end(at: Self.start, succeeded: true, heldByPause: false, device: "-")
        let before = log
        log.pass(lookups: 9, throttled: false, open: 9, askedInVain: 9, stopped: nil)
        #expect(log == before)
    }

    @Test func theNewestNightsAreKeptAcrossLaunches() throws {
        var log = NightRunLog()
        for night in 0..<12 {
            log.begin(at: Self.start.addingTimeInterval(Double(night) * 86_400))
            log.end(at: Self.start.addingTimeInterval(Double(night) * 86_400 + 90), succeeded: true, heldByPause: false, device: "-")
        }
        #expect(log.count == 12 && log.runs.count == NightRunLog.kept)
        #expect(try JSONDecoder().decode(NightRunLog.self, from: JSONEncoder().encode(log)) == log)
        let lines = log.lines(stamp: Self.stamp)
        #expect(lines.count == NightRunLog.kept + 1 && lines[0] == "night runs 12" && lines[1].hasPrefix("night run t+950400"))
    }

    /// The app writes the log where a night begins, passes and ends, and the report prints it. Nothing about photos or places.
    @Test func theAppKeepsTheLog() throws {
        let model = AppSource.code(try AppSource.read("App/Albumist/Model/AppModel.swift"))
        let night = try #require(AppSource.body(of: "func runBackgroundRefinement() async -> Bool", in: model))
        let begin = try #require(night.range(of: "NightRunStore.begin()"))
        let run = try #require(night.range(of: "await refine()"))
        let end = try #require(night.range(of: "NightRunStore.end(succeeded: succeeded, heldByPause: refinementHeldByPause)"))
        #expect(begin.upperBound < run.lowerBound && run.upperBound < end.lowerBound)
        let pass = try #require(AppSource.body(of: "private func refinePass(", in: model))
        #expect(pass.contains("NightRunStore.pass(ended)"))
        #expect(model.components(separatedBy: "NightRunStore.pass(").count == 2, "a run in the app counts as a night")
        #expect(try #require(AppSource.body(of: "func diagnosticReport(", in: model)).contains("lines += NightRunStore.reportLines()"))
        let work = AppSource.code(try AppSource.read("App/Albumist/Platform/BackgroundWork.swift"))
        let submit = try #require(AppSource.body(of: "private static func submitRefinement()", in: work))
        #expect(submit.contains("NightRunStore.asked(refusal: nil)") && submit.contains("NightRunStore.asked(refusal: String(describing: error))"))
    }
}
