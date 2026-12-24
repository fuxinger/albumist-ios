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
/// The tap waits at most `limit`, whatever Photos and Vision do (`AlikePhotos.inTime`): a photo without a print after `looking` is shown
/// as before. Everything up to the answer is on the main actor, so that the tap needs no thread of Swift's shared pool to go on.
enum AlikePhotosFinder {
    static let limit: Duration = .seconds(1)
    /// So long for the prints; the rest is for comparing them.
    private static let looking: Duration = .milliseconds(800)
    /// So many photos at once: more would only wait for each other.
    private static let atOnce = 4

    private struct Kept: Sendable {
        var trip: AlbumistID?
        var prints: [AssetID: PhotoPrint] = [:]
    }
    private static let kept = LockedBox(Kept())
    /// Vision holds the thread that calls it: off Swift's shared pool, which the film needs to start.
    private static let threads = OwnThreads(label: "AlikePhotosFinder.prints")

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

    /// The search off the main thread, with what it did for the diagnostic report; the report is written once the tap has gone on.
    @MainActor private static func measured(_ trip: AlbumistID,
                                            _ find: @escaping @Sendable (ContinuousClock.Instant) async -> AlikePhotos.Found) async -> AlikePhotos.Found {
        let start = ContinuousClock.now
        kept.update { if $0.trip != trip { $0 = Kept(trip: trip) } }
        let found = await AlikePhotos.inTime(limit) { await find(start + looking) }
        let took = Int(((ContinuousClock.now - start) / .milliseconds(1)).rounded())
        Task.detached(priority: .utility) { WorldMapDiagnostics.store(alike: found, milliseconds: took) }
        return found
    }

    /// The revision the limit was measured with: a later one of Apple's may lay its prints out differently.
    static let request = GenerateImageFeaturePrintRequest(.revision2)

    private static func apart(_ a: PhotoPrint, _ b: PhotoPrint) -> Double? { a.distance(to: b) }

    /// The prints there are at `end` at the latest. The work runs beside the wait and not inside it: a picture that hangs in Photos
    /// holds up nothing but itself, and what comes later is not waited for but kept for the next time.
    private static func prints(of ids: [AssetID], in trip: AlbumistID, until end: ContinuousClock.Instant) async -> [AssetID: PhotoPrint] {
        let known = kept.value.prints
        var made = Dictionary(uniqueKeysWithValues: Set(ids).compactMap { id in known[id].map { (id, $0) } })
        let wanted = ids.filter { made[$0] == nil }
        guard !wanted.isEmpty, ContinuousClock.now < end else { return made }
        let (answers, answer) = AsyncStream.makeStream(of: (AssetID, PhotoPrint).self)
        let work = Task.detached(executorPreference: threads, priority: .userInitiated) {
            defer { answer.finish() }
            guard let photos = try? await PhotoKitLibrary.fetchAssets(wanted, what: "fetchAlikeAssets", lane: .thumbnail) else { return }
            await withTaskGroup(of: Void.self) { group in
                for index in photos.assets.indices {
                    if index >= atOnce { await group.next() }
                    group.addTask {
                        let asset = photos.assets[index]
                        guard let image = try? await ImageLoader.preview(of: asset), !Task.isCancelled,
                              let made = try? await request.perform(on: image.cgImage, orientation: image.orientation),
                              let print = PhotoPrint(made.data)
                        else { return }
                        let id = AssetID(asset.localIdentifier)
                        kept.update { if $0.trip == trip { $0.prints[id] = print } }
                        answer.yield((id, print))
                    }
                }
            }
        }
        let timer = Task.detached {
            try? await Task.sleep(until: end, clock: .continuous)
            answer.finish()
        }
        for await (id, print) in answers { made[id] = print }
        timer.cancel()
        work.cancel()
        return made
    }
}
