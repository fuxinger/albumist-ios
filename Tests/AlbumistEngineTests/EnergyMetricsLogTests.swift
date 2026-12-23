import Foundation
import Testing
@testable import AlbumistEngine

/// MetricKit for the diagnostic report (owner, 19.11.2026: battery use of the analysis): iOS
/// sends a day's CPU and GPU time and the hangs at most once a day; the app keeps their numbers
/// (`EnergyMetricsLog`) and the report shows them. Only numbers, nothing about the photos.
@Suite("MetricKit numbers for the report")
struct EnergyMetricsLogTests {
    static let day0 = Date(timeIntervalSince1970: 1_800_000_000)

    static func day(_ index: Int, cpu: Double? = 600, gpu: Double? = 30, hangs: Int? = 0,
                    exits: [String: Int] = [:]) -> EnergyMetricsLog.Day {
        var day = EnergyMetricsLog.Day(begin: day0.addingTimeInterval(Double(index) * 86_400),
                                       end: day0.addingTimeInterval(Double(index + 1) * 86_400))
        day.build = "37"
        day.cpuSeconds = cpu
        day.gpuSeconds = gpu
        day.foregroundSeconds = 1_800
        day.backgroundSeconds = 900
        day.hangBuckets = hangs.map { [EnergyMetricsLog.HangBucket(upTo: 1, count: $0)] }
        day.backgroundExits = exits
        return day
    }

    static func diagnostics(_ index: Int, hangs: [Double] = [], cpuExceptions: [Double] = [], crashes: Int = 0)
        -> EnergyMetricsLog.Diagnostics {
        EnergyMetricsLog.Diagnostics(begin: day0.addingTimeInterval(Double(index) * 86_400),
                                     end: day0.addingTimeInterval(Double(index + 1) * 86_400),
                                     hangSeconds: hangs, cpuExceptionSeconds: cpuExceptions, crashes: crashes,
                                     diskWriteExceptions: 0)
    }

    @Test func keepsTheNewestSevenDaysOnceEach() {
        var log = EnergyMetricsLog()
        for index in [3, 1, 2, 0, 4, 5, 6, 7, 8] { log.add(Self.day(index)) }
        // The same day delivered again (`pastPayloads` at launch) is not kept twice.
        log.add(Self.day(8, cpu: 700))
        #expect(log.days.count == 7)
        #expect(log.days.first?.begin == Self.day(2).begin)
        #expect(log.days.last?.begin == Self.day(8).begin)
        #expect(log.days.last?.cpuSeconds == 700)
    }

    /// Second review: iOS can send several payloads for the same day; a field one of them lacks
    /// never wipes what another said.
    @Test func aSecondPayloadOfTheSameDayKeepsWhatTheFirstSaid() {
        var log = EnergyMetricsLog()
        log.add(Self.day(0, cpu: 600, gpu: 30, hangs: 1, exits: ["watchdog": 1]))
        var later = Self.day(0, cpu: 700, gpu: nil, hangs: nil, exits: [:])
        later.build = nil
        later.foregroundSeconds = nil
        log.add(later)
        #expect(log.days.count == 1)
        let day = log.days[0]
        #expect(day.cpuSeconds == 700)
        #expect(day.gpuSeconds == 30)
        #expect(day.hangCount == 1)
        #expect(day.build == "37")
        #expect(day.foregroundSeconds == 1_800)
        #expect(day.backgroundExits == ["watchdog": 1])
    }

    /// Second review: the hang count is the sum of the histogram's counts, not its number of
    /// buckets.
    @Test func hangsAreTheSumOfTheBucketCounts() {
        var day = Self.day(0)
        day.hangBuckets = [.init(upTo: 0.5, count: 3), .init(upTo: 2, count: 2)]
        #expect(day.hangCount == 5)
        var log = EnergyMetricsLog()
        log.add(day)
        #expect(log.reportLines[0].contains("hangs 5 (longest up to 2.0 s)"))
    }

    @Test func keepsTheNewestSevenDiagnosticsOnceEach() {
        var log = EnergyMetricsLog()
        for index in 0..<9 { log.add(Self.diagnostics(index, hangs: [1])) }
        log.add(Self.diagnostics(8, hangs: [1, 2]))
        #expect(log.diagnostics.count == 7)
        #expect(log.diagnostics.last?.hangSeconds == [1, 2])
    }

    @Test func withoutDataTheReportSaysWhy() {
        #expect(EnergyMetricsLog().reportLines == ["metrickit no data yet (iOS sends it at most once a day)"])
    }

    @Test func theReportSumsTheDaysAndNamesTheLastOne() {
        var log = EnergyMetricsLog()
        log.add(Self.day(0, cpu: 600, gpu: 30, hangs: 1))
        log.add(Self.day(1, cpu: 1_200, gpu: nil, hangs: 2, exits: ["task timeout": 1]))
        let lines = log.reportLines
        #expect(lines.count == 1)
        let line = lines[0]
        #expect(line.hasPrefix("metrickit 2 days 2027-01-15 – 2027-01-17, build 37"))
        #expect(line.contains("cpu 30.0 min"))
        #expect(line.contains("gpu 0.5 min"))
        #expect(line.contains("on screen 1.0 h, background 0.5 h"))
        #expect(line.contains("hangs 3"))
        #expect(line.contains("background exits task timeout 1"))
        #expect(line.contains("last day cpu 20.0 min"))
    }

    /// S-26 (senior review): an iPhone that runs out of memory while the user looks at the analysis closes the app, and the
    /// report said nothing of it, nor how much memory the app needed or how long it took to open.
    @Test func theAppGoneFromTheScreenItsMemoryAndItsLaunchesAreInTheReport() {
        var log = EnergyMetricsLog(), first = Self.day(0), last = Self.day(1)
        first.foregroundExits = ["memory limit": 2]
        first.peakMemoryMegabytes = 812.4
        first.launchBuckets = [.init(upTo: 0.6, count: 7), .init(upTo: 1.8, count: 1), .init(upTo: 3, count: 0)]
        last.foregroundExits = ["memory limit": 1, "watchdog": 1]
        last.peakMemoryMegabytes = 640
        last.launchBuckets = [.init(upTo: 0.4, count: 2)]
        log.add(first)
        log.add(last)
        #expect(log.reportLines.last == "metrickit on screen: exits memory limit 3, watchdog 1; peak memory 812 MB, last day 640 MB; "
                + "launches 10, half up to 0.6 s, longest up to 1.8 s")
        // A second payload of the day keeps what the first said, the higher peak included.
        log.add(Self.day(1))
        var again = Self.day(1)
        again.foregroundExits = ["watchdog": 1]
        again.peakMemoryMegabytes = 100
        log.add(again)
        #expect(log.days.last?.foregroundExits == last.foregroundExits && log.days.last?.peakMemoryMegabytes == 640)
        #expect(log.days.last?.launchBuckets == last.launchBuckets)
    }

    /// „none“ only where iOS said so; „-“ where it said nothing.
    @Test func whatIOSDidNotSayIsNoZero() {
        var log = EnergyMetricsLog(), day = Self.day(0)
        log.add(day)
        #expect(log.reportLines.count == 1)
        day.peakMemoryMegabytes = 300
        log.add(day)
        #expect(log.reportLines.last == "metrickit on screen: exits -; peak memory 300 MB, last day 300 MB; launches -")
        day.foregroundExits = [:]
        day.launchBuckets = []
        log.add(day)
        #expect(log.reportLines.last == "metrickit on screen: exits none; peak memory 300 MB, last day 300 MB; launches 0")
        // Damaged numbers (Z84) end no report.
        day.foregroundExits = ["memory limit": .max]
        day.peakMemoryMegabytes = .infinity
        day.launchBuckets = [.init(upTo: .nan, count: .max), .init(upTo: 1, count: .max), .init(upTo: 2, count: -1)]
        log.add(day)
        var next = Self.day(1)
        next.foregroundExits = ["memory limit": .max]
        log.add(next)
        #expect(log.reportLines.last?.hasPrefix("metrickit on screen: exits memory limit \(Int.max); peak memory ? MB, last day -; launches") == true)
    }

    /// A log stored before S-26 knows none of it and still reads; else the whole week would be lost with the update.
    @Test func aLogStoredBeforeItReadsBack() throws {
        var log = EnergyMetricsLog(), day = Self.day(0)
        log.add(day)
        let before = try JSONEncoder().encode(log)
        #expect(try #require(String(data: before, encoding: .utf8)).contains("foregroundExits") == false)
        #expect(try JSONDecoder().decode(EnergyMetricsLog.self, from: before) == log)
        day.foregroundExits = ["memory limit": 1]
        day.launchBuckets = [.init(upTo: 1, count: 1)]
        day.peakMemoryMegabytes = 1
        log.add(day)
        #expect(try JSONDecoder().decode(EnergyMetricsLog.self, from: try JSONEncoder().encode(log)) == log)
    }

    @Test func diagnosticsSayHangsWithTheLongestAndCPUExceptions() {
        var log = EnergyMetricsLog()
        log.add(Self.diagnostics(0, hangs: [0.4, 3.42], cpuExceptions: [180]))
        log.add(Self.diagnostics(1, hangs: [1.1], crashes: 1))
        let line = log.reportLines.last ?? ""
        #expect(line == "metrickit diagnostics 2 reports: hangs 3 (longest 3.4 s, together 4.9 s), cpu exceptions 1 (3.0 min cpu), "
                + "crashes 1 (unknown 1), disk write exceptions 0")
    }

    @Test func storedLogReadsBack() throws {
        var log = EnergyMetricsLog()
        log.add(Self.day(0))
        log.add(Self.diagnostics(0, hangs: [2]))
        let data = try JSONEncoder().encode(log)
        #expect(try JSONDecoder().decode(EnergyMetricsLog.self, from: data) == log)
    }

    /// A58 (finding Z14): a crash must show its kind in the report, so a crash at the owner's or a
    /// tester's iPhone can be told apart (exception type and signal, never a call stack).
    @Test func crashesShowTheirKind() {
        var log = EnergyMetricsLog()
        var first = Self.diagnostics(0, crashes: 2)
        first.crashKinds = [EnergyMetricsLog.CrashKind.name(exceptionType: 1, signal: 11),
                            EnergyMetricsLog.CrashKind.name(exceptionType: 10, signal: 6)]
        var second = Self.diagnostics(1, crashes: 1)
        second.crashKinds = [EnergyMetricsLog.CrashKind.name(exceptionType: 1, signal: 11)]
        log.add(first)
        log.add(second)
        let line = log.reportLines.last ?? ""
        #expect(line.hasSuffix("crashes 3 (EXC_BAD_ACCESS SIGSEGV 2, EXC_CRASH SIGABRT 1), disk write exceptions 0"))
    }

    /// A report kept before A58 (crashes, no kinds) beside a new one: its crashes count as
    /// "unknown", so the kinds add up to the crashes (second review of A58, finding 9).
    @Test func crashesOfAReportWithoutKindsCountAsUnknown() {
        var log = EnergyMetricsLog()
        log.add(Self.diagnostics(0, crashes: 1))
        var second = Self.diagnostics(1, crashes: 2)
        second.crashKinds = [EnergyMetricsLog.CrashKind.name(exceptionType: 1, signal: 11),
                             EnergyMetricsLog.CrashKind.name(exceptionType: 1, signal: 11)]
        log.add(second)
        let line = log.reportLines.last ?? ""
        #expect(line.hasSuffix("crashes 3 (EXC_BAD_ACCESS SIGSEGV 2, unknown 1), disk write exceptions 0"), "\(line)")
        // No crashes: no brackets.
        var calm = EnergyMetricsLog()
        calm.add(Self.diagnostics(0, crashes: 0))
        #expect((calm.reportLines.last ?? "").hasSuffix("crashes 0, disk write exceptions 0"))
    }

    /// BEFUNDE Z84: a damaged count in the stored log (2^40 crashes without kinds, `Int.max`) neither
    /// stops the report nor ends the app. The crashes without a kind are counted as "unknown", never
    /// listed one by one (2^40 of them would not fit into memory), and every sum stops at `Int.max`
    /// instead of overflowing (Swift ends the app at an overflow); a negative count adds nothing.
    @Test func aDamagedCountNeitherStopsTheReportNorEndsTheApp() throws {
        let huge = 1 << 40
        var log = EnergyMetricsLog()
        log.add(Self.diagnostics(0, crashes: huge))
        var broken = Self.diagnostics(1, crashes: Int.max)
        broken.diskWriteExceptions = Int.max
        broken.crashKinds = [EnergyMetricsLog.CrashKind.name(exceptionType: 1, signal: 11)]
        log.add(broken)
        var negative = Self.diagnostics(2, crashes: -5)
        negative.diskWriteExceptions = 1
        log.add(negative)
        // A crash MetricKit gave no kind for is stored as "unknown" too: it adds to the crashes without a kind.
        var kindless = Self.diagnostics(3, crashes: 1)
        kindless.crashKinds = [EnergyMetricsLog.CrashKind.name(exceptionType: nil, signal: nil)]
        log.add(kindless)
        var day = Self.day(0, hangs: Int.max, exits: ["watchdog": Int.max])
        day.hangBuckets?.append(.init(upTo: 2, count: Int.max))
        #expect(day.hangCount == Int.max)
        log.add(day)
        log.add(Self.day(1, hangs: 1, exits: ["watchdog": 1]))
        let lines = log.reportLines
        #expect(lines.count == 2)
        #expect(lines[0].contains("hangs \(Int.max) (longest up to 2.0 s)"), "\(lines[0])")
        #expect(lines[0].contains("background exits watchdog \(Int.max)"), "\(lines[0])")
        #expect(lines[1].hasSuffix("crashes \(Int.max) (unknown \(Int.max), EXC_BAD_ACCESS SIGSEGV 1), disk write exceptions \(Int.max)"),
                "\(lines[1])")
        // As the app reads it back from its own storage.
        let stored = """
        {"days":[],"diagnostics":[{"begin":0,"end":86400,"hangSeconds":[],"cpuExceptionSeconds":[],"crashes":\(huge),"diskWriteExceptions":0}]}
        """
        let read = try JSONDecoder().decode(EnergyMetricsLog.self, from: Data(stored.utf8))
        #expect(read.reportLines.last?.contains("crashes \(huge) (unknown \(huge)), disk write exceptions 0") == true)
    }

    @Test func crashKindNames() {
        typealias Kind = EnergyMetricsLog.CrashKind
        #expect(Kind.name(exceptionType: 1, signal: 11) == "EXC_BAD_ACCESS SIGSEGV")
        // Darwin's numbers: 10 is SIGBUS on iOS (Linux would say SIGUSR1).
        #expect(Kind.name(exceptionType: 1, signal: 10) == "EXC_BAD_ACCESS SIGBUS")
        #expect(Kind.name(exceptionType: 6, signal: 5) == "EXC_BREAKPOINT SIGTRAP")
        #expect(Kind.name(exceptionType: 12, signal: nil) == "EXC_GUARD")
        #expect(Kind.name(exceptionType: 99, signal: 77) == "exception 99 signal 77")
        #expect(Kind.name(exceptionType: nil, signal: nil) == "unknown")
    }

    /// A log stored by a build before A58 has no crash kinds: it must still read, or the whole log
    /// (seven days of numbers) would be lost at the update.
    @Test func aLogStoredBeforeCrashKindsStillReads() throws {
        let stored = """
        {"days":[],"diagnostics":[{"begin":0,"end":86400,"hangSeconds":[1.5],"cpuExceptionSeconds":[],"crashes":1,"diskWriteExceptions":0}]}
        """
        let log = try JSONDecoder().decode(EnergyMetricsLog.self, from: Data(stored.utf8))
        #expect(log.diagnostics.count == 1)
        #expect(log.diagnostics[0].crashes == 1)
        #expect(log.diagnostics[0].crashKinds == [])
        #expect(log.reportLines.last?.contains("crashes 1 (unknown 1), disk write exceptions 0") == true)
    }
}
