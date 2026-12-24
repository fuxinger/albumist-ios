import Foundation

/// The answer of `work`, or nil when it takes longer than `limit` or the caller is cancelled. For a question to Photos, which may never
/// answer (`PhotosDeadline`), where no answer is an answer too: the work is cancelled then, and nobody waits for it to notice.
public func answer<T: Sendable>(within limit: Duration, of work: @escaping @Sendable () async -> T) async -> T? {
    let (answers, give) = AsyncStream.makeStream(of: T?.self, bufferingPolicy: .bufferingOldest(1))
    let asked = Task { give.yield(await work()) }
    let clock = Task {
        try? await Task.sleep(for: limit)
        give.yield(nil)
    }
    defer {
        asked.cancel()
        clock.cancel()
    }
    // Ends without an answer when this task is cancelled.
    for await answer in answers { return answer }
    return nil
}
