import Foundation
import AlbumistCore

/// What MetricKit says about Albumist's energy and responsiveness, for the diagnostic report
/// (owner, 19.11.2026: "Sollte auch noch Batterie verbraucht analysieren"). iOS sends a payload
/// for each day at most once a day; the app keeps the numbers of the last week
/// (`EnergyMetricsSubscriber` on the device fills this in, `UserDefaults`). Only numbers and
/// short names, never anything about the photos; nothing leaves the phone unless the user
/// shares the report.
///
/// MetricKit has no battery percentage for one app: CPU and GPU time are what the analysis'
/// energy shows up in (the image step runs Vision on the CPU, GPU and Neural Engine). The
/// battery number itself comes from the app's own measuring (`BatteryUse`).
public struct EnergyMetricsLog: Codable, Sendable, Equatable {
    /// How many days and diagnostic reports are kept.
    public static let kept = 7

    /// One `MXMetricPayload`: about one day.
    public struct Day: Codable, Sendable, Equatable {
        public var begin: Date
        public var end: Date
        public var build: String?
        /// `MXCPUMetric.cumulativeCPUTime`.
        public var cpuSeconds: Double?
        /// `MXGPUMetric.cumulativeGPUTime`.
        public var gpuSeconds: Double?
        /// `MXAppRunTimeMetric`.
        public var foregroundSeconds: Double?
        public var backgroundSeconds: Double?
        /// `MXAppResponsivenessMetric.histogrammedApplicationHangTime`, bucket by bucket.
        public var hangBuckets: [HangBucket]?
        /// The hangs of the day: the sum of the buckets' counts (second review: the number of
        /// buckets is not the number of hangs), never past `Int.max` (`DiagnosticNumbers.sum`).
        public var hangCount: Int? { hangBuckets.map { DiagnosticNumbers.sum($0.map(\.count)) } }
        /// The upper end of the longest bucket with a hang.
        public var longestHang: Double? { hangBuckets?.filter { $0.count > 0 }.map(\.upTo).max() }
        /// Times iOS ended the app in the background, by reason ("task timeout", "cpu limit",
        /// "watchdog", "memory limit"); only reasons that happened.
        public var backgroundExits: [String: Int] = [:]
        /// Times iOS ended the app while it was on screen, by reason ("memory limit", "watchdog", "bad access"); only reasons
        /// that happened, nil when iOS said nothing (S-26: without them a tester's iPhone that runs out of memory during the
        /// analysis looked like one on which nothing happened).
        public var foregroundExits: [String: Int]?
        /// `MXMemoryMetric.peakMemoryUsage`, in megabytes.
        public var peakMemoryMegabytes: Double?
        /// `MXAppLaunchMetric.histogrammedTimeToFirstDraw`, bucket by bucket: launches that took up to `upTo` seconds.
        public var launchBuckets: [HangBucket]?

        public init(begin: Date, end: Date) {
            self.begin = begin
            self.end = end
        }
    }

    /// One bucket of a histogram: hangs (or launches) up to `upTo` seconds long, and how many.
    public struct HangBucket: Codable, Sendable, Equatable {
        public var upTo: Double
        public var count: Int
        public init(upTo: Double, count: Int) { self.upTo = upTo; self.count = count }
    }

    /// One `MXDiagnosticPayload`: the durations of its hangs and CPU exceptions, the number of
    /// crashes and the kind of each crash (A58: Mach exception type and signal, as
    /// `CrashKind.name`). No call stacks, no addresses, no termination text.
    public struct Diagnostics: Codable, Sendable, Equatable {
        public var begin: Date
        public var end: Date
        public var hangSeconds: [Double]
        /// CPU time of each CPU exception (iOS saw the app use the CPU too much for too long).
        public var cpuExceptionSeconds: [Double]
        public var crashes: Int
        public var diskWriteExceptions: Int
        /// The kind of each crash ("EXC_BAD_ACCESS SIGSEGV"); empty in reports kept before A58.
        public var crashKinds: [String]

        public init(begin: Date, end: Date, hangSeconds: [Double], cpuExceptionSeconds: [Double], crashes: Int,
                    diskWriteExceptions: Int, crashKinds: [String] = []) {
            self.begin = begin
            self.end = end
            self.hangSeconds = hangSeconds
            self.cpuExceptionSeconds = cpuExceptionSeconds
            self.crashes = crashes
            self.diskWriteExceptions = diskWriteExceptions
            self.crashKinds = crashKinds
        }

        /// A log stored before A58 has no crash kinds; it still reads (else the whole log is lost).
        /// The keys and `encode(to:)` stay the synthesized ones.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            begin = try container.decode(Date.self, forKey: .begin)
            end = try container.decode(Date.self, forKey: .end)
            hangSeconds = try container.decode([Double].self, forKey: .hangSeconds)
            cpuExceptionSeconds = try container.decode([Double].self, forKey: .cpuExceptionSeconds)
            crashes = try container.decode(Int.self, forKey: .crashes)
            diskWriteExceptions = try container.decode(Int.self, forKey: .diskWriteExceptions)
            crashKinds = try container.decodeIfPresent([String].self, forKey: .crashKinds) ?? []
        }
    }

    /// A crash's kind from MetricKit's `MXCrashDiagnostic` (A58, finding Z14: a crash at a tester's
    /// must show what kind it was): the Mach exception type and the signal, by their usual names.
    /// Only these two numbers; an unknown number stays a number.
    public enum CrashKind {
        /// `<mach/exception_types.h>`.
        static let exceptions = [1: "EXC_BAD_ACCESS", 2: "EXC_BAD_INSTRUCTION", 3: "EXC_ARITHMETIC", 4: "EXC_EMULATION",
                                 5: "EXC_SOFTWARE", 6: "EXC_BREAKPOINT", 7: "EXC_SYSCALL", 8: "EXC_MACH_SYSCALL",
                                 9: "EXC_RPC_ALERT", 10: "EXC_CRASH", 11: "EXC_RESOURCE", 12: "EXC_GUARD",
                                 13: "EXC_CORPSE_NOTIFY"]
        /// Darwin's `<sys/signal.h>` (not Linux's numbers: the app runs on iOS).
        static let signals = [1: "SIGHUP", 2: "SIGINT", 3: "SIGQUIT", 4: "SIGILL", 5: "SIGTRAP", 6: "SIGABRT", 7: "SIGEMT",
                              8: "SIGFPE", 9: "SIGKILL", 10: "SIGBUS", 11: "SIGSEGV", 12: "SIGSYS", 13: "SIGPIPE",
                              14: "SIGALRM", 15: "SIGTERM"]

        /// "EXC_BAD_ACCESS SIGSEGV"; "exception 99", "signal 99" for unknown numbers; "unknown"
        /// when MetricKit gave neither.
        public static func name(exceptionType: Int?, signal: Int?) -> String {
            var parts: [String] = []
            if let exceptionType { parts.append(exceptions[exceptionType] ?? "exception \(exceptionType)") }
            if let signal { parts.append(signals[signal] ?? "signal \(signal)") }
            return parts.isEmpty ? "unknown" : parts.joined(separator: " ")
        }
    }

    /// What an `Event` was.
    public enum EventKind: String, Codable, Sendable, CaseIterable {
        case memoryLimit = "memory limit", crash, hang, cpu = "cpu exception", diskWrites = "disk writes", launch = "slow launch", other
    }

    /// One event iOS told of with what Albumist was doing then (A214, from iOS 27 on: `MetricManager.diagnosticReports`): above all that
    /// it ended the app over its memory limit. Beside `Diagnostics`, which iOS 26 has too: the numbers of the two are never added up.
    public struct Event: Codable, Sendable, Equatable {
        public var date: Date
        public var kind: EventKind
        public var build: String?
        /// `AppStates.known`.
        public var states: [String]

        public init(date: Date, kind: EventKind, build: String?, states: [String]) {
            (self.date, self.kind, self.build, self.states) = (date, kind, build, states)
        }

        /// "film + analysis"
        fileprivate var doing: String { states.isEmpty ? "state unknown" : states.joined(separator: " + ") }
    }

    /// How many events are kept.
    public static let keptEvents = 20

    /// Oldest first.
    public private(set) var days: [Day] = []
    public private(set) var diagnostics: [Diagnostics] = []
    /// nil in a log stored before A214 and until the first event.
    public private(set) var events: [Event]?
    /// nil in a log stored before 28.12.2026 and until the first crash (`EnergyMetrics+Crash.swift`).
    public internal(set) var crashes: [Crash]?

    public init() {}

    /// A day delivered again (`pastPayloads` at launch), or a second payload of the same day
    /// (iOS can send several), is merged into the one kept: what it says replaces, what it lacks
    /// never wipes a value (second review).
    public mutating func add(_ day: Day) {
        var merged = day
        if let index = days.firstIndex(where: { $0.begin == day.begin }) {
            let kept = days.remove(at: index)
            merged.end = max(day.end, kept.end)
            merged.build = day.build ?? kept.build
            merged.cpuSeconds = day.cpuSeconds ?? kept.cpuSeconds
            merged.gpuSeconds = day.gpuSeconds ?? kept.gpuSeconds
            merged.foregroundSeconds = day.foregroundSeconds ?? kept.foregroundSeconds
            merged.backgroundSeconds = day.backgroundSeconds ?? kept.backgroundSeconds
            merged.hangBuckets = day.hangBuckets ?? kept.hangBuckets
            merged.backgroundExits = kept.backgroundExits.merging(day.backgroundExits) { max($0, $1) }
            merged.foregroundExits = (kept.foregroundExits ?? [:]).merging(day.foregroundExits ?? [:]) { max($0, $1) }
            if day.foregroundExits == nil && kept.foregroundExits == nil { merged.foregroundExits = nil }
            merged.peakMemoryMegabytes = [day.peakMemoryMegabytes, kept.peakMemoryMegabytes].compactMap { $0 }.max()
            merged.launchBuckets = day.launchBuckets ?? kept.launchBuckets
        }
        days.append(merged)
        days.sort { $0.begin < $1.begin }
        days = Array(days.suffix(Self.kept))
    }

    public mutating func add(_ report: Diagnostics) {
        diagnostics.removeAll { $0.begin == report.begin && $0.end == report.end }
        diagnostics.append(report)
        diagnostics.sort { $0.begin < $1.begin }
        diagnostics = Array(diagnostics.suffix(Self.kept))
    }

    /// An event told twice is kept once.
    public mutating func add(_ event: Event) {
        let sorted = ((events ?? []).filter { $0 != event } + [event]).sorted { $0.date < $1.date }
        var kept = Array(sorted.suffix(Self.keptEvents))
        // The last time the memory ran out stays, however many hangs come after it.
        if let limit = sorted.last(where: { $0.kind == .memoryLimit }), !kept.contains(limit) { kept = [limit] + kept.dropFirst() }
        events = kept
    }

    /// "metrickit events 3: memory limit 2 (film 1, background + analysis 1), hang 1 (start page 1); last memory limit 2026-12-24 build
    /// 120, film". `isHeard`: this iOS tells of them (from 27 on); else "none" would say that nothing happened.
    public func eventLine(isHeard: Bool) -> String {
        guard let events, let first = events.first else { return "metrickit events \(isHeard ? "none" : "- (from iOS 27 on)")" }
        let kinds = EventKind.allCases.compactMap { kind -> String? in
            let those = events.filter { $0.kind == kind }
            guard !those.isEmpty else { return nil }
            return "\(kind.rawValue) \(those.count) (\(Self.kinds(those.map(\.doing), unknown: 0)))"
        }
        var line = "metrickit events \(events.count) since \(Self.date(first.date)): \(kinds.joined(separator: ", "))"
        if let last = events.last(where: { $0.kind == .memoryLimit }) {
            line += "; last memory limit \(Self.date(last.date)) build \(last.build ?? "?"), \(last.doing)"
        }
        return line
    }

    /// Lines for the diagnostic report, in English like the rest of it.
    public var reportLines: [String] {
        var lines: [String] = []
        if let last = days.last, let first = days.first {
            let builds = days.compactMap(\.build).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            var exits: [String: Int] = [:]
            for day in days { exits.merge(day.backgroundExits) { DiagnosticNumbers.sum([$0, $1]) } }
            let exitText = exits.filter { $0.value > 0 }.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }
            lines.append("metrickit \(days.count) days \(Self.date(first.begin)) – \(Self.date(last.end)), build \(builds.isEmpty ? "?" : builds.joined(separator: ", ")): "
                + "cpu \(Self.minutes(Self.sum(days.map(\.cpuSeconds)))), gpu \(Self.minutes(Self.sum(days.map(\.gpuSeconds)))), "
                + "on screen \(Self.hours(Self.sum(days.map(\.foregroundSeconds)))), background \(Self.hours(Self.sum(days.map(\.backgroundSeconds)))), "
                + "hangs \(Self.hangs(days)), "
                + "background exits \(exitText.isEmpty ? "none" : exitText.joined(separator: ", ")); "
                + "last day cpu \(Self.minutes(last.cpuSeconds)), gpu \(Self.minutes(last.gpuSeconds)), hangs \(last.hangCount.map(String.init) ?? "-")")
        }
        if let line = Self.memoryAndLaunches(days) { lines.append(line) }
        if !diagnostics.isEmpty {
            let hangs = diagnostics.flatMap(\.hangSeconds)
            let cpu = diagnostics.flatMap(\.cpuExceptionSeconds)
            var line = "metrickit diagnostics \(diagnostics.count) reports: hangs \(hangs.count)"
            if let longest = hangs.max() {
                line += " (longest \(Self.oneDecimal(longest)) s, together \(Self.oneDecimal(hangs.reduce(0, +))) s)"
            }
            line += ", cpu exceptions \(cpu.count)"
            if !cpu.isEmpty { line += " (\(Self.minutes(cpu.reduce(0, +))) cpu)" }
            line += ", crashes \(DiagnosticNumbers.sum(diagnostics.map(\.crashes)))"
            // A report kept before A58 has its crashes without their kinds: they count as
            // "unknown", so the kinds add up to the crashes (second review of A58, finding 9).
            // Counted as a number, never as a list of that many (BEFUNDE Z84).
            let unnamed = DiagnosticNumbers.sum(diagnostics.map { report in
                let crashes = max(0, report.crashes)
                return crashes - min(crashes, report.crashKinds.count)
            })
            let kinds = Self.kinds(diagnostics.flatMap(\.crashKinds), unknown: unnamed)
            if !kinds.isEmpty { line += " (\(kinds))" }
            line += ", disk write exceptions \(DiagnosticNumbers.sum(diagnostics.map(\.diskWriteExceptions)))"
            lines.append(line)
        }
        lines += (crashes ?? []).map(\.line)
        return lines.isEmpty ? ["metrickit no data yet (iOS sends it at most once a day)"] : lines
    }

    /// "EXC_BAD_ACCESS SIGSEGV 2, EXC_CRASH SIGABRT 1": each kind once with its count, most first;
    /// `unknown` more crashes without a kind count as "unknown".
    private static func kinds(_ kinds: [String], unknown: Int) -> String {
        var counts: [String: Int] = [:]
        for kind in kinds { counts[kind, default: 0] += 1 }
        if unknown > 0 { counts["unknown"] = DiagnosticNumbers.sum([counts["unknown"] ?? 0, unknown]) }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map { "\($0.key) \($0.value)" }.joined(separator: ", ")
    }

    /// "metrickit on screen: exits memory limit 2; peak memory 812 MB, last day 640 MB; launches 14, half up to 0.6 s, longest up
    /// to 1.8 s": what a small iPhone shows first when the analysis needs too much of it (S-25, S-26). nil when no day said any
    /// of it.
    private static func memoryAndLaunches(_ days: [Day]) -> String? {
        let exits = days.compactMap(\.foregroundExits), peaks = days.compactMap(\.peakMemoryMegabytes), launches = days.compactMap(\.launchBuckets)
        if exits.isEmpty && peaks.isEmpty && launches.isEmpty { return nil }
        let reasons = exits.reduce(into: [String: Int]()) { $0.merge($1) { DiagnosticNumbers.sum([$0, $1]) } }
            .filter { $0.value > 0 }.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        let line = "metrickit on screen: exits \(exits.isEmpty ? "-" : reasons.isEmpty ? "none" : reasons); peak memory \(megabytes(peaks.max())), "
            + "last day \(megabytes(days.last?.peakMemoryMegabytes)); launches "
        let buckets = launches.flatMap { $0 }.filter { $0.count > 0 }.sorted { $0.upTo < $1.upTo }
        let count = DiagnosticNumbers.sum(buckets.map(\.count))
        guard let longest = buckets.last else { return line + (launches.isEmpty ? "-" : "0") }
        var before = 0
        let middle = buckets.first { bucket in
            before = DiagnosticNumbers.sum([before, bucket.count])
            return before >= count - count / 2
        } ?? longest
        return line + "\(count), half up to \(oneDecimal(middle.upTo)) s, longest up to \(oneDecimal(longest.upTo)) s"
    }

    /// "5 (longest up to 2.0 s)"; "-" when no day said.
    private static func hangs(_ days: [Day]) -> String {
        let counts = days.compactMap(\.hangCount)
        guard !counts.isEmpty else { return "-" }
        let total = DiagnosticNumbers.sum(counts)
        guard let longest = days.compactMap(\.longestHang).max(), total > 0 else { return "\(total)" }
        return "\(total) (longest up to \(oneDecimal(longest)) s)"
    }

    /// The sum of the values given; `nil` when none was given.
    private static func sum(_ values: [Double?]) -> Double? {
        let known = values.compactMap { $0 }
        return known.isEmpty ? nil : known.reduce(0, +)
    }

    private static func oneDecimal(_ value: Double) -> String { String(format: "%.1f", value) }
    private static func minutes(_ seconds: Double?) -> String { seconds.map { "\(oneDecimal($0 / 60)) min" } ?? "-" }
    private static func megabytes(_ value: Double?) -> String { value.map { DiagnosticNumbers.whole($0) + " MB" } ?? "-" }
    private static func hours(_ seconds: Double?) -> String { seconds.map { "\(oneDecimal($0 / 3_600)) h" } ?? "-" }

    private static func date(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        return formatter.string(from: date)
    }
}
