import Foundation
import Testing
@testable import AlbumistEngine

/// A214 (Fuchs 24.12.2026): the diagnostic report says when iOS ended Albumist over its memory limit, and what the app was doing.
@Suite("What the app was doing when iOS ended it")
struct AppStatesTests {
    static let day0 = Date(timeIntervalSince1970: 1_800_000_000)

    static func event(_ index: Int, _ kind: EnergyMetricsLog.EventKind = .memoryLimit, _ states: [String] = ["film"], build: String? = "120")
        -> EnergyMetricsLog.Event {
        .init(date: day0.addingTimeInterval(Double(index) * 86_400), kind: kind, build: build, states: states)
    }

    // MARK: The state

    @Test func theFilmGoesBeforeThePageAndTheBackgroundBeforeBoth() {
        var states = AppStates()
        #expect(states.screen == "start page")
        #expect(states.work == nil)
        states.shows(.albums)
        #expect(states.screen == "albums")
        states.filmAppears()
        #expect(states.screen == "film")
        states.isInBackground(true)
        #expect(states.screen == "background")
        states.isInBackground(false)
        #expect(states.screen == "film")
        states.filmIsGone()
        #expect(states.screen == "albums")
    }

    /// The analysis goes on under the film and in the background: both are said.
    @Test func theAnalysisIsSaidBesideTheScreen() {
        var states = AppStates()
        states.analyzes(true)
        states.filmAppears()
        #expect(states.screen == "film")
        #expect(states.work == "analysis")
        states.analyzes(false)
        #expect(states.work == nil)
        #expect(states.screen == "film")
    }

    /// SwiftUI may show the next film before the last one is gone, and tell twice that one is gone.
    @Test func theNextFilmMayComeBeforeTheLastOneIsGone() {
        var states = AppStates()
        states.filmAppears()
        states.filmAppears()
        states.filmIsGone()
        #expect(states.screen == "film")
        states.filmIsGone()
        states.filmIsGone()
        #expect(states.screen == "start page")
        states.filmAppears()
        #expect(states.screen == "film")
    }

    /// iOS ends the app when an empty word is reported (`StateReporter.reportTransition`).
    @Test func noStateIsAnEmptyWord() {
        for page in AppStates.Page.allCases {
            var states = AppStates()
            states.shows(page)
            #expect(!states.screen.isEmpty)
            #expect(AppStates.words.contains(states.screen))
        }
        #expect(AppStates.words.count == 7)
        #expect(!AppStates.words.contains(""))
        #expect(AppStates.screenDomain != AppStates.workDomain)
    }

    @Test func ofAReportOnlyOurOwnWordsAreKept() {
        let states = [(AppStates.workDomain, "analysis"), ("com.example.other", "film"), (AppStates.screenDomain, "Tokio"),
                      (AppStates.screenDomain, "film")]
        #expect(AppStates.known(states.map { (domain: $0.0, label: $0.1) }) == ["film", "analysis"])
        #expect(AppStates.known([]).isEmpty)
    }

    // MARK: The report

    @Test func theReportSaysHowOftenAndWhatTheAppWasDoing() {
        var log = EnergyMetricsLog()
        log.add(Self.event(0, .memoryLimit, ["background", "analysis"], build: "118"))
        log.add(Self.event(2))
        log.add(Self.event(1, .hang, ["start page"]))
        log.add(Self.event(3))
        #expect(log.eventLine(isHeard: true) == "metrickit events 4 since 2027-01-15: memory limit 3 (film 2, background + analysis 1), "
                + "hang 1 (start page 1); last memory limit 2027-01-18 build 120, film")
    }

    /// "none" only where iOS would have told: iOS 26 tells nothing.
    @Test func withoutEventsTheReportSaysWhetherIOSWouldTell() {
        #expect(EnergyMetricsLog().eventLine(isHeard: true) == "metrickit events none")
        #expect(EnergyMetricsLog().eventLine(isHeard: false) == "metrickit events - (from iOS 27 on)")
        #expect(EnergyMetricsLog().reportLines == ["metrickit no data yet (iOS sends it at most once a day)"])
    }

    @Test func whatIOSDidNotSayIsSaidAsUnknown() {
        var log = EnergyMetricsLog()
        log.add(Self.event(0, .memoryLimit, [], build: nil))
        #expect(log.eventLine(isHeard: true) == "metrickit events 1 since 2027-01-15: memory limit 1 (state unknown 1); "
                + "last memory limit 2027-01-15 build ?, state unknown")
    }

    @Test func anEventToldTwiceIsKeptOnceAndTheNewestTwentyStay() {
        var log = EnergyMetricsLog()
        log.add(Self.event(0))
        log.add(Self.event(0))
        #expect(log.events?.count == 1)
        for index in 1...30 { log.add(Self.event(index)) }
        #expect(log.events?.count == EnergyMetricsLog.keptEvents)
        #expect(log.events?.last == Self.event(30))
        #expect(log.events?.first == Self.event(11))
    }

    /// Many hangs after it do not push out the one thing the report is asked for.
    @Test func theLastTimeTheMemoryRanOutStays() {
        var log = EnergyMetricsLog()
        log.add(Self.event(0, build: "118"))
        log.add(Self.event(1))
        for index in 2...60 { log.add(Self.event(index, .hang, ["albums"])) }
        #expect(log.events?.count == EnergyMetricsLog.keptEvents)
        #expect(log.events?.filter { $0.kind == .memoryLimit } == [Self.event(1)])
        #expect(log.events?.last == Self.event(60, .hang, ["albums"]))
        log.add(Self.event(61))
        #expect(log.events?.filter { $0.kind == .memoryLimit } == [Self.event(61)])
    }

    // MARK: Stored

    /// The numbers kept before A214 are still there after the update.
    @Test func aLogStoredWithoutEventsReadsBack() throws {
        var before = EnergyMetricsLog()
        before.add(EnergyMetricsLogTests.day(1))
        before.add(EnergyMetricsLogTests.diagnostics(1, hangs: [3]))
        let stored = try JSONEncoder().encode(before)
        #expect(stored.range(of: Data("events".utf8)) == nil)
        let log = try JSONDecoder().decode(EnergyMetricsLog.self, from: stored)
        #expect(log == before)
        #expect(log.events == nil)
    }

    @Test func theEventsReadBackAndLeaveTheOtherNumbersAlone() throws {
        var log = EnergyMetricsLog()
        log.add(EnergyMetricsLogTests.day(1))
        log.add(EnergyMetricsLogTests.diagnostics(1, hangs: [3], crashes: 1))
        let lines = log.reportLines
        for (index, kind) in EnergyMetricsLog.EventKind.allCases.enumerated() { log.add(Self.event(index, kind)) }
        #expect(log.reportLines == lines)
        let read = try JSONDecoder().decode(EnergyMetricsLog.self, from: JSONEncoder().encode(log))
        #expect(read == log)
        #expect(read.events?.count == EnergyMetricsLog.EventKind.allCases.count)
    }
}
