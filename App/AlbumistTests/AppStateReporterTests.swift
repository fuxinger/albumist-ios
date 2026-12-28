import Testing
import AlbumistEngine
@testable import Albumist

/// The part of A214 that Linux cannot build: iOS 27's `StateReporting` and `MetricManager` are there and take what the app says, and
/// each place of the app says the right word. The words and the report themselves: `AppStatesTests` (Linux). Whether iOS sends a report
/// after it ended the app shows only an iPhone.
@MainActor
@Suite("What iOS is told about what the app is doing", .serialized)
struct AppStateReporterTests {
    @Test("Every tab, the film, the background and the analysis arrive as their own word")
    func eachPlaceHasItsWord() {
        // One of its own: other tests show films at the same time, and only the app's shared one speaks to iOS.
        let reporter = AppStateReporter()
        #expect(reporter.states.screen == "start page" && reporter.states.work == nil)
        for (tab, word) in [(MainTabs.MainTab.unsorted, "unsorted"), (.albums, "albums"), (.search, "search"), (.suggestions, "start page")] {
            reporter.shows(tab)
            #expect(reporter.states.screen == word)
        }
        reporter.film(appears: true)
        reporter.analysis(isRunning: true)
        #expect(reporter.states.screen == "film" && reporter.states.work == "analysis")
        reporter.app(isInBackground: true)
        #expect(reporter.states.screen == "background")
        reporter.app(isInBackground: false)
        reporter.film(appears: false)
        reporter.analysis(isRunning: false)
        #expect(reporter.states.screen == "start page" && reporter.states.work == nil)
    }

    @Test("iOS takes every change of the app's shared one, also the end of the analysis, which is no state")
    func iOSTakesEveryChange() {
        // Started at launch by the app; a second start changes nothing.
        AppStateReporter.shared.start()
        AppStateReporter.shared.film(appears: true)
        AppStateReporter.shared.analysis(isRunning: true)
        AppStateReporter.shared.analysis(isRunning: false)
        AppStateReporter.shared.film(appears: false)
        #expect(AppStateReporter.shared.states.work == nil)
    }

    @Test("The diagnostic report ends with the line of the events, and iOS 27 is known to tell of them")
    func theReportHasTheLine() throws {
        let line = try #require(EnergyMetricsSubscriber.summary.last)
        #expect(line.hasPrefix("metrickit events "))
        if #available(iOS 27.0, *) { #expect(AppStateReporter.isHeard && !line.contains("from iOS 27 on")) }
    }
}
