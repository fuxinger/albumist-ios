import CoreMotion
import Observation
import QuartzCore
import AlbumistMap

/// Where the eye stands before a large photo while the iPhone is tilted (A220, E30-155): the rules are the core's (`PhotoTilt`), here they
/// are told what the iPhone's sensors say (`PhotoTiltSensor`). One for the start page's photo, one for the time journey's.
@MainActor @Observable
final class PhotoTiltReader {
    private(set) var pose = FilmSwing.Pose.rest
    /// The photo does not stand as it was taken just now.
    private(set) var isAway = false
    /// False while something else moves the photo or a finger is on the page: it comes to rest.
    @ObservationIgnored var answers = true
    @ObservationIgnored var onStop: ((PhotoTiltMeasurement) -> Void)?
    @ObservationIgnored private var tilt = PhotoTilt()
    @ObservationIgnored private var isEnding = false
    /// For the diagnostic report.
    @ObservationIgnored private(set) var measured = PhotoTiltMeasurement()

    /// Never in UI runs and the unit tests' host, whose pictures would show it halfway; where a test plays the hand itself, it may.
    static var isAllowed: Bool {
        let sensor = PhotoTiltSensor.shared
        // The sensors last: asking for them sets them up.
        return sensor.isGiven || (FilmSwingMaker.isOn && !UITestSupport.isRunning && !Purchases.hostsUnitTests && sensor.isThere)
    }

    /// The photo answers from now on.
    func start() {
        isEnding = false
        PhotoTiltSensor.shared.start(self)
    }

    /// It comes to rest softly, then the sensors stop.
    func finish() {
        isEnding = true
        if !isAway { stop() }
    }

    /// At once at rest: the page is gone, or Albumist is not in front.
    func stop() {
        let ran = PhotoTiltSensor.shared.stop(self)
        (tilt, isEnding) = (PhotoTilt(), false)
        shows()
        if ran { onStop?(measured) }
    }

    /// A touch: it comes to rest, and the posture then is the new middle.
    func rest() { tilt.step(nil, seconds: 0, answers: false) }

    func found(_ depth: PhotoDepth.Answer) { measured.found(depth.said) }
    func shines() { measured.shines = true }

    /// One picture further; true while the photo or the hand moves.
    fileprivate func step(_ reading: PhotoTilt.Reading?, seconds: Double) -> Bool {
        let before = tilt.pause
        tilt.step(reading, seconds: seconds, answers: answers && !isEnding)
        measured.step(seconds, isDrawn: tilt.pose != pose, pause: tilt.pause == before ? nil : tilt.pause)
        shows()
        if isEnding, !isAway { stop() }
        return !tilt.isStill || tilt.isTurning
    }

    private func shows() {
        if pose != tilt.pose { pose = tilt.pose }
        if isAway != (tilt.pose != .rest) { isAway.toggle() }
    }
}

extension PhotoDepth.Answer {
    var said: PhotoTiltMeasurement.Depth {
        switch self {
        case .depth(_, let seconds): .ready(seconds: seconds)
        case .flat(let why): .flat(why: why)
        case .cancelled: .none
        }
    }
}

/// The only place that reads the iPhone's motion sensors, and only while a large photo may answer: with the screen's pictures, half as often
/// while nothing moves. What they say goes into the photo's place (`PhotoTilt`) and is neither kept nor passed on (`docs/PRIVACY.md`). iOS
/// asks for no permission for it.
@MainActor
final class PhotoTiltSensor: NSObject {
    static let shared = PhotoTiltSensor()

    /// Apple allows one for the whole app. Made when a photo may answer for the first time, never by a page that only comes to rest: the start
    /// page does that at every start, and the main thread waited there for the sensors' own thread (finding Z797).
    private lazy var motion = CMMotionManager()
    private var link: CADisplayLink?
    private var last: CFTimeInterval?
    private weak var reader: PhotoTiltReader?
    /// A hand of the tests and the Mac's proofs, where no iPhone is.
    private var given: (@MainActor () -> PhotoTilt.Reading?)?

    var isThere: Bool { given != nil || motion.isDeviceMotionAvailable }
    /// A test plays the hand: the photo may answer although a test runs.
    var isGiven: Bool { given != nil }

    func give(_ hand: (@MainActor () -> PhotoTilt.Reading?)?) { given = hand }

    /// The newest reader gets them; another one's photo comes to rest.
    fileprivate func start(_ reader: PhotoTiltReader) {
        guard isThere, self.reader !== reader else { return }
        self.reader?.stop()
        self.reader = reader
        if given == nil {
            motion.deviceMotionUpdateInterval = 1 / 60
            motion.startDeviceMotionUpdates()
        }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = Self.waits
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// False when it did not run for this reader.
    fileprivate func stop(_ reader: PhotoTiltReader) -> Bool {
        guard self.reader === reader else { return false }
        end()
        return true
    }

    private func end() {
        link?.invalidate()
        (link, last, reader) = (nil, nil, nil)
        motion.stopDeviceMotionUpdates()
    }

    private static let waits = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
    private static let moves = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)

    @objc private func tick(_ link: CADisplayLink) {
        guard let reader else { return end() }
        let seconds = last.map { link.timestamp - $0 } ?? link.duration
        last = link.timestamp
        let range = reader.step(given.map { $0() } ?? motion.deviceMotion.map(Self.reading), seconds: seconds) ? Self.moves : Self.waits
        if self.link === link, link.preferredFrameRateRange != range { link.preferredFrameRateRange = range }
    }

    private static func reading(_ motion: CMDeviceMotion) -> PhotoTilt.Reading {
        let turns = motion.rotationRate, moved = motion.userAcceleration, degrees = 180 / Double.pi
        return PhotoTilt.Reading(time: motion.timestamp, turnsUp: turns.x * degrees, turnsRight: turns.y * degrees, flat: motion.gravity.z,
                                 shaken: (moved.x * moved.x + moved.y * moved.y + moved.z * moved.z).squareRoot())
    }
}
