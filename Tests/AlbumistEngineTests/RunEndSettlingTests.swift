import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistTestSupport

/// Z181 (PR #120, UI run 49028252232, job 150806447692, 12.12.2026): right after a run in the
/// app, the start page said "0 von 247 Fotos analysiert · Den Rest holt Albumist später nach" with
/// its check mark, a moment after the card had said 239 von 247 (test6 rebuilt the analysis, so
/// the line's counts from before the run were 0). The run showed as ended before its end had
/// refreshed the overview (`AppModel.refreshDerived`, seconds with a large library), and the line
/// reads its counts from that refresh. A number went back and the line said "analysiert" over
/// photos that were done (project limits: no number goes back, no false "fertig"). Now the card the
/// run showed last stays until that refresh (`AnalysisCardState.settling`), its Pause dimmed.
@Suite("Run end: the card stays until the overview is refreshed (Z181)")
struct RunEndSettlingTests {
    static let images = AnalysisCardState.Position(step: .content, completed: 247, total: 247)
    static let running = AnalysisCardState.running(images, slower: nil, appleWait: false, catchingUp: nil)

    /// The inputs of the card when nothing runs any more and nothing waits (`AppModel.updateCard`).
    static func ended() -> AnalysisCardState.Inputs {
        var i = AnalysisCardState.Inputs()
        i.isRunning = false
        return i
    }

    @Test func aRunThatEndedKeepsItsCardUntilTheRefresh() {
        // During the run: the card with its count.
        var during = AnalysisCardState.Inputs()
        during.isRunning = true
        during.position = Self.images
        let shown = AnalysisCardState.resolve(during)
        #expect(shown == Self.running)
        // Ended, the refresh still going: nothing of its own to show, so the line would come.
        let resolved = AnalysisCardState.resolve(Self.ended())
        #expect(resolved == nil)
        let held = AnalysisCardState.settling(resolved, shown: shown, endPending: true, endedForAReason: false)
        #expect(held == Self.running, "the line with the counts from before the run showed")
        // Asked again meanwhile (a tick, a setting, the scene): the same card.
        let again = AnalysisCardState.settling(resolved, shown: held, endPending: true, endedForAReason: false)
        #expect(again == Self.running)
        // Refreshed: the line, now with the counts of this run.
        let refreshed = AnalysisCardState.settling(resolved, shown: again, endPending: false, endedForAReason: false)
        #expect(refreshed == nil)
    }

    /// "Analyse fertig" is decided after the refresh, so it comes in the card's place at once.
    @Test func theFinishCardComesAfterTheHeldCard() {
        var finished = Self.ended()
        finished.finished = (photos: 247, proposals: 13)
        let resolved = AnalysisCardState.resolve(finished)
        #expect(resolved == .finished(photos: 247, proposals: 13))
        for pending in [true, false] {
            let card = AnalysisCardState.settling(resolved, shown: Self.running, endPending: pending, endedForAReason: false)
            #expect(card == .finished(photos: 247, proposals: 13))
        }
    }

    /// A state of its own shows at once, never the card held from the run (Pause reacts in under
    /// a second; a wait for Photos or for Albumist says so with its own button).
    @Test func aStateOfItsOwnIsNeverHeldBack() {
        var paused = Self.ended()
        paused.pausedByUser = true
        paused.pausedAt = Self.images
        var photos = Self.ended()
        photos.photosNotResponding = true
        photos.pausedAt = Self.images
        var busy = Self.ended()
        busy.albumistBusy = true
        let expected: [AnalysisCardState] = [.paused(Self.images), .waiting(.photos, Self.images), .waiting(.busy, nil)]
        for (inputs, own) in zip([paused, photos, busy], expected) {
            let resolved = AnalysisCardState.resolve(inputs)
            #expect(resolved == own)
            #expect(AnalysisCardState.settling(resolved, shown: Self.running, endPending: true, endedForAReason: false) == own)
        }
    }

    /// Ended by the device, iOS or the photo access: the overview shows the reason and
    /// "Fortsetzen" at once (`OverviewView.analysisCard`), it has no counts to get wrong.
    @Test func aRunEndedForAReasonShowsItAtOnce() {
        let card = AnalysisCardState.settling(nil, shown: Self.running, endPending: true, endedForAReason: true)
        #expect(card == nil)
    }

    /// A newer run shows its own card, also while the end of the one before still refreshes.
    @Test func aNewerRunShowsItsOwnCard() {
        var newer = AnalysisCardState.Inputs()
        newer.isRunning = true
        newer.isQuickCheck = true
        let resolved = AnalysisCardState.resolve(newer)
        #expect(resolved == .quickCheck(showsPause: false))
        #expect(AnalysisCardState.settling(resolved, shown: Self.running, endPending: true, endedForAReason: false) == resolved)
    }

    /// What the run showed last: its card as it was (a quick check, a Pause that came too late),
    /// a wait as the run's position (the wait ended with the run: "Fotos antwortet gerade nicht"
    /// with "Jetzt versuchen" would start one more run); no card without a run on it.
    @Test func whatTheRunShowedLastIsHeldAsTheRun() {
        let pausing = AnalysisCardState.pausing(Self.images, longer: false)
        let kept: [AnalysisCardState] = [Self.running, .quickCheck(showsPause: true), .quickCheck(showsPause: false), pausing]
        for shown in kept {
            #expect(AnalysisCardState.settling(nil, shown: shown, endPending: true, endedForAReason: false) == shown)
        }
        for wait in [AnalysisCardState.Wait.cooling, .charging, .photos, .busy] {
            let card = AnalysisCardState.settling(nil, shown: .waiting(wait, Self.images), endPending: true, endedForAReason: false)
            #expect(card == .running(Self.images, slower: nil, appleWait: false, catchingUp: nil), "\(wait)")
        }
        let none: [AnalysisCardState?] = [nil, .paused(Self.images), .finished(photos: 247, proposals: 13)]
        for shown in none {
            #expect(AnalysisCardState.settling(nil, shown: shown, endPending: true, endedForAReason: false) == nil)
        }
    }

    /// Two ends can overlap: a run that follows at once, "Neu prüfen" during the refresh of an
    /// end. The card is free only once each of them has refreshed; an end that settles twice or
    /// without a beginning changes nothing (review of Z181, K4).
    @Test func overlappingEndsFreeTheCardOnlyOnceEachRefreshed() {
        var ends = AnalysisCardState.UnsettledEnds()
        #expect(!ends.any)
        ends.began(7)
        ends.began(8)
        ends.settled(7)
        #expect(ends.any, "the newer end still refreshes")
        ends.settled(8)
        #expect(!ends.any)
        ends.began(9)
        ends.began(10)
        ends.settled(10)
        #expect(ends.any, "the older end still refreshes")
        ends.settled(10)
        ends.settled(11)
        #expect(ends.any, "a second or a strange settle freed the card")
        ends.settled(9)
        #expect(!ends.any)
    }

    /// The overview's cards read the analysis as running exactly while the card is held
    /// (`AppModel.analysisRunsOrSettles`: it runs, or the card is held). After a run that ended
    /// without a reason the sorted count keeps turning until the refresh; after one the device,
    /// iOS or the photo access ended, it stands still at once beside "Fortsetzen", as before the
    /// fix (review of Z181, M2: it kept turning there until the refresh).
    @Test func theSortedCountTurnsOnlyWhileTheCardIsHeld() {
        let heldCount = RecountState(fully: 100, total: 247)
        for reason in [false, true] {
            let resolved = AnalysisCardState.resolve(Self.ended())
            let card = AnalysisCardState.settling(resolved, shown: Self.running, endPending: true, endedForAReason: reason)
            let isHeld = card != resolved
            #expect(isHeld == !reason)
            for recount in [nil, heldCount] {
                // Not running any more: running for the overview only while held.
                let shown = SortedCountCard.make(.init(
                    progress: .init(), recount: recount, settings: OverviewNumbersTests.germanSettings(), hasSuggestions: false,
                    analysisRunning: isHeld, analysisPaused: reason, analysedOnce: false, analysisCard: card))
                let expected: SortedCountCard = recount == nil
                    ? (reason ? .notCountedYet : .counting)
                    : (reason ? .recountWaiting(heldCount) : .recounting(heldCount))
                #expect(shown == expected, "ended for a reason: \(reason), held count: \(recount != nil), shown \(shown)")
            }
        }
    }

    /// The App holds the card by this rule (it does not build on Linux, so its code is read
    /// without comments and strings, `AppSource.code`): the end of a run in the app marks itself
    /// before it shows as ended and settles after its refresh and "Analyse fertig"; the card takes
    /// the rule with the overview's own test for the reason row; every Pause is dimmed while the
    /// card is held; the overview's cards read the analysis as running until then.
    @Test func theAppHoldsTheCardByThisRule() throws {
        let model = try AppSource.read("App/Albumist/Model/AppModel.swift")
        func code(_ declaration: String, in source: String, file: String) throws -> String {
            AppSource.code(try #require(AppSource.body(of: declaration, in: source), "\(file): no \(declaration)"))
        }
        let run = try code("func startAnalysisNow(", in: model, file: "AppModel.swift")
        func at(_ text: String) -> String.Index? { run.range(of: text)?.lowerBound }
        let begins = at("runEndBegins(generation)"), ends = at("analysis.isRunning = false")
        let refresh = at("await refreshDerived()"), finish = at("finishMoment.afterWait(")
        let settles = at("runEndSettled(generation)"), follows = at("follow(settled.next, after: generation)")
        #expect(begins != nil && ends != nil && refresh != nil && finish != nil && settles != nil && follows != nil)
        if let begins, let ends { #expect(begins < ends, "the run shows as ended before its end is marked") }
        if let settles, let refresh { #expect(refresh < settles, "the card leaves before the overview is refreshed") }
        if let settles, let finish { #expect(finish < settles, "the line shows before \"Analyse fertig\" is decided") }
        if let settles, let follows { #expect(settles < follows, "a run that follows starts before this end settled") }
        #expect(run.components(separatedBy: "runEndBegins(").count == 2 && run.components(separatedBy: "runEndSettled(").count == 2)
        // Nothing between the two leaves the end early: the card would stay held, and the overview
        // would read the analysis as running, for good (review of Z181, K4).
        if let begins, let settles, begins < settles {
            let between = String(run[begins..<settles])
            let words = between.split { !($0.isLetter || $0.isNumber || $0 == "_" || $0 == "?") }.map(String.init)
            for leaves in ["return", "throw", "try", "break", "continue", "fatalError"] {
                #expect(!words.contains(leaves), "the end of a run can leave before it settles: \(leaves)")
            }
        }

        let update = try code("func updateCard(", in: model, file: "AppModel.swift")
        let rule = AppSource.calls(of: "AnalysisCardState.settling(", in: update)
        #expect(rule.count == 1, "\(rule)")
        let arguments = OverviewNumbersTests.labelled(rule.first ?? "")
        #expect(arguments["shown"] == "analysisCard" && arguments["endPending"] == "analysisSettling", "\(arguments)")
        #expect(arguments["endedForAReason"] == "analysisEnded", "\(arguments)")
        // One test for the card, the overview's row and the start page (Z657).
        let ended = try code("var analysisEnded: Bool", in: AppSource.read("App/Albumist/Model/AppModel+Start.swift"), file: "AppModel+Start.swift")
        #expect(ended.contains("analysis.lastReport?.pausedBecause != nil && !analysis.onlyNightWorkLeft"))
        #expect(update.contains("analysisCardHeld = held"), "the held card is not told to the view")
        // The overview shows the reason row by the same test, where it would show the line.
        let overview = try AppSource.read("App/Albumist/Views/OverviewView.swift")
        let card = try code("private var analysisCard: some View", in: overview, file: "OverviewView.swift")
        #expect(card.contains("else if model.analysisEnded, let reason = model.analysis.lastReport?.pausedBecause"), "the reason row has another test")

        // Every Pause on the card is dimmed while the card is held.
        let progress = AppSource.code(try AppSource.read("App/Albumist/Views/AnalysisProgressCard.swift"))
        let pauses = progress.components(separatedBy: "model.pauseAnalysis()").count - 1
        let dimmed = progress.components(separatedBy: ".disabled(model.analysisCardHeld)").count - 1
        #expect(pauses >= 2 && pauses == dimmed, "\(pauses) Pause buttons, \(dimmed) dimmed while held")
        #expect(progress.contains("@Environment(\\.isEnabled) private var isEnabled"), "a dimmed Pause looks the same")
    }

    @Test func theAppReadsTheAnalysisAsRunningUntilThen() throws {
        let model = try AppSource.read("App/Albumist/Model/AppModel.swift"), overview = try AppSource.read("App/Albumist/Views/OverviewView.swift")
        func code(_ declaration: String, in source: String, file: String) throws -> String {
            AppSource.code(try #require(AppSource.body(of: declaration, in: source), "\(file): no \(declaration)"))
        }
        // The sorted count and the empty library read the analysis as running until then
        // (`OverviewNumbersTests.theOverviewShowsTheCardDecidedHere`: both alike).
        // The card's facts, in one place for the card and the analysis line below it (D-19).
        let start = try AppSource.read("App/Albumist/Model/AppModel+Start.swift")
        let made = AppSource.calls(of: "SortedCountCard.Input(", in: start)
        #expect(OverviewNumbersTests.labelled(made.first ?? "")["analysisRunning"] == "analysisRunsOrSettles")
        let notice = try code("private var finishNotice: FinishNotice?", in: overview, file: "OverviewView.swift")
        #expect(notice.contains("!model.analysisCardHeld"), "\"Bescheid sagen\" stays on a run that has ended")
        // Running for the overview exactly while the card is held (M2), the end of the start page
        // too (K1), and the diagnosis report says how long the last end refreshed (M1, K5).
        let runsOrSettles = try code("var analysisRunsOrSettles: Bool", in: model, file: "AppModel.swift")
        let runsOrSettlesCode = runsOrSettles.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        #expect(runsOrSettlesCode.contains("analysis.isRunning || analysisCardHeld") && !runsOrSettlesCode.contains("analysisSettling"),
                "\(runsOrSettlesCode)")
        let bringsSuggestions = try code("var analysisMayBringSuggestions: Bool", in: start, file: "AppModel+Start.swift")
        #expect(bringsSuggestions.contains("analysisRunsOrSettles &&"), "\(bringsSuggestions)")
        let report = AppSource.code(try #require(AppSource.body(of: "func diagnosticReport(", in: model)), keepStrings: true)
        #expect(report.contains("last end refreshed in"), "the diagnosis report does not say how long the end refreshed")
    }
}
