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
        /// So dark it has to be under the clock (`VoyageShade.clock`).
        var clock = 0.34
    }

    /// The newest photo on the start page: the film ends with it.
    struct Newest: Sendable {
        /// The thread there, in points of the page, out of the page beside it and with its free end.
        var rest: VoyageRest
        var photo: VoyageRow.Photo
        /// The page's size.
        var page: SIMD2<Double>
        /// How the page lies on the stage.
        var growth: VoyageStage.Growth

        /// Where the whole of the photo's picture lies on the page.
        var picture: SIMD4<Double> {
            let wide = page.x / photo.part.z, high = page.y / photo.part.w
            return SIMD4(-photo.part.x * wide, -photo.part.y * high, wide, high)
        }

        /// Which part of it is seen in a frame on the stage, when it has grown so far.
        func part(_ frame: SIMD4<Double>, _ grown: Double) -> SIMD4<Double> {
            let picture = growth.grown(grown).place(picture)
            return SIMD4((frame.x - picture.x) / picture.z, (frame.y - picture.y) / picture.w, frame.z / picture.z, frame.w / picture.w)
        }
    }

    /// What the person does and the page knows, moment by moment.
    struct Now: Sendable {
        var time = 0.0
        /// Where the first sentence ends: the thread's tip is its full stop.
        var stop: SIMD2<Double>
        /// From where to where the second sentence goes, in points: the silk swings around it. nil: as on the draft's screen.
        var second: ClosedRange<Double>?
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
        var number = 0
    }

    let stage: VoyageStage
    let score: VoyageTaleScore
    /// nil: there are only the words in the dark yet.
    let newest: Newest?
    /// With Reduce Motion the silk rests and the photos melt into each other.
    let isCalm: Bool
    let acts: [Act]
    /// So long the words in the dark stood: the silk of the first photo is the same, and breathes on.
    var since = 0.0
    private let old: [String: VoyageTone]
    private let clocks: [String: Double]

    /// Part I only, until the photos are there.
    init(on stage: VoyageStage, isCalm: Bool = false) {
        (self.stage, self.isCalm, score, newest, acts, old, clocks) = (stage, isCalm, VoyageTaleScore(VoyageTale(parts: [])), nil, [], [:], [:])
    }

    init(_ score: VoyageTaleScore, photos: [String: Photo], newest: Newest, on stage: VoyageStage, isCalm: Bool = false) {
        (self.score, self.newest, self.stage, self.isCalm) = (score, newest, stage, isCalm)
        func view(_ photo: VoyageTale.Photo) -> VoyagePath.View { photos[photo.id]?.view ?? VoyagePath.View(width: stage.width, height: stage.photo) }
        (old, clocks) = (photos.mapValues(\.tone), photos.mapValues(\.clock))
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
                       inside: lie.inside.count, number: number)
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
        shades(&made)
        return made
    }

    /// The photos reach under the clock and „Überspringen“: there it is a little darker, as on the start page, as far as one of them is there.
    private func shades(_ made: inout VoyagePicture) {
        let dark = made.shots.map { shot in
            (clocks[shot.photo] ?? 0) * min(shot.light, 1) * shot.solid * VoyageGlobe.smooth(shot.place.z / stage.width, 0.72, 1)
        }.max() ?? 0
        guard dark > 0.002 || made.shade != nil else { return }
        var shade = made.shade ?? .under(clock: 0)
        // At the end the page's own dark is there, with all its words need.
        (shade.darks, shade.much) = (shade.darks * shade.much, 1)
        shade.darks.x = max(shade.darks.x, dark)
        made.shade = shade
    }

    /// It draws back into the dark, to the side to which its silk leaves the screen: one still sees it there when the thread has the next one already, at
    /// the other side. The silk itself stays with the person and glides out of it.
    func sinking(_ act: Act, at time: Double) -> VoyageLens {
        guard !isCalm else { return VoyageLens() }
        if act.scene.isLooped { return drawnBack(act, at: time) }
        let back = VoyageGlobe.smooth(time, act.scene.leaves, act.scene.leaves + act.scene.draws)
        return VoyageLens(scale: 1 - 0.34 * back, centre: stage.middle, aside: SIMD2(act.lie.side == .left ? 0.2 : -0.2, -0.1) * back * stage.width)
    }

    /// It is one thread: where it left the photo before this one it turns around, and runs on to this one. nil: this is the first.
    /// `isLine`: that is the end of the years' line, beside the screen and not under it.
    func turn(before act: Act) -> (spot: SIMD2<Double>, isLine: Bool)? {
        guard act.number > 0, !isCalm else { return nil }
        let before = acts[act.number - 1]
        if before.scene.isLooped { return (pulled(before), false) }
        if case .again = before.scene.kind {
            return (SIMD2(before.lie.side == .right ? -0.075 * stage.width : 1.075 * stage.width, stage.line), true)
        }
        return (before.lie.near.last?.spot ?? SIMD2(stage.width / 2, stage.height), false)
    }

    /// With Reduce Motion a photo only melts into the next one.
    func calmShot(_ act: Act, at time: Double) -> VoyagePicture.Shot {
        var made = VoyagePicture.Shot(photo: act.scene.photo.id, place: stage.place, tone: act.tone)
        (made.solid, made.edges) = (act.scene.isThere(at: time), stage.edges)
        return made
    }

    func calmThread(_ act: Act, at time: Double) -> VoyagePicture.Thread {
        var way = act.run.drawn(SilkRun.Pull()).shimmering().veiled(act.scene.isThere(at: time))
        if act.lie.isBehind { way = way.hidden(in: stage.place, melts: VoyageStage.melts) }
        return VoyagePicture.Thread(way: way, light: light(act, at: time), shadow: shadow(act, of: way),
                                    cover: act.lie.isBehind ? .init(photo: act.scene.photo.id, place: stage.place) : nil)
    }

    /// A hair's shadow on the photo, as far as the thread lies in it.
    func shadow(_ act: Act, of way: SilkWay) -> SilkShadow {
        SilkShadow(beside: SIMD2(0.9, 2.8), spread: 1.3, dark: 0.45, part: 0...min(Double(act.inside) / Double(max(way.points.count, 1)), 1))
    }

    /// Part III: one photo of many.
    private func passes(_ act: Act, _ now: Now, _ made: inout VoyagePicture) {
        guard !isCalm else {
            made.shots.append(calmShot(act, at: now.time))
            return made.threads.append(calmThread(act, at: now.time))
        }
        let fetch = fetched(act, at: now.time)
        made.shots.append(shot(act, fetch, at: now.time))
        made.threads.append(thread(act, fetch, at: now.time))
        if let spark = made.threads.last.flatMap({ tip(of: act, $0.way, at: now.time) }) { made.sparks.append(spark) }
    }

    /// Light everywhere, and a lamp that wanders a little at the near bend.
    func light(_ act: Act, at time: Double) -> SilkLight {
        SilkLight(around: 0.62, lamp: 3.3, place: act.lamp + sway(since + time), reach: 104 * stage.width / 402)
    }

    /// The lamp is held by a hand.
    func sway(_ time: Double) -> SIMD2<Double> { isCalm ? SIMD2(0, 0) : SIMD2(20 * sin(time * 0.9), 16 * cos(time * 0.7)) }

    func tone(of photo: String) -> VoyageTone { old[photo] ?? VoyageTone() }
}
#endif
