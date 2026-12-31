import Foundation
import AlbumistCore
import AlbumistMap

/// The map's part of the diagnostic report (concept 2.0 §9: "Der Diagnosebericht schreibt mit"):
/// the summary of the user's own trips as the map last made it, with its build time. Written each
/// time the map opens (`WorldMapData.load`) and kept in the user defaults, so the report the owner
/// sends after a relaunch still has it.
///
/// Counts and times only (`MapDiagnostics.lines`): no coordinate, no place, trip or country name,
/// no country code. Empty until the map was opened once.
///
/// The globe before the map has lines of its own (`EarthDiagnostics`).
enum WorldMapDiagnostics {
    private static let summaryKey = "mapPrototype.summaryLines"
    private static let filmKey = "map.film.last"
    private static let alikeKey = "map.film.alike"
    private static let stageKey = "map.film.stage"
    private static let tiltKey = "start.photoTilt"
    private static let pictureKey = "trip.picture.last"
    #if ALBUMIST_OWNER
    private static let ownWorldKey = "map.film.ownWorld"

    /// How our own landscape did under the last sample film that had it (A244).
    static func store(ownWorld: OwnWorldMeasurement) { save(ownWorld, ownWorldKey) }

    private static var ownWorld: [String] { load(OwnWorldMeasurement.self, ownWorldKey)?.lines ?? [] }
    #else
    private static let ownWorld: [String] = []
    #endif

    /// The lines for `AppModel.diagnosticReport`: the summary, then how the last trip film played (`FilmMeasurement`).
    static func lines() -> [String] {
        (load([String].self, summaryKey) ?? []) + (load(FilmMeasurement.self, filmKey)?.lines ?? [])
            + (load([String].self, alikeKey) ?? []) + (load(TravelStageMeasurement.self, stageKey).map { [$0.line] } ?? [])
            + (load(PhotoTiltMeasurement.self, tiltKey).map { [$0.line("start page")] } ?? [])
            + (load(TripPictureMeasurement.self, pictureKey).map { [$0.line] } ?? []) + ownWorld
    }

    /// How the trip film played this time (frames, waits for the map, photos), for the next report.
    static func store(film: FilmMeasurement) {
        save(film, filmKey)
    }

    #if ALBUMIST_OWNER
    /// The same as it is kept: the big self-test puts it back after the films it played itself (`OwnerFilms`), so the report still names the
    /// one the user watched last.
    static var keptFilm: Data? {
        get { UserDefaults.standard.data(forKey: filmKey) }
        set { UserDefaults.standard.set(newValue, forKey: filmKey) }
    }
    #endif

    /// What was looked for before the last film or story (`AlikePhotosFinder`): counts and the time the tap waited.
    static func store(alike found: AlikePhotos.Found, milliseconds: Int) {
        save([found.line(milliseconds: milliseconds)], alikeKey)
    }

    /// The last picture of a trip that was shared (A68): counts only.
    static func store(picture: TripPictureMeasurement) { save(picture, pictureKey) }

    /// The last way from the start page's photo into a film and back, or why there was none (A204).
    static func store(stage: TravelStageMeasurement) {
        save(stage, stageKey)
    }

    /// How the start page's photo answered the iPhone's tilt, or why it stayed flat (A220).
    static func store(tilt: PhotoTiltMeasurement) {
        save(tilt, tiltKey)
    }

    /// The summary of the user's own trips as the report has it (`MapDiagnostics`: counts and
    /// the build time).
    static func store(summary: MapSummary, factsByTrip: [AlbumistID: [AssetFacts]], buildMilliseconds: Int) {
        save(MapDiagnostics.lines(for: summary, factsByTrip: factsByTrip, buildMilliseconds: buildMilliseconds), summaryKey)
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
