import Foundation
import Observation

/// The test unlock in Fuchs' own builds (Fuchs 17.12.2026, E30-86: tap „Test-Freischaltung bauen“ on the card „Wie willst du
/// nach den 10 Gratis-Alben weitertesten?“, then „Brauchs sofort“): all films and albums without a purchase, so he tests
/// past the free albums and films while a purchase in TestFlight still needs the paid-apps agreement and the in-app
/// purchase in App Store Connect (A86). On from the start (Fuchs 05:45: „Ist halt meine App“): every build that holds it is
/// one of his own; he switches it off in the settings' section „Kauf (Test)“ (`TestUnlockSection`) to see the purchase as a
/// buyer does, and that choice is kept in the user defaults on this iPhone. `Purchases` asks it
/// for the gates only (`Purchases.purchaseState`): it buys nothing, writes no transaction and leaves the free counts as
/// they are. It never reaches a build for testers or the App Store: `.github/hidden-switches.json` lists it, and the gate
/// big stops while the app holds it. A UI run and the unit tests' host never read or keep it, so it never changes a test.
@MainActor @Observable
final class TestUnlockStore {
    static let shared = TestUnlockStore()

    static let key = "purchases.testUnlock"
    private(set) var unlocked: Bool
    @ObservationIgnored private let keeps: Bool

    private init() {
        if UITestSupport.isRunning || Purchases.hostsUnitTests {
            unlocked = false
            keeps = false
        } else {
            unlocked = UserDefaults.standard.object(forKey: Self.key) as? Bool ?? true
            keeps = true
        }
    }

    /// The switch „Vollversion (Test)“.
    var isOn: Bool {
        get { unlocked }
        set {
            guard newValue != unlocked else { return }
            unlocked = newValue
            guard keeps else { return }
            UserDefaults.standard.set(newValue, forKey: Self.key)
        }
    }
}
