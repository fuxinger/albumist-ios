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

    /// 8,000 MB of addresses: `web` of them WebKit's in one piece from the start, `eaten` malloc's after it.
    private static func space(web: Int = 0, eaten: Int = 0) -> AddressSpace {
        let mb = UInt64(1_048_576), start = 4_000 * mb
        let regions = [AddressSpace.Region(start: start, size: UInt64(web) * mb, tag: 63),
                       .init(start: start + UInt64(web) * mb, size: UInt64(eaten) * mb, tag: 1)]
        return AddressSpace(regions.filter { $0.size > 0 }, in: start..<(start + 8_000 * mb))
    }

    /// An iPhone whose memory the test decides.
    private final class Iphone: Sendable {
        let memory = Locked<OwnerMemory?>(OwnerMemory(used: 300, left: 2_800, space: OwnerMemoryTests.space()))
        let glance = Locked<OwnerMemory.Glance?>(.init(used: 300 << 20, addresses: 1_000 << 20))
        let kept = Locked<OwnerMemoryLog?>(nil)
        /// What malloc gives back when it is asked.
        let relief = Locked<AddressSpace?>(nil)
        let asked = Locked(0)

        func watch(_ log: OwnerMemoryLog = .init(), looksEvery: Duration = .zero, keepsEvery: Duration = .zero, launched: Date = OwnerMemoryTests.launched,
                   build: String = "134") -> OwnerMemoryWatch {
            OwnerMemoryWatch(log, launched: launched, build: build, looksEvery: looksEvery, keepsEvery: keepsEvery, read: {
                self.asked.withLock { $0 += 1 }
                return self.memory.withLock { $0 }
            }, glance: { self.glance.withLock { $0 } }, relieve: {
                if let space = self.relief.withLock({ $0 }) { self.memory.withLock { $0?.space = space } }
            }, keep: { log in self.kept.withLock { $0 = log } })
        }

        func has(_ used: Int, left: Int? = 2_800, space: AddressSpace? = OwnerMemoryTests.space()) {
            memory.withLock { $0 = OwnerMemory(used: used, left: left, space: space) }
        }

        func takes(_ used: Int, _ addresses: Int) { glance.withLock { $0?.used += used << 20; $0?.addresses += addresses << 20 } }
    }

    @Test func littleMemoryOrNoRoomIsShort() {
        #expect(!OwnerMemory(used: 900, left: OwnerMemory.leastLeft).isShort)
        #expect(OwnerMemory(used: 900, left: OwnerMemory.leastLeft - 1).isShort)
        // Of the 10 MB that Build 133 did not get, `left` said nothing: there was memory, only no place for it.
        #expect(!OwnerMemory(used: 900, left: 2_400, space: Self.space(web: 7_488)).isShort)
        #expect(OwnerMemory(used: 900, left: 2_400, space: Self.space(web: 7_489)).isShort)
        // The simulator sets no limit.
        #expect(!OwnerMemory(used: 9_000).isShort)
    }

    @Test func eachPartSaysWhatItTookAndLeft() {
        var log = OwnerMemoryLog()
        log.begins("pictures", .init(used: 377, left: 2_700, space: Self.space(web: 1_800)), at: Self.at(60), launched: Self.launched, build: "133")
        for _ in 0..<212 { log.asked("text", .init(used: 5, addresses: 5), .init(used: 5, addresses: 5 + (10 << 20)), in: "pictures") }
        log.asked("eyes", .init(used: 9 << 20, addresses: 9), .init(used: 5 << 20, addresses: 9), in: "pictures")
        log.sees(.init(used: 812, left: 2_265, space: Self.space(web: 1_800, eaten: 2_120)), at: Self.at(100), in: "pictures")
        log.sees(.init(used: 690, left: 2_387, space: Self.space(web: 1_800, eaten: 2_120)), at: Self.at(272), in: "pictures", ends: true)
        log.begins("edits", .init(used: 690, left: 2_387), at: Self.at(272), launched: Self.launched, build: "133")
        log.sees(.init(used: 700, left: 2_300), at: Self.at(300), in: "edits", isShort: true)
        let start = "self-test memory, start 2026-12-28T18:12:59Z build 133, addresses free 6200 MB, largest piece 6200, 1 regions; most: JavaScript 1800: "
        let parts = "pictures 212 s, 377 to 690 MB, at most 812, left at least 2265, addresses free -2120 MB, largest piece -2120; malloc +2120, "
            + "asked text 212 times +0 MB, addresses +2120, asked eyes 1 times -4 MB, addresses +0 | "
            + "edits 28 s, 690 to 700 MB, at most 700, left at least 2300, memory ran short"
        #expect(log.lines(running: Self.launched) == ["\(start)\(parts) (runs)"])
        // The next start of the app: that part never ended, the app ended in it.
        #expect(log.lines(running: Self.at(630)) == ["\(start)\(parts) (the app ended here)"])
        // Who had which address is kept only while a part runs: it would be most of the log.
        #expect(log.starts[0].parts.allSatisfy { $0.space == nil })
        // A part that is over, or was never there, hears nothing more.
        var same = log
        same.sees(.init(used: 9_000), at: Self.at(400), in: "pictures")
        same.sees(.init(used: 9_000), at: Self.at(400), in: "films")
        same.asked("text", .init(used: 0, addresses: 0), .init(used: 1, addresses: 1), in: "pictures")
        #expect(same == log)
    }

    /// Each question to Apple is asked once, answered or not, and only what a part asks is written down.
    @Test func whatAQuestionKeepsIsWrittenDown() async throws {
        struct Refused: Error {}
        let iphone = Iphone(), watch = iphone.watch()
        #expect(await watch.measures("text") { iphone.takes(50, 50); return 7 } == 7)
        watch.enters("pass pictures")
        for _ in 0..<3 { await watch.measures("text") { iphone.takes(1, 12) } }
        await #expect(throws: Refused.self) { try await watch.measures("codes") { iphone.takes(0, 2); throw Refused() } }
        // It is kept with the next look, so a crash after it does not take it along.
        _ = watch.isShort()
        let left = try #require(iphone.kept.withLock { $0 })
        #expect(left.starts.last?.parts.last?.asked == [.init(what: "text", times: 3, used: 3 << 20, addresses: 36 << 20),
                                                        .init(what: "codes", times: 1, used: 0, addresses: 2 << 20)])
        iphone.glance.withLock { $0 = nil }
        #expect(await watch.measures("text") { 8 } == 8)
        #expect(watch.lines[0].contains("asked text 3 times +3 MB, addresses +36"))
    }

    @Test func onlyTheLastStartsAndPartsStay() {
        var log = OwnerMemoryLog()
        for start in 0..<5 {
            for part in 0..<100 { log.begins("part \(part)", .init(used: part), at: Self.at(0), launched: Self.at(Double(start)), build: "\(start)") }
        }
        #expect(log.starts.map(\.build) == ["2", "3", "4"])
        #expect(log.starts.allSatisfy { $0.parts.count == OwnerMemoryLog.partsKept && $0.parts.last?.name == "part 99" })
        #expect(log.lines(running: Self.at(4)).allSatisfy { $0.contains("build") && $0.contains(": part 20 0 s") })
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

    /// Photos read large leave empty pieces behind that malloc keeps (Mac run 52378533526): it is asked for them before anything stops, and after each part.
    @Test func whatMallocKeepsComesBackFirst() {
        let iphone = Iphone(), watch = iphone.watch()
        watch.enters("pass pictures")
        iphone.has(900, space: Self.space(web: 1_800, eaten: 5_900))
        iphone.relief.withLock { $0 = Self.space(web: 1_800, eaten: 5_100) }
        #expect(!watch.isShort(), "300 MB are too little, 1100 are enough")
        iphone.has(900, space: Self.space(web: 1_800, eaten: 5_600))
        watch.enters("pass edits")
        #expect(watch.lines[0].contains("; malloc +5100, JavaScript +1800, malloc gave back 1300 MB | pass edits"), "\(watch.lines)")
        // Nothing comes back any more: now it is short.
        iphone.relief.withLock { $0 = nil }
        iphone.has(900, space: Self.space(web: 1_800, eaten: 5_900))
        #expect(watch.isShort() && watch.lines[0].contains("malloc gave back 0 MB, memory ran short"), "\(watch.lines)")
        watch.ends()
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
        work.halts = { watch.isShort() ? .room : nil }
        surroundings.diagnosis = ["one", "\(OwnerMemoryLog.mark), of before"]
        surroundings.memory = { watch.lines }
        let looked = Locked(0)
        surroundings.pictures = .init(shown: [.init(photo: AssetID("a"), suggestion: AlbumistID("b"), place: .cover)], kept: .init(build: "1"), seconds: 60,
                                      look: { _ in looked.withLock { $0 += 1 }; return nil }, keep: { _ in })
        let report = try await work.run(surroundings) { stage, _ in watch.enters("pass \(stage.rawValue)") }
        watch.ends()
        #expect(looked.withLock { $0 } == 0)
        for code in [OwnerChecks.detectedNow, OwnerPicture.Rule.kind.rawValue] {
            #expect(report.checks.first { $0.code == code }.map { $0.count == nil && $0.why == "stopped: memory ran short" } == true, "\(code)")
        }
        #expect(report.library.assets.count == world.assets.count)
        let memory = report.diagnosis.filter { $0.hasPrefix(OwnerMemoryLog.mark) }
        #expect(report.diagnosis.contains("one") && memory.count == 1, "\(report.diagnosis)")
        #expect(memory.first?.contains("memory ran short") == true && memory.first?.contains("pass pictures") == true, "\(memory)")
    }
}
