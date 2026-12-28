import Foundation
import MetricKit
import os
import AlbumistEngine

/// MetricKit for the diagnostic report (owner, 19.11.2026: "Sollte auch noch Batterie
/// verbraucht analysieren"): iOS sends Albumist's CPU and GPU time, time on screen and in the
/// background, hangs, the reasons it ended the app, the most memory it used and how long it took to open, at most once a day,
/// and hang, CPU exception and crash reports (of a crash only its kind: Mach exception type and
/// signal, A58). Only their numbers are kept (`EnergyMetricsLog`,
/// AlbumistEngine, the last week, `UserDefaults`); no call stacks, nothing about the photos, and
/// nothing leaves the phone unless the user shares the report. Fuchs' own builds alone keep of the
/// last three crashes also when, which build and where in the program (`EnergyMetricsLog.Crash`).
///
/// From iOS 27 on `AppStateReporter` adds the single events with what the app was doing.
/// Added at launch (`AlbumistApp.init`), so iOS can hand over what it collected.
final class EnergyMetricsSubscriber: NSObject, MXMetricManagerSubscriber, Sendable {
    static let shared = EnergyMetricsSubscriber()
    private static let key = "diagnostics.metricKit"
    /// MetricKit calls on a queue of its own: one change of the stored log at a time.
    private static let log = OSAllocatedUnfairLock(initialState: stored())

    @MainActor
    static func start() {
        let manager = MXMetricManager.shared
        manager.add(shared)
        // What iOS delivered before this launch and is not kept yet (each is kept once).
        let days = manager.pastPayloads.map(Self.day)
        let reports = manager.pastDiagnosticPayloads.map(Self.diagnostics), crashes = manager.pastDiagnosticPayloads.flatMap(Self.crashes)
        if !days.isEmpty || !reports.isEmpty { store(days: days, reports: reports, crashes: crashes) }
    }

    /// Lines for the diagnostic report.
    static var summary: [String] {
        let kept = log.withLock { $0 }
        return kept.reportLines + [kept.eventLine(isHeard: AppStateReporter.isHeard)]
    }

    func didReceive(_ payloads: [MXMetricPayload]) {
        Self.store(days: payloads.map(Self.day), reports: [])
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        Self.store(days: [], reports: payloads.map(Self.diagnostics), crashes: payloads.flatMap(Self.crashes))
    }

    // MARK: Numbers only

    private static func seconds(_ value: Measurement<UnitDuration>) -> Double {
        value.converted(to: .seconds).value
    }

    static func day(_ payload: MXMetricPayload) -> EnergyMetricsLog.Day {
        var day = EnergyMetricsLog.Day(begin: payload.timeStampBegin, end: payload.timeStampEnd)
        day.build = payload.metaData?.applicationBuildVersion
        day.cpuSeconds = payload.cpuMetrics.map { seconds($0.cumulativeCPUTime) }
        day.gpuSeconds = payload.gpuMetrics.map { seconds($0.cumulativeGPUTime) }
        day.foregroundSeconds = payload.applicationTimeMetrics.map { seconds($0.cumulativeForegroundTime) }
        day.backgroundSeconds = payload.applicationTimeMetrics.map { seconds($0.cumulativeBackgroundTime) }
        day.hangBuckets = payload.applicationResponsivenessMetrics.map { hangBuckets($0.histogrammedApplicationHangTime) }
        if let exits = payload.applicationExitMetrics?.backgroundExitData {
            day.backgroundExits = [
                "task timeout": exits.cumulativeBackgroundTaskAssertionTimeoutExitCount,
                "cpu limit": exits.cumulativeCPUResourceLimitExitCount,
                "watchdog": exits.cumulativeAppWatchdogExitCount,
                "memory limit": exits.cumulativeMemoryResourceLimitExitCount,
                "memory pressure": exits.cumulativeMemoryPressureExitCount,
            ].filter { $0.value > 0 }
        }
        // S-26: the app gone from the screen, how much memory it needed at most, and how long it takes to open.
        if let exits = payload.applicationExitMetrics?.foregroundExitData {
            day.foregroundExits = [
                "memory limit": exits.cumulativeMemoryResourceLimitExitCount,
                "watchdog": exits.cumulativeAppWatchdogExitCount,
                "bad access": exits.cumulativeBadAccessExitCount,
                "illegal instruction": exits.cumulativeIllegalInstructionExitCount,
                "abnormal": exits.cumulativeAbnormalExitCount,
            ].filter { $0.value > 0 }
        }
        day.peakMemoryMegabytes = payload.memoryMetrics.map { $0.peakMemoryUsage.converted(to: .megabytes).value }
        day.launchBuckets = payload.applicationLaunchMetrics.map { hangBuckets($0.histogrammedTimeToFirstDraw) }
        return day
    }

    /// The histogram's buckets with their counts (`totalBucketCount` is the number of buckets,
    /// not of hangs: second review).
    static func hangBuckets(_ histogram: MXHistogram<UnitDuration>) -> [EnergyMetricsLog.HangBucket] {
        var buckets: [EnergyMetricsLog.HangBucket] = []
        let enumerator = histogram.bucketEnumerator
        while let bucket = enumerator.nextObject() as? MXHistogramBucket<UnitDuration> {
            buckets.append(.init(upTo: seconds(bucket.bucketEnd), count: bucket.bucketCount))
        }
        return buckets
    }

    static func diagnostics(_ payload: MXDiagnosticPayload) -> EnergyMetricsLog.Diagnostics {
        EnergyMetricsLog.Diagnostics(
            begin: payload.timeStampBegin,
            end: payload.timeStampEnd,
            hangSeconds: (payload.hangDiagnostics ?? []).map { seconds($0.hangDuration) },
            cpuExceptionSeconds: (payload.cpuExceptionDiagnostics ?? []).map { seconds($0.totalCPUTime) },
            crashes: payload.crashDiagnostics?.count ?? 0,
            diskWriteExceptions: payload.diskWriteExceptionDiagnostics?.count ?? 0,
            // A58: each crash's kind (exception type and signal only; no call stack, no
            // termination text, no addresses).
            crashKinds: (payload.crashDiagnostics ?? []).map {
                EnergyMetricsLog.CrashKind.name(exceptionType: $0.exceptionType?.intValue, signal: $0.signal?.intValue)
            }
        )
    }

    /// Where each crash was: only Fuchs' own builds keep it (`OwnerCrashes`).
    private static func crashes(_ payload: MXDiagnosticPayload) -> [EnergyMetricsLog.Crash] {
        #if ALBUMIST_OWNER
        OwnerCrashes.told(payload)
        #else
        []
        #endif
    }

    // MARK: Storage

    private static func store(days: [EnergyMetricsLog.Day], reports: [EnergyMetricsLog.Diagnostics], crashes: [EnergyMetricsLog.Crash] = []) {
        change { log in
            for day in days { log.add(day) }
            for report in reports { log.add(report) }
            for crash in crashes { log.add(crash) }
        }
    }

    /// What `AppStateReporter` hears from iOS 27 on (A214).
    static func store(_ event: EnergyMetricsLog.Event) { change { $0.add(event) } }

    private static func change(_ change: @Sendable (inout EnergyMetricsLog) -> Void) {
        log.withLock { log in
            change(&log)
            if let data = try? JSONEncoder().encode(log) { UserDefaults.standard.set(data, forKey: key) }
        }
    }

    private static func stored() -> EnergyMetricsLog {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(EnergyMetricsLog.self, from: $0) }
            ?? EnergyMetricsLog()
    }
}
