#if ALBUMIST_OWNER
import Foundation

/// How the film may end in a photo (A272), decided before the film, on the iPhone. An exact landing at a wrong place is the worst mistake: when in
/// doubt it is always the weaker ending.
struct LandingVerdict: Hashable, Sendable {
    /// As the landscape's page calls them.
    enum Ending: String, Codable, Sendable {
        /// The landscape turns into the photo, point by point.
        case exact = "genau"
        /// The way the camera was held is known, but not exactly where it looked.
        case partly = "teilweise"
        /// The photo grows out of a point of light at its place.
        case soft = "weich"
    }

    /// For the diagnosis report: why it ended so.
    enum Reason: String, CaseIterable, Codable, Sendable {
        case noPlace = "no place", outside, night, noCamera = "no tilt or lens", noEdge = "no edge of the sky", unsure, disagree = "rules disagree"
        case compass = "against the compass"
        case roughPlace = "place too rough", horizon = "sea horizon", mountains, water
    }

    var ending: Ending
    var reason: Reason
    /// The photo's camera: degrees from the true north, its tilt, and its eye in metres above the sea.
    var direction: Double?
    var camera: LandingCamera?
    var eye: Double?
    /// The same above the ground the rules know there.
    var above: Double?
    /// How sure the rule was, for the report.
    var value: Double?

    static func soft(_ reason: Reason, value: Double? = nil) -> LandingVerdict { LandingVerdict(ending: .soft, reason: reason, value: value) }
}

/// Decides for one photo after the other over one landscape.
struct LandingJudge: Sendable {
    let ground: LandingGround
    let frame: LandingFrame
    var references = LandingReferences.nine

    /// A place that may be wrong by more than this shows other things near by.
    static let accuracy = 100.0
    /// The two rules may differ by so many degrees.
    static let apart = 5.0
    /// The compass is rough, but of 147 sure answers all but one lay within so many degrees of it.
    static let compass = 25.0

    /// - Parameters:
    ///   - picture: what is where in the photo; asked for only if the photo's file says enough.
    ///   - isNight: the sun is well below the horizon.
    func verdict(_ photo: LandingPhoto, isNight: Bool, picture: () -> LandingPicture?) -> LandingVerdict {
        guard let latitude = photo.latitude, let longitude = photo.longitude else { return .soft(.noPlace) }
        let place = frame.metres(latitude: latitude, longitude: longitude), north = frame.north(latitude: latitude, longitude: longitude)
        guard ground.holds(place) else { return .soft(.outside) }
        guard !isNight else { return .soft(.night) }
        guard let camera = photo.camera else { return .soft(.noCamera) }
        guard let picture = picture() else { return .soft(.noEdge) }
        // The rules reckon in the landscape's own north, the photo and the page in the true one.
        let compass = photo.compass.map { $0 + north }, sky = picture.cleanSky()
        let water = LandingWater(picture, sky: sky, camera: camera).flatMap { $0.wet >= LandingWater.enough ? $0 : nil }
        let mountains = LandingMountains(picture, sky: sky, camera: camera)
        guard water != nil || mountains != nil else { return .soft(.noEdge) }
        let heights = Eyes(place: place, altitude: photo.altitude)
        let high = mountains.flatMap { sure($0, heights, compass) }, wet = water.flatMap { sure($0, heights, compass, latitude, longitude) }
        var verdict = Self.together(high, wet)
        if verdict.ending == .exact, (photo.accuracy ?? .infinity) > Self.accuracy { verdict = .soft(.roughPlace, value: verdict.value) }
        if verdict.ending == .exact, let compass, let direction = verdict.direction, LandingSkyline.apart(direction, compass) > Self.compass {
            verdict = .soft(.compass, value: verdict.value)
        }
        if verdict.ending == .soft, let water, water.horizon, let compass {
            verdict = LandingVerdict(ending: .partly, reason: .horizon, direction: compass, camera: water.camera, eye: wet?.eye, value: verdict.value)
        }
        verdict.above = verdict.eye.map { $0 - ground.near.height(place) }
        verdict.direction = verdict.direction.map { ($0 - north + 720).truncatingRemainder(dividingBy: 360) }
        return verdict
    }

    // MARK: Two rules

    private struct Eyes {
        let place: SIMD2<Double>
        let altitude: Double?
    }

    /// What one rule found.
    struct Finding: Hashable, Sendable {
        var isSure: Bool
        var direction: Double
        var camera: LandingCamera
        var eye: Double
        var value: Double
    }

    /// One of them has to be sure. If the photo shows water, the other must not say something else: sure or not, the mountains' rule counts there
    /// only where the water's own best direction is the same.
    static func together(_ mountains: Finding?, _ water: Finding?) -> LandingVerdict {
        func exact(_ finding: Finding, _ reason: LandingVerdict.Reason) -> LandingVerdict {
            LandingVerdict(ending: .exact, reason: reason, direction: finding.direction, camera: finding.camera, eye: finding.eye, value: finding.value)
        }
        guard let water else {
            guard let mountains else { return .soft(.unsure) }
            return mountains.isSure ? exact(mountains, .mountains) : .soft(.unsure, value: mountains.value)
        }
        guard let mountains, mountains.isSure else { return water.isSure ? exact(water, .water) : .soft(.unsure, value: water.value) }
        guard LandingSkyline.apart(mountains.direction, water.direction) <= apart else { return .soft(water.isSure ? .disagree : .unsure, value: water.value) }
        return water.isSure ? exact(water, .water) : exact(mountains, .mountains)
    }

    private func sure(_ rule: LandingMountains, _ eyes: Eyes, _ compass: Double?) -> Finding? {
        let views = ground.mountains(at: eyes.place, altitude: eyes.altitude)
        let answers = views.compactMap { view in rule.answer(on: view.skyline).map { (answer: $0, eye: view.eye) } }
        guard let first = answers.first else { return nil }
        let best = answers.dropFirst().reduce(first) { $1.answer.fit.cost < $0.answer.fit.cost ? $1 : $0 }, fit = best.answer.fit
        let value = LandingMountains.value(best.answer, compass: compass)
        return Finding(isSure: value > LandingMountains.rule.limit, direction: fit.direction, camera: rule.camera.mended(fit.pitch, fit.roll),
                       eye: best.eye, value: value)
    }

    private func sure(_ rule: LandingWater, _ eyes: Eyes, _ compass: Double?, _ latitude: Double, _ longitude: Double) -> Finding? {
        let views = ground.coast(at: eyes.place, altitude: eyes.altitude)
        let answers = views.compactMap { view in rule.answer(on: [view.skyline]).map { (answer: $0, eye: view.eye) } }
        guard let first = answers.first else { return nil }
        let best = answers.dropFirst().reduce(first) { $1.answer.cost < $0.answer.cost ? $1 : $0 }, answer = best.answer
        let elsewhere = references.far(from: latitude, longitude).compactMap { rule.answer(on: $0.skylines)?.cost }
        let value = LandingWater.value(answer, elsewhere: elsewhere, compass: compass)
        return Finding(isSure: value > LandingWater.rule.limit, direction: answer.direction, camera: rule.camera.mended(answer.pitch, answer.roll),
                       eye: best.eye, value: value)
    }
}
#endif
