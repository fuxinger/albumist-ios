import Foundation
import Observation
import AlbumistCore

/// Which design the start page "Reisen" and a trip's page show on this iPhone (Fuchs 17.12.2026: „Ja nur Reisen und Reise
/// seiten von beiden“, after „Aufwändig beide zu bauen um am Handy zu testen?“): today's, draft A „Plakat“ or draft B
/// „Reisebuch“ (`DesignDraft`). Set only in the settings' hidden section „Entwurf (Test)“ (`DesignDraftSection`), shown
/// like „Reisefilm (Test)“; kept in the user defaults on this iPhone. Only in Fuchs' own builds: the big gate refuses a
/// build for testers while the switch is in the code (`.github/hidden-switches.json`). Once Fuchs chose, the other draft
/// and this switch go. A UI run takes `-AlbumistUITestDesignDraft` instead (`UITestSupport.designDraft`) and never reads
/// or keeps what is stored, so one run never reaches the next.
@MainActor @Observable
final class DesignDraftStore {
    static let shared = DesignDraftStore()
    static let key = "design.draft"

    private(set) var current: DesignDraft
    @ObservationIgnored private let keeps: Bool

    private init() {
        if UITestSupport.isRunning {
            current = UITestSupport.designDraft
            keeps = false
        } else {
            current = DesignDraft(stored: UserDefaults.standard.string(forKey: Self.key))
            keeps = true
        }
    }

    /// The picker „Design“.
    var draft: DesignDraft {
        get { current }
        set {
            guard newValue != current else { return }
            current = newValue
            guard keeps else { return }
            UserDefaults.standard.set(newValue.rawValue, forKey: Self.key)
        }
    }
}
