import Foundation
import Observation

/// The test unlock in Fuchs' own builds (Fuchs 17.12.2026, E30-86: tap „Test-Freischaltung bauen“ on the card „Wie willst du
/// nach den 10 Gratis-Alben weitertesten?“, then „Brauchs sofort“): all films and albums without a purchase, so he tests
/// past the free albums and films while a purchase in TestFlight still needs the paid-apps agreement and the in-app
/// purchase in App Store Connect (A86). On from the start (Fuchs 05:45: „Ist halt meine App“): every build that holds it is
/// one of his own; he switches it off in the settings' section „Kauf (Test)“ (`TestUnlockSection`) to see the purchase as a
/// buyer does, and that choice is kept in the user defaults on this iPhone. `Purchases` asks it
/// for the gates only (`Purchases.purchaseState`): it buys nothing and writes no transaction. Films take no free film;
/// albums made while it is on count as after the purchase, because a finished plan counts its albums whatever the gates
/// said, so they can be added to later for free and their undo gives them back (Fable 17.12.2026, M2). It never reaches
/// a build for testers or the App Store: `.github/hidden-switches.json` lists it, and the gate
/// big stops while the app holds it. A UI run and the unit tests' host never read or keep it, so it never changes a test.
@MainActor @Observable
final class TestUnlockStore {
    static let shared = TestUnlockStore()

    static let key = "purchases.testUnlock"
    private(set) var unlocked: Bool
    /// Whether the section showed in this run of the app: from the moment the switch is on until the app ends, so a
    /// switch just turned off can be turned on again without the hidden gesture (Fable 17.12.2026, K1).
    private(set) var shown: Bool
    @ObservationIgnored private let keeps: Bool

    private init() {
        // The value goes through a local first: an observed property can't be read before every stored property is set.
        let value: Bool
        if UITestSupport.isRunning || Purchases.hostsUnitTests {
            value = false
            keeps = false
        } else {
            value = UserDefaults.standard.object(forKey: Self.key) as? Bool ?? true
            keeps = true
        }
        unlocked = value
        shown = value
    }

    /// The switch „Vollversion (Test)“.
    var isOn: Bool {
        get { unlocked }
        set {
            guard newValue != unlocked else { return }
            unlocked = newValue
            if newValue { shown = true }
            guard keeps else { return }
            UserDefaults.standard.set(newValue, forKey: Self.key)
        }
    }
}
