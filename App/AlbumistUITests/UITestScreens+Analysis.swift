import XCTest

/// The analysis and the trial year as the UI tests reach them (`UITestScreens`; a file of its
/// own for SwiftLint's file length).
extension UITestScreens {
    // MARK: Analysis

    @MainActor
    enum Analysis {
        /// The start page while the analysis rests: the UI runs' marker (`AnalysisAtRestMarker`). The line itself is in the
        /// settings since E30-134 (`analysis.summary`: "Alle N Fotos analysiert", "58 von 246 Fotos analysiert", "Fertig, 1
        /// Foto ließ sich nicht lesen" or "Analyse fertig"), and the marker says its words, also beside "Analyse fertig" right
        /// after a long run (`analysis.finished`). None without a photo (D-19, design panel A144): the card for an empty
        /// library says it.
        static func line(_ app: XCUIApplication) -> XCUIElement {
            app.descendants(matching: .any)["analysis.atRest"]
        }

        /// Nothing runs and nothing waits: no "Pause", and the start page shows its line (a run
        /// that waits for the device or for Photos shows its card instead), or the card for an
        /// empty library, which has no line below it since D-19 and shows only once the analysis
        /// went through (`EmptyLibraryState.evaluate`). The Pause button first: one query while
        /// the analysis runs; the card only when there is no line.
        static func isIdle(_ app: XCUIApplication) -> Bool {
            guard !app.buttons["Pause"].exists else { return false }
            return line(app).exists || emptyLibraryCard(app).exists || (readsSettings && restsInSettings(app))
        }

        /// The Release build draws no marker (`UITestSupport.isRunning` is false there), so its one test (`ReleaseSmokeUITests`)
        /// reads the line where a user does, in the settings. Without this it waited 20 minutes beside a finished analysis
        /// (night run 51698181425, 25.12.2026, Z581).
        static let readsSettings = ProcessInfo.processInfo.environment["ALBUMIST_RELEASE_SMOKE"] == "1"

        /// Whether the settings show the analysis' line; they are opened for it and closed again.
        private static func restsInSettings(_ app: XCUIApplication) -> Bool {
            guard openSettings(app) else { return false }
            defer { closeSheet(app) }
            return app.buttons["analysis.summary"].waitUntilExists(timeout: 5)
        }

        /// The card for an empty library or one with nothing to suggest (`EmptyLibraryCard`,
        /// `overview.libraryHint`).
        static func emptyLibraryCard(_ app: XCUIApplication) -> XCUIElement {
            app.descendants(matching: .any)["overview.libraryHint"]
        }

        /// Opens the sheet "Analyse" from the start page through the settings, whose first section has the line; true once its
        /// "Fertig" shows, by its identifier, in any language (test6 opens it in its English largest-text walk; the German
        /// headline did not match there, second review of S5). False when there is no line: it goes as soon as a run begins,
        /// and a tap on it then was a hard failure (UI night 47596792864, 6.12., test11, Z121); `Cards.tapVisible` taps it
        /// only while it is there, XCTest's own tap a line that is there but not yet where a tap lands (`tapLine`).
        @discardableResult
        static func openSheet(_ app: XCUIApplication, timeout: TimeInterval = 10) -> Bool {
            let done = app.buttons["analysis.summary.done"]
            if done.exists { return true }
            guard readsSettings || line(app).waitUntilExists(timeout: timeout) else {
                print("UI_FACT the start page does not show the analysis at rest: no sheet \"Analyse\"")
                return false
            }
            settleBeforeTap(app)
            guard openSettings(app) else { return false }
            let row = app.buttons["analysis.summary"]
            guard row.waitUntilExists(timeout: timeout) else {
                print("UI_FACT no analysis line (analysis.summary) in the settings to open the sheet \"Analyse\"")
                return false
            }
            let tapped = tapLine(row, in: app)
            // Z305: the line went at the very tap, for the app's own check (0.2 s after it there). Only a line gone within 3 s,
            // and once: one that stands and opens nothing stays a failure, also when a check takes its place later.
            let settledOrGone = UITestWait.holds(timeout: 3) { done.exists || !row.exists }
            let went = settledOrGone && !done.exists
            if tapped, done.waitUntilExists(timeout: timeout) { return true }
            guard went, !done.exists else { return done.exists }
            guard row.waitUntilExists(timeout: 120) else { return false }
            print("UI_FLAKY_RETRY \(StallReportAtTestEnd.running) the analysis line in the settings went "
                  + "\(tapped ? "as it was tapped" : "before the tap") (the app's own check), tapped once more after it")
            return tapLine(row, in: app) && done.waitUntilExists(timeout: timeout)
        }

        /// The settings from the start page; true once their "Fertig" shows. An alert of the system in front swallows the tap.
        private static func openSettings(_ app: XCUIApplication) -> Bool {
            let done = app.buttons["settings.done"]
            if done.exists { return true }
            let gear = app.buttons["overview.settings"]
            UITestWait.clearSystemAlert("before the settings for the sheet \"Analyse\"")
            guard gear.waitUntilExists(timeout: 5) else {
                print("UI_FACT no gear (overview.settings) on the start page: no sheet \"Analyse\"")
                return false
            }
            gear.tap()
            let opened = done.waitUntilExists(timeout: 20)
            if !opened { print("UI_FACT the settings did not open within 20 s: no sheet \"Analyse\"") }
            return opened
        }

        /// Taps the analysis line where it can be seen; false with nothing tapped when the line is gone. As it stands first: it is in the
        /// settings' first section. At the largest text on the small iPhone it reaches under the bar at the bottom, and the quick swipe of
        /// `Cards.reach` threw it out of the list, which drops rows far off the screen: "went away before the tap", then 120 s of waiting
        /// for it (night run 52043578495, Z592). Out of reach it comes by slow drags, which stop where it is (`Cards.bring`).
        private static func tapLine(_ row: XCUIElement, in app: XCUIApplication) -> Bool {
            if Cards.tapVisible(row, in: app) != nil { return true }
            Cards.bring(row, in: app)
            if Cards.tapVisible(row, in: app) != nil { return true }
            // There, but not in the band after the drags (PR #105, UI run 48256239952: the English walk at the largest
            // text on the small iPhone, when the line was far down the start page). XCTest's own tap scrolls to it, as
            // before 9.12.; only while the line is there (Z121). The fact says where it was.
            guard let frame = Cards.frameIfThere(row) else {
                print("UI_FACT the analysis line went away before the tap: no sheet \"Analyse\"")
                return false
            }
            let band = Cards.visibleBand(app)
            print("UI_FACT the analysis line at y \(Int(frame.minY)) to \(Int(frame.maxY)), not between \(Int(band.top)) and "
                  + "\(Int(band.bottom)) after the drags: XCTest's own tap")
            row.tap()
            return true
        }

        /// How long "Analyse fertig" stands unchanged on the start page before the settings are opened for the line, and the
        /// marker that took its place (`settleBeforeTap`, Z172).
        static let finishedStands: TimeInterval = 24
        static let otherStands: TimeInterval = 3

        /// Z172 (PR #118, UI run 48951481847, job 150560017042, 12.12.2026): a run that saw changes in Photos is followed by a
        /// quick check of the app's own (`LibraryChangeWatcher.scheduleCatchUp`: 20 s after the run's end at the earliest, 3 s
        /// after "Analyse fertig" when the end took longer), and while it runs the line is not there: a tap that came as the
        /// check began opened no sheet in 10 s. So while the start page shows "Analyse fertig", it stands unchanged
        /// `finishedStands` s with nothing running first, longer than that gap; the marker that takes its place `otherStands`
        /// s. Up to 120 s, then the tap as before (not asserted: the sheet is). With the marker alone the line is tapped at
        /// once. The time and the line are in the log. Every tap on the line goes through here (`openSheet`, so `counts` and
        /// `checkAgain`).
        ///
        /// The wait makes that check at the tap rare, it cannot rule it out: Photos may tell of a change at any time (Z305, UI
        /// run 50087889153, job 154437053804, 17.12.2026). So `openSheet` taps once more after a line that went at the tap.
        static func settleBeforeTap(_ app: XCUIApplication) {
            guard app.buttons["analysis.finished"].exists else { return }
            settle(app)
        }

        /// Waits up to 120 s until the line stands unchanged with nothing running (`settleBeforeTap`); true if it did.
        @discardableResult
        private static func settle(_ app: XCUIApplication) -> Bool {
            let started = Date()
            var shown: String?
            var since = started
            let stands = UITestWait.holds(timeout: 120, interval: 1) {
                let finished = app.buttons["analysis.finished"]
                let snapshot = isIdle(app) ? (try? (finished.exists ? finished : line(app)).snapshot()) : nil
                let now = snapshot.map { "\($0.identifier) '\($0.label)'" }
                if now != shown {
                    shown = now
                    since = Date()
                }
                guard let snapshot else { return false }
                let needed = snapshot.identifier == "analysis.finished" ? finishedStands : otherStands
                return Date().timeIntervalSince(since) >= needed
            }
            print("UI_TIMING the start page's analysis before the tap \(Int(Date().timeIntervalSince(started))) s "
                  + "(\(stands ? "stood" : "did not stand")): \(shown ?? "no line")")
            return stands
        }

        /// Closes the sheet "Analyse" if it is open, and the settings below it: back on the start page.
        static func closeSheet(_ app: XCUIApplication) {
            for id in ["analysis.summary.done", "settings.done"] {
                let done = app.buttons[id]
                guard done.exists else { continue }
                done.tap()
                _ = UITestWait.holds(timeout: 5) { !done.exists }
            }
        }

        /// The sheet's headline: "Alle N Fotos analysiert", "N von M Fotos analysiert" or
        /// "Analyse aktuell" (no photo; the line in the settings is a button, never a text).
        static func headline(_ app: XCUIApplication) -> XCUIElement {
            app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@ OR label == %@", "Fotos analysiert", "Analyse aktuell")).firstMatch
        }

        /// A snapshot of `element`, tried three times half a second apart: the count changes
        /// while the analysis runs, and reading `label` of an element that has just changed is a
        /// hard test failure ("No matches found", flow test 5 in UI run 44038288087, right after
        /// "checking again"). `gone`: the element went away between the tries.
        private static func snapshot(of element: XCUIElement) -> (shot: (any XCUIElementSnapshot)?, gone: Bool) {
            var taken: (any XCUIElementSnapshot)?
            var gone = false
            var tries = 0
            // Three tries end it; the 30 s cap only keeps the wait finite and visible to the
            // time-limit rule (second review of P5-05).
            _ = UITestWait.holds(timeout: 30) {
                tries += 1
                if let snapshot = try? element.snapshot() { taken = snapshot; return true }
                gone = !element.exists
                return gone || tries >= 3
            }
            return (taken, gone)
        }

        private static func number(_ text: Substring) -> Int { Int(text.filter(\.isNumber)) ?? 0 }

        /// The line `counts` reads: the start page's marker, in a Release build the same words in the settings (`readsSettings`),
        /// which stay open until `closeAfterReading`; nil when neither shows within `wait`.
        private static func lineToRead(_ app: XCUIApplication, wait: TimeInterval) -> XCUIElement? {
            guard readsSettings else {
                let marker = line(app)
                return marker.waitUntilExists(timeout: wait) ? marker : nil
            }
            guard openSettings(app) else { return nil }
            let row = app.buttons["analysis.summary"]
            if row.waitUntilExists(timeout: wait) { return row }
            closeSheet(app)
            return nil
        }

        /// The settings `lineToRead` opened in a Release build; nothing to close elsewhere.
        private static func closeAfterReading(_ app: XCUIApplication) {
            if readsSettings { closeSheet(app) }
        }

        /// The counts once nothing runs, or nil when the start page shows no line (`line`) within
        /// `wait` (or it went while it was read: a run started; none without a photo, D-19). "Alle N
        /// Fotos analysiert" is read from the line (nothing follows later then); "58 von 246 Fotos
        /// analysiert", "Fertig, 1 Foto ließ sich nicht lesen" and "Analyse fertig" (something
        /// follows later, or a run that just finished) from the sheet "Analyse", which also says how
        /// many photos could not be read; it is opened and closed again. A line or a sheet that
        /// cannot be read is `readFailed`, never complete (it was, while `try?` gave nil).
        static func counts(_ app: XCUIApplication, wait: TimeInterval = 3) -> Counts? {
            guard let row = lineToRead(app, wait: wait) else { return nil }
            defer { closeAfterReading(app) }
            let read = snapshot(of: row)
            if read.gone { return nil }
            guard let shot = read.shot else {
                print("UI_FACT analysis: the line is on screen but could not be read three times")
                return Counts(label: "(not readable)", analyzed: 0, photos: 0, unreadable: 0, loads: "", readFailed: true)
            }
            let lineLabel = shot.label
            let lineLoads = (shot.value as? String) ?? ""
            if let m = lineLabel.firstMatch(of: #/^Alle ([0-9.]+) Fotos analysiert/#) {
                let photos = number(m.1)
                return Counts(label: lineLabel, analyzed: photos, photos: photos, unreadable: 0, loads: lineLoads)
            }
            // Every other line: the sheet says how far, and what could not be read.
            // Open, and its (German) headline there: the counts are read from it.
            guard openSheet(app), headline(app).waitUntilExists(timeout: 10) else {
                closeSheet(app)
                print("UI_FACT analysis: '\(lineLabel)' and the sheet \"Analyse\" did not open")
                return Counts(label: lineLabel, analyzed: 0, photos: 0, unreadable: 0, loads: lineLoads, readFailed: true)
            }
            defer { closeSheet(app) }
            guard let sheet = snapshot(of: headline(app)).shot else {
                print("UI_FACT analysis: the sheet's count could not be read three times")
                return Counts(label: lineLabel, analyzed: 0, photos: 0, unreadable: 0, loads: lineLoads, readFailed: true)
            }
            let label = sheet.label
            let sheetLoads = (sheet.value as? String) ?? ""
            let loads = sheetLoads.isEmpty ? lineLoads : sheetLoads
            var analyzed = 0, photos = 0
            if let m = label.firstMatch(of: #/([0-9.]+) von ([0-9.]+) Fotos analysiert/#) {
                analyzed = number(m.1)
                photos = number(m.2)
            } else if let m = label.firstMatch(of: #/Alle ([0-9.]+) Fotos analysiert/#) {
                analyzed = number(m.1)
                photos = analyzed
            } else if label != "Analyse aktuell" {
                print("UI_FACT analysis: the sheet says '\(label)'")
                return Counts(label: label, analyzed: 0, photos: 0, unreadable: 0, loads: loads, readFailed: true)
            }
            return Counts(label: label, analyzed: analyzed, photos: photos, unreadable: unreadable(app), loads: loads)
        }

        /// What the sheet "Analyse" says could not be read: the photos tried again later, and those given up (Z490).
        private static func unreadable(_ app: XCUIApplication) -> Int {
            ["analysis.unread.trying", "analysis.unread.title"].reduce(0) { sum, id in
                let note = app.element(id: id)
                let label = note.exists ? (try? note.snapshot())?.label : nil
                return sum + (label?.split(separator: " ").first.map(number) ?? 0)
            }
        }

        /// "Neu prüfen" in the sheet "Analyse" (it closes the sheet as the check starts); then the settings are closed.
        @discardableResult
        static func checkAgain(_ app: XCUIApplication, _ what: String,
                               file: StaticString = #filePath, line: UInt = #line) -> Bool {
            let again = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Neu prüfen"))
            guard openSheet(app), again.firstMatch.waitUntilExists(timeout: 5) else {
                closeSheet(app)
                print("UI_STEP_MISSING \(what): no \"Neu prüfen\" in the sheet \"Analyse\"")
                XCTFail("\(what): no \"Neu prüfen\" in the sheet \"Analyse\"", file: file, line: line)
                return false
            }
            reachable(again).tap()
            print("UI_STEP_OK \(what)")
            _ = UITestWait.holds(timeout: 5) { !app.buttons["analysis.summary.done"].exists }
            closeSheet(app)
            return true
        }
    }

    // MARK: Trial year

    /// The trial year chosen in the settings ("Albumist arbeitet nur mit Fotos aus 2026") and
    /// the way back to the whole library.
    @MainActor
    enum TrialYear {
        /// The words of the button that takes in every year: "Alle Jahre" beside the overview's
        /// note where that fits in one line, "Ganze Mediathek dazunehmen" under it where it does
        /// not (`trialNote`, a `ViewThatFits`), and on the card for an empty trial year
        /// (`EmptyLibraryCard`). Design wave 1's ring card is narrower: on the iPhone 18 Pro the
        /// note shows the long words (UI run 44852630315). `UITestHelperSourceTests` keeps the
        /// list in step with the app.
        static let allYearsWords = ["Alle Jahre", "Ganze Mediathek dazunehmen"]

        /// The button that takes in every year, in whichever words the screen shows it.
        static func allYearsButton(_ app: XCUIApplication) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label IN %@", allYearsWords)).firstMatch
        }

        /// A trial year is on: the overview's note (`analysis.trial`), or the card of a trial year
        /// without photos ("Keine Fotos aus 2026"), which says it and offers the whole library
        /// itself while the note stays away (`EmptyLibraryState.offersAllYears`). The demo library
        /// has no photos of the current year, so test6 sees the card.
        static func shown(_ app: XCUIApplication) -> XCUIElement {
            app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier == %@ OR label BEGINSWITH %@", "analysis.trial", "Keine Fotos aus "))
                .firstMatch
        }
    }
}

/// Beside `Analysis` rather than in it (SwiftLint's nesting).
extension UITestScreens.Analysis {
    /// What the start page's marker and the sheet "Analyse" say about the photos.
    struct Counts {
        /// What was read: the line ("Alle 246 Fotos analysiert, …") or the sheet's headline
        /// ("58 von 246 Fotos analysiert").
        let label: String
        let analyzed: Int
        let photos: Int
        /// "12 Fotos konnten noch nicht gelesen werden" and "1 Foto ließ sich nicht lesen", 0 without either.
        let unreadable: Int
        /// How the image requests ended (the line's or the headline's value in UI runs).
        let loads: String
        /// The line or the sheet was there but could not be read: never taken as complete.
        var readFailed = false

        /// Photos the analysis never came to; unreadable ones it tried and keeps for later.
        var cutOff: Bool { readFailed || analyzed + unreadable < photos }
        /// Every photo analysed, none left unreadable.
        var complete: Bool { !readFailed && analyzed >= photos && unreadable == 0 }

        var unreadableText: String {
            "\(unreadable) of \(photos) photos could not be read ('\(label)', \(loads))"
        }
    }
}
