#if ALBUMIST_OWNER
import Foundation
import Synchronization
import AlbumistCore

/// Asked by everything in a pass that can leave out the rest, and it remembers why it said so: a line that is only "stopped" left open whether
/// memory ran short, the iPhone was hot or the time was over (BEFUNDE Z803, report of 30.12.2026).
final class OwnerStop: Sendable {
    enum Reason: String, Sendable {
        /// iOS has little memory left for the app, or the app no large piece of addresses (`OwnerMemory.isShort`).
        case room = "memory ran short"
        case heat = "the iPhone is hot"
    }

    private let asks: @Sendable () -> Reason?
    private let last = Mutex<Reason?>(nil)

    init(_ asks: @escaping @Sendable () -> Reason?) { self.asks = asks }

    /// Whether to leave out the rest now; also once the pass itself was stopped, whose report nobody gets.
    func isNow() -> Bool {
        if Task.isCancelled { return true }
        guard let reason = asks() else { return false }
        last.withLock { $0 = reason }
        return true
    }

    /// The lines of the part that ended just now, with the reason where it was not all looked at. The next part has reasons of its own.
    func named(_ checks: [OwnerReport.CheckResult]) -> [OwnerReport.CheckResult] {
        let reason = last.withLock { last in
            defer { last = nil }
            return last
        }
        guard let reason else { return checks }
        return checks.map { check in
            var check = check
            if check.why == SelfCheckKind.Skip.stopped.rawValue { check.why = Self.words(reason) } else if check.why == nil, let tried = check.tried {
                check.tried = tried + ", then " + reason.rawValue
            }
            return check
        }
    }

    static func words(_ reason: Reason) -> String { SelfCheckKind.Skip.stopped.rawValue + ": " + reason.rawValue }
}
#endif
