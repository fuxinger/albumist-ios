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
        // Onboarding first and with VoiceOver off: run 52600510196 failed there after the welcome page had been read.
        UITestOnboarding.completeIfNeeded(app, in: "voiceover")
        read("startseite", app: app)
        let tabs = app.tabBars.firstMatch.buttons
        for index in 1..<max(1, min(tabs.count, 5)) {
            tabs.element(boundBy: index).tap()
            _ = app.staticTexts.firstMatch.waitForExistence(timeout: 10)
            read("tab\(index)", app: app)
        }
    }

    /// A second test, so that the welcome page cannot spoil the others.
    func test2_ReadsWelcomeAloud() throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("needs iOS 27") }
        let app = XCUIApplication()
        app.launchArguments = ["-AlbumistUITestUnlocked", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        UITestAppEnd.launch(app)
        guard app.buttons["onboarding.letsGo"].waitForExistence(timeout: 30) else {
            say("willkommen", "nicht da")
            return
        }
        read("willkommen", app: app)
    }

    /// Reads one page from the first element on. A freshly booted simulator answers "No speech available" for up to two minutes
    /// after VoiceOver came on (Qiita fa26bbb7f84bddf6e09a, Xcode 27.2; our runs 52600510196 and 52606332153 gave up after 38 s),
    /// so the first read waits for an answer that is more than "VoiceOver on". Later, silence is counted and the next step tried.
    @available(iOS 27.0, *)
    private func read(_ page: String, app: XCUIApplication, steps: Int = 45) {
        let service = XCUIDevice.shared.voiceOverService
        let begun = Date()
        do { try service.enable() } catch {
            say(page, "FEHLER beim Einschalten \(error)")
            return
        }
        say(page, "an nach \(seconds(since: begun)) s, enabled=\(service.isEnabled)")
        guard ready(service, page: page) else {
            do { try service.disable() } catch { say(page, "FEHLER beim Ausschalten \(error)") }
            return
        }
        var last = ""
        var same = 0
        var silent = 0
        for step in 0...steps {
            let started = Date()
            do {
                let text = step == 0 ? try service.currentSpeech().utterance : try service.moveForward().utterance
                say(page, "\(step) | \(text) | \(seconds(since: started)) s")
                same = text == last ? same + 1 : 0
                last = text
                silent = 0
            } catch {
                silent += 1
                say(page, "\(step) | STUMM \((error as NSError).code) | \(seconds(since: started)) s")
            }
            if same >= 2 || silent >= 6 { break }
        }
        do { try service.disable() } catch { say(page, "FEHLER beim Ausschalten \(error)") }
        say(page, "fertig nach \(seconds(since: begun)) s")
    }

    /// Waits up to 4 minutes for the first real answer and says how long it took.
    @available(iOS 27.0, *)
    private func ready(_ service: XCUIVoiceOverService, page: String) -> Bool {
        let begun = Date()
        var tries = 0
        var heard = ""
        while Date().timeIntervalSince(begun) < 240 {
            tries += 1
            if let text = try? service.currentSpeech().utterance {
                if text != heard { say(page, "erste Worte nach \(seconds(since: begun)) s, Versuch \(tries): \(text)") }
                heard = text
                let plain = text.lowercased()
                if !plain.isEmpty, !(plain.hasPrefix("voiceover") && plain.count < 16) { return true }
            }
            Thread.sleep(forTimeInterval: 3)
        }
        say(page, "keine Antwort in \(seconds(since: begun)) s, \(tries) Versuche, zuletzt „\(heard)“")
        return false
    }

    private func seconds(since date: Date) -> String { String(format: "%.2f", Date().timeIntervalSince(date)) }

    private func say(_ page: String, _ text: String) {
        print("A263_VO \(page) \(text.replacingOccurrences(of: "\n", with: " / "))")
    }
}
