import Foundation
import Testing
import AlbumistEngine

/// When Albumist looks at what changed in Photos (Z836).
@Suite("Catching up with Photos")
struct CatchUpPaceTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// Changes at `seconds`: when the check begins, or nil if each change began the wait anew until the last.
    private func begins(_ seconds: [TimeInterval], lastRun: TimeInterval? = nil) -> TimeInterval? {
        var pace = CatchUpPace(), due: TimeInterval?
        for second in seconds {
            if let due, due <= second { return due }
            due = second + pace.wait(at: start.addingTimeInterval(second), lastRun: lastRun.map(start.addingTimeInterval))
        }
        return due
    }

    @Test func severalChangesInARowStartOneCheck() {
        #expect(begins([0]) == 3)
        #expect(begins([0, 1, 2.5]) == 5.5)
        // A run ended a moment ago: 20 s after it at the earliest.
        #expect(begins([0, 1], lastRun: -5) == 15)
        #expect(begins([0], lastRun: -100) == 3)
    }

    /// iCloud brings a photo every two seconds for an hour: the check begins after a minute, not after the last.
    @Test func changesWithoutEndDoNotHoldItOff() throws {
        let stream = stride(from: 0.0, through: 3_600, by: 2).map { $0 }
        #expect(try #require(begins(stream)) <= CatchUpPace.longest + 2)
        #expect(try #require(begins(stream, lastRun: -1)) <= CatchUpPace.longest + 2)
    }

    /// After a check a new row begins; a run that ended just now still gets its gap; a clock set back holds nothing off.
    @Test func eachCheckBeginsANewRow() {
        var pace = CatchUpPace()
        _ = pace.wait(at: start, lastRun: nil)
        #expect(pace.wait(at: start.addingTimeInterval(59), lastRun: nil) == 1)
        #expect(pace.wait(at: start.addingTimeInterval(70), lastRun: nil) == 0)
        #expect(pace.wait(at: start.addingTimeInterval(70), lastRun: start.addingTimeInterval(65)) == 15)
        pace.ended()
        #expect(pace.wait(at: start.addingTimeInterval(80), lastRun: nil) == 3)
        #expect(pace.wait(at: start.addingTimeInterval(-3_600), lastRun: start) == 20)
        #expect(pace.wait(at: start.addingTimeInterval(-3_590), lastRun: nil) == 3)
    }

    /// The app waits by it alone.
    @Test func theAppWaitsByIt() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "App/Albumist/Platform/LibraryChangeWatcher.swift")
        let watcher = try String(contentsOf: file, encoding: .utf8)
        #expect(watcher.contains("let delay = pace.wait(at: Date(), lastRun: model.analysis.lastRun)") && watcher.contains("pace.ended()"))
        #expect(!watcher.contains("minimumGap"))
    }
}
