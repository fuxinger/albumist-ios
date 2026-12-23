/// What the diagnostics report says about the album around the last film (A185): counts and times only, never a place, a name or a photo.
public struct TravelBookMeasurement: Codable, Hashable, Sendable {
    /// `long`, or `short` for a trip whose film ran before.
    public var version: String?
    /// Why the film had no album at its beginning (nil: it had one).
    public var problem: String?
    /// How long after the tap its first picture came and its country stood, seconds.
    public var firstPicture: Double?
    public var country: Double?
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

    public init(problem: String? = nil) { self.problem = problem }

    public var line: String {
        let begin = problem.map { "none (\($0))" } ?? "\(version ?? "-"), first picture \(FilmMeasurement.seconds(firstPicture)) s, country "
            + "\(FilmMeasurement.seconds(country)) s, seen \(FilmMeasurement.seconds(seconds)) s, skipped \(FilmMeasurement.yesNo(skipped)), pictures "
            + "\(pictures), slow \(slow), longest \(longest) ms, hitches \(hitches), photos \(FilmMeasurement.count(photos)), moving "
            + FilmMeasurement.count(moving)
        let end = ending.map { $0 == "shown" ? "shown, pictures \(endPictures), slow \(endSlow), longest \(endLongest) ms" : "none (\($0))" } ?? "-"
        return "map film album: \(begin); at the end \(end)"
    }
}
