import Foundation
import Observation

/// Whether the settings' hidden sections of Fuchs' own builds show („Kauf (Test)“, E30-86; „Entwurf (Test)“, E30-84):
/// once the version row was tapped five times in a row or held (`HiddenSettingsHold`). Known to this session alone, never
/// kept. Since E30-94 (Fuchs 18.12.2026: „Neuer Film wird Standard“) the film has no switch of its own any more: every trip
/// plays the new film on the satellite map (`StartTravel.film`, `WorldMapView.play`).
@MainActor @Observable
final class HiddenSettingsStore {
    static let shared = HiddenSettingsStore()

    /// The version row was tapped five times or held: the hidden sections show until the app quits. Never kept.
    var revealed = false

    private init() {}
}
