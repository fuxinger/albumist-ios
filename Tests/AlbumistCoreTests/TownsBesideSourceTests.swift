import Foundation
import Testing
import AlbumistTestSupport

/// Z508: where the app starts and ends asking for the open towns (`AppModel+Towns.swift`; the asking itself: TownCatchUpTests).
/// The app does not build on Linux, so these read its code.
@Suite("Z508: the app asks for the open towns by itself")
struct TownsBesideSourceTests {
    static func model() throws -> String { try AppSource.read("App/Albumist/Model/AppModel.swift") }
    static func towns() throws -> String { try AppSource.read("App/Albumist/Model/AppModel+Towns.swift") }

    /// The code from `start` up to `end`.
    static func part(_ code: String, from start: String, to end: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> String {
        let first = try #require(code.range(of: start), "\(start)", sourceLocation: sourceLocation)
        let last = try #require(code.range(of: end, range: first.upperBound..<code.endIndex), "\(end)", sourceLocation: sourceLocation)
        return String(code[first.lowerBound..<last.lowerBound])
    }

    @Test func startsAfterARunAndOnReturnToTheApp() throws {
        let model = try Self.model()
        let ends = try Self.part(model, from: "follow(settled.next, after: generation)", to: "/// What the end of a run asked for")
        #expect(ends.contains("askForOpenTowns()"))
        let scene = try Self.part(model, from: "func sceneChanged(onScreen: Bool)", to: "func keepRunningInBackgroundIfLong")
        #expect(scene.contains("if onScreen {\n            askForOpenTowns()\n        } else {\n            holdOpenTowns()"))
    }

    /// A run, the refinement, a rebuild and "Pause" end it before the next lookup.
    @Test func makesWayForEverythingElse() throws {
        let model = try Self.model()
        #expect(model.components(separatedBy: "analysis.isRunning = true").count == 3, "a new way to start a run: it holds the towns too")
        #expect(model.components(separatedBy: "analysis.isRunning = true\n        holdOpenTowns()").count == 3)
        #expect(model.contains("analysisResetting = true\n        holdOpenTowns()"))
        #expect(try Self.part(model, from: "func pauseAnalysis()", to: "analysisControl?.pause()").contains("holdOpenTowns()"))
    }

    @Test func asksOnlyWhenItMay() throws {
        let towns = try Self.towns()
        let ask = try Self.part(towns, from: "func askForOpenTowns()", to: "let control")
        for condition in ["towns.control == nil", "isOnScreen", "!analysis.isRunning", "!analysis.isPausedByUser", "runMayStartNow",
                          "restoreFailed == nil", "settings.privacy.allowOnlineGeocoding"] {
            #expect(ask.contains(condition), "\(condition)")
        }
        let page = try Self.part(towns, from: "func askForTownsOfThePage", to: "let control")
        for condition in ["!analysis.isRunning", "runMayStartNow", "restoreFailed == nil", "settings.privacy.allowOnlineGeocoding"] {
            #expect(page.contains(condition), "\(condition)")
        }
    }

    /// Never under the user's eyes: a suggestion's page and the preview hold the new names back, and an album being made too. No
    /// alert and no "Vorschläge werden angepasst" for something the user did not ask for.
    @Test func neverChangesASuggestionTheUserReads() throws {
        let towns = try Self.towns()
        let tell = try Self.part(towns, from: "private func tellOfTowns()", to: "return true")
        #expect(tell.contains("towns.readers == 0, canChangeHome"))
        // Also when the user opens one, or makes an album, while they are being made again: given up.
        #expect(tell.contains("remakeSuggestionsWithTheTowns(pipeline, control)") && tell.contains("guard !control.isPaused else { return false }"))
        #expect(try Self.part(towns, from: "func readsSuggestion(_ reads: Bool)", to: "\n    }").contains("if reads { keepSuggestions() }"))
        #expect(try Self.model().contains("executionClaimed = true\n        keepSuggestions()"))
        for (file, view) in [("ProposalViews", "struct ProposalDetailView: View"), ("PlanReviewView", "struct PlanReviewView: View")] {
            let code = try AppSource.read("App/Albumist/Views/\(file).swift")
            let from = try #require(code.range(of: view)).upperBound
            let end = code.range(of: "\nstruct ", range: from..<code.endIndex)?.lowerBound ?? code.endIndex
            #expect(code[from..<end].contains(".readsSuggestion(model)"), "\(view)")
        }
        let remake = try Self.part(try Self.model(), from: "func remakeSuggestionsWithTheTowns", to: "    }\n\n")
        #expect(!remake.contains("homeChangeRunning") && !remake.contains("message ="))
        #expect(remake.contains("storedDecisions(decisions)"), "what the user chose a moment ago is held")
        #expect(remake.contains("resuggest(always: true, onlyTowns: true, control: control)"))
    }

    /// "Hessen" the user decided about is "Fulda" now (`DecidedPlaces`): the app holds the decisions itself, and lets them go on
    /// with every refresh, before it shows the new suggestions. A pick only an open preview shows is none.
    @Test func whatTheUserDecidedGoesOnInTheAppToo() throws {
        let model = try Self.model()
        let refresh = try Self.part(model, from: "func refreshDerived(", to: "self.snapshot = snapshot")
        #expect(refresh.contains("shown: shownFacts)\n            await followRenamedPlaces()"))
        let goOn = try Self.part(model, from: "func goOn(with renamed: [RenamedPlace])", to: "private func persistDecisions()")
        #expect(goOn.contains("var stored = storedDecisions(decisions)") && goOn.contains("persistDecisions()"))
        #expect(goOn.contains("forKey: Key.titles"))
        // The old one is no longer chosen, but a pick only an open preview shows stays.
        #expect(goOn.contains("if was != nil, stored[place.before] == nil { decisions[place.before] = nil }"))
    }

    /// A home chosen by its region is called by its town also when the photos there had it before (check of 23.12.2026, M1).
    @Test func thePageNamesAHomeWithoutANewAnswer() throws {
        let page = try Self.part(try Self.towns(), from: "func askForTownsOfThePage", to: "askForOpenTowns()")
        #expect(page.contains("await takeTownsOfHomes()\n            if let asked, asked.answered > 0 {"))
    }

    /// "Dein Zuhause" asks for its towns when it opens and after a run, and says that they come instead of only the region.
    @Test func thePageAsksForItsTownsAtOnce() throws {
        let page = try AppSource.read("App/Albumist/Views/HomeSettingsView.swift")
        #expect(page.contains(".onChange(of: model.homesWithoutTown, initial: true) { _, places in model.askForTownsOfThePage(places) }"))
        #expect(page.contains(".onChange(of: regionsOnly, initial: true) { _, places in model.askForTownsOfThePage(places) }"))
        #expect(page.contains("Text(\"Name der Stadt kommt gleich\")"))
        #expect(page.components(separatedBy: "HomeText.townComes").count == 4, "the chosen home, the found one, a place to choose")
    }

    @Test func theReportSaysHowTheTownsCame() throws {
        #expect(try Self.model().contains("lines.append(lookups.reportLine)"))
    }
}
