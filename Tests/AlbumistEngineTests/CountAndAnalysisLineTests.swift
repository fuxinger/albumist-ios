import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// The overview's sorted count and the analysis line below it say one thing (design panel A144, D-19, 16.12.2026).
///
/// Three of the panel's readers saw "Noch nicht gezählt · Die Zahl kommt, sobald die Analyse weiterläuft." right above
/// "Analyse aktuell" with its check mark: two answers to one question, on the start page. "Analyse aktuell" came with
/// no photo counted yet (`AnalysisDoneLine.make` said so for 0 photos), the count card waited for an analysis that had
/// not gone through. And under the card for an empty library ("Noch keine Fotos … Neue Fotos erkennt Albumist von
/// selbst.") the line said the same once more ("Analyse aktuell · Gerade eben geprüft").
///
/// Over every state of the analysis the overview can meet (`OverviewNumbersTests.situations`), with and without
/// photos, analysed in part or all of them, with or without suggestions: the line says done only once the analysis
/// went through, the fact the count card reads (`SortedCountCard.Input.wentThrough`), so never beside "Noch nicht
/// gezählt"; there is no line without a photo; and a finished analysis still says so.
@Suite("The count card and the analysis line agree")
struct CountAndAnalysisLineTests {
    @Test func theLineNeverSaysDoneBesideACountThatIsNotThere() {
        var problems: [String] = []
        var seen: Set<String> = []
        for photos in [0, 4, 300] {
            for analyzed in Set([0, photos / 2, photos]).sorted() {
                for later in [0, 12] {
                    for proposals in [0, 3] {
                        for s in OverviewNumbersTests.situations {
                            var progress = OrganizationStatusResolver.Progress()
                            progress.total = photos
                            progress.unorganized = photos
                            let input = SortedCountCard.Input(
                                progress: progress, settings: OverviewNumbersTests.germanSettings(), hasSuggestions: proposals > 0,
                                analysisRunning: s.running, analysisPaused: s.paused, analysedOnce: s.once, analysisCard: s.card,
                                openSuggestions: proposals)
                            let card = SortedCountCard.make(input)
                            let line = AnalysisDoneLine.make(photos: photos, analyzed: analyzed, givenUp: 0, later: later,
                                                             wentThrough: input.wentThrough)
                            let state = "photos \(photos), analysed \(analyzed), later \(later), proposals \(proposals), "
                                + "running \(s.running), paused \(s.paused), once \(s.once), card \(String(describing: s.card)): "
                                + "\(card) / \(String(describing: line))"
                            seen.insert("\(card)".prefix { $0 != "(" } + " / " + "\(String(describing: line))".prefix { $0 != "(" })
                            problems += Self.problems(card, line, input: input, photos: photos, analyzed: analyzed)
                                .map { $0 + " · " + state }
                        }
                    }
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.count) states, e.g. \(problems.prefix(3))")
        // The grid meets the states of the finding, and the line still says done after a finished analysis.
        #expect(seen.isSuperset(of: ["notCountedYet / nil", "notCountedYet / Optional", "nothingSortedYet / Optional"]),
                "\(seen.sorted())")
    }

    /// What the overview must never show for these facts (see `theLineNeverSaysDoneBesideACountThatIsNotThere`).
    static func problems(_ card: SortedCountCard, _ line: AnalysisDoneLine?, input: SortedCountCard.Input, photos: Int,
                         analyzed: Int) -> [String] {
        var found: [String] = []
        // One fact for both: the test's own reading of "went through", as `OverviewNumbersTests.problems` has it.
        let wentThrough = !input.analysisRunning && !input.analysisPaused && input.analysedOnce
        if input.wentThrough != wentThrough { found.append("the card and the line read different facts") }
        if photos == 0, line != nil { found.append("an analysis line without a photo") }
        if let line, line.isDone {
            if card == .notCountedYet || card == .counting { found.append("done beside a count that is not there") }
            if !wentThrough { found.append("done before the analysis went through") }
        }
        // A finished analysis says so: every photo analysed, nothing running, paused or left to go on with.
        if wentThrough, photos > 0, analyzed == photos, line?.isDone != true { found.append("no done line after a finished analysis") }
        // Part way is said with its numbers, wherever the analysis stands.
        if analyzed < photos, line != .partly(analyzed: analyzed, photos: photos) { found.append("part way without its numbers") }
        return found
    }

    /// The panel's screens, as states: an empty library once the analysis went through has no line (its card says
    /// it); a run that ended before it counted a photo has none either (the count card says the count comes); every
    /// photo looked at, the analysis not through, no "Alle 300 Fotos analysiert" under "Noch nicht gezählt".
    @Test func thePanelsScreensHaveOneStatementEach() {
        #expect(AnalysisDoneLine.make(photos: 0, analyzed: 0, givenUp: 0, later: 0, wentThrough: true) == nil)
        #expect(AnalysisDoneLine.make(photos: 0, analyzed: 0, givenUp: 0, later: 0, wentThrough: false) == nil)
        #expect(AnalysisDoneLine.make(photos: 300, analyzed: 300, givenUp: 0, later: 0, wentThrough: false) == nil)
        #expect(AnalysisDoneLine.make(photos: 300, analyzed: 300, givenUp: 0, later: 12, wentThrough: false) == nil)
        #expect(AnalysisDoneLine.make(photos: 300, analyzed: 58, givenUp: 0, later: 0, wentThrough: false) == .partly(analyzed: 58, photos: 300))
        // "Ended on an error" before the first analysis went through, no suggestion yet: the count card waits.
        let ended = SortedCountCard.Input(progress: .init(), settings: OverviewNumbersTests.germanSettings(), hasSuggestions: false,
                                          analysisRunning: false, analysisPaused: false, analysedOnce: false)
        #expect(SortedCountCard.make(ended) == .notCountedYet)
        #expect(!ended.wentThrough)
        // The check mark only for done; part way waits as the count card's hourglass does.
        #expect(AnalysisDoneLine.all(photos: 300).isDone)
        #expect(AnalysisDoneLine.restLater.isDone)
        #expect(!AnalysisDoneLine.partly(analyzed: 58, photos: 300).isDone)
    }

    /// The overview draws what is decided here (the App does not build on Linux, so its code is read): the line from
    /// the count card's own facts, no line and no empty card frame when it has nothing to say, a separator only
    /// between two rows, the check mark only for done, and no "Analyse aktuell" on the page.
    @Test func theOverviewDrawsTheLineDecidedHere() throws {
        let overview = try AppSource.read("App/Albumist/Views/OverviewView.swift")
        let code = AppSource.code(overview)
        let line = AppSource.code(try #require(AppSource.body(of: "private var doneLine", in: overview)))
        #expect(line.contains("AnalysisDoneLine.make(photos: counts.photos, analyzed: counts.analyzed, givenUp: 0, later: later,"), "\(line)")
        #expect(line.contains("wentThrough: countInput.wentThrough)"), "the line reads its own facts: \(line)")
        let card = AppSource.code(try #require(AppSource.body(of: "private var analysisCard", in: overview)))
        #expect(card.contains("} else if let line = doneLine {"), "\(card)")
        #expect(AppSource.calls(of: "doneRow(", in: code) == ["line"], "the done line drawn elsewhere too")
        let shows = AppSource.code(try #require(AppSource.body(of: "private var analysisShows", in: overview)))
        #expect(shows.contains("model.analysisCard != nil || model.analysis.lastReport?.pausedBecause != nil || doneLine != nil"),
                "\(shows)")
        // The empty library's card says it all: no frame below it with nothing in it.
        #expect(code.contains("if analysisShows || trialNoteShows(empty: empty) {\n"), "the empty card's frame is always drawn")
        let rows = AppSource.code(try #require(AppSource.body(of: "private func analysisRows", in: overview)))
        #expect(rows.contains("let analysis = withAnalysis && analysisShows"), "\(rows)")
        #expect(rows.contains("if belowCount { RingCardSeparator() }"), "\(rows)")
        #expect(rows.contains("if analysis || belowCount { RingCardSeparator() }"), "\(rows)")
        #expect(code.contains("analysisRows(empty: nil, withAnalysis: !analysisOnTop, belowCount: statusShows)"), "the ring card's rows")
        #expect(!code.contains("if !analysisOnTop { RingCardSeparator() }"), "a separator above an analysis with nothing to say")
        let row = AppSource.code(try #require(AppSource.body(of: "private func doneRow", in: overview)))
        #expect(row.contains("line.isDone ?"), "\(row)")
        let words = AppSource.code(try #require(AppSource.body(of: "private func doneTitle", in: overview)), keepStrings: true)
        #expect(!words.contains("Analyse aktuell"), "\(words)")
    }
}
