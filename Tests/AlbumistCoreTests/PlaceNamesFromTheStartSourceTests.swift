import Foundation
import Testing
import AlbumistCore
import AlbumistTestSupport

/// Place names from Apple from the start (decision Fuchs 21.12.2026, E30-98: "mach immer mit Städten"; it replaces the
/// question of E30-20): the access page of the first start asks nothing about places, says before the first analysis what
/// goes to Apple and where to turn it off, and the end of the onboarding touches no setting. The App does not build on
/// Linux, so these read its code; the first run itself is tested on the Mac (`AppModelPlaceNamesTests`), and that nothing
/// goes to Apple with the switch off on the core (`NetworkConsentAtTheReadTests`).
@Suite("Place names from the start")
struct PlaceNamesFromTheStartSourceTests {
    static func onboarding() throws -> String {
        AppSource.code(try AppSource.read("App/Albumist/Views/OnboardingView.swift"), keepStrings: true)
    }

    /// No question and nothing to choose, and no button waits for an answer.
    @Test func theFirstStartAsksNothingAboutPlaces() throws {
        let view = try Self.onboarding()
        for gone in ["PlaceNamesChoice", "placeNames", "Wie genau sollen deine Orte sein?", "access.chooseFirst", "access.places.online"] {
            #expect(!view.contains(gone), "\(gone)")
        }
        let button = try #require(AppSource.body(of: "private var accessButton: some View", in: view))
        #expect(button.contains(".disabled(starting)") && button.contains(".disabled(asking || starting)"), "\(button)")
        #expect(button.components(separatedBy: ".disabled(").count - 1 == 2, "\(button)")
    }

    /// The sentence stands among the promises of the access page, whose button starts the first analysis, and names the
    /// switch as the settings do; it is no small footnote (A144, D-65).
    @Test func theAccessPageSaysItBeforeTheFirstAnalysis() throws {
        let page = try #require(AppSource.body(of: "private var access: some View", in: try Self.onboarding()))
        let said = "\(PromiseWordingTests.placeNamesDE), nie ein Foto."
            + " Das kannst du in Albumists Einstellungen unter „Orte online genauer bestimmen“ ausschalten."
        let sentence = try #require(page.range(of: "Text(\"\(said)\")"), "\(page)")
        let analysis = try #require(page.range(of: "Die Analyse passiert nur auf diesem Gerät."))
        let footer = try #require(page.range(of: "} footer: {"))
        #expect(analysis.lowerBound < sentence.lowerBound && sentence.upperBound < footer.lowerBound)
        // Shown whatever iOS allows now: above the cards that depend on the access.
        let cards = try #require(page.range(of: "switch model.access {"))
        #expect(sentence.upperBound < cards.lowerBound)
        let list = String(page[sentence.lowerBound..<cards.lowerBound])
        #expect(list.contains(".font(.subheadline)") && !list.contains(".footnote") && !list.contains(".noteText"), "\(list)")
    }

    /// On in a new installation, and the end of the onboarding changes no setting: a switch turned off before (the choice of
    /// an earlier version, a restored copy) stays off.
    @Test func theEndOfTheOnboardingLeavesTheSwitchAsItIs() throws {
        #expect(PrivacySettings().allowOnlineGeocoding)
        let model = AppSource.code(try AppSource.read("App/Albumist/Model/AppModel.swift"), keepStrings: true)
        let finish = try #require(AppSource.body(of: "func finishOnboarding(scope: OrganizationScope)", in: model))
        #expect(!finish.contains("settings") && !finish.contains("allowOnlineGeocoding"), "\(finish)")
        let steps = ["onboardingDone = true", "startAnalysis(scope: scope, cause: .tap)"]
        let places = try steps.map { step in try #require(finish.range(of: step), "\(step)").lowerBound }
        #expect(places == places.sorted(), "\(finish)")
        // The diagnostic report names the setting.
        #expect(model.contains("place names online \\(settings.privacy.allowOnlineGeocoding)"))
    }

    /// Only the switch in the settings turns place names on or off: whatever else the app does with the settings (a start, an
    /// update, a restore), it never sets this one, so a "no" stays one (second review of 22.12.2026, M4: a start that turned
    /// it on again passed every test).
    @Test func nothingButTheSwitchChangesIt() throws {
        let assignment = try Regex(#"allowOnlineGeocoding\s*(=[^=]|\.toggle)"#)
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            let code = AppSource.code(try AppSource.read(path), keepStrings: true)
            #expect(code.firstMatch(of: assignment) == nil, "\(path) sets the switch")
            let bindings = code.components(separatedBy: "$model.settings.privacy.allowOnlineGeocoding").count - 1
            #expect(bindings == (path.hasSuffix("/SettingsView.swift") ? 1 : 0), "\(path)")
        }
        for path in AppSource.swiftFiles(under: "Sources") where !path.contains("TestSupport") {
            let code = AppSource.code(try AppSource.read(path), keepStrings: true).replacing("var allowOnlineGeocoding = true", with: "")
            #expect(code.firstMatch(of: assignment) == nil, "\(path) sets the switch")
        }
    }

    /// The switch stays in the settings and says under it what it is for and what turning it off changes: nothing goes to
    /// Apple any more, and the towns found before stay (`PlaceNamesTurnedOffLaterTests`; "shows only countries" was wrong,
    /// second review of 22.12.2026, M3).
    @Test func theSwitchSaysWhatIsMissingWithoutIt() throws {
        let settings = AppSource.code(try AppSource.read("App/Albumist/Views/SettingsView.swift"), keepStrings: true)
        let toggle = try #require(settings.range(of: "Toggle(isOn: $model.settings.privacy.allowOnlineGeocoding) {"))
        let label = String(settings[toggle.upperBound...].prefix(500))
        #expect(label.contains("Text(\"Orte online genauer bestimmen\")"), "\(label)")
        #expect(label.contains("Text(\"Für Städte, Karte und Reise-Filme. Ausgeschaltet geht kein Ort an Apple, gefundene Städte bleiben.\")"),
                "\(label)")
    }
}
