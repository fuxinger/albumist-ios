#if ALBUMIST_OWNER
import Foundation

/// The first opening as a film (A299): what is seen at each moment, worked out from the person's photos and the score. Its movement is that of the
/// draft's film: silk rises in the dark and becomes the full stop of the first sentence; it pulls a photo up from far away; each photo comes out of
/// the dark, its lights first, and its own thread grows out of its depth towards the person; then it sinks back, and the silk glides out of it.
struct VoyageFilm: Sendable {
    /// What is known of a photo.
    struct Photo: Sendable {
        var tone = VoyageTone()
        /// Who and what stands in it, in points of its place on the stage.
        var view: VoyagePath.View
    }

    /// The newest photo on the start page: the film ends with it.
    struct Newest: Sendable {
        /// The thread there, in points of the page, with its free end; how it is lit, and whether something stands in front of it.
        var run: SilkRun
        var light = SilkLight()
        var isBehind = false
        /// How the page lies on the stage, and where the photo's picture lies on the page.
        var growth: VoyageStage.Growth
        var picture: SIMD4<Double>
    }

    /// What the person does and the page knows, moment by moment.
    struct Now: Sendable {
        var time = 0.0
        /// Where the first sentence ends: the thread's tip is its full stop.
        var stop: SIMD2<Double>
        /// The line of the years: how high it lies, and where the words stand on it.
        var years: (line: Double, gaps: [ClosedRange<Double>])?
        /// Of the two photos of one place: 0 the newer one, 1 the older one.
        var blend = 0.0
        /// Where a finger lies on the line, and how firmly, 0 to 1.
        var hand = 0.0
        var pressed = 0.0
    }

    struct Act: Sendable {
        var scene: VoyageTaleScore.Scene
        var lie: VoyageStage.Lie
        var run: SilkRun
        var tone: VoyageTone
        /// Where the lamp stands: at the near bend of the thread.
        var lamp: SIMD2<Double>
        /// How far the thread is still in the photo, in points of its way.
        var inside: Int
    }

    let stage: VoyageStage
    let score: VoyageTaleScore
    let newest: Newest
    /// With Reduce Motion the silk rests and the photos melt into each other.
    let isCalm: Bool
    let acts: [Act]
    private let old: [String: VoyageTone]

    init(_ score: VoyageTaleScore, photos: [String: Photo], newest: Newest, on stage: VoyageStage, isCalm: Bool = false) {
        (self.score, self.newest, self.stage, self.isCalm) = (score, newest, stage, isCalm)
        func view(_ photo: VoyageTale.Photo) -> VoyagePath.View { photos[photo.id]?.view ?? VoyagePath.View(width: stage.width, height: stage.photo) }
        old = photos.mapValues(\.tone)
        let sides = Self.sides(score)
        // The place it comes back to: the same bow in both photos, and already when it was seen for the first time.
        var bow: VoyageStage.Lie?
        if let again = score.again, case .again(let before, _) = score.scenes[again.scene].kind {
            bow = stage.laid(view(score.scenes[again.scene].photo), also: view(before), side: .right, turn: 0)
        }
        acts = score.scenes.enumerated().map { number, scene in
            var lie: VoyageStage.Lie
            switch scene.kind {
            case .again: lie = bow ?? stage.laid(view(scene.photo), side: sides[number], turn: number)
            case .calm where scene.isFirst && Self.isSeenAgain(scene.photo, score):
                lie = bow ?? stage.laid(view(scene.photo), side: sides[number], turn: number)
                lie.isBehind = view(scene.photo).front.map { !$0.isGround } ?? false
            default: lie = stage.laid(view(scene.photo), side: sides[number], turn: number)
            }
            let low = lie.near.min { abs($0.y - 0.85 * stage.height) < abs($1.y - 0.85 * stage.height) } ?? SilkPoint(x: 0, y: 0)
            return Act(scene: scene, lie: lie, run: lie.run, tone: photos[scene.photo.id]?.tone ?? VoyageTone(), lamp: SIMD2(low.x, low.y),
                       inside: lie.inside.count)
        }
    }

    private static func isSeenAgain(_ photo: VoyageTale.Photo, _ score: VoyageTaleScore) -> Bool {
        score.scenes.contains { if case .again(let old, _) = $0.kind { old.id == photo.id } else { false } }
    }

    /// The thread leaves at the right the first time and where it comes back to, and in turns before and after that. Where this does not come out
    /// even, two that hurry past have the same side.
    private static func sides(_ score: VoyageTaleScore) -> [VoyageStage.Side] {
        let again = score.again?.scene ?? 0, quick = score.scenes.firstIndex { $0.kind == .quick } ?? again
        return score.scenes.indices.map { number in
            number < min(quick, again) ? (number.isMultiple(of: 2) ? .right : .left) : (number - again).isMultiple(of: 2) ? .right : .left
        }
    }

    // MARK: Parts II to V

    /// Everything that is seen at a moment after the words.
    func picture(_ now: Now) -> VoyagePicture {
        var made = VoyagePicture()
        for number in score.seen(at: now.time) {
            let act = acts[number]
            switch act.scene.kind {
            case .arrival: arrives(act, now, &made)
            case .again(let before, _): comesBack(act, before, now, &made)
            case .calm where act.scene.isFirst && !isCalm: isPulledUp(act, now, &made)
            case .calm, .quick: passes(act, now, &made)
            }
        }
        return made
    }

    /// Out of the dark from one side, and back into it, a little smaller.
    func lens(_ act: Act, at time: Double, comes: Double, from: SIMD2<Double>, to: SIMD2<Double>, small: Double = 0.80, least: Double = 0.84) -> VoyageLens {
        guard !isCalm else { return VoyageLens() }
        let there = VoyageTaleScore.softer(time, act.scene.from, act.scene.from + comes), gone = act.scene.isGone(at: time)
        return VoyageLens(scale: (small + (1 - small) * there) * (1 - (1 - least) * gone), centre: SIMD2(stage.width / 2, 0.3776 * stage.height),
                          aside: (from * (1 - there) + to * gone) * (stage.width / 402))
    }

    /// A photo as it comes and goes.
    func shot(_ act: Act, at time: Double, _ lens: VoyageLens) -> VoyagePicture.Shot {
        let scene = act.scene, there = VoyageGlobe.smooth(time, scene.from, scene.from + scene.comes), gone = scene.isGone(at: time)
        var made = VoyagePicture.Shot(photo: scene.photo.id, place: lens.place(stage.place), tone: act.tone)
        guard !isCalm else {
            (made.solid, made.edges) = (there * (1 - gone), stage.edges)
            return made
        }
        // While it is not quite there it is a cloud of light without edges.
        let loose = max(1 - VoyageTaleScore.softer(time, scene.from + 0.3 * scene.comes, scene.from + scene.comes + 0.5), gone)
        made.light = 1.25 * there * (1 - gone)
        made.bright = (0.55 + 0.45 * there) * (1 - 0.5 * gone)
        made.soft = 2 * (1 - there) + 1.6 * gone
        made.edges = pointwiseMax(stage.edges, SIMD4(96, 90, 96, 90) * loose * (stage.width / 402)) * lens.scale
        (made.oval, made.cloud) = (0.75 * loose, max(0.3, 0.6 * loose))
        made.covers = VoyageGlobe.smooth(made.light, 0.1, 0.9)
        return made
    }

    /// Part III: one photo of many.
    private func passes(_ act: Act, _ now: Now, _ made: inout VoyagePicture) {
        let scene = act.scene, sign = act.lie.side == .left ? 1.0 : -1, isQuick = scene.kind == .quick
        let lens = lens(act, at: now.time, comes: scene.comes + 0.3, from: SIMD2(68 * sign, 52), to: SIMD2(50 * sign, -30))
        made.shots.append(shot(act, at: now.time, lens))
        var pull = SilkRun.Pull.growing(from: scene.from + (isQuick ? 0.12 : 0.25), takes: isQuick ? 1.0 : 1.5, at: now.time)
        pull.tail = VoyageGlobe.smooth(now.time, scene.leaves - 0.15, scene.gone - 0.05) * 1.05
        made.threads.append(thread(act, act.run, pull, now.time, lens))
    }

    /// The silk of a photo, as it is there now.
    func thread(_ act: Act, _ run: SilkRun, _ pull: SilkRun.Pull, _ time: Double, _ lens: VoyageLens) -> VoyagePicture.Thread {
        var pull = pull
        if isCalm { pull = SilkRun.Pull() }
        var way = run.drawn(pull).shimmering()
        if isCalm { way = way.veiled(act.scene.isThere(at: time)) }
        let count = way.points.count
        if act.lie.isBehind { way = way.hidden(until: count) }
        let light = light(act, at: time), share = count > 1 ? min(Double(act.inside) / Double(count), 1) : 1
        return VoyagePicture.Thread(way: lens.place(way), light: lens.place(light),
                                    shadow: SilkShadow(beside: SIMD2(0.9, 2.8), spread: 1.3, dark: 0.45, part: 0...share),
                                    cover: act.lie.isBehind ? .init(photo: act.scene.photo.id, place: lens.place(stage.place)) : nil)
    }

    /// Light everywhere, and a lamp that wanders a little at the near bend.
    func light(_ act: Act, at time: Double) -> SilkLight {
        let sway = isCalm ? SIMD2(0, 0) : SIMD2(20 * sin(time * 0.9), 16 * cos(time * 0.7))
        return SilkLight(around: 0.62, lamp: 3.3, place: act.lamp + sway, reach: 104 * stage.width / 402)
    }

    func tone(of photo: String) -> VoyageTone { old[photo] ?? VoyageTone() }
}
#endif
