import AlbumistCore

/// A closure a test hangs in and the code under test calls, often once per photo. Never `Locked<() -> Void>` itself: `withLock` hands
/// its value over as `inout`, and Swift puts a bare closure into a new shell on the way in and another on the way back, so every look
/// nests it deeper. After 10,000 photos one call went through 20,000 shells and ran out of the 512 KB a thread has on Apple's systems
/// (nightly.yml 51746908886, 25.12.2026, "signal code 10"); Linux gives 8 MB and showed nothing. Inside a type of its own it stays as
/// it is.
final class Hook<Function: Sendable>: Sendable {
    private struct Kept: Sendable { var function: Function }
    private let kept: Locked<Kept>

    init(_ function: Function) { kept = Locked(Kept(function: function)) }

    /// To call it, outside the lock.
    var now: Function { kept.withLock { $0 }.function }

    /// The one before.
    @discardableResult func set(_ function: Function) -> Function {
        kept.withLock { kept in
            defer { kept.function = function }
            return kept.function
        }
    }
}
