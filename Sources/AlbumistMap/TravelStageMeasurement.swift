/// What the diagnostics report says about the last way from the start page's photo into a film and back (A204): times and counts only, never a
/// place, a name or a photo.
public struct TravelStageMeasurement: Codable, Hashable, Sendable {
    /// `long` or `short` (the album's version); nil: there was no way, `problem` says why.
    public var version: String?
    /// Why the photo did not become the album's cover (nil: it did).
    public var problem: String?
    /// The album was ready behind the photo as the tap came, how long that took before, and the megabytes it held.
    public var prepared: Double?
    public var megabytes: Int?
    /// From the tap to the way's first picture, seconds, and whether "Der Film lädt noch …" was seen meanwhile.
    public var firstPicture: Double?
    public var waited: Bool?
    /// How long the way took until the film had the screen, seconds; the pictures the page should have drawn meanwhile, and those left out.
    public var seconds: Double?
    public var pictures = 0
    public var dropped = 0
    /// How it came back: `turned`, `faded`, `grew`, `gone` (without a way), and how long that took, seconds, with the pictures left out.
    public var back: String?
    public var backSeconds: Double?
    public var backPictures = 0
    public var backDropped = 0

    public init(problem: String? = nil) { self.problem = problem }

    /// One picture of the way: `gap` seconds after the one before, on a screen with one every `period` seconds.
    public mutating func picture(after gap: Double, period: Double, isBack: Bool) {
        guard gap > 0, gap.isFinite, period > 0 else { return }
        let due = max(Int((gap / period).rounded()), 1)
        if isBack {
            (backPictures, backDropped) = (backPictures + due, backDropped + due - 1)
        } else {
            (pictures, dropped) = (pictures + due, dropped + due - 1)
        }
    }

    public var line: String {
        let begin = if let problem { "none (\(problem))" } else {
            "\(version ?? "-"), ready \(prepared == nil ? "no" : "yes") (\(FilmMeasurement.seconds(prepared)) s, \(FilmMeasurement.count(megabytes)) MB), "
                + "first picture \(FilmMeasurement.seconds(firstPicture)) s, waited \(FilmMeasurement.yesNo(waited)), "
                + "took \(FilmMeasurement.seconds(seconds)) s, pictures \(pictures), dropped \(dropped)"
        }
        let end = back.map { "\($0) in \(FilmMeasurement.seconds(backSeconds)) s, pictures \(backPictures), dropped \(backDropped)" } ?? "-"
        return "start page way: \(begin); back \(end)"
    }
}
