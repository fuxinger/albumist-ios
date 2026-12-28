import AlbumistCore
import Foundation

/// The clock the runs read and a test moves on. A class: `Locked` cannot be copied and so cannot be kept by a struct such as a test's `World`.
final class HeldClock: Sendable {
    let now: Locked<Date>

    init(_ date: Date) { now = Locked(date) }
}
