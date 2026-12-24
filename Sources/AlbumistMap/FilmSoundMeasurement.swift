/// What the diagnostics report says about the sound of the last trip film (E30-146): counts and times only. Never what was heard in a recording
/// of the user's, nor where or which one it was.
public struct FilmSoundMeasurement: Codable, Hashable, Sendable {
    /// The film's own switch for its sound when it ended.
    public var isOn = true
    /// Why the film was silent (nil: it was not).
    public var problem: String?
    /// How long after the tap the sound was ready, seconds.
    public var ready: Double?
    /// Sounds that were played, and those left out because every player was busy.
    public var sounds = 0
    public var leftOut = 0
    /// How often the music was cut to fit, and how often it ran dry (a gap one hears).
    public var cuts = 0
    public var gaps = 0
    /// The user's own music played, so the film's band was silent.
    public var besideOwnMusic = false
    /// How often a call, unplugged headphones or a new output came in between.
    public var interruptions = 0
    /// Stops, those with a video or Live Photo from there, recordings listened to, and stops that got their own sound in time or too late.
    public var stops = 0
    public var withRecordings = 0
    public var listened = 0
    public var own = 0
    public var late = 0
    /// Why stretches of them are not played (`FilmOwnSound.Refusal`), in windows of the analysis.
    public var refused: [String: Int] = [:]
    /// How long the iPhone listened in all, seconds.
    public var listening = 0.0
    /// Why nothing was listened to (nil: it was, or there was nothing).
    public var deaf: String?

    public init() {}

    public var line: String {
        let begin = problem.map { "none (\($0))" } ?? "\(isOn ? "on" : "off"), ready after \(FilmMeasurement.seconds(ready)) s, sounds \(sounds), left out "
            + "\(leftOut), music cuts \(cuts), gaps \(gaps), beside own music \(FilmMeasurement.yesNo(besideOwnMusic)), interruptions \(interruptions)"
        let why = refused.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        let heard = deaf.map { "not listened (\($0))" } ?? "listened to \(listened) in \(FilmMeasurement.seconds(listening)) s, played at \(own), too late "
            + "\(late), refused \(why.isEmpty ? "-" : why)"
        return "map film sound: \(begin); own recordings at \(withRecordings) of \(stops) stops, \(heard)"
    }
}
