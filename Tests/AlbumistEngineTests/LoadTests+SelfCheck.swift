import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore

/// The self-check (A157) on the library the load test analysed: how long its two passes take, how much memory they need on
/// top, and that no rule is broken in a large library.
extension LoadTests {
    static func selfCheck(_ pipeline: AnalysisPipeline, photos: Int) async throws {
        // The highest memory from here on (Linux: 5 sets `VmHWM` back), against what the process holds now.
        try? "5".write(toFile: "/proc/self/clear_refs", atomically: false, encoding: .utf8)
        let before = peakMemoryMB()
        let clock = ContinuousClock()
        let input = try #require(try await SelfCheckProbe.input(pipeline, settings: OrganizationSettings()))
        let state = await pipeline.selfCheckUserState()
        var afterRun: SelfCheckRecord?, atNight: SelfCheckRecord?
        let day = await clock.measure { afterRun = await pipeline.selfCheck(afterRunOn: input, userState: state, offeredEarly: false, build: "1") }
        let night = await clock.measure { atNight = await pipeline.selfCheck(atNight: 1, build: "1", stoppingWhen: { false }) }
        func ms(_ d: Duration) -> Int { Int(d.components.seconds * 1000 + d.components.attoseconds / 1_000_000_000_000_000) }
        let more = zip2(peakMemoryMB(), before).map { "\($0 - $1) MB" } ?? "unknown"
        print("LOAD_SELFCHECK photos \(photos) after the run \(ms(day)) ms | at night \(ms(night)) ms | memory on top \(more)")
        #expect(afterRun?.afterRun?.photos == photos)
        let record = try #require(atNight)
        let faults = SelfCheckKind.allCases.filter { !$0.isSuspicion && (record[$0].count ?? 0) > 0 }
        #expect(faults.isEmpty, "\(faults.map(\.rawValue))")
        #expect(SelfCheckKind.night.allSatisfy { record[$0].skipped == nil && record[$0].count == 0 })
    }

    private static func zip2(_ a: Int?, _ b: Int?) -> (Int, Int)? {
        guard let a, let b else { return nil }
        return (a, b)
    }
}
