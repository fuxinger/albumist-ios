import Foundation
import MetricKit
import StateReporting
import AlbumistEngine

/// Tells iOS (from 27 on) what Albumist is doing, and hears from it when it ended the app over its memory limit and in which state that
/// was: the film, the analysis, the start page (A214, Fuchs 24.12.2026). The words are fixed (`AppStates`), nothing about the photos; of
/// a report only the kind, the day, the build and those words are kept (`EnergyMetricsLog.Event`), no call stacks, and nothing leaves
/// the phone unless the user shares the diagnostic report. iOS hands over no reports on a simulator.
@MainActor
final class AppStateReporter {
    static let shared = AppStateReporter()
    /// Whether this iOS tells of such events at all.
    nonisolated static var isHeard: Bool { if #available(iOS 27.0, *) { true } else { false } }

    private(set) var states = AppStates()
    /// Listens for as long as the app runs and holds the one manager Apple asks for.
    private var listening: Task<Void, Never>?

    /// At launch, so iOS can hand over what happened before it.
    func start() {
        guard #available(iOS 27.0, *), listening == nil else { return }
        let manager = MetricManager(enabledStateReportingDomains: [StateReportingDomain(stringLiteral: AppStates.screenDomain),
                                                                   StateReportingDomain(stringLiteral: AppStates.workDomain)])
        listening = Task.detached(priority: .utility) {
            for await report in manager.diagnosticReports { EnergyMetricsSubscriber.store(Self.event(report)) }
        }
        tell()
    }

    func shows(_ tab: MainTabs.MainTab) {
        change {
            switch tab {
            case .suggestions: $0.shows(.start)
            case .unsorted: $0.shows(.unsorted)
            case .albums: $0.shows(.albums)
            case .search: $0.shows(.search)
            }
        }
    }

    func film(appears: Bool) { change { if appears { $0.filmAppears() } else { $0.filmIsGone() } } }
    func analysis(isRunning: Bool) { change { $0.analyzes(isRunning) } }
    func app(isInBackground: Bool) { change { $0.isInBackground(isInBackground) } }

    private func change(_ change: (inout AppStates) -> Void) {
        let before = states
        change(&states)
        if states != before { tell() }
    }

    /// The same state again is no news to iOS.
    private func tell() {
        guard #available(iOS 27.0, *), listening != nil else { return }
        StateReporter<Never, Never>.reporter(for: AppStates.screenDomain).reportTransition(to: states.screen)
        StateReporter<Never, Never>.reporter(for: AppStates.workDomain).reportTransition(to: states.work)
    }

    @available(iOS 27.0, *)
    private nonisolated static func event(_ report: DiagnosticReport) -> EnergyMetricsLog.Event {
        let kind: EnergyMetricsLog.EventKind = switch report.result {
        case .memoryException: .memoryLimit
        case .crash: .crash
        case .hang: .hang
        case .cpuException: .cpu
        case .diskWriteException: .diskWrites
        case .appLaunch: .launch
        @unknown default: .other
        }
        return EnergyMetricsLog.Event(date: report.timeRange.end, kind: kind, build: report.environment.applicationBuildVersion,
                                      states: AppStates.known(report.environment.states.map { ($0.domain, $0.label) }))
    }
}
