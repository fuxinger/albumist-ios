import Foundation
import Testing
import AlbumistTestSupport

/// The UI tests' own helpers, read as source: they build only on a Mac. Each test here comes
/// from a UI run whose failures came from the helpers, not from the app.
@Suite("UI test helpers")
struct UITestHelperSourceTests {
    /// A tap that opens another screen takes the tapped element out of the tree: reading it
    /// afterwards ("UI_STEP_OK … \(all.identifier)") fails the test with "Failed to get matching
    /// snapshot" once the push has ended. UI run 44852630315: flow-other's test1c, test1d, test3,
    /// test4 and test5 failed so right after `openList` had opened the list; flow-full's test1
    /// passed only because its print came before the push ended. What a step reports of the
    /// element is read before the tap.
    @Test func noStepReadsTheElementItJustTapped() throws {
        var found: [String] = []
        for path in AppSource.swiftFiles(under: "App/AlbumistUITests") {
            let lines = try AppSource.read(path).components(separatedBy: "\n")
            for (index, line) in lines.enumerated() {
                // `x.tap()` and the tests' own `tap(x, "step")`. Reads that check the same
                // screen (a selection, a field's value) stay allowed: they read neither the
                // identifier nor the label, which only name the element in a report.
                var names = Set(line.matches(of: /\b(\w+)\.tap\(\)/).map { String($0.1) })
                names.formUnion(line.matches(of: /\btap\((\w+)\s*,/).map { String($0.1) })
                for name in names.subtracting(["app", "self"]) {
                    for later in lines[(index + 1)..<min(lines.count, index + 9)] {
                        if later.contains(" \(name) = ") { break }
                        if later.contains("\(name).identifier") || later.contains("\(name).label") {
                            found.append("\(path):\(index + 1): \(later.trimmingCharacters(in: .whitespaces))")
                        }
                    }
                }
            }
        }
        #expect(found.isEmpty, "\(found)")
    }

    /// The overview's trial-year note has "Alle Jahre" beside its line where that fits and
    /// "Ganze Mediathek dazunehmen" under it where it does not (`ViewThatFits`); the card for an
    /// empty trial year says the latter too. Design wave 1's ring card is narrower: on the
    /// iPhone 18 Pro the note shows the long words, test6 looked for "Alle Jahre" only and left
    /// the trial year on, and every later test of flow-other found "Keine Fotos aus 2026" and
    /// nothing to sort (UI run 44852630315, six failures from one). The UI tests know every
    /// wording, and every test starts with the whole library (`prepare`).
    @Test func theUITestsKnowEveryWordingOfTakingInAllYears() throws {
        let overview = try AppSource.read("App/Albumist/Views/OverviewView.swift")
        let note = try #require(AppSource.body(of: "private func trialNote(", in: overview))
        var words = note.matches(of: /changeScope\(\.all\)\s*\}\s*label:\s*\{\s*TapTarget\("([^"]+)"\)/).map { String($0.1) }
        let empty = try AppSource.read("App/Albumist/Views/EmptyLibraryCard.swift")
        words += empty.matches(of: /Button\("([^"]+)"\)\s*\{\s*model\.changeScope\(\.all\)/).map { String($0.1) }
        #expect(Set(words) == ["Alle Jahre", "Ganze Mediathek dazunehmen"], "the app's wordings changed: \(words)")

        let screens = try UITestScreensSource.read()
        let trialYear = try #require(AppSource.body(of: "enum TrialYear", in: screens))
        let list = try #require(trialYear.firstMatch(of: /static let allYearsWords\s*=\s*\[([^\]]*)\]/))
        let known = Set(list.1.matches(of: /"([^"]+)"/).map { String($0.1) })
        for word in words {
            #expect(known.contains(word), "the UI tests do not know \"\(word)\"")
        }

        let flow = try AppSource.read("App/AlbumistUITests/AlbumistFlowUITests.swift")
        #expect(!flow.contains("button(\"Alle Jahre\")"), "a step still looks for \"Alle Jahre\" only")
        let test6 = try #require(AppSource.body(of: "func test6_AnalysisKeepsGoingThroughBackgroundAndTabs(", in: flow))
        #expect(test6.contains("UITestScreens.TrialYear.allYearsButton(app)"), "test6 does not take in all years by every wording")
        let prepare = try #require(AppSource.body(of: "private func prepare(", in: flow))
        #expect(prepare.contains("UITestScreens.TrialYear.allYearsButton(app)"), "prepare leaves a trial year on")
        // Since prepare repairs it for the tests after, test6 itself must fail when the year stays.
        #expect(test6.contains(/XCTAssertTrue\(gone,/), "test6 only prints whether the trial year went")
    }

    /// The shelves of design wave 1 show two cards and the edge of the third, so the third
    /// card's text runs off the side of the screen by design: UI run 44852630315 failed the
    /// accessibility test at "landscape albums" on the third album of "Von Albumist" ("Neu",
    /// its name and count off the side, and the audit's contrast on the few points of "Neu" on
    /// screen). The tree check and the audit let text pass only in a card that peeks in from a
    /// shelf (`SideShelfCheck`, tested in `SideShelfCheckTests`); any other text that runs off
    /// the side fails as before.
    @Test func theAccessibilityTestLetsOnlyPeekingCardsRunOffTheSide() throws {
        let walk = try AppSource.read("App/AlbumistUITests/AccessibilityUITests.swift")
        let tree = try #require(AppSource.body(of: "private func inspectTree(", in: walk))
        #expect(tree.contains("SideShelfCheck.peekingCard(of:"), "the tree check does not know the shelves")
        #expect(tree.contains("fail(\"text runs off the side of the screen\""), "text running off the side no longer fails")
        // Emptied before the first way out: without a tree nothing of the screen before may excuse a finding (second check of 23.12.2026).
        let emptied = try #require(tree.firstRange(of: "(framesBeforeAudit, pictureFrames, passportPages, peekingCards, rows) = ([:], [], [], [], [])"))
        let leaves = try #require(tree.firstRange(of: "return"))
        #expect(emptied.lowerBound < leaves.lowerBound, "cards of the screen before would count")
        #expect(tree.contains("type == .image && !label.isEmpty && SideShelfCheck.speaksForItsWords(frame, screen: bounds)"))
        #expect(tree.contains("SideShelfCheck.isShelfCard("), "the tree check finds no card beside its text")
        #expect(tree.contains("A11Y_DETAIL"), "a text that fails does not say what lies above it")
        let record = try #require(AppSource.body(of: "private func record(", in: walk))
        // Only what the audit measures on the part on screen: contrast and clipped text. A small
        // target or a missing label on a peeking card fails as anywhere else.
        let exemption = try #require(record.split(separator: "\n").first { $0.contains("SideShelfCheck.inPeekingCard(") })
        #expect(exemption.contains("type == .contrast || type == .textClipped"), "\(exemption)")
        // The second contrast audit must not confirm a finding on screen by a peeking card's
        // text of the same label ("Neu" on every new album).
        let confirm = try #require(AppSource.body(of: "private func confirmContrast(", in: walk))
        #expect(confirm.contains("SideShelfCheck.inPeekingCard("), "the confirmation counts the peeking card")
        let package = try AppSource.read("Package.swift")
        #expect(package.contains("\"SideShelfCheck.swift\""), "Linux does not build the side check")
    }

    /// SwiftPM builds three files of the UI tests for tests of their own (target
    /// `AlbumistUITestLogic`), on Linux and in CI's macOS job. On Apple platforms `CGRect` is
    /// Equatable only through CoreGraphics' own Swift module, which Foundation alone does not
    /// make visible to that build: CI 44862185266 failed to compile `SideShelfCheck.Ancestor:
    /// Equatable` on the Mac, while Linux (whose Foundation has a CGRect of its own) and the
    /// Xcode UI test target (which imports XCTest) built it. Every file of the target and of its
    /// tests that names a CoreGraphics type imports CoreGraphics where it can.
    @Test func theSwiftPMFilesOfTheUITestsImportCoreGraphicsWhereTheyUseIt() throws {
        let package = AppSource.code(try AppSource.read("Package.swift"), keepStrings: true)
        let target = try #require(package.range(of: #"name: "AlbumistUITestLogic""#), "no target AlbumistUITestLogic")
        let sources = try #require(package[target.upperBound...].firstMatch(of: /sources:\s*\[([^\]]*)\]/), "the target lists no sources")
        let files = sources.1.matches(of: /"([^"]+\.swift)"/).map { "App/AlbumistUITests/" + String($0.1) }
        #expect(files.contains("App/AlbumistUITests/SideShelfCheck.swift"), "\(files)")
        var missing: [String] = []
        for path in files + AppSource.swiftFiles(under: "Tests/AlbumistUITestLogicTests") {
            let code = AppSource.code(try AppSource.read(path))
            guard code.contains(/\bCG(Rect|Point|Size|Float|Vector)\b/) else { continue }
            let imports = code.contains(/#if canImport\(CoreGraphics\)\s*import CoreGraphics\s*#endif/)
            if !imports { missing.append(path) }
        }
        #expect(missing.isEmpty, "these files use CoreGraphics types without importing CoreGraphics: \(missing)")
    }

    /// At the largest text size of UI run 44852630315 a swipe left the suggestion's page and the
    /// preview where they were: their "lower" shots equal the first ones and so do their trees,
    /// so their lower parts were never checked. Both have a tall bar of their own at the bottom.
    /// The lower checks scroll by `scrollUp(_:swipes:)`: when the swipes moved nothing on the
    /// screen, it drags inside the part of the page that shows (between the navigation bar and
    /// the page's own bar or the tab bar) and says so.
    @Test func theLowerChecksSeeTheLowerPart() throws {
        let walk = try AppSource.read("App/AlbumistUITests/AccessibilityUITests.swift")
        let code = AppSource.code(walk, keepStrings: true)
        for screen in ["start page", "suggestion detail", "plan", "passport"] {
            let check = "check(\"\\(tag) \(screen) lower\""
            let at = try #require(code.range(of: check), "no lower check of the \(screen)")
            let before = code[..<at.lowerBound].suffix(160)
            #expect(before.contains("scrollUp(\"\\(tag) \(screen) lower\""), "the \(screen)'s lower check follows a bare swipe")
        }
        let scroll = try #require(AppSource.body(of: "private func scrollUp(", in: walk))
        #expect(scroll.contains("XCUIScreen.main.screenshot()"), "the walk does not see whether the swipes moved the page")
        #expect(scroll.contains("press(forDuration:"), "no drag where the swipes moved nothing")
        #expect(scroll.contains("\"plan.bar\"") && scroll.contains("\"proposal.bar\""), "the drag does not keep clear of the page's own bar")
        #expect(scroll.contains("UI_FACT"), "a page the swipes did not move is not reported")
    }

    /// "Anlegen" makes at once only what needs no look first (`AppModel.createNow`: a plan with
    /// something to point out opens the suggestion's page before the free albums are counted).
    /// UI run 44878163259: locked test8 tapped „København V, Mai 2023“, whose page opened instead
    /// of the purchase sheet (an earlier test had left an album of that name in its folder), as
    /// in UI run 44862187776; `FrameUITests.test3` went on to the next card in the same run and
    /// passed. test8 tries the next card too, at most three, and fails only when none opens the
    /// sheet.
    @Test func theLockedCardTestTriesTheNextCardWhenOneIsLookedAtFirst() throws {
        let locked = try AppSource.read("App/AlbumistUITests/AlbumistLockedUITests.swift")
        let test8 = try #require(AppSource.body(of: "func test8_CardWithoutFreeAlbumsOpensThePurchaseSheet(", in: locked))
        #expect(test8.contains(/for attempt in 0\.\.<3/), "test8 taps one card only")
        #expect(test8.contains("cardThatCreates(skipping: attempt)"), "test8 does not go on to the next card")
        #expect(test8.contains("UITestScreens.SuggestionPage.isShown(app)"), "test8 does not see that the card opened its page")
        let finder = try #require(AppSource.body(of: "private func cardThatCreates(", in: locked))
        #expect(finder.contains("element(boundBy: skipped)"), "the cards after the first are never found")
    }

    /// testRemovePhotoFromSuggestion runs last of its group in flow-other: the flows before it
    /// made nearly every suggestion, no area had two open any more and so no "Alle N", and the
    /// test failed on its first step in every UI run of design waves 1 to 3 (the last
    /// 44878163259; test7 before it found its personal place alone on the page). It takes back
    /// the newest plans then, as the locked tests do, through the same helper, which lives in
    /// `UITestScreens` once.
    @Test func theRemovePhotoTestTakesBackPlansWhenNoListIsLeft() throws {
        let flow = try AppSource.read("App/AlbumistUITests/AlbumistFlowUITests.swift")
        let test = try #require(AppSource.body(of: "func testRemovePhotoFromSuggestion(", in: flow))
        #expect(test.contains("UITestScreens.Albums.takeBackNewestPlans(app,"), "no list, and nothing taken back")
        #expect(test.matches(of: /StartPage\.openList\(/).count >= 2, "the list is not looked for again after taking back")
        #expect(test.contains("shot(\"x-"), "a missing list leaves no picture")

        let screens = try UITestScreensSource.read()
        let shared = try #require(AppSource.body(of: "static func takeBackNewestPlans(", in: screens))
        #expect(shared.contains("\"receipt.undo\""), "the shared helper takes nothing back")
        #expect(shared.contains("springboard"), "the shared helper does not answer iOS's question before albums are deleted")
        // The answer is given in its helper, which the shared helper asks with the springboard.
        #expect(shared.contains("finishUndo(app, springboard: springboard)"), "the shared helper does not wait for its undo")
        let confirm = try #require(AppSource.body(of: "private static func finishUndo(", in: screens))
        #expect(confirm.contains("springboard.alerts") && confirm.contains("\"Löschen\""),
                "the shared helper does not answer iOS's question before albums are deleted")
        let locked = try AppSource.read("App/AlbumistUITests/AlbumistLockedUITests.swift")
        let own = try #require(AppSource.body(of: "private func takeBackNewestPlans(", in: locked))
        #expect(own.contains("UITestScreens.Albums.takeBackNewestPlans(app,"), "the locked tests keep a copy of their own")
        #expect(!own.contains("receipt.undo"), "the locked tests keep a copy of their own")

        // A list that is not found says what the page showed instead.
        let start = try #require(AppSource.body(of: "static func openList(", in: screens))
        #expect(start.contains("facts(app)"), "a missing \"Alle N\" does not say what the page showed")
    }

    /// "Keine Reise?" is a popover hanging from the "…" at the top. Where the helper found no
    /// region around it, it tapped at 4 % of the screen's height: the status bar, not around the
    /// popover. UI run 46187668736 (Z11, flow-other test1d, Mac load around 450): the question was
    /// still open 5 s later, and the log did not say which way the helper had tried. The helper
    /// taps away from the dialog, never in the top tenth, and says which way it closed.
    @Test func closingADialogNeverTapsTheStatusBarAndSaysHow() throws {
        let flow = try AppSource.read("App/AlbumistUITests/AlbumistFlowUITests.swift")
        let body = try #require(AppSource.body(of: "private func closeDialog(", in: flow))
        let heights = body.matches(of: /dy:\s*([^)]+)\)/).flatMap { $0.1.matches(of: /\d+\.\d+/).map { Double($0.0) ?? 0 } }
        #expect(!heights.isEmpty, "the helper taps no point of its own any more: check this test")
        #expect(heights.allSatisfy { $0 >= 0.1 }, "a tap in the top tenth hits the status bar: \(heights)")
        #expect(body.contains("closed by \\(way)"), "the log does not say which way the dialog was closed")
        #expect(body.contains("x-dialog-stays"), "a dialog that stays open leaves no screenshot")
    }

    /// "Alle Länder als Liste" sits in the map's sheet, over which the app's bars are still in the
    /// tree: the walk's `tap` took it for a button under the tab bar, swiped the sheet past it and
    /// tapped the map above the sheet (UI run 46569163299, en xxxl dark, "Not opened: atlas").
    /// XCTest scrolls the sheet to it itself (`tapOverMap`, before 1.12.2026 `tapInMapSheet`).
    @Test func theMapSheetsButtonIsScrolledToByXCTest() throws {
        let walk = try AppSource.read("App/AlbumistUITests/AccessibilityUITests.swift")
        #expect(walk.contains("tapOverMap(app.buttons[\"worldmap.countryList\"], \"\\(tag) open the list of countries\", timeout: 30)"))
        #expect(!walk.contains("tap(app.buttons[\"worldmap.countryList\"]"), "the sheet's button goes through the bar-swiping tap again")
        let helper = try #require(AppSource.body(of: "private func tapOverMap(", in: walk))
        #expect(helper.contains("element.tap()") && !helper.contains("swipe"), "\(helper)")
    }

    /// The map in Apple's audit (senior reviews 3 and 4, PR #66): the trips are several
    /// "worldmap.trip" rows, and a query without `.firstMatch` ended test6 with "Multiple matching
    /// elements found" right after the map (contrast run 46717633414). The film is audited from a
    /// row's "Abspielen" (A69) when the first trip tells its photos as a story: run 46725039833
    /// opened Kyoto, a trip in one town, and never reached the film. Over the map every tap goes
    /// straight to its element: `tap` took the story's "Schließen" for a button under a bar and
    /// dragged for 30 s.
    @Test func theMapsAuditTakesTheFirstMatchAndReachesTheFilm() throws {
        let walk = try AppSource.read("App/AlbumistUITests/AccessibilityUITests.swift")
        let map = try #require(AppSource.body(of: "private func auditMap(", in: walk))
        let film = try #require(AppSource.body(of: "private func auditFilm(", in: walk))
        let story = try #require(AppSource.body(of: "private func auditStory(", in: walk))
        let queries = [map, film, story].flatMap { $0.matches(of: /\["worldmap\.[a-z.]+"\](\.firstMatch)?/) }
        #expect(queries.count >= 8, "the map's steps query fewer elements than they did: check this test (\(queries.count))")
        let single = queries.filter { $0.1 == nil }.map { String($0.0) }
        #expect(single.isEmpty, "a query without .firstMatch: \(single)")
        #expect(map.contains("\"worldmap.trip.play\"") && map.contains("auditFilm("), "the film is not reached when the first trip is a story")
        for body in [map, film, story] {
            #expect(!body.contains(" tap(") && !body.contains("(tap("), "a tap over the map goes through the bar-swiping tap")
        }
    }

    /// Night run 51261275913 (23.12.2026, Z447): test4 pressed the first card at y -22, off the screen, because the swipe
    /// that brought it had flung it under the navigation bar. It is dragged between the bars before its frame is read.
    @Test func theLongPressedCardIsBroughtBetweenTheBars() throws {
        let source = try AppSource.read("App/AlbumistUITests/FrameUITests+LongPress.swift")
        let press = try #require(AppSource.body(of: "func longPressACard()", in: source))
        let reached = try #require(press.range(of: "Cards.reach(body, in: app)")), brought = try #require(press.range(of: "Cards.bring(body, in: app)"))
        let read = try #require(press.range(of: "let pressed = body.frame"))
        #expect(reached.upperBound <= brought.lowerBound && brought.upperBound <= read.lowerBound)
        let point = try #require(AppSource.body(of: "func pressLongOnScreen(", in: source))
        #expect(point.contains("frame.midY < band.top || frame.midY > band.bottom"), "a card whose middle lies under a bar is pressed there")
    }

    /// The large library's atlas entry is the last card of a long start page: `reach` swipes it
    /// to the end of the page, its top under the bar "Vorschläge" (frame y 9), and a tap at its
    /// middle (y 116) met the bar's lower edge. The nightly runs 46134025743 and 46251085401 (A41)
    /// failed "atlas took 31 s" without the atlas ever opening. The tap goes to the middle of the
    /// part between the navigation bar and the tab bar, and the log says where that was. Since A43
    /// the card "Deine Welt" opens the map first, the atlas follows from its list; since E30-111 the globe comes
    /// before the map (step "globe").
    /// Since 9.12.2026 through `Cards.tapVisible`, never off the screen: UI night 47968584243 (8.12.)
    /// tapped at y -944 after the swipes of `reach` went only up (the decision is
    /// `ReachPlan.tapPoint`, tested on Linux in `ReachPlanTests`).
    @Test func theLargeAtlasIsTappedBetweenTheBars() throws {
        let source = try AppSource.read("App/AlbumistUITests/DeviceConditionUITests.swift")
        let step = try #require(source.range(of: "timed(\"globe\"").map { String(source[$0.lowerBound...].prefix(900)) })
        #expect(step.contains("UITestScreens.Cards.tapVisible(entry, in: app)"), "the map's entry is not tapped on its visible part")
        #expect(!step.contains("entry.tap()"), "the map's entry is tapped at its own middle again")
        #expect(step.contains("tap at y"), "the log does not say where the tap went")
        let screens = try AppSource.read("App/AlbumistUITests/UITestScreens.swift")
        let tap = try #require(AppSource.body(of: "static func tapVisible(", in: screens))
        #expect(tap.contains("ReachPlan.tapPoint(") && tap.contains("visibleBand(app)"), "the tap is not kept between the bars")
        let band = try #require(AppSource.body(of: "static func visibleBand(", in: screens))
        #expect(band.contains("navigationBars.firstMatch") && band.contains("tabBars.firstMatch"), "the band is not between the bars")
    }

    /// A card's action in a sideways shelf ("Deine Reisen") can stand partly beyond the screen's side: PR #103's UI run
    /// 48255206604 (test8) tapped the button's middle at x 427 on a screen 402 pt wide, and nothing opened. `tapAction`
    /// then taps the part on the screen (`tapVisible`, the point from `ReachPlan.tapPoint`, tested in `ReachPlanTests`
    /// "theTapStaysOnTheScreenSideways"), and only then.
    @Test func aCardsActionBeyondTheScreensSideIsTappedOnItsVisiblePart() throws {
        let screens = try AppSource.read("App/AlbumistUITests/UITestScreens.swift")
        let action = try #require(AppSource.body(of: "static func tapAction(", in: screens))
        #expect(action.contains("frame.minX < app.frame.minX || frame.maxX > app.frame.maxX"), "the side of the screen is not checked")
        #expect(action.contains("tapVisible(button, in: app)"), "a button beyond the screen's side is tapped at its own middle")
        let sideways = try #require(action.range(of: "tapVisible(button, in: app)"))
        let plain = try #require(action.range(of: "button.tap()"))
        #expect(sideways.lowerBound < plain.lowerBound, "the plain tap comes before the check of the screen's side")
    }

    /// The sheet "Analyse" opens from its line also when the line is not yet where a tap lands after the
    /// swipes of `reach`: PR #105's UI run 48256239952 gave up there in the English walk at the largest text on the
    /// small iPhone ("the sheet "Analyse" did not open from the start page"). Then XCTest's own tap, which scrolls to
    /// it, as before 9.12., but only while the line is there (Z121: a tap on a line that went away was a hard failure).
    @Test func theAnalysisSheetOpensAlsoWhenItsLineIsFurtherDown() throws {
        let screens = try AppSource.read("App/AlbumistUITests/UITestScreens+Analysis.swift")
        let open = try #require(AppSource.body(of: "private static func tapLine(", in: screens))
        let visible = try #require(open.range(of: "Cards.tapVisible(row, in: app) != nil"), "the line is not tapped on its visible part first")
        let there = try #require(open.range(of: "Cards.frameIfThere(row)"), "the line is not looked for before XCTest's own tap")
        let own = try #require(open.range(of: "row.tap()"), "no tap that scrolls to a line further down")
        #expect(visible.lowerBound < there.lowerBound && there.lowerBound < own.lowerBound, "\(open)")
        #expect(open.contains("UI_FACT the analysis line at y"), "the log does not say where the line was")
    }

    /// The line is in the settings since E30-134: the way there, and back to the start page however the sheet is closed.
    @Test func theAnalysisSheetIsReachedThroughTheSettings() throws {
        let screens = try AppSource.read("App/AlbumistUITests/UITestScreens+Analysis.swift")
        let open = try #require(AppSource.body(of: "static func openSheet(", in: screens))
        let settings = try #require(open.range(of: "guard openSettings(app) else { return false }"))
        let row = try #require(open.range(of: "app.buttons[\"analysis.summary\"]"))
        #expect(settings.lowerBound < row.lowerBound)
        let close = try #require(AppSource.body(of: "static func closeSheet(", in: screens))
        #expect(close.contains("[\"analysis.summary.done\", \"settings.done\"]"), "\(close)")
        let again = try #require(AppSource.body(of: "static func checkAgain(", in: screens))
        let tapped = try #require(again.range(of: "reachable(again).tap()"))
        #expect(again[tapped.upperBound...].contains("closeSheet(app)"), "the settings stay open over the check: \(again)")
        // What the tests read on the start page is the app's marker, with the line's words.
        #expect(try #require(AppSource.body(of: "static func line(", in: screens)).contains("[\"analysis.atRest\"]"))
        let app = try AppSource.read("App/Albumist/Views/LibraryStatusSection.swift")
        #expect(app.contains("\"analysis.atRest\"") && app.contains("\"analysis.summary\""))
    }

    /// Z172 (PR #118, UI run 48951481847, job 150560017042): the app's own check after a run (up to 20 s after "Analyse
    /// fertig" shows) takes the line away, and test6's tap landed where it had stood. While the start page shows "Analyse
    /// fertig", it stands longer than that gap before the settings are opened for the line: in `openSheet`, so `counts` and
    /// `checkAgain` (also the check after a cut-off analysis) wait too, and test6 once.
    @Test func theFinishedLineStandsBeforeEveryTapOnIt() throws {
        let screens = try AppSource.read("App/AlbumistUITests/UITestScreens+Analysis.swift")
        let open = try #require(AppSource.body(of: "static func openSheet(", in: screens))
        let settle = try #require(open.range(of: "settleBeforeTap(app)"), "the line is tapped without letting it settle")
        let tap = try #require(open.range(of: "tapLine(row, in: app)"))
        #expect(settle.lowerBound < tap.lowerBound, "the line settles only after it was tapped")
        #expect(!open.contains("Cards."), "a tap on the line beside `tapLine`")
        let before = try #require(AppSource.body(of: "static func settleBeforeTap(", in: screens))
        #expect(before.contains("guard app.buttons[\"analysis.finished\"].exists else { return }") && before.contains("settle(app)"), "\(before)")
        let settling = try #require(AppSource.body(of: "private static func settle(", in: screens))
        #expect(settling.contains("(finished.exists ? finished : line(app)).snapshot()"), "\(settling)")
        #expect(settling.contains("snapshot.identifier == \"analysis.finished\" ? finishedStands : otherStands"), "\(settling)")
        #expect(screens.contains("static let finishedStands: TimeInterval = 24"), "\"Analyse fertig\" stands less than the gap")
        for helper in ["static func counts(", "static func checkAgain("] {
            let call = try #require(AppSource.body(of: helper, in: screens))
            #expect(call.contains("openSheet(app)"), "\(helper) taps the line itself")
        }
        let flow = try AppSource.read("App/AlbumistUITests/AlbumistFlowUITests.swift")
        #expect(!flow.contains("analysisLineStands"), "test6 waits a second time")
    }

    /// Z305 (UI run 50087889153, job 154437053804): the line had stood 24 s, and the app's own check began at the very tap.
    /// The wait cannot rule that out, so `openSheet` taps the line once more after that check: only when it is gone within
    /// 3 s after the tap with no sheet open, once, counted. A line still there after a tap that opened nothing stays a
    /// failure.
    @Test func aLineThatWentAtTheTapIsTappedOnceMore() throws {
        let screens = try AppSource.read("App/AlbumistUITests/UITestScreens+Analysis.swift")
        let open = try #require(AppSource.body(of: "static func openSheet(", in: screens))
        let gone = try #require(open.range(of: "UITestWait.holds(timeout: 3) { done.exists || !row.exists }"), "the line may go at any time")
        let same = try #require(open.range(of: "let went = settledOrGone && !done.exists"))
        let waited = try #require(open.range(of: "if tapped, done.waitUntilExists(timeout: timeout) { return true }"))
        #expect(gone.lowerBound < same.lowerBound && same.lowerBound < waited.lowerBound, "asked only after the sheet's wait: \(open)")
        let only = try #require(open.range(of: "guard went, !done.exists else { return done.exists }"), "tapped again without the line gone")
        let back = try #require(open.range(of: "guard row.waitUntilExists(timeout: 120) else { return false }"), "tapped before the line is back")
        let counted = try #require(open.range(of: "UI_FLAKY_RETRY \\(StallReportAtTestEnd.running)"), "the second tap is not counted")
        #expect(only.lowerBound < back.lowerBound && back.lowerBound < counted.lowerBound, "\(open)")
        #expect(open.components(separatedBy: "tapLine(row, in: app)").count == 3, "not exactly one tap and one more: \(open)")
    }

    /// Z314 (UI run 50136168250, job 154614431187): under a very high Mac load the tap around "Keine Reise?" never reached the
    /// app; the popover stood 18 s later, unchanged to the pixel. Every tap around a popover goes through one helper, which
    /// makes it once more only while popover and region still stand after 5 s, counted; `closeDialog` still fails after that.
    @Test func aLostTapAroundAPopoverIsMadeOnceMoreAndCounted() throws {
        let flow = try AppSource.read("App/AlbumistUITests/AlbumistFlowUITests.swift")
        let body = try #require(AppSource.body(of: "private func tapAroundPopover(", in: flow))
        let only = try #require(body.range(of: "guard !UITestWait.holds(timeout: 5, { !gone.exists }), around.exists else { return }"), "\(body)")
        let counted = try #require(body.range(of: "UI_FLAKY_RETRY \\(UITestWait.testID(self))"), "the second tap is not counted")
        let again = try #require(body.range(of: "guard around.exists else { return }"), "the second tap may find nothing: a hard failure")
        #expect(only.lowerBound < counted.lowerBound && counted.lowerBound < again.lowerBound)
        #expect(flow.components(separatedBy: "around.tap()").count == 3, "a tap around a popover beside the helper, or a third one")
        let close = try #require(AppSource.body(of: "private func closeDialog(", in: flow))
        #expect(close.contains("tapAroundPopover(until: title)") && close.contains("UITestWait.disappears(title, what, timeout: 5)"), "\(close)")
        let sheet = try #require(AppSource.body(of: "private func closeSheet(", in: flow))
        #expect(sheet.contains("tapAroundPopover(until: around)"), "\(sheet)")
    }

    /// A test that launched the app again printed only its last launch's file (the app writes it anew, and the
    /// launch record removes it before): the stalls, load steps and readings of every thread (Z107) of the launches
    /// before were lost. Smoke run 49062892543: test1c had two launches and one process line; Mac proof 49065148936:
    /// the first launch's readings came only through the system log. Every launch prints the ended app's file,
    /// after its end (so its last lines are in it) and before the new launch removes it.
    @Test func everyLaunchPrintsTheFileOfTheAppItEnded() throws {
        let helper = try AppSource.read("App/AlbumistUITests/UITestAppEnd.swift")
        let launch = try #require(AppSource.body(of: "static func launch(_ app: XCUIApplication", in: helper))
        let ended = try #require(launch.range(of: "end(app)"))
        let printed = try #require(launch.range(of: "UITestStalls.report()"), "the ended app's file is not printed")
        let removed = try #require(launch.range(of: "UITestLaunchRecord.shared.launching("))
        let started = try #require(launch.range(of: "app.launch()"))
        #expect(ended.upperBound <= printed.lowerBound, "the file is printed before the app ended: its last lines are lost")
        #expect(printed.upperBound <= removed.lowerBound, "the launch record removes the file before it is printed")
        #expect(removed.upperBound <= started.lowerBound)
        let record = try AppSource.read("App/AlbumistUITests/UITestLaunchRecord.swift")
        let launching = try #require(AppSource.body(of: "func launching(", in: record))
        #expect(launching.contains("FileManager.default.removeItem(atPath: watch)"), "the order above guards nothing")
    }
}
