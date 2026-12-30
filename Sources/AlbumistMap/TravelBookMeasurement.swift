/// What the diagnostics report says about the album around the last film (A185): counts and times only, never a place, a name or a photo.
public struct TravelBookMeasurement: Codable, Hashable, Sendable {
    /// `long`, or `short` for a trip whose film ran before.
    public var version: String?
    /// Why the film had no album at its beginning (nil: it had one).
    public var problem: String?
    /// How long after the tap its first picture came and its country stood, seconds.
    public var firstPicture: Double?
    public var country: Double?
    /// The country stood in plain paper, as Apple's picture of it did not come in time; and how many finer ones there were for the dive.
    public var isPaper: Bool?
    public var finer: Int?
    /// How long the album was seen until Apple's map took over, seconds, and whether a tap ended it.
    public var seconds: Double?
    public var skipped: Bool?
    /// The pictures drawn, those that took longer than `TravelBookPace.most`, and the longest in milliseconds; the hitches the eye sees
    /// (`FilmMeasurement.hitch`).
    public var pictures = 0
    public var slow = 0
    public var longest = 0
    public var hitches = 0
    /// Photos on its pages, and how many of them moved.
    public var photos: Int?
    public var moving: Int?
    /// The album that closes the film: `shown`, or why not; nil: the film was closed before.
    public var ending: String?
    public var endPictures = 0
    public var endSlow = 0
    public var endLongest = 0
    /// Milliseconds the film's last picture took to be drawn ahead (nil: it was not), and the main thread to lay it in the album.
    public var endAhead: Int?
    public var endLaid: Int?

    public init(problem: String? = nil) { self.problem = problem }

    public var line: String {
        let stood = "country \(FilmMeasurement.seconds(country)) s\(isPaper == true ? " in paper" : ""), finer \(FilmMeasurement.count(finer))"
        let begin = problem.map { "none (\($0))" } ?? "\(version ?? "-"), first picture \(FilmMeasurement.seconds(firstPicture)) s, \(stood), seen "
            + "\(FilmMeasurement.seconds(seconds)) s, skipped \(FilmMeasurement.yesNo(skipped)), pictures \(pictures), slow \(slow), longest "
            + "\(longest) ms, hitches \(hitches), photos \(FilmMeasurement.count(photos)), moving \(FilmMeasurement.count(moving))"
        let laid = endLaid.map { ", last picture \(endAhead.map { "drawn ahead in \($0) ms" } ?? "not drawn ahead"), laid in \($0) ms" } ?? ""
        let end = ending.map { $0 == "shown" ? "shown, pictures \(endPictures), slow \(endSlow), longest \(endLongest) ms\(laid)" : "none (\($0))" } ?? "-"
        return "map film album: \(begin); at the end \(end)"
    }
}
