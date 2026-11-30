import XCTest

/// Mac proof of A70-K10 (branch claude/mac-proof-s5 only, never merged; CLAUDE.md "Immer" 8): does the
/// start page keep its screen over the background with -AlbumistUITestKeepVisit, and does it change
/// without it (PR #54: 6233 to 6289 pt after the background)? The second launch of
/// AccessibilityUITests.test6 (English, largest text, dark) and the signature of its
/// contrastHangRetry, nothing else.
@MainActor
final class KeepVisitProofUITests: XCTestCase {
    private var app = XCUIApplication()

    func test1_KeepVisitOverTheBackground() {
        continueAfterFailure = true
        seed()
        for keep in [false, true] { compare(keep: keep) }
    }

    private func launch(_ extra: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-AlbumistUITestUnlocked", UITestOnboarding.analysedLibrary] + extra
        UITestAppEnd.launch(app)
    }

    /// Onboarding, demo library and analysis, as the first launch of test6 (German, default size).
    private func seed() {
        launch(["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"])
        let letsGo = app.buttons["onboarding.letsGo"]
        if letsGo.waitForExistence(timeout: 30) {
            letsGo.tap()
            XCTAssertTrue(UITestOnboarding.passAccessPage(app), "onboarding")
        }
        let demo = app.buttons["Beispiel-Mediathek anlegen"]
        if demo.waitForExistence(timeout: 30) {
            demo.tap()
            XCTAssertTrue(UITestOnboarding.demoLibraryCreated(app, timeout: 900), "demo library")
        }
        let idle = UITestOnboarding.waitStable(timeout: 1200) { UITestOnboarding.analysisIdle(app) }
        XCTAssertTrue(idle, "analysis")
        print("KEEPVISIT_SEEDED idle=\(idle)")
    }

    private func compare(keep: Bool) {
        launch(["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL", "-AlbumistUITestDark"]
               + (keep ? ["-AlbumistUITestKeepVisit"] : []))
        let tab = UITestScreens.tabButton(app, "Suggestions")
        if tab.waitForExistence(timeout: 20) { tab.tap() }
        XCTAssertTrue(app.navigationBars["Suggestions"].waitForExistence(timeout: 20), "start page")
        _ = UITestScreens.StartPage.allSuggestions(app).waitForExistence(timeout: 20)
        UITestWait.screenAtRest(app, "keep \(keep) before")
        let before = signature()
        let why = "proof keep \(keep)"
        UITestWait.toBackground(app, why, atLeast: 1, in: self)
        let back = UITestWait.toForeground(app, why, in: self)
        // As contrastHangRetry: answers again, a snapshot in under 2 s, at most 30 s.
        _ = UITestWait.holds(timeout: 30, interval: 1) {
            let asked = Date()
            return (try? self.app.snapshot()) != nil && Date().timeIntervalSince(asked) < 2
        }
        let after = signature()
        UITestWait.screenAtRest(app, "keep \(keep) after")
        let settled = signature()
        let changed = (before ?? []).symmetricDifference(after ?? []).sorted()
        let changedLater = (before ?? []).symmetricDifference(settled ?? []).sorted()
        print("KEEPVISIT_RESULT keep=\(keep) back=\(back) same=\(before != nil && before == after) "
              + "sameAtRest=\(before != nil && before == settled) elements=\(before?.count ?? -1)/\(after?.count ?? -1) "
              + "changed=\(changed.count): \(changed.prefix(6).joined(separator: " / ")) | at rest \(changedLater.count): "
              + changedLater.prefix(6).joined(separator: " / "))
        if keep { XCTAssertEqual(before, after, "the start page changed over the background with the switch") }
    }

    /// As AccessibilityUITests.screenSignature: each element's type, label and frame.
    private func signature() -> Set<String>? {
        guard let root = try? app.snapshot() else { return nil }
        var seen = Set<String>()
        var stack: [any XCUIElementSnapshot] = [root]
        while let node = stack.popLast() {
            let frame = node.frame
            seen.insert(String(format: "%lu '%@' %.0f,%.0f %.0fx%.0f", node.elementType.rawValue, node.label,
                               frame.minX, frame.minY, frame.width, frame.height))
            stack.append(contentsOf: node.children)
        }
        return seen
    }
}
