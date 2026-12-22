import XCTest

/// The analysis and the trial year as the UI tests reach them (`UITestScreens`; a file of its
/// own for SwiftLint's file length).
extension UITestScreens {
    // MARK: Analysis

    @MainActor
    enum Analysis {
        /// The start page's line once nothing runs (`analysis.summary`: "Alle N Fotos analysiert",
        /// "58 von 246 Fotos analysiert" or "Analyse fertig"), or right after a long run ("Analyse
        /// fertig", "N Vorschläge warten auf dich.", `analysis.finished`). Each opens the sheet
        /// "Analyse". No line without a photo since D-19 (design panel A144): the card for an empty
        /// library says it, where "Analyse aktuell" said it once more below it.
        static func line(_ app: XCUIApplication) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "identifier IN %@", ["analysis.summary", "analysis.finished"])).firstMatch
        }

        /// Nothing runs and nothing waits: no "Pause", and the start page shows its line (a run
        /// that waits for the device or for Photos shows its card instead), or the card for an
        /// empty library, which has no line below it since D-19 and shows only once the analysis
        /// went through (`EmptyLibraryState.evaluate`). The Pause button first: one query while
        /// the analysis runs; the card only when there is no line.
        static func isIdle(_ app: XCUIApplication) -> Bool {
            !app.buttons["Pause"].exists && (line(app).exists || emptyLibraryCard(app).exists)
        }

        /// The card for an empty library or one with nothing to suggest (`EmptyLibraryCard`,
        /// `overview.libraryHint`).
        static func emptyLibraryCard(_ app: XCUIApplication) -> XCUIElement {
            app.descendants(matching: .any)["overview.libraryHint"]
        }

        /// Opens the sheet "Analyse" from the start page's line; true once its "Fertig" shows, by its
        /// identifier, in any language (test6 opens it in its English largest-text walk; the
        /// German headline did not match there, second review of S5). False when the line went away
        /// before the tap: the line goes as soon as a run begins (a library that still grows), and a tap
        /// on it then was a hard failure (UI night 47596792864, 6.12., test11: "Failed to get matching
        /// snapshot … analysis.summary, analysis.finished", Z121); `Cards.tapVisible` taps it only while it is there,
        /// XCTest's own tap a line that is there but not yet where a tap lands after the swipes of `reach`.
        @discardableResult
        static func openSheet(_ app: XCUIApplication, timeout: TimeInterval = 10) -> Bool {
            let done = app.buttons["analysis.summary.done"]
            if done.exists { return true }
            let row = line(app)
            guard row.waitUntilExists(timeout: timeout) else {
                print("UI_FACT no analysis line (analysis.summary, analysis.finished) to open the sheet \"Analyse\"")
                return false
            }
            settleBeforeTap(app)
            let finished = app.buttons["analysis.finished"]
            let stoodOnTop = finished.exists
            let tapped = tapLine(row, in: app)
            // Z305: "Analyse fertig" went at the very tap, for the app's own check (0.2 s after it there). Only a line gone
            // within 3 s, and once: one that stands and opens nothing stays a failure, also when a check moves it later.
            let settledOrGone = UITestWait.holds(timeout: 3) { done.exists || !finished.exists }
            let went = stoodOnTop && settledOrGone && !done.exists
            if tapped, done.waitUntilExists(timeout: timeout) { return true }
            guard went, !done.exists, !finished.exists else { return done.exists }
            guard settle(app) else { return false }
            print("UI_FLAKY_RETRY \(StallReportAtTestEnd.running) \"Analyse fertig\" went \(tapped ? "as it was tapped" : "before the tap") "
                  + "(the app's own check), its new line in the ring card tapped")
            return tapLine(row, in: app) && done.waitUntilExists(timeout: timeout)
        }

        /// Taps the analysis line where it can be seen; false with nothing tapped when the line is gone.
        private static func tapLine(_ row: XCUIElement, in app: XCUIApplication) -> Bool {
            Cards.reach(row, in: app)
            if Cards.tapVisible(row, in: app) != nil { return true }
            // There, but not in the band after the swipes of `reach` (PR #105, UI run 48256239952: the English walk
            // at the largest text on the small iPhone, where the start page is long and the line far down). XCTest's
            // own tap scrolls to it, as before 9.12.; only while the line is there (Z121). The fact says where it was.
            guard let frame = Cards.frameIfThere(row) else {
                print("UI_FACT the analysis line went away before the tap: no sheet \"Analyse\"")
                return false
            }
            let band = Cards.visibleBand(app)
            print("UI_FACT the analysis line at y \(Int(frame.minY)) to \(Int(frame.maxY)), not between \(Int(band.top)) and "
                  + "\(Int(band.bottom)) after the swipes: XCTest's own tap")
            row.tap()
            return true
        }

        /// How long "Analyse fertig" on top stands unchanged before a tap on the line, and a line that took its place
        /// (`settleBeforeTap`, Z172).
        static let finishedStands: TimeInterval = 24
        static let otherStands: TimeInterval = 3

        /// Z172 (PR #118, UI run 48951481847, job 150560017042, 12.12.2026): "Analyse fertig" stands on top of the page
        /// (`analysis.finished`, `OverviewView.analysisOnTop`), and a run that saw changes in Photos is followed by a
        /// quick check of the app's own (`LibraryChangeWatcher.scheduleCatchUp`: 20 s after the run's end at the
        /// earliest, 3 s after "Analyse fertig" when the end took longer), whose card sits in the ring card further
        /// down. In test6 the tap on "Analyse fertig" came as that check began and landed where the line had just stood:
        /// no sheet in 10 s. So before a tap that line stands unchanged `finishedStands` s with nothing running, longer
        /// than that gap; a line that takes its place (the check's own, in the ring) `otherStands` s. Up to 120 s, then
        /// the tap as before (not asserted: the sheet is). Any other line is tapped at once. The time and the line are
        /// in the log. Every tap on the line goes through here (`openSheet`, so `counts` and `checkAgain`) since the
        /// test helpers' PR after #118, where test6 alone waited so.
        ///
        /// The wait makes that check at the tap rare, it cannot rule it out: Photos may tell of a change at any time
        /// (Z305, UI run 50087889153, job 154437053804, 17.12.2026). There the line had stood 24 s and was in every look
        /// until 16:10:30.6, the tap came at 16:10:31.1 and took 1.6 s, and at 16:10:32.8 the ring card already said
        /// "Alle 247 Fotos analysiert, Gerade eben geprüft". So `openSheet` looks once for the line in its new place.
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
                let snapshot = isIdle(app) ? (try? line(app).snapshot()) : nil
                let now = snapshot.map { "\($0.identifier) '\($0.label)'" }
                if now != shown {
                    shown = now
                    since = Date()
                }
                guard let snapshot else { return false }
                let needed = snapshot.identifier == "analysis.finished" ? finishedStands : otherStands
                return Date().timeIntervalSince(since) >= needed
            }
            print("UI_TIMING analysis line before the tap \(Int(Date().timeIntervalSince(started))) s "
                  + "(\(stands ? "stood" : "did not stand")): \(shown ?? "no line")")
            return stands
        }

        /// Closes the sheet "Analyse" if it is open.
        static func closeSheet(_ app: XCUIApplication) {
            let done = app.buttons["analysis.summary.done"]
            guard done.exists else { return }
            done.tap()
            _ = UITestWait.holds(timeout: 5) { !done.exists }
        }

        /// The sheet's headline: "Alle N Fotos analysiert", "N von M Fotos analysiert" or
        /// "Analyse aktuell" (no photo; the line on the page is a button, never a text).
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

        /// The counts once nothing runs, or nil when the page shows no line within `wait` (or it
        /// went while it was read: a run started; none without a photo, D-19). "Alle N Fotos
        /// analysiert" is read from the line (nothing follows later then); "58 von 246 Fotos
        /// analysiert" and "Analyse fertig" (something follows later, or a run that just
        /// finished) from the sheet "Analyse", which also says how many photos could not be
        /// read; it is opened and closed again. A line or a sheet that cannot be read is
        /// `readFailed`, never complete (it was, while `try?` gave nil).
        static func counts(_ app: XCUIApplication, wait: TimeInterval = 3) -> Counts? {
            let row = line(app)
            guard row.waitUntilExists(timeout: wait) else { return nil }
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
            // "58 von 246 Fotos analysiert" or "Analyse fertig": the sheet says how far, and what
            // could not be read.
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
            let note = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "konnten noch nicht gelesen")).firstMatch
            let noteLabel = note.exists ? (try? note.snapshot())?.label : nil
            let unreadable = noteLabel.map { $0.split(separator: " ").first.map(number) ?? 0 } ?? 0
            return Counts(label: label, analyzed: analyzed, photos: photos, unreadable: unreadable, loads: loads)
        }

        /// "Neu prüfen" in the sheet "Analyse" (it closes the sheet as the check starts).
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
    /// What the start page and the sheet "Analyse" say about the photos.
    struct Counts {
        /// What was read: the line ("Alle 246 Fotos analysiert, …") or the sheet's headline
        /// ("58 von 246 Fotos analysiert").
        let label: String
        let analyzed: Int
        let photos: Int
        /// "12 Fotos konnten noch nicht gelesen werden", 0 without the note.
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
