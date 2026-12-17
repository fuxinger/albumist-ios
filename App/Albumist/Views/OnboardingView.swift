import SwiftUI
import AlbumistCore
import AlbumistEngine

/// First start (decision 1A of 17.11.2026, review P3-04; design DS-09, draft `E5-willkommen`):
/// the welcome with the app's own icon and the four promises, then the photo access, and with
/// the access the first analysis starts at once with the settings as they are (decision 2A:
/// the areas as today, the whole library; since E30-23 towns of several visits on, countries
/// as albums off). The areas, the two switches for place albums and "nur ein Jahr" are in the
/// settings only. iOS asks about notifications when the user taps "Bescheid sagen, wenn
/// fertig" on the analysis card (decision 3B), never here.
///
/// The access page also asks "Wie genau sollen deine Orte sein?" with nothing chosen (decision
/// Fuchs 1.12.2026, E30-20); its button waits for the choice, which `finishOnboarding` stores.
///
/// Every way through: access not asked yet ("Weiter", then the iOS question: full or limited
/// starts the analysis, denied shows the way to the Settings app); denied or restricted before
/// ("Einstellungen öffnen"; back with access, "Analyse starten"); readable before, e.g. a
/// relaunch after the iOS question ("Analyse starten"). Nothing of the onboarding is stored
/// but its end (`onboardingDone`), so a relaunch half way starts at the welcome again;
/// settings an earlier version stored on its areas page stay as they are, and a part of the
/// library stored before is kept (`analysisScope`, `.all` on a first start).
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    /// The access page is pushed (design review W13): the system back button and the swipe
    /// from the edge lead back to the welcome; the welcome itself has no way back.
    enum Step: Hashable { case access }

    @State private var path: [Step]

    /// `path`: the pages pushed at the start; the app always starts on the welcome (`[]`), the
    /// image tests draw the access page too (`ScreenImageTests`, S5).
    init(path: [Step] = []) {
        _path = State(initialValue: path)
    }

    /// Draft of point 3 of the app review A159 (E30-90; `PlacesQuestionDraft`): without the question, on the safe way
    /// (countries and regions); the question comes with the first trip. Only the draft's pictures pass `true`.
    init(path: [Step] = [], placesLater: Bool) {
        _path = State(initialValue: path)
        self.placesLater = placesLater
        _placeNames = State(initialValue: placesLater ? false : nil)
    }

    private var placesLater = false
    /// The iOS question is open (a second tap on "Weiter" does not ask twice).
    @State private var asking = false
    /// The analysis is started (a second tap does not start it twice).
    @State private var starting = false
    /// "Wie genau sollen deine Orte sein?": nil until the user chooses (no choice made for them).
    @State private var placeNames: Bool?
    /// The choice could not be stored (a full disk): said above the button, nothing starts.
    @State private var notStored = false
    private static let notStoredText: LocalizedStringResource =
        "Deine Wahl konnte nicht gespeichert werden. Gib etwas Speicher frei und versuche es noch einmal."

    var body: some View {
        NavigationStack(path: $path) { // Own path: the onboarding pages only, no PushLink (navigation_rule.py OWN_STACKS).
            screen(WelcomePage { go(.access) })
                .navigationDestination(for: Step.self) { step in
                    switch step {
                    case .access: screen(access)
                    }
                }
        }
        // Back from the Settings app (access denied before): the access page shows what iOS
        // allows now ("Analyse starten" once the photos can be read). Not while the iOS
        // question is open: its answer comes with `requestAccess`.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && !asking { Task { await model.refreshAccess() } }
        }
    }

    private func screen(_ content: some View) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .navigationBarTitleDisplayMode(.inline)
    }

    /// Goes one step on; a second tap while the push runs does not add the step twice.
    private func go(_ step: Step) {
        if path.last != step { path.append(step) }
    }

    /// The end of the onboarding: the analysis starts over the part of the library stored
    /// before (the whole library on a first start), the main screen follows.
    private func start() {
        guard !starting, let placeNames else { return }
        starting = true
        notStored = false
        Task {
            // Not stored (a full disk): the page stays, says so, and the button can be tapped again.
            if await !model.finishOnboarding(scope: model.analysisScope, onlineGeocoding: placeNames) {
                notStored = true
                starting = false
                AccessibilityNotification.Announcement(String(localized: Self.notStoredText)).post()
            }
        }
    }

    /// "Weiter": the iOS question; with access (full or limited) the analysis starts at once.
    private func askForAccess() {
        guard !asking, placeNames != nil else { return }
        asking = true
        Task {
            await model.requestAccess()
            asking = false
            if model.access.canRead { start() }
        }
    }

    // MARK: Access

    private var access: some View {
        OnboardingPage {
            IconTile(systemName: "photo.on.rectangle", tint: Theme.accent).scaleEffect(1.4).padding(.bottom, Theme.Spacing.s)
                .hiddenAtAccessibilitySizes()
            Text("Zugriff auf deine Fotos").font(.title.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("Albumist braucht vollen Zugriff, um deine Mediathek zu analysieren und Alben anzulegen.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            // Place names from Apple are chosen here, with no choice made for the user (decision
            // Fuchs 1.12.2026, E30-20, replaces "on by default" of 18.11.): first on the page, so
            // at the largest text the choice is seen before the button that waits for it.
            if !placesLater {
                PlaceNamesChoice(choice: $placeNames)
                    // Fixed while the choice is stored: the rows show what is saved.
                    .disabled(starting)
            }
            // The promises, one per line with its symbol, as on the welcome (usability review
            // U-08). The words are checked word for word (`PromiseWordingTests`).
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Label {
                    Text("Die Analyse passiert nur auf diesem Gerät.").fontWeight(.semibold)
                } icon: {
                    Image(systemName: "lock.iphone").foregroundStyle(Theme.accent)
                }
                // Testers asked exactly here whether "full access" means the app may delete.
                Label {
                    Text("Albumist löscht und verändert nie eines deiner Fotos. Es legt nur Alben an, und jeder Schritt lässt sich rückgängig machen.")
                } icon: {
                    Image(systemName: "checkmark.shield").foregroundStyle(Theme.accent)
                }
            }
            .labelStyle(OnboardingPromiseLabelStyle())
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            switch model.access {
            case .denied, .restricted:
                Card {
                    // Where to tap in the Settings app as a picture instead of a path to learn, like `NoPhotoAccessView`
                    // (A159 point 19; before, the path of iOS 18 and later in words, design review W14).
                    Label("Kein Zugriff auf deine Fotos", systemImage: "exclamationmark.triangle").font(.headline)
                    PhotoAccessSettingsPicture()
                }
            case .limited:
                Card {
                    Label("Nur ausgewählte Fotos", systemImage: "photo.badge.checkmark").font(.headline).accessibilityAddTraits(.isHeader)
                    Text("Albumist analysiert dann nur die Fotos, die du freigegeben hast, und zeigt dir Vorschläge dafür. Alben anlegen kann es erst mit vollem Zugriff, den du später erlauben kannst.")
                }
            default:
                EmptyView()
            }
        } footer: {
            accessButton
        }
    }

    @ViewBuilder private var accessButton: some View {
        if model.access == .denied || model.access == .restricted {
            // iOS does not ask a second time: the way on is the Settings app.
            Button("Einstellungen öffnen") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("access.settings")
        } else {
            VStack(spacing: Theme.Spacing.s) {
                // Waits for the place-name choice, and says so (a grey button alone gives no reason).
                if notStored {
                    Text(Self.notStoredText)
                        .font(.footnote).foregroundStyle(.noteText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("access.notStored")
                } else if placeNames == nil {
                    Text("Wähle zuerst, wie genau deine Orte sein sollen.")
                        .font(.footnote).foregroundStyle(.noteText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("access.chooseFirst")
                }
                if model.access.canRead {
                    // The photos can be read already (a relaunch after the iOS question, or back
                    // from the Settings app): the button says what happens.
                    Button("Analyse starten") { start() }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(starting || placeNames == nil)
                        .accessibilityIdentifier("onboarding.start")
                } else {
                    // "Weiter", not "Zugriff erlauben": a screen before the system prompt must not
                    // read like the consent itself (App Review 5.1.1, plugin review K5).
                    Button("Weiter") { askForAccess() }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(asking || starting || placeNames == nil)
                        .accessibilityIdentifier("access.continue")
                }
            }
        }
    }
}

/// "Wie genau sollen deine Orte sein?" (A88 (7), draft `ortsnamen-schalter-2026-12-01`, decision
/// Fuchs 1.12.2026, E30-20): two rows, neither chosen at first. `true` is "Orte online genauer
/// bestimmen" on (place names and the map from Apple), `false` off (countries and regions from
/// the offline map only). The same switch is in the settings under "Datenschutz".
private struct PlaceNamesChoice: View {
    @Binding var choice: Bool?
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize

    private let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Wie genau sollen deine Orte sein?").font(.headline)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                row(online: true, title: "Mit Städten, Karte und Reise-Filmen",
                    note: "Für Ortsnamen schickt iOS einzelne Aufnahmeorte, etwa einen pro Gegend (nur Koordinaten und die Sprache der Ortsnamen), an Apples Kartendienst, nie ein Foto.")
                Divider().padding(.leading, typeSize.isAccessibilitySize ? Theme.Spacing.l : 52)
                row(online: false, title: "Nur Länder und Regionen",
                    note: "Dein Gerät erkennt sie selbst. Keine Städte und Reise-Filme, statt der Karte ein Länder-Atlas.")
            }
            .background(Theme.card, in: shape)
            // As `Card`: with Increase Contrast the white card gets an edge on the light grey.
            .overlay {
                if contrast == .increased { shape.strokeBorder(Color(uiColor: .separator), lineWidth: 1) }
            }
            Text("Später änderbar in den Einstellungen unter „Orte online genauer bestimmen“.")
                .font(.footnote).foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(online: Bool, title: LocalizedStringKey, note: LocalizedStringKey) -> some View {
        let chosen = choice == online
        return Button { choice = online } label: {
            // At the accessibility sizes the circle stands above the words, which keep the width.
            AdaptiveStack(verticalAlignment: .firstTextBaseline, spacing: Theme.Spacing.m) {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(chosen ? Theme.accent : Theme.noteText)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    // What leaves the iPhone and what does not, in the text's own colour and readable size, not as a
                    // small grey footnote (A144, D-65: "Mit 62 brauche ich dafür die Brille").
                    Text(note).font(.subheadline)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(online ? "access.places.online" : "access.places.offline")
    }
}

/// The promises on the access page: their symbols step aside at the accessibility text sizes,
/// where they would squeeze the text to two or three words a line.
private struct OnboardingPromiseLabelStyle: LabelStyle {
    @Environment(\.dynamicTypeSize) private var typeSize

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m) {
            if !typeSize.isAccessibilitySize { configuration.icon }
            configuration.title
        }
    }
}

/// The welcome (draft `E5-willkommen`): the app's own icon, large, with a calm entrance, its
/// name, the headline and the four promises, word for word as decided and tested
/// (`PromiseWordingTests`). The headline says what happens next, before anything is found: "Aus deinen Fotos werden
/// Reisen." (draft 1 of A95, A95 of E30-17; before it "Deine Fotos, endlich sortiert."). The icon comes in rising a little and settling, the texts follow
/// one after the other; with Reduce Motion everything only fades in.
private struct WelcomePage: View {
    var letsGo: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var shown = false

    var body: some View {
        OnboardingPage {
            VStack(spacing: 0) {
                AppIconImage(side: typeSize.isAccessibilitySize ? 80 : 112)
                    .scaleEffect(shown || reduceMotion ? 1 : 0.86)
                    .entrance(shown, order: 0, calm: reduceMotion)
                    .padding(.bottom, 22)
                Text("Albumist").font(.subheadline.weight(.semibold)).foregroundStyle(.noteText)
                    .entrance(shown, order: 1, calm: reduceMotion)
                    .padding(.bottom, 6)
                Text("Aus deinen Fotos werden Reisen.").font(.largeTitle.weight(.bold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .entrance(shown, order: 1, calm: reduceMotion)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, Theme.Spacing.m)
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                promise("iphone", "Kein Foto wird hochgeladen. Die Analyse läuft auf deinem Gerät.")
                    .entrance(shown, order: 2, calm: reduceMotion)
                promise("lock.shield", "Originale werden nie gelöscht, verändert oder kopiert.")
                    .entrance(shown, order: 3, calm: reduceMotion)
                promise("checklist", "Du siehst jeden Vorschlag, bevor etwas passiert, und kannst alles rückgängig machen.")
                    .entrance(shown, order: 4, calm: reduceMotion)
                promise("rectangle.stack", "Vorhandene Alben werden erkannt und ergänzt statt doppelt angelegt.")
                    .entrance(shown, order: 5, calm: reduceMotion)
            }
        } footer: {
            // The one filled button of the page; there from the start (not part of the entrance).
            Button("Los geht’s", action: letsGo)
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("onboarding.letsGo")
        }
        .onAppear { shown = true }
    }

    private func promise(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            IconTile(systemName: symbol, tint: Theme.accent)
            Text(text).font(.body).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One onboarding page: the content scrolls when it does not fit (large text, small iPhones)
/// and is centered when it does; the button stays at the bottom.
private struct OnboardingPage<Content: View, Footer: View>: View {
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) { content }
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.vertical, Theme.Spacing.l)
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center, for: .alignment)
        .safeAreaInset(edge: .bottom) {
            // One button at a time (each page's footer), large on a long press.
            footer
                .accessibilityShowsLargeContentViewer()
                .frame(maxWidth: 560)
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.vertical, Theme.Spacing.m)
                .frame(maxWidth: .infinity)
                .background(Theme.background)
                .pinnedBar()
        }
    }
}

extension View {
    /// The welcome's entrance: rising a little and fading in, `order` steps after the start;
    /// `calm` (Reduce Motion): only the fade, sooner and without movement.
    fileprivate func entrance(_ shown: Bool, order: Int, calm: Bool) -> some View {
        opacity(shown ? 1 : 0)
            .offset(y: shown || calm ? 0 : 10)
            .animation(calm ? Animation.easeOut(duration: 0.35).delay(0.04 * Double(order))
                            : Animation.spring(duration: 0.7, bounce: 0.18).delay(0.1 + 0.08 * Double(order)),
                       value: shown)
    }
}
