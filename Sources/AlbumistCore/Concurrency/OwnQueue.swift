import Dispatch

/// Work that holds its thread and waits there for others, as Apple's Vision does for as long as it looks at a picture: one piece after the
/// other on a queue of its own, never on one of the threads Swift's tasks share.
///
/// Those are only as many as the device has cores, and Vision needs one more to go on. Three photos looked at at once on a Mac with three
/// cores waited for each other for good, and with them every task of Albumist (UI run 51527758400, 24.12.2026: the start page). A caller
/// that goes away before its turn is never started.
public actor OwnQueue {
    private let executor: Executor

    public nonisolated var unownedExecutor: UnownedSerialExecutor { executor.asUnownedSerialExecutor() }

    /// `label`: its name in crash and hang reports.
    public init(label: String) { executor = Executor(label: label) }

    /// Whether the caller runs on this queue (for the tests).
    nonisolated var isCurrent: Bool { DispatchQueue.getSpecific(key: Executor.mark) == ObjectIdentifier(executor) }

    /// What `work` gives, once it is its turn; nil when the caller went away before.
    public func run<Value: Sendable>(_ work: @Sendable () -> Value) -> Value? { Task.isCancelled ? nil : work() }

    private final class Executor: SerialExecutor {
        static let mark = DispatchSpecificKey<ObjectIdentifier>()
        private let queue: DispatchQueue

        init(label: String) {
            queue = DispatchQueue(label: label, qos: .userInitiated)
            queue.setSpecific(key: Self.mark, value: ObjectIdentifier(self))
        }

        func enqueue(_ job: consuming ExecutorJob) {
            let job = UnownedJob(job)
            queue.async { job.runSynchronously(on: self.asUnownedSerialExecutor()) }
        }
    }
}
