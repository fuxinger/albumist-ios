import Foundation

/// How much of its own light a photo may show on an HDR screen (E30-140, Fuchs 23.12.2026: „Warum nicht alles?“; A194).
///
/// An iPhone's photo knows how much brighter than white its sky, a lamp or the sun on water was. Apple has three levels
/// (`Image.DynamicRange`) and says where each belongs (WWDC23 10181, „Enhancing high dynamic range image rendering“):
/// all of it where the photo is what the screen is about, a softened one where photos stand beside each other or beside
/// words and buttons, which otherwise look grey, and none of it where the brightness would be in the way.
public enum PhotoLight: String, CaseIterable, Sendable, Comparable {
    /// As bright as the white of the page at most, as before.
    case standard
    /// A little brighter than white (`constrainedHigh`).
    case softened
    /// As bright as the photo and the screen are (`high`).
    case full

    private var rank: Int {
        switch self {
        case .standard: 0
        case .softened: 1
        case .full: 2
        }
    }

    public static func < (a: PhotoLight, b: PhotoLight) -> Bool { a.rank < b.rank }
}

/// Where a photo shows, as far as its light goes.
public enum PhotoPlace: Hashable, Sendable {
    /// The photo itself fills the screen (`ZoomablePhoto`).
    case photoView
    /// The photo a long press lifts out of its grid.
    case lifted
    /// The large cover of a trip's or a suggestion's page: a photo across the screen, its words under it.
    case pageCover
    /// A card or tile that stands for a trip or an album, this wide in points; its words are beside or under it.
    case cover(width: Double)
    /// A photo with words of the app on it (the start page's big trip, the globe's cards, a place's story).
    case underWords
    /// A thumbnail in a grid, this large in points.
    case thumbnail(side: Double)
    /// A photo mostly there to be marked or covered: under a preview's „+24“, in a grid while photos are ticked.
    case covered
    /// The large photo of a year in „Deine Zeitreise“ while it stands there (`JourneyClock.shining`).
    case journey
}

extension PhotoLight {
    /// What speaks for less light at this moment.
    public struct Conditions: Hashable, Sendable {
        /// „Kontrast erhöhen“ is on.
        public var increasedContrast: Bool
        /// The low power mode is on: a bright photo costs power.
        public var lowPower: Bool
        /// The iPhone is hot (`serious` or worse): iOS dims the screen then anyway.
        public var hot: Bool

        public init(increasedContrast: Bool = false, lowPower: Bool = false, hot: Bool = false) {
            self.increasedContrast = increasedContrast
            self.lowPower = lowPower
            self.hot = hot
        }
    }

    /// Smaller than this (in points) a photo stays as it was: pins, stamps, the small rows, a grid zoomed out to many
    /// photos a row. Nobody sees the light of a sky that is a few points high, but each of them would cost its memory.
    public static let smallestSide = 100.0

    /// The most light a photo may show at this place, whatever the moment is.
    public static func most(at place: PhotoPlace) -> PhotoLight {
        switch place {
        case .photoView, .lifted, .pageCover, .journey: .full
        case .cover(let width): width >= smallestSide ? .softened : .standard
        case .underWords: .softened
        case .thumbnail(let side): side >= smallestSide ? .softened : .standard
        case .covered: .standard
        }
    }

    /// The light a photo shows at this place now.
    public static func shown(at place: PhotoPlace, _ now: Conditions) -> PhotoLight {
        if now.lowPower || now.hot { return .standard }
        if place == .underWords, now.increasedContrast { return .standard }
        return most(at: place)
    }

    /// Whether a photo that Photos hands out without light is looked at in its own file: only where it shows all of its light,
    /// one photo across the screen. A card or a tile would cost as much for a softened light nobody has measured yet; and the
    /// journey runs while the first analysis has the iPhone's hands full: nothing is opened for it then.
    public static func readsFile(at place: PhotoPlace) -> Bool { place != .journey && most(at: place) == .full }

    /// Whether Photos is asked for the photo's HDR picture, which then comes in over the ordinary one: only where it
    /// would show now, and only on a screen that is brighter than white (an iPhone SE's is not).
    public static func asksForHDR(at place: PhotoPlace, _ now: Conditions, screenHeadroom: Double) -> Bool {
        screenHeadroom > 1 && shown(at: place, now) > .standard
    }
}

// MARK: The HDR picture over the ordinary one

extension PhotoLight {
    /// Whether the HDR picture Photos handed out may lie over the ordinary one: the same photo in the same shape (not one
    /// edited in between), and not blurrier where it is drawn (Photos may have only a small preview of a photo in iCloud).
    /// - Parameter target: The pixels it is drawn at; `fills`: cut to fill them, otherwise fitted into them.
    public static func mayCover(_ bright: PixelSize, ordinary: PixelSize, at target: PixelSize, fills: Bool) -> Bool {
        guard !bright.isEmpty, !ordinary.isEmpty, !target.isEmpty else { return false }
        // Both round to whole pixels; on a small or very wide picture that is more than a hundredth.
        let shortest = min(bright.width, bright.height, ordinary.width, ordinary.height)
        let shapes = bright.width * ordinary.height / (bright.height * ordinary.width)
        guard abs(shapes - 1) <= max(0.02, 2 / shortest) else { return false }
        return stretched(bright, to: target, fills: fills) <= max(1, stretched(ordinary, to: target, fills: fills)) * 1.15
    }

    /// More than twice as large as it is drawn, both ways: Photos may hand out the original where it has no smaller one, and two dozen tiles of
    /// a grid would each hold 12 million pixels (finding Z662). Such a photo stays ordinary there.
    public static func isTooLarge(_ bright: PixelSize, at target: PixelSize, fills: Bool) -> Bool {
        !bright.isEmpty && !target.isEmpty && stretched(bright, to: target, fills: fills) < 0.45
    }

    /// How much larger than it is `picture` is drawn.
    private static func stretched(_ picture: PixelSize, to target: PixelSize, fills: Bool) -> Double {
        let across = target.width / picture.width, down = target.height / picture.height
        return fills ? max(across, down) : min(across, down)
    }
}

extension PhotoLight {
    /// The size, in whole pixels, a photo read from its file is drawn at: just enough to fill the pixels it shows at, or to fit
    /// into them, and never larger than the photo is.
    public static func drawnSize(of photo: PixelSize, at target: PixelSize, fills: Bool) -> PixelSize {
        guard !photo.isEmpty, !target.isEmpty else { return PixelSize(width: 0, height: 0) }
        let across = target.width / photo.width, down = target.height / photo.height
        let scale = min(1, fills ? max(across, down) : min(across, down))
        return PixelSize(width: max(1, (photo.width * scale).rounded()), height: max(1, (photo.height * scale).rounded()))
    }

    /// Whether a photo's file may be opened for its light. While it is made smaller it may stand in memory whole, up to 25
    /// million pixels 100 to 200 MB for a moment (the iPhone's camera takes 12 or 24 as a rule). A photo of 48 million and a
    /// long panorama stay as Photos hands them out, until the memory is measured on an iPhone.
    public static func mayOpenFile(of photo: PixelSize) -> Bool { !photo.isEmpty && photo.width * photo.height <= 25_000_000 }
}

// MARK: Words and signs on a bright photo

extension PhotoLight {
    /// How many times as bright as white a photo gets at this level, as the app's darkenings on photos count with it.
    /// Softened: Apple names no number; its own WebKit holds the web's „constrained“ to 1.6 (`PlatformDynamicRangeLimit`,
    /// read on 23.12.2026), so 2 leaves room. Full: an iPhone's photo and screen reach 8 (WWDC23 10181).
    public var headroom: Double {
        switch self {
        case .standard: 1
        case .softened: 2
        case .full: 8
        }
    }

    /// The black that keeps a photo at this level as dark under words or a sign as `opacity` of black keeps an ordinary
    /// photo: the app's white is only as bright as ordinary white, and a brighter sky behind it would eat the contrast.
    /// The same number at `.standard`, and none stays none: the clear end of a veil that runs out over the photo.
    public func veil(_ opacity: Double) -> Double {
        guard self != .standard, opacity > 0 else { return opacity }
        let clear = 1 - min(max(opacity, 0), 1)
        return 1 - clear / Contrast.encoded(headroom)
    }
}
