/// When the photo on screen in the photo view opens up its light (A194): its Live Photo's motion is an ordinary picture, so
/// the light waits until the short motion after a swipe is over, and steps back while a long press plays the whole one.
/// Otherwise every Live Photo would light up, go dull and light up again.
public struct PhotoOpening: Equatable, Sendable {
    /// Whether a motion comes is not known yet, or it is about to.
    private var waits = true
    private var moves = false

    public init() {}

    /// How long the light waits at most for a motion that does not begin (a Live Photo that takes long to load).
    public static let longestWait = 1.5
    /// How long a motion that was asked for may take to begin.
    public static let motionBegins = 0.6

    public var isOpen: Bool { !waits && !moves }

    /// It is no Live Photo, its motion is not welcome (Reduce Motion, the low power mode), or none began in time.
    public mutating func noMotionComes() { waits = false }

    /// The motion began or ended.
    public mutating func motion(plays: Bool) {
        moves = plays
        waits = false
    }
}
