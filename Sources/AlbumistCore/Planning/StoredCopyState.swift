import Foundation

/// How one stored copy of a free count looked when it was read, for the diagnostic report (BEFUNDE Z210, Z212).
///
/// The copy in the app's settings and the one in the keychain each on its own, as read, before the two are put
/// together (reference A128-H5-Z204-Z198/r1, cases 1, 4 and 5). Only the report reads it: no count, gate or write
/// depends on it, and reading the report changes no copy.
public enum StoredCopyState: String, Hashable, Sendable {
    /// Readable, and a count the app writes.
    case fine = "ok"
    /// Nothing stored (a new install, or a copy not written yet).
    case missing
    /// The keychain did not answer with the item (locked before the first unlock, or an error of the keychain): nothing
    /// known about it, not checkable now.
    case notAccessible = "not accessible"
    /// Stored by a later version (a tester build put back over a later one): not checkable, not damaged.
    case laterVersion = "later version"
    /// Stored bytes that are no count at all: damaged, and not checkable, as what they held is lost.
    case unreadable
    /// Readable, but holding a count the app never writes (`FreeAlbumLedger.looksDamaged`).
    case damaged
    /// The keychain's answer has not come yet (the report waits for it a while first).
    case notReadYet = "not read yet"
    /// No keychain copy at all (UI runs and the unit tests keep only the settings).
    case noCopy = "none"

    /// The copy holds what the app never writes: a count no version counts, or bytes that are no count.
    public var isDamaged: Bool { self == .damaged || self == .unreadable }

    /// The count the app uses may lack what this copy holds: it could not be read, or not yet.
    public var leavesTheCountUnchecked: Bool {
        switch self {
        case .notAccessible, .laterVersion, .unreadable, .notReadYet: true
        case .fine, .missing, .damaged, .noCopy: false
        }
    }
}

extension StoredCopy {
    /// The state of this copy as read. `damaged`: whether a readable value holds a count the app never writes.
    public func state(damaged: (Value) -> Bool = { _ in false }) -> StoredCopyState {
        switch self {
        case .none: .missing
        case .inaccessible: .notAccessible
        case .laterVersion: .laterVersion
        case .unreadable: .unreadable
        case .readable(let value): damaged(value) ? .damaged : .fine
        }
    }
}

/// The two copies of one count as read: the app's settings and the keychain (`StoredCopyState`).
public struct StoredCopies: Hashable, Sendable {
    public var settings: StoredCopyState
    public var keychain: StoredCopyState

    public init(settings: StoredCopyState, keychain: StoredCopyState) {
        self.settings = settings
        self.keychain = keychain
    }

    /// For the report, for example "settings ok, keychain missing".
    public var description: String { "settings \(settings.rawValue), keychain \(keychain.rawValue)" }

    /// The report's words after a count read from these copies: " (stored count damaged)" when one of them, as read,
    /// holds what the app never writes, or the count put together from them does (`countLooksDamaged`); " (not
    /// checkable)" when one could not be read, or not yet, so the count may lack what that copy holds. Empty when
    /// neither applies. The same words for the free albums and the free films.
    public func words(countLooksDamaged: Bool = false) -> String {
        let damaged = countLooksDamaged || settings.isDamaged || keychain.isDamaged
        let unchecked = settings.leavesTheCountUnchecked || keychain.leavesTheCountUnchecked
        return (damaged ? " (stored count damaged)" : "") + (unchecked ? " (not checkable)" : "")
    }
}

extension FreeAlbumLedger {
    /// The state of the app's settings copy as read: what `read` gave for the stored value, or the count carried over
    /// from the three keys of versions before the count was one value (`carried`, none of the keys there when `nil`).
    public static func settingsState(of copy: StoredCopy<FreeAlbumLedger>, carried: FreeAlbumLedger?) -> StoredCopyState {
        if case .none = copy, let carried { return carried.looksDamaged ? .damaged : .fine }
        return copy.state { $0.looksDamaged }
    }

    /// The report's words for the free albums (E30-21; BEFUNDE Z198, Z210, Z212): how many are used of the free ones;
    /// "stored count damaged" when the count used, or one of its copies as read, holds what the app never writes, also
    /// when putting the copies together repaired it and the other copy decides; "not checkable" when a copy could not
    /// be read, or not yet, so the number may lack what that copy holds. Numbers and states only. The number is the one
    /// the app counts with (`used`): what the report says changes no count.
    public func diagnosticText(limit: Int, copies: StoredCopies) -> String {
        "free albums used \(used) of \(limit)" + copies.words(countLooksDamaged: looksDamaged)
    }
}
