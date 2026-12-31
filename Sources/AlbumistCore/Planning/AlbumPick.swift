import Foundation

/// The photos picked for an album by hand („Zu Album“), before its preview: Albumist puts no ignored photo into an album, so with
/// nothing but ignored ones the preview came with 0 photos and a grey button, and no word why (Z826).
public struct AlbumPick: Hashable, Sendable {
    /// Those the user ignores, in the order picked: „Nicht mehr ignorieren“ brings them back first.
    public var ignored: [AssetID]
    /// Some photo can go into an album.
    public var canAdd: Bool

    public init(_ assets: [AssetID], ignored: Set<AssetID>) {
        self.ignored = assets.filter(ignored.contains)
        canAdd = self.ignored.count < assets.count
    }
}
