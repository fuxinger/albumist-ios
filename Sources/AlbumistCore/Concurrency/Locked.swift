#if canImport(Darwin)
import Synchronization

/// A value behind a lock, for every lock in the core package and its tests. On Apple platforms
/// this is exactly the standard library's `Mutex` (an `os_unfair_lock`), so the app is unchanged.
///
/// On Linux it is a small lock of its own (`NSLock`, a pthread mutex), because Thread Sanitizer
/// cannot see `Mutex` there: the standard library's Linux `Mutex` locks with atomics inside the
/// prebuilt `Synchronization` module, which TSan does not instrument, so every value read under
/// it is reported as a race although the lock holds (reproduced 21.11.2026 with a 5-line program
/// and in `AppSource.code`, the first report of the Linux TSan run, sanitize.yml). A pthread
/// mutex is one TSan knows, so its reports on Linux are real ones.
public typealias Locked = Mutex
#else
import Foundation

/// See the Apple-platform branch above: the Linux stand-in for `Mutex` with the same `withLock`.
///
/// Not copyable, exactly like `Mutex`: whatever copies a lock (a struct that keeps one, a parameter that does not say `borrowing`) builds
/// on no platform. While this was a class it built here only, and the core tests did not build on the Mac (night run 51698181425).
public struct Locked<Value: ~Copyable>: ~Copyable, Sendable {
    private let state: State

    public init(_ initialValue: consuming sending Value) { state = State(initialValue) }

    public borrowing func withLock<Result: ~Copyable, E: Error>(
        _ body: (inout sending Value) throws(E) -> sending Result
    ) throws(E) -> sending Result {
        state.lock.lock()
        defer { state.lock.unlock() }
        return try body(&state.value)
    }

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var value: Value

        init(_ value: consuming sending Value) { self.value = value }
    }
}
#endif
