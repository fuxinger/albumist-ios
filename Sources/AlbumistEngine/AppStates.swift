import Foundation

/// What Albumist is doing, told to iOS (`StateReporting`, from iOS 27 on; `AppStateReporter` in the app): when iOS ends the app because
/// it used too much memory, its report says in which state (A214, Fuchs 24.12.2026; the film needed up to 2,109 MB, Z552 and Z563).
/// Fixed words only, never anything about the photos or the trips.
public struct AppStates: Sendable, Equatable {
    /// One state at a time in each: what is on the screen, and the analysis beside it.
    public static let screenDomain = "app.albumist.ios.screen", workDomain = "app.albumist.ios.work"

    public enum Page: String, Sendable, CaseIterable { case start = "start page", unsorted, albums, search }

    static let film = "film", background = "background", analysis = "analysis"
    /// Every word there is; the report shows no other.
    static let words = Set(Page.allCases.map(\.rawValue) + [film, background, analysis])

    public private(set) var page = Page.start
    public private(set) var isInBackground = false
    public private(set) var isAnalyzing = false
    /// How many film views are up: "Noch einmal" shows the next one before the last one is gone.
    private var films = 0

    public init() {}

    public mutating func shows(_ page: Page) { self.page = page }
    public mutating func analyzes(_ now: Bool) { isAnalyzing = now }
    public mutating func isInBackground(_ now: Bool) { isInBackground = now }
    public mutating func filmAppears() { films += 1 }
    public mutating func filmIsGone() { films = max(0, films - 1) }

    /// A film view is up.
    public var showsAFilm: Bool { films > 0 }

    /// The state in `screenDomain`.
    public var screen: String { isInBackground ? Self.background : showsAFilm ? Self.film : page.rawValue }
    /// The state in `workDomain`; nil while there is none.
    public var work: String? { isAnalyzing ? Self.analysis : nil }

    /// Of the states iOS names in a report, ours, the screen's first: "film", "analysis".
    public static func known(_ states: [(domain: String, label: String)]) -> [String] {
        [screenDomain, workDomain].flatMap { domain in states.filter { $0.domain == domain && words.contains($0.label) }.map(\.label) }
    }
}
