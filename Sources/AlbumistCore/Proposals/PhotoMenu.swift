import Foundation

/// What the long press on a photo of a grid offers (design wave 2, DS-06a; draft E4 "lang
/// drücken": "Lang drücken gibt es auf allen Karten, Alben und Fotos"), in groups, in order:
/// only what that place already offers for one photo, run the way it runs there. No "Teilen":
/// that is the photo view's.
///
/// - "Unsortiert", an album's photos, the search: "Ansehen" (the tap) and "Zu Album hinzufügen …"
///   (the sheet, then the preview), then "Ignorieren" (with "Widerrufen" after it) or, for an
///   ignored photo, "Nicht mehr ignorieren", as its "Info" offers them.
/// - A suggestion's photos: "Ansehen", then "Aus Vorschlag entfernen", asked first as
///   "Auswählen" › "… aus Vorschlag entfernen" asks.
/// - Nothing while the grid selects (a press ticks), or while the photo cannot be opened.
public struct PhotoMenu: Equatable, Sendable {
    /// Where the photo is shown.
    public enum Place: Equatable, Sendable {
        /// The tab "Unsortiert".
        case unsorted
        /// The photos of an open suggestion.
        case suggestion
        /// The photos of an album.
        case album
        /// The hits of a search.
        case search
    }

    public enum Item: String, Equatable, Hashable, Sendable, Identifiable {
        /// "Ansehen": the photo large (`PhotoViewer`), as a tap opens it.
        case view
        /// "Zu Album hinzufügen …" (`AddToAlbumSheet`, then the preview).
        case addToAlbum
        /// "Ignorieren", with "Widerrufen" right after it (`IgnoreUndoBar`).
        case ignore
        /// "Nicht mehr ignorieren".
        case stopIgnoring
        /// "Aus Vorschlag entfernen", asked first.
        case removeFromSuggestion

        public var id: String { rawValue }
    }

    /// The groups of the menu, in order; none when there is no menu now.
    public let sections: [[Item]]

    /// - Parameters:
    ///   - isIgnored: the photo is ignored (its "Info" offers "Nicht mehr ignorieren").
    ///   - selecting: the grid selects photos.
    ///   - available: the photo can be opened now (a search hit has its facts; a suggestion's
    ///     photos are not waiting for its album, and the suggestion is still there).
    public init(place: Place, isIgnored: Bool = false, selecting: Bool = false, available: Bool = true) {
        guard Self.isOffered(selecting: selecting, available: available) else {
            sections = []
            return
        }
        switch place {
        case .unsorted, .album, .search:
            sections = [[.view, .addToAlbum], [isIgnored ? .stopIgnoring : .ignore]]
        case .suggestion:
            sections = [[.view], [.removeFromSuggestion]]
        }
    }

    /// No menu: the long press does nothing.
    public var isEmpty: Bool { sections.isEmpty }

    /// Every item, in order.
    public var items: [Item] { sections.flatMap { $0 } }

    /// The items that are also actions of the photo for VoiceOver: all but "Ansehen", which is
    /// the photo's own (a double tap opens it).
    public var accessibilityItems: [Item] { items.filter { $0 != .view } }

    /// Whether the photo has a menu at all, known from its grid alone: none while the grid
    /// selects or the photo cannot be opened. Without one the app attaches no context menu and no
    /// actions to the photo at all, so nothing lifts (`PhotoLongPress`; review C2 of design wave
    /// 2, N1: a menu that returns nothing beside a preview of its own is not documented to).
    public static func isOffered(selecting: Bool, available: Bool) -> Bool {
        !selecting && available
    }

    /// Whether the photo is ignored, so its menu offers "Nicht mehr ignorieren". With a state, as
    /// its "Info" says it (`OrganizationStatusResolver.overall`: an excluded photo shows as
    /// excluded, also when the user ignored it too). A photo without a state (an album's photo
    /// the analysis has not read yet) gets none from "Ignorieren", only its place in `ignored`
    /// (the store's, with the taps since laid over it, `IgnoreChange`): that decides for it
    /// (review C of design wave 2, L6).
    public static func isIgnored(_ id: AssetID, ignored: Set<AssetID>, state: AssetOrganizationState?) -> Bool {
        guard let state else { return ignored.contains(id) }
        return !OrganizationStatusResolver.isExcluded(state) && OrganizationStatusResolver.isIgnored(state)
    }

    /// The size of the lifted photo, in points.
    public struct PreviewSize: Equatable, Sendable {
        public let width: Double
        public let height: Double

        /// Width to height.
        public var aspectRatio: Double { width / height }
    }

    /// How far the lifted photo keeps from each side of the screen, in points: a page's margin.
    public static let previewMargin = 16.0
    /// How much of the screen's height the lifted photo takes at most. On the smallest iPhone
    /// (375 × 667 pt) 427 pt, as high as the lift could be before (a photo taken upright 320 pt
    /// wide, as an album's lifted preview), with room beneath for the menu's three items (about
    /// 160 pt at the standard text size). An estimate, not measured on an iPhone: the long press's
    /// screenshots show it (`FrameUITests`). At the largest text sizes the menu needs more room,
    /// and the system lays the two out (no screenshot shows that yet).
    public static let previewHeightShare = 0.64
    /// Proportions beyond any camera are held here, so the preview is never a line.
    public static let previewAspectRange: ClosedRange<Double> = 0.25...6

    /// The box the lifted photo fills on a screen `screenWidth` × `screenHeight` points (upright,
    /// the app's only way): the width less `previewMargin` on each side, and `previewHeightShare`
    /// of the height: about 343 × 427 pt on the smallest iPhone (375 × 667), 408 × 612 pt on the
    /// largest (440 × 956).
    public static func previewBox(screenWidth: Double, screenHeight: Double) -> PreviewSize {
        PreviewSize(width: max(0, screenWidth - 2 * previewMargin), height: max(0, screenHeight * previewHeightShare))
    }

    /// The size of the lifted photo, in points (I-04, Fuchs' iPhone 2.12.2026: the lift "sollte
    /// etwas größer sein"): the photo whole, in its own proportions (`imageWidth` × `imageHeight`,
    /// of the image its cell shows, which has them), as large as the screen leaves room for
    /// (`previewBox`), as Photos lifts a photo. A photo taken upright is about 320 × 427 pt on the
    /// smallest iPhone and 370 × 493 pt on an iPhone 17 Pro, one taken across 343 × 257 and
    /// 370 × 278 pt; a panorama is as wide as the box and low. Before, the lift was only as
    /// large as the image in memory was sharp: about 177 × 236 pt for a photo taken upright on the
    /// smallest iPhone (Fuchs: "etwas größer").
    /// The image shown first is the one in memory, enlarged; a sharp one follows (`PhotoPreview`
    /// in the app). A square of the cell (`cellSide`) when the image or the screen is not known.
    public static func liftSize(imageWidth: Double, imageHeight: Double, screenWidth: Double, screenHeight: Double,
                                cellSide: Double) -> PreviewSize {
        let box = previewBox(screenWidth: screenWidth, screenHeight: screenHeight)
        guard imageWidth > 0, imageHeight > 0, box.width > 0, box.height > 0 else {
            return PreviewSize(width: cellSide, height: cellSide)
        }
        let ratio = min(max(imageWidth / imageHeight, previewAspectRange.lowerBound), previewAspectRange.upperBound)
        // As high as the box allows, on the side that decides in these proportions.
        let height = min(box.height, box.width / ratio)
        return PreviewSize(width: height * ratio, height: height)
    }
}
