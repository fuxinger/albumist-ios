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

    /// The first opening was seen, or the person did not want to. The number goes up when it was made anew: then it is shown once more.
    static let seenKey = "voyage.beginningSeen.2"

    private(set) var isOn: Bool
    /// The new start page begins with its first opening (`VoyageBeginning`): once, and again when it is asked for in the settings.
    private(set) var beginningIsDue: Bool
    /// The new page did not come up twice in a row, and today's page is back by itself.
    private(set) var gaveUp = false
    @ObservationIgnored private let kept: UserDefaults?

    /// `kept`: nil keeps nothing, so no test changes another one.
    init(in kept: UserDefaults?) {
        self.kept = kept
        let wasOn = kept?.bool(forKey: Self.key) ?? false, isBroken = (kept?.integer(forKey: Self.brokenKey) ?? 0) >= Self.mostBroken
        isOn = wasOn && !isBroken
        gaveUp = wasOn && isBroken
        beginningIsDue = kept.map { !$0.bool(forKey: Self.seenKey) } ?? false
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
        if !on, kept != nil { VoyageKeptStore.forget() }
    }

    func beginningWasSeen() {
        beginningIsDue = false
        kept?.set(true, forKey: Self.seenKey)
    }

    func beginsAgain() { beginningIsDue = true }

    /// For the diagnostic report: whether it is on, and how the thread's last motion went (`SilkPace.line`).
    static var reportLine: String {
        let pace = UserDefaults.standard.string(forKey: VoyageStrip.paceKey) ?? "not moved yet"
        let front = UserDefaults.standard.string(forKey: VoyagePhotoFront.paceKey) ?? "no photo"
        let beginning = UserDefaults.standard.string(forKey: VoyageStory.paceKey) ?? "not seen"
        let first = UserDefaults.standard.string(forKey: VoyagePhotos.paceKey) ?? "none"
        return "new start page \(shared.isOn ? "on" : shared.gaveUp ? "gave up" : "off"), thread \(pace), in front: \(front), \(VoyageEarth.reportLine), "
            + "beginning: \(beginning), first photo: \(first)"
    }

    /// The new page comes up now.
    func begins() { kept?.set((kept?.integer(forKey: Self.brokenKey) ?? 0) + 1, forKey: Self.brokenKey) }

    /// It stood for a while, or the person left the app: it works.
    func stands() { kept?.set(0, forKey: Self.brokenKey) }
}

/// The switch's row at the end of the settings.
struct VoyageSection: View {
    @State private var store = VoyageSwitch.shared
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(\.locale) private var locale

    var body: some View {
        Section {
            Toggle(isOn: Binding { store.isOn } set: { store.turn($0) }) {
                Label { Text(verbatim: words("Neue Startseite (Test)", "New Start Page (Test)")) } icon: { Image(systemName: "photo") }.symbolAboveRowWords()
            }
            .accessibilityIdentifier("settings.voyage")
            if store.isOn {
                Button {
                    store.beginsAgain()
                    navigator?.path = []
                } label: {
                    Label { Text(verbatim: words("Den Anfang noch einmal ansehen", "Watch the Beginning Again")) } icon: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .symbolAboveRowWords()
                }
                .accessibilityIdentifier("settings.voyage.beginning")
            }
            VoyageTypeLicense(words: words("Schrift der neuen Startseite: Cormorant Garamond (SIL Open Font License 1.1)",
                                           "Typeface of the new start page: Cormorant Garamond (SIL Open Font License 1.1)"))
        } footer: {
            Text(verbatim: store.gaveUp
                 ? words("Die neue Startseite ist zweimal nicht gestartet und darum wieder aus. Nur in deinen eigenen Builds.",
                         "The new start page failed to start twice, so it’s off again. Only in your own builds.")
                 : words("Ein Foto, ein Ort, ein Faden: „Eine Reise durch deine Reisen“. Ausschalten bringt sofort alles zurück, wie es war. "
                             + "Nur in deinen eigenen Builds.",
                         "One photo, one place, one thread. Turning it off brings everything back at once. Only in your own builds."))
        }
    }

    /// The settings are drawn in English too, and no German word may stand there (`ScreenChecks.germanWords`, CI 53042748071).
    private func words(_ german: String, _ english: String) -> String { locale.language.languageCode == .english ? english : german }
}
#endif
