import XCTest

/// A263 (29.12.2026), only on its proof branch, never merged: whether `XCUIVoiceOverService` (Xcode 27, iOS 27) reads our
/// pages aloud on a simulator of the build Macs, what it says, and what a step costs. It judges nothing.
/// The photos are the demo library, so what is printed is nobody's.
@MainActor
final class VoiceOverProofUITests: XCTestCase {
    func test1_ReadsPagesAloud() throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("needs iOS 27") }
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-AlbumistUITestUnlocked", UITestOnboarding.analysedLibrary, "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        UITestAppEnd.launch(app)
        if app.buttons["onboarding.letsGo"].waitForExistence(timeout: 30) { read("willkommen", app: app) }
        UITestOnboarding.completeIfNeeded(app, in: "voiceover")
        read("startseite", app: app)
        let tabs = app.tabBars.firstMatch.buttons
        for index in 1..<max(1, min(tabs.count, 5)) {
            tabs.element(boundBy: index).tap()
            _ = app.staticTexts.firstMatch.waitForExistence(timeout: 10)
            read("tab\(index)", app: app)
        }
    }

    @available(iOS 27.0, *)
    private func read(_ page: String, app: XCUIApplication, steps: Int = 70) {
        let service = XCUIDevice.shared.voiceOverService
        let begun = Date()
        do {
            try service.enable()
            say(page, "an nach \(seconds(since: begun)) s, enabled=\(service.isEnabled)")
            let first = try service.currentSpeech().utterance
            say(page, "0 | \(first)")
            var last = first
            var same = 0
            for step in 1...steps {
                let started = Date()
                let text = try service.moveForward().utterance
                say(page, "\(step) | \(text) | \(seconds(since: started)) s")
                same = text == last ? same + 1 : 0
                last = text
                if same >= 2 { break }
            }
        } catch {
            say(page, "FEHLER \(error)")
        }
        do { try service.disable() } catch { say(page, "FEHLER beim Ausschalten \(error)") }
        say(page, "fertig nach \(seconds(since: begun)) s")
    }

    private func seconds(since date: Date) -> String { String(format: "%.2f", Date().timeIntervalSince(date)) }

    private func say(_ page: String, _ text: String) {
        print("A263_VO \(page) \(text.replacingOccurrences(of: "\n", with: " / "))")
    }
}
