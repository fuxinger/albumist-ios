import XCTest
import UIKit

/// The App Store screenshots (A83, plan `docs/launch/SCREENSHOTS_VIDEO_PLAN.md`): the app on the
/// store library of free travel photos (`-AlbumistUITestStoreLibrary`, Fuchs E30-14 of 1.12.2026;
/// each licence in `design/store-photos/photos/LICENSES.json`), one picture per motif at the
/// simulator's own size (1206 × 2622 on the iPhone Pro, 1320 × 2868 on the Pro Max). Only by
/// hand: `.github/workflows/store-shots.yml` sets ALBUMIST_STORE_SHOTS (the motifs, "1 3" or
/// "all"); everywhere else the test skips itself, as the stress test does (ui.yml's group
/// flow-other runs it as a skip). It gates nothing.
///
/// Each picture goes to ALBUMIST_STORE_SHOTS_OUT on the Mac as PNG (`STORESHOT_FILE` line); when
/// the simulator cannot write there, it is printed as `STORESHOT_JPEG` chunks instead.
@MainActor
final class StoreShotsUITests: XCTestCase {
    private var app = XCUIApplication()
    private let environment = ProcessInfo.processInfo.environment

    /// The motifs this run takes ("all" = 1 to 7).
    private var motifs: Set<Int> {
        let asked = environment["ALBUMIST_STORE_SHOTS"] ?? ""
        if asked == "all" { return Set(1...7) }
        return Set(asked.split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Int($0) })
    }

    /// de or en (ALBUMIST_SCREEN_LANGUAGE, as the screen image tests' German pass).
    private var language: String { environment["ALBUMIST_SCREEN_LANGUAGE"] == "de" ? "de" : "en" }

    /// The free photos: the folder the workflow names, else the repository's next to this file
    /// (the simulator reads the Mac's files).
    private var photos: String {
        if let folder = environment["ALBUMIST_STORE_PHOTOS"], !folder.isEmpty { return folder }
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "design/store-photos/photos").path
    }

    private func launch(dark: Bool = false) {
        app = XCUIApplication()
        let locale = language == "de" ? "de_DE" : "en_US"
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", locale, "-AlbumistUITestUnlocked",
                               "-AlbumistUITestFastStart", "-AlbumistUITestAnalysedLibrary",
                               "-AlbumistUITestStoreLibrary", photos] + (dark ? ["-AlbumistUITestDark"] : [])
        UITestAppEnd.launch(app)
    }

    private var tabs: UITestScreens.Tabs { language == "de" ? .german : .english }

    /// The store library created and analysed: the start page idle on three checks in a row, and
    /// the seed done. The demo card (`demo.card`) shows until the seed is done
    /// (`OverviewView`, `DemoLibrary.isDone`): Mac proof 46549218413 found the start page idle
    /// after 11 s while the seed still wrote, and pictured "Mediathek wird gelesen 0 von 165".
    private func libraryReady() -> Bool {
        let started = Date()
        _ = UITestWait.holds(timeout: 30) { app.tabBars.firstMatch.exists }
        if app.tabBars.buttons[tabs.suggestions].exists { UITestScreens.tabButton(app, tabs.suggestions).tap() }
        var streak = 0
        var said = Date.distantPast
        let ready = UITestWait.holds(timeout: 900, interval: 2) {
            streak = UITestOnboarding.analysisIdle(app) && !app.element(id: "demo.card").exists ? streak + 1 : 0
            // Every 30 s what the wait sees: proof 46553818578 waited 789 s in German, 43 s in English.
            if Date().timeIntervalSince(said) >= 30 {
                said = Date()
                let line = UITestScreens.Analysis.line(app)
                print("STORESHOT_WAIT \(Int(said.timeIntervalSince(started))) s demo \(app.element(id: "demo.card").exists) "
                      + "pause \(app.buttons["Pause"].exists) line \(line.exists ? line.label : "-")") // text: the label is what the log shows
            }
            return streak >= 3
        }
        print("STORESHOT_TIME library \(Int(Date().timeIntervalSince(started))) s \(ready ? "ready" : "NOT READY")")
        return ready
    }

    // MARK: Pictures

    /// The screen as it is, at the simulator's size: PNG into the output folder, else JPEG lines.
    private func picture(_ motif: Int, _ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let image = screenshot.image
        let pixels = "\(Int(image.size.width * image.scale))x\(Int(image.size.height * image.scale))"
        let file = "\(motif)-\(name)-\(language)-\(pixels)"
        if let out = environment["ALBUMIST_STORE_SHOTS_OUT"], !out.isEmpty {
            let url = URL(fileURLWithPath: out).appending(path: file + ".png")
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try screenshot.pngRepresentation.write(to: url)
                print("STORESHOT_FILE \(url.path)")
                return
            } catch {
                print("STORESHOT_FILE_FAILED \(url.path): \(error.localizedDescription)")
            }
        }
        guard let data = image.jpegData(compressionQuality: 0.9) else { return }
        let text = data.base64EncodedString()
        let size = 8000
        let total = (text.count + size - 1) / size
        var start = text.startIndex
        var index = 0
        while start < text.endIndex {
            let end = text.index(start, offsetBy: size, limitedBy: text.endIndex) ?? text.endIndex
            print("STORESHOT_JPEG \(file) \(index + 1)/\(total) \(text[start..<end])")
            start = end
            index += 1
        }
    }

    // MARK: Test

    func testStoreShots() throws {
        try XCTSkipIf(motifs.isEmpty, "Only by hand (store-shots.yml sets ALBUMIST_STORE_SHOTS)")
        continueAfterFailure = true
        print("STORESHOT_RUN motifs \(motifs.sorted()) language \(language) photos \(photos)")
        launch()
        guard libraryReady() else { return XCTFail("The store library was not created and analysed") }

        if motifs.contains(1) {
            // 1 "Every trip becomes an album.": the suggestions with their trips, from the top.
            UITestScreens.tabButton(app, tabs.suggestions).tap()
            _ = UITestWait.holds(timeout: 5) { app.navigationBars.firstMatch.exists }
            app.swipeDown()
            picture(1, "suggestions")
        }
    }
}
