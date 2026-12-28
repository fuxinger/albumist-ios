import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// The self-check (A157) on the library the load test analysed: how long its two passes take, how much memory they need on
/// top, and that no rule is broken in a large library. Measured with 100,000 photos (22.12.2026): 1.0 s, 8.4 s and 276 MB (369 MB with another seed);
/// with 20,000: 0.2 s, 2.3 s and 84 MB.
extension LoadTests {
    static func selfCheck(_ pipeline: AnalysisPipeline, photos: Int) async throws {
        // The highest memory from here on (Linux: 5 sets `VmHWM` back), against what the process holds now.
        try? "5".write(toFile: "/proc/self/clear_refs", atomically: false, encoding: .utf8)
        let before = peakMemoryMB()
        let clock = ContinuousClock()
        let input = try #require(try await SelfCheckProbe.input(pipeline, settings: OrganizationSettings()))
        let state = await pipeline.selfCheckUserState()
        var afterRun: SelfCheckRecord?, atNight: SelfCheckRecord?
        let day = await clock.measure {
            afterRun = await pipeline.selfCheck(afterRunOn: input, startedWith: input.settings, userState: state, offeredEarly: false, build: "1")
        }
        let night = await clock.measure { atNight = await pipeline.selfCheck(atNight: 1, build: "1", stoppingWhen: { false }) }
        func ms(_ d: Duration) -> Int { Int(d.components.seconds * 1000 + d.components.attoseconds / 1_000_000_000_000_000) }
        let more = peakMemoryMB().flatMap { peak in before.map { peak - $0 } }
        print("LOAD_SELFCHECK photos \(photos) after the run \(ms(day)) ms | at night \(ms(night)) ms | "
              + "memory on top \(more.map { "\($0) MB" } ?? "unknown")")
        // The Mac's test build needs ten times as long as Linux: 10.8 s against 1.0 s (nightly.yml 51758017752, 25.12.2026, its first run
        // there). In the finished app on an iPhone it is well under a second.
        let limit: Duration = machinePace > 1 ? .seconds(15) : .seconds(5)
        #expect(TimingLimit.holds(day, under: limit, "self-check after the run"), "after the run took \(day)")
        #expect(TimingLimit.holds(night, under: .seconds(45), "self-check at night"), "at night took \(night)")
        if let more { #expect(more < 600) }
        #expect(afterRun?.afterRun?.photos == photos)
        let record = try #require(atNight)
        let faults = SelfCheckKind.allCases.filter { !$0.isSuspicion && (record[$0].count ?? 0) > 0 }
        #expect(faults.isEmpty, "\(faults.map(\.rawValue))")
        #expect(SelfCheckKind.night.allSatisfy { record[$0].skipped == nil && record[$0].count == 0 })
    }
}
