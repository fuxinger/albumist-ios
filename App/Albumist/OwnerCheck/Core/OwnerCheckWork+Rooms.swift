#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistMap
import AlbumistStore

extension OwnerCheckWork {
    /// So long for the prints; what has none by then is left out.
    static let roomSeconds = 60.0

    /// The library as the comparison of rooms needs it.
    struct RoomPhotos: Sendable {
        var library: OwnerLibrary, trips: [Trip], home: GeoCoordinate?
    }

    /// What Apple's prints (`read`, nil: nothing is said) tell of the rooms of his home, of a place often been to and of his trips (`OwnerRooms`):
    /// lines for the report.
    static func rooms(_ read: (@Sendable (AssetID) async throws -> [PhotoPrint])?, of photos: RoomPhotos, _ store: AlbumistStore, _ stop: OwnerStop,
                      progress: @Sendable (Double) -> Void) async throws -> [String] {
        try Task.checkCancellation()
        progress(0)
        guard let read else { return [] }
        let begun = ContinuousClock.now, facts = photos.library.facts
        let labels = try await store.results(ContentAnalysis.self, kind: "content").mapValues { OwnerRooms.room($0.labels) }
        let often = photos.library.answers.oftenHere.map(\.center) + [OwnerRooms.regular(facts, home: photos.home)].compactMap { $0 }
        let shots = OwnerRooms.chosen(facts, rooms: labels, trips: photos.trips, home: photos.home, often: often)
        var prints: [AssetID: [PhotoPrint]] = [:]
        for (index, shot) in shots.enumerated() {
            guard !stop.isNow(), begun.duration(to: .now) < .seconds(roomSeconds) else { break }
            do { prints[shot.photo] = try await read(shot.photo) } catch { try Task.checkCancellation() }
            progress(Double(index + 1) / Double(shots.count + 1))
        }
        let looked = begun.duration(to: .now) / .seconds(1)
        defer { _ = stop.named([]) }   // the next part has reasons of its own
        return OwnerRooms(shots, prints: prints, stoppingWhen: stop.isNow).lines(asked: shots.count, seconds: looked)
    }
}
#endif
