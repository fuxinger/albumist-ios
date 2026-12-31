import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// Where the app says how the analysis stands (E30-134): on the start page while it works or needs the user, else only in the
/// first section of the settings.
@Suite("The analysis on the start page and in the settings")
struct StatusRowsTests {
    static let running = AnalysisCardState.running(nil, slower: nil, appleWait: false, catchingUp: nil)

    /// Fuchs' words and what was promised to him (23.12.2026, 15:36): it stays on the start page while it runs, waits, is
    /// paused or was stopped, and goes afterwards by itself.
    @Test func theStartPageShowsItOnlyWhileItWorksOrNeedsTheUser() {
        func place(_ card: AnalysisCardState?, refining: Bool = false, ended: Bool = false) -> AnalysisPlace {
            AnalysisPlace.make(card: card, refining: refining, ended: ended)
        }
        for card in [Self.running, .waiting(.cooling, nil), .waiting(.charging, nil), .waiting(.photos, nil), .waiting(.busy, nil),
                     .pausing(nil, longer: false), .paused(nil), .finished(photos: 300, proposals: 3)] {
            #expect(place(card) == .startTop, "\(card)")
        }
        // Ended by the device, iOS or the photo access: the reason and "Fortsetzen".
        #expect(place(nil, ended: true) == .startTop)
        // Nothing runs: the page keeps its room.
        #expect(place(nil) == .settingsOnly)
        // A check for new photos is over in a moment; its card would flash at each start of the app. A longer one shows, with Pause.
        #expect(place(.quickCheck(showsPause: false)) == .settingsOnly)
        #expect(place(.quickCheck(showsPause: true)) == .startEnd)
        // The overnight refinement seen in the app needs nothing.
        #expect(place(Self.running, refining: true) == .startEnd)
        #expect(place(.waiting(.cooling, nil), refining: true) == .startEnd)
        // The reason a run was ended for stays while a check runs over it.
        #expect(place(.quickCheck(showsPause: false), ended: true) == .settingsOnly)
    }

    /// Over every state of the analysis: a stop is always on the start page, where its button is, and the settings never say
    /// "Alle Fotos analysiert" while the start page shows the analysis at work.
    @Test func theTwoPlacesNeverDisagree() {
        let ring = SortedCountCard.ring(.init(fully: 3_058, total: 3_150, partially: 0, notCounted: .init()))
        let done = AnalysisDoneLine.all(photos: 14_772)
        for s in OverviewNumbersTests.situations {
            for ended in [false, true] {
                let place = AnalysisPlace.make(card: s.card, refining: false, ended: ended)
                let rows = StatusRows.make(count: ring, card: s.card, ended: ended, done: done)
                let state = "card \(String(describing: s.card)), ended \(ended): \(place) / \(String(describing: rows))"
                #expect(rows?.count == ring, "the ring is gone: \(state)")
                switch rows?.analysis {
                case .stopped?: #expect(place == .startTop, "\(state)")
                case .working?: #expect(place != .settingsOnly, "\(state)")
                case .done?:
                    if case .finished? = s.card { #expect(place == .startTop, "\(state)") } else { #expect(place == .settingsOnly, "\(state)") }
                case .checking?: if case .quickCheck? = s.card {} else { Issue.record("no check runs: \(state)") }
                case nil: Issue.record("no line: \(state)")
                }
            }
        }
    }

    /// The count's row: not while nothing is sorted yet (U-01), and not "Noch nichts sortiert" or "Noch nicht gezählt" beside a
    /// line that says why (A159, point 1). The other states stay, also while the analysis works.
    @Test func theCountHasItsRowWhileItSaysSomething() {
        let done = AnalysisDoneLine.partly(analyzed: 58, photos: 246)
        let held = RecountState(fully: 82, total: 176)
        #expect(StatusRows.make(count: .nothingSortedYet, card: nil, ended: false, done: done) == StatusRows(count: nil, analysis: .done(done)))
        for waiting in [SortedCountCard.counting, .notCountedYet] {
            #expect(StatusRows.make(count: waiting, card: Self.running, ended: false, done: done)?.count == nil)
            #expect(StatusRows.make(count: waiting, card: .paused(nil), ended: false, done: done)?.count == nil)
            #expect(StatusRows.make(count: waiting, card: nil, ended: true, done: done)?.count == nil)
            #expect(StatusRows.make(count: waiting, card: nil, ended: false, done: done)?.count == waiting)
        }
        for said in [SortedCountCard.recounting(held), .recountWaiting(held), .noMainAreaChosen, .nothingToSort(.init())] {
            for card in [nil, Self.running, .paused(nil), .quickCheck(showsPause: false)] {
                #expect(StatusRows.make(count: said, card: card, ended: false, done: nil)?.count == said, "\(said)")
            }
        }
    }

    /// The rows keep the ring's wide column only while it stands there: without it a small check mark stood indented over nothing (A229).
    @Test func theRingsColumnGoesWithTheRing() throws {
        let done = AnalysisDoneLine.all(photos: 244), held = RecountState(fully: 82, total: 176)
        let ring = SortedCountCard.ring(.init(fully: 20, total: 129, partially: 0, notCounted: .init()))
        for (count, hasRing) in [(ring, true), (.counting, true), (.recounting(held), true), (.recountWaiting(held), false), (.notCountedYet, false),
                                 (.noMainAreaChosen, false), (.nothingToSort(.init()), false), (.nothingSortedYet, false)] {
            #expect(StatusRows.make(count: count, card: nil, ended: false, done: done)?.hasRing == hasRing, "\(count)")
        }
        // Each state with a ring draws one, no other does, and the section says it to its rows.
        let section = try AppSource.read("App/Albumist/Views/LibraryStatusSection.swift")
        #expect(AppSource.code(section).contains(".environment(\\.ringCardHasRing, rows.hasRing)"))
    }

    /// Nothing to say, no section: an empty library, the first start.
    @Test func noEmptySection() {
        #expect(StatusRows.make(count: .nothingSortedYet, card: nil, ended: false, done: nil) == nil)
        #expect(StatusRows.make(count: .nothingSortedYet, card: .finished(photos: 0, proposals: 0), ended: false, done: nil) == nil)
        #expect(StatusRows.make(count: .counting, card: Self.running, ended: false, done: nil) == StatusRows(count: nil, analysis: .working))
    }
}

/// The App draws what is decided above (it does not build on Linux, so its code is read).
@Suite("The status rows in the App (E30-134)")
struct StatusRowsSourceTests {
    static func code(_ path: String) throws -> String { AppSource.code(try AppSource.read(path), keepStrings: true) }

    @Test func theStartPageHasNoStatusCard() throws {
        let page = try Self.code("App/Albumist/Views/OverviewView.swift")
        for gone in ["SortedRing", "SortedSheet", "sortedCount", "doneLine", "statusRows", "Fotos analysiert"] {
            #expect(!page.contains(gone), "\(gone) is on the start page again")
        }
        let body = try #require(AppSource.body(of: ["struct OverviewView", "var body: some View"], in: page))
        #expect(body.contains("let place = model.analysisPlace"))
        let top = try #require(AppSource.body(of: ["struct StartTopCards", "var body: some View"], in: page))
        #expect(body.contains("StartTopCards(empty: empty, place: place, showAnalysis: $showAnalysis)"))
        #expect(top.contains("} else if place == .startTop {"))
        #expect(body.contains("showsNote: noteShows(place), note: {"))
        #expect(body.contains("RingCardFrame { StartAnalysisRows(empty: nil, withAnalysis: place == .startEnd, showAnalysis: $showAnalysis) }"))
        let shows = try #require(AppSource.body(of: "private func noteShows(", in: page))
        #expect(shows.contains("place == .startEnd || StartAnalysisRows.trialNoteShows(empty: nil, scope: model.analysisScope)"), "\(shows)")
        // A line only between two rows.
        let rows = try #require(AppSource.body(of: "private func analysisRows(", in: page))
        #expect(rows.contains("if withAnalysis { RingCardSeparator() }"), "\(rows)")
        // The empty library's card says it all: no frame below it with nothing in it (D-19).
        #expect(top.contains("if place != .settingsOnly || StartAnalysisRows.trialNoteShows(empty: empty, scope: model.analysisScope) {"))
    }

    /// "Analyse fertig" goes by itself once it was seen and the user goes on; one nobody saw waits for the next visit.
    @Test func analyseFertigGoesByItself() throws {
        let page = try Self.code("App/Albumist/Views/OverviewView.swift")
        let body = try #require(AppSource.body(of: ["struct OverviewView", "var body: some View"], in: page))
        #expect(body.contains(".onDisappear { model.startPageLeft() }"))
        #expect(body.contains("if phase == .background { model.startPageLeft() }"))
        let model = try Self.code("App/Albumist/Model/AppModel.swift")
        let left = try #require(AppSource.body(of: "func startPageLeft()", in: model))
        #expect(left.contains("guard analysisFinished != nil, finishMoment.played else { return }"), "\(left)")
        #expect(left.contains("analysisFinished = nil") && left.contains("updateCard()"), "\(left)")
    }

    /// The first section of the settings, before "Mediathek"; its sheets are the settings', since a row goes as a run begins.
    @Test func itIsTheFirstSectionOfTheSettings() throws {
        let settings = try Self.code("App/Albumist/Views/SettingsView.swift")
        let form = try #require(AppSource.body(of: ["struct SettingsView", "private var form: some View"], in: settings))
        let first = try #require(form.range(of: "return Form {"))
        let section = try #require(form.range(of: "LibraryStatusSection(sheet: $statusSheet) { countingRequests += 1 }"))
        let above = form[first.upperBound..<section.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        // Only the title of „Neue Startseite (Test)“ (A299) may stand over it: a head without rows, nil in the settings' own sheet.
        #expect(above == "if let head { Section {} header: { head } }", "above it: \(above)")
        let body = try #require(AppSource.body(of: ["struct SettingsView", "var body: some View"], in: settings))
        #expect(body.contains("case .sorted: SortedSheet(model: model) { goesToCounting = true }"), "\(body)")
        #expect(body.contains("case .analysis: AnalysisSummarySheet()"), "\(body)")
        #expect(body.contains(".onChange(of: countingRequests) { showCounting(proxy) }"), "\(body)")
        // The switches it scrolls to have ids of their own: the list of areas above has the same areas.
        #expect(form.contains(".id(CountingRow(area: area))"))
        let rows = try Self.code("App/Albumist/Views/LibraryStatusSection.swift")
        #expect(!rows.contains(".sheet("), "a sheet on a row that may go")
    }

    /// While the start page shows the analysis, the settings name no second number for it.
    @Test func theSettingsNameNoSecondNumberMeanwhile() throws {
        let rows = try Self.code("App/Albumist/Views/LibraryStatusSection.swift")
        let row = try #require(AppSource.body(of: "private func analysisRow(", in: rows))
        #expect(!row.contains(".formatted()"), "\(row)")
        for words in ["Analyse läuft", "Wie weit sie ist, siehst du auf der Startseite.", "Sucht neue Fotos", "Analyse pausiert",
                      "Auf der Startseite geht es weiter."] {
            #expect(row.contains("\"\(words)\""), "\(words)")
        }
    }

    /// What the tests read on the start page is never drawn outside a UI run.
    @Test func theMarkerIsForUIRunsOnly() throws {
        let rows = try Self.code("App/Albumist/Views/LibraryStatusSection.swift")
        let marker = try #require(AppSource.body(of: ["struct AnalysisAtRestMarker", "var body: some View"], in: rows))
        #expect(marker.contains("if UITestSupport.isRunning, case .done(let line)? = model.statusRows?.analysis {"), "\(marker)")
        #expect(marker.contains("\"analysis.atRest\""))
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
}
