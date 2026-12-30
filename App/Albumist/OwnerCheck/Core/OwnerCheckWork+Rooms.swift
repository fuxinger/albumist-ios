#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistMap
import AlbumistStore

extension OwnerCheckWork {
    /// So long for the prints; what has none by then is left out.
    static let roomSeconds = 60.0

    /// What Apple's prints say of the rooms of his home, of the places he is often at and of his trips (`OwnerRooms`): lines for the report.
    static func rooms(_ surroundings: Surroundings, _ owned: OwnerLibrary, trips: [Trip], home: GeoCoordinate?, store: AlbumistStore,
                      stoppingWhen stop: @escaping @Sendable () -> Bool, progress: @Sendable (Double) -> Void) async throws -> [String] {
        progress(0)
        guard let read = surroundings.rooms else { return [] }
        let begun = ContinuousClock.now
        let labels = try await store.results(ContentAnalysis.self, kind: "content").mapValues { OwnerRooms.room($0.labels) }
        let often = owned.answers.oftenHere.map(\.center) + [OwnerRooms.regular(owned.facts, home: home)].compactMap { $0 }
        let shots = OwnerRooms.chosen(owned.facts, rooms: labels, trips: trips, home: home, often: often)
        var prints: [AssetID: [PhotoPrint]] = [:]
        for (index, shot) in shots.enumerated() {
            guard !stop(), begun.duration(to: .now) < .seconds(roomSeconds) else { break }
            do { prints[shot.photo] = try await read(shot.photo) } catch { try Task.checkCancellation() }
            progress(Double(index + 1) / Double(shots.count + 1))
        }
        let looked = begun.duration(to: .now) / .seconds(1)
        return OwnerRooms(shots, prints: prints, stoppingWhen: stop).lines(asked: shots.count, seconds: looked)
    }
}
#endif
