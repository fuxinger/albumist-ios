import AVFoundation
import Foundation
import UIKit
import AlbumistCore
import AlbumistMap

/// What the film's album tells (A185): the trip itself and the user's other trips, whose photos are on the pages before it.
struct TravelBookRequest: Sendable {
    var trip: TravelBookTrip
    var others: [TravelBookTrip]
    /// The trip's time as the film writes it („September 2025 · 9 Tage“).
    var when: String
    /// The photo on the album's cover, cut to its shape (`TravelBookCover.shape`) and as many points wide as the screen; nil: gold words alone.
    /// From the start page it is the very picture that stands on the stage (A204).
    var cover: CGImage?
    /// Which photo that is where no picture of it stands on the screen: the one the trip's card shows.
    var coverPhoto: AssetID?
    /// Where the trip was: the evening photo is one taken while the sun stood low there.
    var place: GeoCoordinate?
    /// The Mac proof's photos; nil in the app.
    var given: Given?
    #if ALBUMIST_OWNER
    /// The closing album's double page on a film with a ground of its own: that ground from above. nil: Apple's picture, as in the opening.
    var ownPage: OwnPage?

    typealias OwnPage = @Sendable (TravelBookSheet) async -> CGImage?
    #endif

    struct Given: Sendable {
        var photos: [AssetID: UIImage]
        /// Each stop's best photo.
        var stops: [AssetID]
        /// The videos of those that move.
        var films: [AssetID: URL] = [:]
    }

    /// It is a video or a Live Photo.
    func moves(_ id: AssetID) -> Bool { ([trip] + others).contains { $0.looks[id]?.moves == true } }

    /// Its motion, if it is on the iPhone.
    @MainActor
    func motion(_ id: AssetID) async -> PhotoMotion.Found? {
        if let given { return given.films[id].map { PhotoMotion.Found(film: AVURLAsset(url: $0), isLivePhoto: false) } }
        return await PhotoMotion.load(id)
    }

    /// The photo for the cover, cut to its shape. Only a sharp one, and none that takes long: then the cover has its gold words alone, as ever.
    @MainActor
    func titlePicture() async -> CGImage? {
        guard let coverPhoto else { return nil }
        let answer = FilmFirstAnswer<CGImage?>()
        return await withCheckedContinuation { continuation in
            answer.wait(continuation)
            Task {
                let size = CGSize(width: Self.coverSide, height: Self.coverSide / TravelBookCover.shape)
                let found = await self.photo(coverPhoto, side: Self.coverSide).flatMap { ThumbnailRequest.isSharp($0, for: size) ? $0 : nil }
                var cut: CGImage?
                if let found { cut = await TravelBookCut.made(found, columns: Int(Self.coverSide)) }
                answer.give(cut)
            }
            Task { try? await Task.sleep(for: .milliseconds(800)); answer.give(nil) }
        }
    }

    private static let coverSide = 900.0

    /// A photo of the library, at least `side` wide where the iPhone has it that large; nil when it is only in iCloud.
    @MainActor
    func photo(_ id: AssetID, side: Double) async -> UIImage? {
        if let given { return given.photos[id] }
        guard case .image(let image, _) = await ThumbnailCache.shared.cover(for: id, pixels: CGSize(width: side, height: side)) else { return nil }
        return image
    }

    @MainActor
    func photos(_ ids: [AssetID], side: Double) async -> [AssetID: UIImage] {
        var found: [AssetID: UIImage] = [:]
        for id in ids where found[id] == nil && !Task.isCancelled { found[id] = await photo(id, side: side) }
        return found
    }
}

/// What the map knows of the trips when a film is asked for; the album's photos are chosen out of it away from the main thread
/// (`request`): a big library has tens of thousands.
struct TravelBookSource: Sendable {
    struct Trip: Sendable {
        var id: AlbumistID
        var title: String
        var start: Date
        var end: Date
        var facts: [AssetFacts]
        /// Of the film's own trip: the photos the film leaves out because it shows a better one of the same (`TripPhotos.alike`).
        var alike: Set<AssetID>?

        var told: TravelBookTrip { TravelBookTrip(id: id, title: title, start: start, end: end, facts: facts, alike: alike) }
    }

    private let make: @Sendable () async -> TravelBookRequest?

    init(trip: Trip, others: [Trip], when: String, place: GeoCoordinate?, cover: AssetID? = nil) {
        make = {
            var made = await Self.told(trip, others, when, place)
            made?.coverPhoto = cover
            return made
        }
    }

    #if DEBUG
    /// The Mac proof's sample trips.
    init(given: TravelBookRequest) { make = { given } }
    #endif

    #if ALBUMIST_OWNER
    /// The sample trip of Fuchs' own builds (`FilmRequest.ownSample`), with the photos its landscape brings.
    init(sample: TravelBookRequest) { make = { sample } }
    #endif

    func request() async -> TravelBookRequest? { await make() }

    /// nil: the trip has no photo the film may show, so there is nothing to open an album with.
    @concurrent
    nonisolated private static func told(_ trip: Trip, _ others: [Trip], _ when: String, _ place: GeoCoordinate?) async -> TravelBookRequest? {
        let own = trip.told
        guard !own.photos.isEmpty else { return nil }
        return TravelBookRequest(trip: own, others: others.map(\.told).filter { !$0.photos.isEmpty }, when: when, place: place)
    }
}
