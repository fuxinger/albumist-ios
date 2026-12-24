import Foundation
import Testing
@testable import AlbumistCore

/// A question Photos may never answer (check of A195, S1).
@Suite("An answer in time")
struct AnswerInTimeTests {
    /// Goes on whatever happens to its task, like a request whose answer never comes.
    private static func never() async -> Int {
        await withCheckedContinuation { answer in kept.withLock { $0.append(answer) } }
    }
    private static let kept = Locked<[CheckedContinuation<Int, Never>]>([])

    @Test func theAnswerComes() async {
        #expect(await answer(within: .seconds(60)) { 7 } == 7)
    }

    @Test(.timeLimit(.minutes(10))) func noneInTime() async {
        #expect(await answer(within: .milliseconds(20)) { await Self.never() } == nil)
    }

    @Test(.timeLimit(.minutes(10))) func nobodyWaitsAnyMore() async {
        let asked = Task { await answer(within: .seconds(3600)) { await Self.never() } }
        asked.cancel()
        #expect(await asked.value == nil)
    }

    /// The work hears of it, so a request to Photos is taken back.
    @Test(.timeLimit(.minutes(10))) func theWorkIsCancelled() async {
        let (heard, tell) = AsyncStream.makeStream(of: Void.self)
        _ = await answer(within: .milliseconds(20)) {
            try? await Task.sleep(for: .seconds(3600))
            if Task.isCancelled { tell.finish() }
        }
        for await _ in heard {}
    }
}
