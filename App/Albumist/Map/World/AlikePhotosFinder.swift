import Foundation
import Photos
import Vision
import AlbumistCore
import AlbumistMap

/// Right before a trip's film or photo story starts, which photos it leaves out because it shows a better one of the same
/// (`AlikePhotos`, Fuchs 23.12.2026, E30-117). How alike two photos are tell Apple's feature prints, which the iPhone makes itself
/// from the small previews Photos keeps on it: nothing is loaded from iCloud, nothing leaves the iPhone, and the prints stay in
/// memory, only the last trip's.
///
/// The tap waits at most `limit`, whatever Photos and Vision do: a photo without a print by then is shown as before. Vision holds the
/// thread it runs on, so all of this has threads of its own and never waits for one of Swift's shared pool (`OwnThreads`).
enum AlikePhotosFinder {
    static let limit: Duration = .seconds(1)
    /// So many photos at once: more would only wait for each other.
    private static let atOnce = 4
    private static let threads = OwnThreads(label: "app.albumist.alike")

    private struct Kept: Sendable {
        var trip: AlbumistID?
        var prints: [AssetID: FeaturePrintObservation] = [:]
    }
    private static let kept = LockedBox(Kept())

    /// What the trip's film leaves out of `photos` (`WorldMapData.lookedPhotos`).
    @MainActor static func inFilm(_ trip: AlbumistID, geometry: TripGeometry, photos: TripPhotos) async -> AlikePhotos.Found {
        await measured(trip) { end in
            await photos.alikeInFilm(geometry: geometry, choices: FilmPictures.choices, prints: { await prints(of: $0, in: trip, until: end) },
                                     apart: apart)
        }
    }

    /// What the story of these places leaves out, `nil`: of the whole trip.
    @MainActor static func inStory(_ trip: AlbumistID, places: [Int]?, photos: TripPhotos) async -> AlikePhotos.Found {
        await measured(trip) { end in
            await photos.alikeInStory(ofPlaces: places, taken: { photos.looks[$0]?.taken }, prints: { await prints(of: $0, in: trip, until: end) },
                                      apart: apart)
        }
    }

    /// Off the main thread, with what it did for the diagnostic report.
    @MainActor private static func measured(_ trip: AlbumistID,
                                            _ find: @escaping @Sendable (ContinuousClock.Instant) async -> AlikePhotos.Found) async -> AlikePhotos.Found {
        let start = ContinuousClock.now
        kept.update { if $0.trip != trip { $0 = Kept(trip: trip) } }
        let found = await threads.wait { await find(start + limit) }
        WorldMapDiagnostics.store(alike: found, milliseconds: Int(((ContinuousClock.now - start) / .milliseconds(1)).rounded()))
        return found
    }

    private static func apart(_ a: FeaturePrintObservation, _ b: FeaturePrintObservation) -> Double? { try? a.distance(to: b) }

    /// The prints there are at `end` at the latest. What was begun by then and comes later is kept for the next time.
    private static func prints(of ids: [AssetID], in trip: AlbumistID, until end: ContinuousClock.Instant) async -> [AssetID: FeaturePrintObservation] {
        let known = kept.value.prints
        var made = Dictionary(uniqueKeysWithValues: Set(ids).compactMap { id in known[id].map { (id, $0) } })
        let wanted = ids.filter { made[$0] == nil }
        guard !wanted.isEmpty, ContinuousClock.now < end else { return made }
        let answers = await threads.told(by: end) { (tell: @escaping @Sendable ((AssetID, FeaturePrintObservation)) -> Void) in
            guard let photos = try? await PhotoKitLibrary.fetchAssets(wanted, what: "fetchAlikeAssets", lane: .thumbnail) else { return }
            await withTaskGroup(of: Void.self) { group in
                for index in photos.assets.indices {
                    if index >= atOnce { await group.next() }
                    group.addTask {
                        let asset = photos.assets[index]
                        guard !Task.isCancelled, let image = try? await ImageLoader.preview(of: asset), !Task.isCancelled,
                              let print = try? await GenerateImageFeaturePrintRequest().perform(on: image.cgImage, orientation: image.orientation)
                        else { return }
                        let id = AssetID(asset.localIdentifier)
                        kept.update { if $0.trip == trip { $0.prints[id] = print } }
                        tell((id, print))
                    }
                }
            }
        }
        for (id, print) in answers { made[id] = print }
        return made
    }
}
