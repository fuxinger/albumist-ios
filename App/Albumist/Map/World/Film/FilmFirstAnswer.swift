import Synchronization

/// The first of several answers wins, later ones are dropped: Apple's completion handler or the time limit (second check of
/// the film update 21.12.2026, M6). `give` says whether this answer was the first.
final class FilmFirstAnswer<Value: Sendable>: Sendable {
    private struct Box {
        var continuation: CheckedContinuation<Value, Never>?
        var pending: Value?
        var done = false
    }

    private let state = Mutex(Box())

    func wait(_ continuation: CheckedContinuation<Value, Never>) {
        let early: Value? = state.withLock { box in
            if box.done, let value = box.pending { box.pending = nil; return value }
            box.continuation = continuation
            return nil
        }
        if let early { continuation.resume(returning: early) }
    }

    @discardableResult
    func give(_ value: Value) -> Bool {
        let waiting: (first: Bool, continuation: CheckedContinuation<Value, Never>?) = state.withLock { box in
            guard !box.done else { return (false, nil) }
            box.done = true
            guard let continuation = box.continuation else { box.pending = value; return (true, nil) }
            box.continuation = nil
            return (true, continuation)
        }
        waiting.continuation?.resume(returning: value)
        return waiting.first
    }
}
