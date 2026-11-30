import Foundation
import AlbumistCore

/// What a start of the app brought back from the copy of the user's decisions
/// (`SafetyBackup.restoreAtLaunch`, called by `AppModel.restoreFromBackupIfNeeded`): into a
/// database without decisions (rebuilt after damage, "Neu aufbauen", or a new install from an
/// iPhone backup) the decisions come back at once; album records and history only when the copy
/// belongs to this library. The overview's card "Entscheidungen zurückgeholt" says it.
public struct SafetyBackupRestore: Sendable, Equatable {
    /// What became of the copy's album records and history.
    public enum Albums: Sendable, Equatable {
        /// They came back ("Alben und den Verlauf aus der Sicherung").
        case included
        /// The copy comes from another library (a new iPhone with new album identifiers): only
        /// the decisions came back, the copy is renewed without them.
        case otherLibrary
        /// Not known yet (no photo access, or limited access that may hide the albums): they wait,
        /// and the copy is not overwritten meanwhile.
        case waiting
    }

    /// Something came back: the decisions, or album records and history.
    public var restored = false
    /// Nil: nothing was decided about album records and history (the copy has none, the
    /// database has its own, or writing them failed).
    public var albums: Albums?

    public init(restored: Bool = false, albums: Albums? = nil) {
        self.restored = restored
        self.albums = albums
    }
}

extension SafetyBackup {
    /// Restores this copy into `store` at a start of the app. The decisions come back only into a
    /// database that has none (`hasSafetyData`), album records and history only into one without
    /// them (`hasLibraryState`) and only when `belongs` says the copy is this library's
    /// (`belongsToLibrary`; asked only then, as it reads the albums in Photos). Nothing in a
    /// database that has its own is overwritten, and a second start restores nothing again.
    public func restoreAtLaunch(into store: AlbumistStore, belongs: @Sendable () async -> Bool?) async -> SafetyBackupRestore {
        var result = SafetyBackupRestore()
        if (try? await store.hasSafetyData()) == false {
            result.restored = (try? await store.restore(self, includingLibraryState: false)) == true
        }
        guard !managedAlbums.isEmpty || !plans.isEmpty, (try? await store.hasLibraryState()) == false else { return result }
        switch await belongs() {
        case true?:
            if (try? await store.restoreLibraryState(self)) == true {
                result.restored = true
                result.albums = .included
            }
        case false?:
            result.albums = .otherLibrary
        case nil:
            result.albums = .waiting
        }
        return result
    }
}
