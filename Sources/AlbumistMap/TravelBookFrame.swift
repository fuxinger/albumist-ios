import Foundation

/// Everything the shader needs for one picture of the album besides the things themselves: only groups of four numbers, in this order in
/// `TravelBookShader` too.
public struct TravelBookValues: Hashable, Sendable {
    public var sight: TravelBookMatrix = .identity
    /// From the book to the sun's picture of it (the shadows).
    public var sunlight: TravelBookMatrix = .identity
    /// The eye, and the time in w.
    public var eye = SIMD4<Float>()
    /// Towards the sun, and in w how much of the leaves' shadow lies on everything.
    public var sun = SIMD4<Float>()
    /// The leaves' shadow moves by x and y; z: how far the light gives way to the pictures' own colours (at the end of the dive); w: Increase Contrast.
    public var wind = SIMD4<Float>()
    /// The country: how far it has risen (`TravelBook.spring` runs over it), its height, how far its colour has come, how far the finer
    /// pictures of the first place have (one after the other).
    public var land = SIMD4<Float>()
    /// The way: how much of it the light has drawn, how strongly it shows, whether only the right half of the double page is there (1),
    /// how much the page's fold shows.
    public var way = SIMD4<Float>()
    /// The first place on the page (x, z), how many finer pictures of it there are, and whether there is a picture of the country at all.
    public var place = SIMD4<Float>()
    /// How wide each finer picture is on the page.
    public var sides = SIMD8<Float>()
    /// The ending: seconds since the closed book began to break up (0: whole), where the light runs over the gold.
    public var tear = SIMD4<Float>(0, -4_000, 0, 0)
    /// Haze of the evening far away: its colour and strength.
    public var dust = SIMD4<Float>(0.92, 0.55, 0.55, 0)
    /// (x: seconds since then, y: the light on the gold, z: how far the left half has closed.)
    /// The film's last picture over the page: from the book to that picture (`film`); `rim`: whether it is there, how far beyond the page's
    /// edge it reaches, and how much its own rim shows.
    public var film: TravelBookMatrix = .identity
    public var rim = SIMD4<Float>()
    /// The photo on the cover (`TravelBookCover.look`).
    public var cover = SIMD4<Float>()

    public init() {}
}

/// What lies over the whole picture: darker edges, the clouds.
public struct TravelBookVeil: Hashable, Sendable {
    /// Clouds: how thick, how far the flight through them has come, how far they have opened in the middle, and how much of the album
    /// itself is under them (0: only Apple's map).
    public var clouds = SIMD4<Float>()
    /// Darker edges, brightness, the picture's width for its height, and a number for the grain.
    public var tone = SIMD4<Float>()
    /// How much is out of focus: how wide the lens is open, the distance that is sharp, and half the picture's height there (all in the book's
    /// points).
    public var focus = SIMD4<Float>()

    /// The evening gets darker under the closing titles: how much, and from where to where (shares of the screen's height).
    public var night = SIMD4<Float>()

    public init() {}
}

/// One picture of the album: the app draws exactly this (`TravelBookRenderer`).
public struct TravelBookFrame: Sendable {
    public var values = TravelBookValues()
    public var veil = TravelBookVeil()
    public var view: TravelBookView
    public var draws: [TravelBookDraw] = []
    /// The corners of the leaves, by their number.
    public var leaves: [[TravelBookCorner]] = []
    /// Whether the double page (`TravelBookSheet`) is drawn at all.
    public var showsLand = true
    /// Whether something lies behind the table's far end (the evening).
    public var showsSky = false

    init(view: TravelBookView) { self.view = view }
}
