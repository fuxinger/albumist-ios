import Foundation
import Testing
import AlbumistTestSupport

/// A88 (7), decision Fuchs 1.12.2026 (E30-20): the access page of the first start asks
/// "Wie genau sollen deine Orte sein?" with no choice made for the user, "Weiter" waits for the
/// choice, and the choice reaches the analysis before its first run. The App does not build on
/// Linux, so these read its code; that the pipeline asks no geocoder with the switch off is
/// tested on the core (`allowOnlineGeocoding = false` in the engine tests).
@Suite("Place-name choice on the access page")
struct PlaceNamesChoiceSourceTests {
    static func onboarding() throws -> String {
        AppSource.code(try AppSource.read("App/Albumist/Views/OnboardingView.swift"), keepStrings: true)
    }

    /// No preset: the choice starts as nil, and both rows set it, one to on and one to off.
    @Test func nothingIsChosenForTheUser() throws {
        let view = try Self.onboarding()
        #expect(view.contains("@State private var placeNames: Bool?\n"), "the choice must start empty")
        let choice = try #require(AppSource.body(of: "private struct PlaceNamesChoice: View", in: view))
        #expect(choice.contains("row(online: true, title: \"Mit Städten, Karte und Reise-Filmen\""))
        #expect(choice.contains("row(online: false, title: \"Nur Länder und Regionen\""))
        #expect(choice.contains("Button { choice = online }"))
        // VoiceOver hears which row is chosen.
        #expect(choice.contains(".accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)"))
    }

    /// "Weiter" and "Analyse starten" wait for the choice and say why; only "Einstellungen öffnen"
    /// (no access, nothing is analysed) does not.
    @Test func theButtonWaitsForTheChoice() throws {
        let view = try Self.onboarding()
        let buttons = try #require(AppSource.body(of: "private var accessButton: some View", in: view))
        #expect(buttons.contains(".disabled(starting || placeNames == nil)"), "\(buttons)")
        #expect(buttons.contains(".disabled(asking || starting || placeNames == nil)"), "\(buttons)")
        #expect(buttons.contains("if placeNames == nil {"), "\(buttons)")
        #expect(buttons.contains("Text(\"Wähle zuerst, wie genau deine Orte sein sollen.\")"), "\(buttons)")
        let start = try #require(AppSource.body(of: "private func start()", in: view))
        #expect(start.contains("guard !starting, let placeNames else { return }"), "\(start)")
        #expect(start.contains("model.finishOnboarding(scope: model.analysisScope, onlineGeocoding: placeNames)"), "\(start)")
        let ask = try #require(AppSource.body(of: "private func askForAccess()", in: view))
        #expect(ask.contains("guard !asking, placeNames != nil else { return }"), "\(ask)")
    }

    /// The choice comes before the promises, so at the largest text it is seen before the
    /// pinned button that waits for it.
    @Test func theChoiceComesFirst() throws {
        let page = try #require(AppSource.body(of: "private var access: some View", in: try Self.onboarding()))
        let choice = try #require(page.range(of: "PlaceNamesChoice(choice: $placeNames)"))
        let promise = try #require(page.range(of: "Die Analyse passiert nur auf diesem Gerät."))
        #expect(choice.lowerBound < promise.lowerBound)
    }

    /// The choice is stored and handed to the pipeline before the first run starts: with
    /// "Nur Länder und Regionen" not one place goes to Apple. The diagnostic report says it.
    @Test func theChoiceReachesTheFirstRun() throws {
        let model = AppSource.code(try AppSource.read("App/Albumist/Model/AppModel.swift"), keepStrings: true)
        let finish = try #require(AppSource.body(of: "func finishOnboarding(scope: OrganizationScope, onlineGeocoding: Bool)", in: model))
        let set = try #require(finish.range(of: "settings.privacy.allowOnlineGeocoding = onlineGeocoding"))
        let store = try #require(finish.range(of: "await store?.setValue(settings, forKey: Key.settings)"))
        let update = try #require(finish.range(of: "await pipeline?.update(settings: settings)"))
        let run = try #require(finish.range(of: "startAnalysis(scope: scope, cause: .tap)"))
        #expect(set.lowerBound < store.lowerBound && store.lowerBound < update.lowerBound && update.lowerBound < run.lowerBound,
                "\(finish)")
        #expect(model.contains("place names online \\(settings.privacy.allowOnlineGeocoding)"))
    }
}
