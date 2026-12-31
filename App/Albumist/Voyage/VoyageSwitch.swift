#if ALBUMIST_OWNER
import Observation
import SwiftUI

/// „Neue Startseite (Test)“ in the settings of Fuchs' own builds (A299, Fuchs 31.12.2026: „Kann starten“): with it on the app begins with the
/// draft „Eine Reise durch deine Reisen“ (A289) instead of its four tabs. Off from the start; off, the app is the one it was.
@MainActor @Observable
final class VoyageSwitch {
    static let shared = VoyageSwitch(in: UITestSupport.isRunning || Purchases.hostsUnitTests ? nil : .standard)
    static let key = "voyage.isOn"
    /// Starts of the new page that did not last: it was just open when the app went away without a word, as it does in a crash.
    static let brokenKey = "voyage.brokenStarts"
    static let mostBroken = 2

    private(set) var isOn: Bool
    /// The new page did not come up twice in a row, and today's page is back by itself.
    private(set) var gaveUp = false
    @ObservationIgnored private let kept: UserDefaults?

    /// `kept`: nil keeps nothing, so no test changes another one.
    init(in kept: UserDefaults?) {
        self.kept = kept
        let wasOn = kept?.bool(forKey: Self.key) ?? false, isBroken = (kept?.integer(forKey: Self.brokenKey) ?? 0) >= Self.mostBroken
        isOn = wasOn && !isBroken
        gaveUp = wasOn && isBroken
        if gaveUp {
            kept?.set(false, forKey: Self.key)
            kept?.set(0, forKey: Self.brokenKey)
        }
    }

    func turn(_ on: Bool) {
        guard on != isOn else { return }
        (isOn, gaveUp) = (on, false)
        kept?.set(on, forKey: Self.key)
        kept?.set(0, forKey: Self.brokenKey)
    }

    /// For the diagnostic report: whether it is on, and how the thread's last motion went (`SilkPace.line`).
    static var reportLine: String {
        let pace = UserDefaults.standard.string(forKey: VoyageStrip.paceKey) ?? "not moved yet"
        let front = UserDefaults.standard.string(forKey: VoyagePhotoFront.paceKey) ?? "no photo"
        return "new start page \(shared.isOn ? "on" : shared.gaveUp ? "gave up" : "off"), thread \(pace), in front: \(front), \(VoyageEarth.reportLine)"
    }

    /// The new page comes up now.
    func begins() { kept?.set((kept?.integer(forKey: Self.brokenKey) ?? 0) + 1, forKey: Self.brokenKey) }

    /// It stood for a while, or the person left the app: it works.
    func stands() { kept?.set(0, forKey: Self.brokenKey) }
}

/// The switch's row at the end of the settings.
struct VoyageSection: View {
    @State private var store = VoyageSwitch.shared

    var body: some View {
        Section {
            Toggle(isOn: Binding { store.isOn } set: { store.turn($0) }) {
                Label { Text(verbatim: "Neue Startseite (Test)") } icon: { Image(systemName: "photo") }.symbolAboveRowWords()
            }
            .accessibilityIdentifier("settings.voyage")
        } footer: {
            Text(verbatim: store.gaveUp
                 ? "Die neue Startseite ist zweimal nicht gestartet und darum wieder aus. Nur in deinen eigenen Builds."
                 : "Ein Foto, ein Ort, ein Faden: „Eine Reise durch deine Reisen“. Ausschalten bringt sofort alles zurück, wie es war. "
                     + "Nur in deinen eigenen Builds.")
        }
    }
}
#endif
