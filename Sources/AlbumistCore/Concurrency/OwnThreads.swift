import Dispatch
import Foundation

/// Threads of its own for work that holds the thread it runs on (Apple's Vision does, for as long as it looks at a picture), and one
/// more for the wait beside it, so that the wait ends on time whatever the work does.
///
/// Swift's shared pool has only as many threads as the device has cores. Held by such work, or by the running analysis, it wakes
/// nobody: a tap that was to wait a second at most waited 2.5 (Mac proof 51508520759, 24.12.2026, A180).
public final class OwnThreads: Sendable {
    private let working: QueueExecutor
    /// Serial: Dispatch always gives such a queue a thread, while a concurrent one gets no more than the device has cores.
    private let waiting: QueueExecutor

    /// `label`: the threads' name in crash and hang reports.
    public init(label: String) {
        working = QueueExecutor(DispatchQueue(label: label + ".work", qos: .userInitiated, attributes: .concurrent))
        waiting = QueueExecutor(DispatchQueue(label: label + ".wait", qos: .userInitiated))
    }

    /// Whether the caller runs on one of the work's threads, or on the one of the wait.
    var isWorking: Bool { working.isCurrent }
    var isWaiting: Bool { waiting.isCurrent }

    /// Runs `body`, which waits for `told`, on the wait's thread. Its caller should be on the main thread: one on the shared pool
    /// gets the answer only when the pool has a thread for it.
    public func wait<Result: Sendable>(_ body: @escaping @Sendable () async -> Result) async -> Result {
        await Task.detached(executorPreference: waiting, priority: .userInitiated) { await body() }.value
    }

    /// What `work` has told by `end`, sooner if it is done before. It is cancelled then and not waited for: what hangs in it holds up
    /// nothing but itself, and what it tells later comes too late. The work and its child tasks run on threads of their own.
    public func told<Answer: Sendable>(
        by end: ContinuousClock.Instant,
        _ work: @escaping @Sendable (_ tell: @escaping @Sendable (Answer) -> Void) async -> Void
    ) async -> [Answer] {
        await withTaskExecutorPreference(waiting) {
            let (answers, answer) = AsyncStream.makeStream(of: Answer.self)
            let running = Task.detached(executorPreference: working, priority: .userInitiated) {
                await work { answer.yield($0) }
                answer.finish()
            }
            // Dispatch's time, not a sleeping task's (as `PhotosDeadline.timers`).
            let left = max(.zero, end - .now).components
            waiting.queue.asyncAfter(deadline: .now() + Double(left.seconds) + Double(left.attoseconds) / 1e18) { answer.finish() }
            var told: [Answer] = []
            for await one in answers { told.append(one) }
            running.cancel()
            return told
        }
    }
}

/// Runs tasks on a Dispatch queue instead of on Swift's shared pool.
private final class QueueExecutor: TaskExecutor {
    private static let current = DispatchSpecificKey<ObjectIdentifier>()
    let queue: DispatchQueue

    init(_ queue: DispatchQueue) {
        self.queue = queue
        queue.setSpecific(key: Self.current, value: ObjectIdentifier(self))
    }

    var isCurrent: Bool { DispatchQueue.getSpecific(key: Self.current) == ObjectIdentifier(self) }

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        queue.async { job.runSynchronously(on: self.asUnownedTaskExecutor()) }
    }
}
