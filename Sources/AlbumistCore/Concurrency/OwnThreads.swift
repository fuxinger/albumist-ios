import Dispatch

/// Threads of its own for tasks that must not run on Swift's shared pool: `Task.detached(executorPreference:)` and
/// `withTaskExecutorPreference`, for the task and its child tasks.
///
/// The pool has no more threads than the device has cores. A task that holds the thread it runs on, as a call into Apple's Vision does
/// for as long as it looks at a picture, takes one from everything else, and what the user waits for must not need one: a task that has
/// waited goes on over the pool, also one of the main actor, which only then comes back to the main thread (Z537, A180).
public final class OwnThreads: TaskExecutor {
    private let queue: DispatchQueue

    /// `label`: the threads' name in crash and hang reports. `oneAtATime`: a single thread, which Dispatch always gives such a queue; else
    /// as many as there are tasks, up to the device's cores.
    public init(label: String, oneAtATime: Bool = false) {
        queue = DispatchQueue(label: label, qos: .userInitiated, attributes: oneAtATime ? [] : .concurrent)
    }

    public func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        queue.async { job.runSynchronously(on: self.asUnownedTaskExecutor()) }
    }
}
