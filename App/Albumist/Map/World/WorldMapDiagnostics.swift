import Foundation
import AlbumistMap

/// The map's part of the diagnostic report (concept 2.0 §9: "Der Diagnosebericht schreibt mit"):
/// the summary of the user's own trips as the map last made it, with its build time. Written each
/// time the map opens (`WorldMapData.load`) and kept in the user defaults, so the report the owner
/// sends after a relaunch still has it.
///
/// Counts and times only (`MapDiagnostics.lines`): no coordinate, no place, trip or country name,
/// no country code. Empty until the map was opened once.
///
/// The measuring page of wave 0 left with A43 (29.11.2026). Its 60-second tests are still kept
/// here for `PrototypeMetrics`, which the globe of wave 1 uses until A53 removes it, but the
/// report no longer shows them: nothing in the app runs those tests now.
enum WorldMapDiagnostics {
    private static let resultsKey = "mapPrototype.results"
    private static let summaryKey = "mapPrototype.summaryLines"
    private static let filmKey = "map.film.last"

    /// The lines for `AppModel.diagnosticReport`: the summary, then how the last trip film played (`FilmMeasurement`).
    static func lines() -> [String] {
        (load([String].self, summaryKey) ?? []) + (load(FilmMeasurement.self, filmKey)?.lines ?? [])
    }

    /// How the trip film played this time (frames, waits for the map, photos), for the next report.
    static func store(film: FilmMeasurement) {
        save(film, filmKey)
    }

    /// The summary of the user's own trips as the report has it (`MapDiagnostics`: counts and
    /// the build time).
    static func store(summary: MapSummary, buildMilliseconds: Int) {
        save(MapDiagnostics.lines(for: summary, buildMilliseconds: buildMilliseconds), summaryKey)
    }

    /// The two latest tests of each view, oldest first (`MapMeasurements.TestResult.keeping`).
    static func storedResults() -> [MapMeasurements.TestResult] {
        load([MapMeasurements.TestResult].self, resultsKey) ?? []
    }

    /// Keeps `result` as its view's latest test, and the test before it for a first-against-second
    /// comparison (concept §9: data over the network the first and the second time).
    static func store(_ result: MapMeasurements.TestResult) {
        save(MapMeasurements.TestResult.keeping(storedResults(), adding: result), resultsKey)
    }

    private static func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func save(_ value: some Encodable, _ key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
