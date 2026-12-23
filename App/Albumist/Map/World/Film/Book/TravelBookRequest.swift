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
    /// The Mac proof's photos, by the photos' names; nil in the app.
    var given: [AssetID: UIImage]?

    /// A photo of the library, at least `side` wide where the iPhone has it that large; nil when it is only in iCloud.
    @MainActor
    func photo(_ id: AssetID, side: Double) async -> UIImage? {
        if let given { return given[id] }
        guard case .image(let image, _) = await ThumbnailCache.shared.cover(for: id, pixels: CGSize(width: side, height: side)) else { return nil }
        return image
    }

    @MainActor
    func photos(_ ids: [AssetID], side: Double) async -> [AssetID: UIImage] {
        var found: [AssetID: UIImage] = [:]
        for id in ids where found[id] == nil { found[id] = await photo(id, side: side) }
        return found
    }
}
