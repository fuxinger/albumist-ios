import CoreGraphics
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// A photo as the start page's stage shows it (A204): the very picture the album has on its cover, so nothing changes where the one becomes
/// the other.
struct TravelStagePhoto: Equatable, @unchecked Sendable {
    let id: AssetID
    /// The stage's part of the photo, pixel for pixel as wide as the screen, in the screen's own colours (`TravelBookCut`).
    let picture: CGImage
    /// What the shade under the words is worked out from: the part above the stage's foot, in few large points.
    let look: TravelStageShade.Look
    /// The whole photo, and the part of it that `picture` shows, in shares of its width and height: for the camera's way once a day.
    let whole: UIImage
    let window: CGRect

    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.picture === b.picture }
}
