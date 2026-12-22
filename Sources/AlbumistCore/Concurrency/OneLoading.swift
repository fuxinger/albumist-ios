/// Lets one loading run at a time: whoever comes meanwhile waits, then says what is still missing.
///
/// The loading itself frees the place, before it ends. If its caller did, the app froze: those who wait are woken before the caller,
/// saw the place still taken by a loading that had ended, waited for it once more without ever letting go of the main thread, and the
/// caller never got to free it (second check of the passport, 22.12.2026, S1).
@MainActor
public final class OneLoading {
    private var running: Task<Void, Never>?

    public init() {}

    /// `next` is asked once nobody else loads, for what to do then; nil: nothing is missing any more. Never from within a loading: it
    /// would wait for itself.
    public func load(_ next: () -> (@MainActor () async -> Void)?) async {
        while let running { await running.value }
        guard let work = next() else { return }
        let task = Task {
            defer { running = nil }
            await work()
        }
        running = task
        await task.value
    }
}
