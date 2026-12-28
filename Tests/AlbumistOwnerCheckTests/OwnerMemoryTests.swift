import Foundation
import Testing
import AlbumistCore
import AlbumistEngine
@testable import AlbumistOwnerCheck

/// What the big self-test writes down of the memory, and when it stops for want of it (the crash of Build 133, 28.12.2026, 19:23).
@Suite("Owner memory")
struct OwnerMemoryTests {
    private static let launched = Date(timeIntervalSince1970: 1_798_481_579)

    private static func at(_ seconds: Double) -> Date { launched.addingTimeInterval(seconds) }

    /// An iPhone whose memory the test decides.
    private final class Iphone: Sendable {
        let memory = Locked<OwnerMemory?>(OwnerMemory(used: 300, left: 2_800, addresses: 1_000))
        let kept = Locked<OwnerMemoryLog?>(nil)
        let asked = Locked(0)

        func watch(_ log: OwnerMemoryLog = .init(), looksEvery: Duration = .zero, keepsEvery: Duration = .zero, launched: Date = OwnerMemoryTests.launched,
                   build: String = "134") -> OwnerMemoryWatch {
            OwnerMemoryWatch(log, launched: launched, build: build, looksEvery: looksEvery, keepsEvery: keepsEvery, read: {
                self.asked.withLock { $0 += 1 }
                return self.memory.withLock { $0 }
            }, keep: { log in self.kept.withLock { $0 = log } })
        }

        func has(_ used: Int, left: Int? = 2_800, addresses: Int? = 1_000, hasRoom: Bool = true) {
            memory.withLock { $0 = OwnerMemory(used: used, left: left, addresses: addresses, hasRoom: hasRoom) }
        }
    }

    @Test func littleMemoryOrNoRoomIsShort() {
        #expect(!OwnerMemory(used: 900, left: OwnerMemory.leastLeft).isShort)
        #expect(OwnerMemory(used: 900, left: OwnerMemory.leastLeft - 1).isShort)
        // Of the 10 MB that Build 133 did not get, `left` said nothing: there was memory, only no place for it.
        #expect(OwnerMemory(used: 900, left: 2_400, hasRoom: false).isShort)
        // The simulator sets no limit.
        #expect(!OwnerMemory(used: 9_000).isShort)
    }

    @Test func eachPartSaysWhatItTookAndLeft() {
        var log = OwnerMemoryLog()
        log.begins("pictures", .init(used: 377, left: 2_700, addresses: 1_000), at: Self.at(60), launched: Self.launched, build: "133")
        log.sees(.init(used: 812, left: 2_265, addresses: 1_900), at: Self.at(100), in: "pictures")
        log.sees(.init(used: 690, left: 2_387, addresses: 1_310), at: Self.at(272), in: "pictures", ends: true)
        log.begins("edits", .init(used: 690, left: 2_387, addresses: 1_310), at: Self.at(272), launched: Self.launched, build: "133")
        log.sees(.init(used: 700, left: 2_300, addresses: 7_300, hasRoom: false), at: Self.at(300), in: "edits", isShort: true)
        let parts = "pictures 212 s, 377 to 690 MB, at most 812, left at least 2265, addresses +310 MB; "
            + "edits 28 s, 690 to 700 MB, at most 700, left at least 2300, addresses +5990 MB, no large piece free, memory ran short"
        #expect(log.lines(running: Self.launched) == ["self-test memory, start 2026-12-28T18:12:59Z build 133: \(parts) (runs)"])
        // The next start of the app: that part never ended, the app ended in it.
        #expect(log.lines(running: Self.at(630)) == ["self-test memory, start 2026-12-28T18:12:59Z build 133: \(parts) (the app ended here)"])
        // A part that is over, or was never there, hears nothing more.
        var same = log
        same.sees(.init(used: 9_000), at: Self.at(400), in: "pictures")
        same.sees(.init(used: 9_000), at: Self.at(400), in: "films")
        #expect(same == log)
    }

    @Test func onlyTheLastStartsAndPartsStay() {
        var log = OwnerMemoryLog()
        for start in 0..<5 {
            for part in 0..<50 { log.begins("part \(part)", .init(used: part), at: Self.at(0), launched: Self.at(Double(start)), build: "\(start)") }
        }
        #expect(log.starts.map(\.build) == ["2", "3", "4"])
        #expect(log.starts.allSatisfy { $0.parts.count == OwnerMemoryLog.partsKept && $0.parts.last?.name == "part 49" })
    }

    /// Kept at once, or a crash would take it along; and read again after the crash.
    @Test func whatACrashLeavesIsThereAtTheNextStart() throws {
        let iphone = Iphone(), watch = iphone.watch()
        #expect(!watch.isShort() && iphone.kept.withLock { $0 } == nil, "nothing runs: nothing is written down")
        watch.enters("pass pictures")
        iphone.has(1_400)
        #expect(!watch.isShort())
        watch.enters("pass edits")
        iphone.has(1_900)
        #expect(!watch.isShort())
        let left = try #require(iphone.kept.withLock { $0 }), data = try JSONEncoder().encode(left)
        let next = iphone.watch(try JSONDecoder().decode(OwnerMemoryLog.self, from: data), launched: Self.at(900), build: "135")
        #expect(next.lines.count == 1 && next.lines[0].contains("pass pictures 0 s, 300 to 1400 MB, at most 1400")
                && next.lines[0].hasSuffix("(the app ended here)") && next.lines[0].contains("pass edits 0 s, 1400 to 1900 MB"), "\(next.lines)")
        next.enters("pass begins")
        next.ends()
        #expect(next.lines.count == 2 && next.lines[1].contains("build 135") && !next.lines[1].contains("(runs)"))
    }

    /// Short once, it stays so for the rest of the pass, though the memory comes back when something was given up; the next pass begins anew.
    @Test func shortStaysShortUntilTheEnd() {
        let iphone = Iphone(), watch = iphone.watch()
        watch.enters("pass detection")
        iphone.has(2_700, left: 400)
        #expect(watch.isShort())
        iphone.has(500)
        #expect(watch.isShort())
        watch.enters("pass edits")
        #expect(watch.isShort())
        watch.ends()
        watch.enters("pass begins")
        #expect(!watch.isShort())
        // iOS warned: it knows better than the numbers.
        watch.warned()
        #expect(watch.isShort() && watch.lines[0].contains("memory ran short"))
    }

    /// The checks ask at each photo; the iPhone is asked, and the log written, only now and then.
    @Test func theIphoneIsNotAskedAllTheTime() {
        let iphone = Iphone(), watch = iphone.watch(looksEvery: .seconds(60), keepsEvery: .seconds(60))
        watch.enters("pass detection")
        for _ in 0..<10_000 { _ = watch.isShort() }
        for _ in 0..<10_000 { watch.enters("pass detection") }
        #expect(iphone.asked.withLock { $0 } == 2)
        // It does not answer: nothing is said of it, and nothing stops.
        let silent = Iphone()
        silent.memory.withLock { $0 = nil }
        let other = silent.watch()
        other.enters("pass detection")
        #expect(!other.isShort() && other.lines.isEmpty)
        other.warned()
        other.ends()
    }

    /// The pass itself: with little memory what takes long and much is left out, the report comes all the same and says why.
    @Test func aPassWithLittleMemoryStopsByItself() async throws {
        let world = try await OwnerCheckWorld(), iphone = Iphone(), watch = iphone.watch()
        iphone.has(3_000, left: 300)
        var work = world.work, surroundings = world.surroundings()
        work.tooHot = { watch.isShort() }
        surroundings.diagnosis = ["one", "\(OwnerMemoryLog.mark), of before"]
        surroundings.memory = { watch.lines }
        let looked = Locked(0)
        surroundings.pictures = .init(shown: [.init(photo: AssetID("a"), suggestion: AlbumistID("b"), place: .cover)], kept: .init(build: "1"), seconds: 60,
                                      look: { _ in looked.withLock { $0 += 1 }; return nil }, keep: { _ in })
        let report = try await work.run(surroundings) { stage, _ in watch.enters("pass \(stage.rawValue)") }
        watch.ends()
        #expect(report.checks.contains { $0.code == OwnerChecks.detectedNow && $0.count == nil } && looked.withLock { $0 } == 0)
        #expect(report.library.assets.count == world.assets.count)
        let memory = report.diagnosis.filter { $0.hasPrefix(OwnerMemoryLog.mark) }
        #expect(report.diagnosis.contains("one") && memory.count == 1, "\(report.diagnosis)")
        #expect(memory.first?.contains("memory ran short") == true && memory.first?.contains("pass pictures") == true, "\(memory)")
    }
}
