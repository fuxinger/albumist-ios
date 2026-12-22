/// Lets two who want the same thing at once share one making of it: whoever comes meanwhile gets what the first one is making.
/// Nothing is kept afterwards; that is the caller's cache. What is being made is finished even when everybody who wanted it left.
@MainActor
public final class MakingOnce<Key: Hashable, Made: Sendable> {
    private var running: [Key: Task<Made, Never>] = [:]

    public init() {}

    /// Never for the same key from within `work`: it would wait for itself.
    public func make(_ key: Key, _ work: @escaping @MainActor () async -> Made) async -> Made {
        if let task = running[key] { return await task.value }
        // The making itself frees the place, before it ends (as `OneLoading`): nobody finds one there that is over.
        let task = Task {
            defer { running[key] = nil }
            return await work()
        }
        running[key] = task
        return await task.value
    }
}
