import Foundation
import AlbumistCore

/// Which pictures of the ground (`FilmGroundShot`) lie over Apple's map in each frame, and how much each shows: in a flight
/// always, so nothing flickers between sharp, blurred and grey; after it until Apple's map has stood drawn for a moment.
///
/// They lie in one another: the nearer, sharper one over the middle of the coarser one, its edges soft (`FilmGroundPlace.rim`).
/// So the middle of the picture is sharp all the way in and out, and nothing pulses between sharp and blurred (Fuchs
/// 22.12.2026: „Das muss noch geiler werden. Besonders das raus und rein zoomen und die Übergänge“; until then the coarser one
/// came over the sharp one, up to 5.7 times larger than taken).
public struct FilmGroundCover: Sendable {
    public struct Layer: Hashable, Sendable {
        /// The shot's index.
        public var index: Int
        public var place: FilmGroundPlace
        public var opacity: Double
    }

    /// A picture comes and goes this long, and all of them together over the map; over the map again a little longer.
    public static let fade = 0.2
    public static let leaves = 0.25
    /// Apple's map shows again once it has stood drawn this long, ...
    public static let settles = 0.2
    /// ... at the latest this long after the flight.
    public static let longestStay = 0.5
    /// Where the flight's own picture is missing another one may show, up to this much larger than taken.
    public static let largestScale = 8.0
    /// A picture still counts where a corner of the screen lies this many points outside of it: Apple's map shows there.
    static let beyond = 60.0
    /// A picture was taken over the same place as the film's camera looks at now within this share of the screen's height, or
    /// this many metres.
    static let samePlace = 0.05
    static let sameGround = 400.0
    /// How fast a picture's lift follows the one read now, in seconds.
    static let lifting = 0.3

    public let shots: [FilmGroundShot]
    /// How much all the pictures together show over Apple's map now, 0 ... 1.
    public private(set) var share = 0.0
    private let lens: FilmLens
    private var drawnFor = 0.0
    private var isLeaving = false
    private var last: Double?
    /// Per shot shown, since when it shows: it comes softly also where it was taken late.
    private var since: [Int: Double] = [:]
    /// Whether the pictures covered the screen in the last frame, none of them half transparent.
    private var isCovered = false
    /// Per shot shown, the metres Apple aimed above the ground it drew when it took the picture.
    private var lifts: [Int: Double] = [:]

    public init(shots: [FilmGroundShot], lens: FilmLens) {
        self.shots = shots
        self.lens = lens
    }

    /// The pictures over the map at the film's `time`, the lowest first, all of them together `share` of it; none where the map
    /// shows alone. `camera`: the film's own; `lift`: the metres Apple aims above the ground it draws in a picture of that place
    /// (`FilmPlayback.lift`). `drawn`: Apple's map has drawn all of its picture. `ready`: the shots that are taken.
    ///
    /// A picture always comes and goes softly (Fuchs 22.12.2026: „teilweise noch ruckeln drin. Liegt das am Übergang von
    /// echter zur geladenen Karte?“: at four landings it was cut off at once, as it no longer covered the screen).
    public mutating func layers(at time: Double, camera: FilmCamera, lift: Double = 0, drawn: Bool, ready: Set<Int>) -> [Layer] {
        let step = last.map { time - $0 } ?? 0
        last = time
        if step < 0 || step > 1 { _ = gone() }
        guard let now = shots.lastIndex(where: { $0.from <= time }) else { return gone() }
        let shot = shots[now], view = View(camera: camera, lift: lift, step: max(step, 0))
        let isFlying = time < shot.flies
        if isFlying {
            drawnFor = 0
            isLeaving = false
        } else {
            drawnFor = drawn ? drawnFor + view.step : 0
            // Once it goes it goes: half gone, the ground would show twice.
            if drawnFor >= Self.settles || time - shot.flies > Self.longestStay || !covers(view, at: time, ready: ready) { isLeaving = true }
        }
        let layers = stack(at: time, view, ready: ready, isFlying: isFlying)
        guard !layers.isEmpty else { return gone() }
        share = isLeaving ? share - view.step / Self.leaves : min(share + (isFlying ? view.step / Self.fade : 0), 1)
        return share > 0 ? layers : gone()
    }

    /// The pictures that show at `time`, the lowest first, as if they covered the map wholly.
    private mutating func stack(at time: Double, _ view: View, ready: Set<Int>, isFlying: Bool) -> [Layer] {
        // The first ones come with all of them together (`share`).
        let isFirst = since.isEmpty, wasCovered = isCovered
        var layers: [Layer] = [], covered = false
        for index in shots.indices where shots[index].fadesFrom <= time && time < shots[index].until + Self.fade {
            guard isDue(index, at: time, ready: ready, isFlying: isFlying), let place = place(index, view, ready: ready, beyond: .infinity),
                  place.scale <= Self.largestScale else { continue }
            hold(index, view)
            let shot = shots[index], opacity = comes(index, at: time, isFirst: isFirst, planned: shot.fadesFrom, view)
            // One that the next lies around goes softly, small in the middle; one the next lies over is hidden by then.
            let goes = index + 1 < shots.count && shots[index + 1].under ? min(max((shot.until - time) / Self.fade, 0), 1) : 1
            covered = covered || (opacity >= 1 && goes >= 1 && self.place(index, view, ready: ready) != nil)
            layers.insert(Layer(index: index, place: place, opacity: min(opacity, goes)), at: shot.under ? 0 : layers.count)
        }
        if !covered, isFlying {
            // Its picture did not come in time: the sharpest other one that covers the screen lies under them.
            let others = ready.compactMap { index in
                layers.contains { $0.index == index } ? nil : place(index, view, ready: ready).map { Layer(index: index, place: $0, opacity: 1) }
            }
            if var best = others.min(by: { $0.place.scale < $1.place.scale }), best.place.scale <= Self.largestScale {
                hold(best.index, view)
                let opacity = comes(best.index, at: time, isFirst: isFirst, planned: time, view)
                // Under one that covered the screen until now it lies at once: else the map would show through both.
                if wasCovered { since[best.index] = -.infinity }
                best.opacity = wasCovered ? 1 : opacity
                covered = best.opacity >= 1
                layers.insert(best, at: 0)
            }
        }
        isCovered = covered
        let shown = Set(layers.map(\.index))
        since = since.filter { shown.contains($0.key) }
        lifts = lifts.filter { shown.contains($0.key) }
        return layers
    }

    /// Whether one of the pictures that show at `time` covers the screen by itself.
    private func covers(_ view: View, at time: Double, ready: Set<Int>) -> Bool {
        shots.indices.contains { shots[$0].fadesFrom <= time && time < shots[$0].until + Self.fade && place($0, view, ready: ready) != nil }
    }

    /// Whether shot `index` still shows after its time: until the one over it has come in wholly, or the flight's last one goes.
    private func isDue(_ index: Int, at time: Double, ready: Set<Int>, isFlying: Bool) -> Bool {
        guard time >= shots[index].until else { return true }
        // After the flight only what showed at its end.
        guard isFlying else { return since[index] != nil }
        let next = index + 1
        guard next < shots.count, shots[next].fadesFrom <= time, !shots[next].under, ready.contains(next) else { return false }
        return since[next].map { time - $0 < Self.fade } ?? true
    }

    /// How far shot `index` has come in: from when the film wants it (`planned`), or from when it is there.
    private mutating func comes(_ index: Int, at time: Double, isFirst: Bool, planned: Double, _ view: View) -> Double {
        let from = since[index] ?? (isFirst ? -.infinity : time - planned <= view.step + 1e-9 ? planned : time)
        since[index] = from
        return min(max((time - from) / Self.fade, 0), 1)
    }

    /// What the film shows in a frame.
    private struct View {
        var camera: FilmCamera
        var lift: Double
        var step: Double
    }

    /// The shots whose pictures lie unpacked at the film's `time`: those that show now and within `unpacksAhead`. Unpacked, one
    /// is 12 MB and more on an iPhone (recording of 22.12.2026: 760 MB with five seconds of them ahead, 362 MB without any).
    public static func needed(_ shots: [FilmGroundShot], at time: Double) -> Set<Int> {
        Set(shots.indices.filter { index in
            shots[index].fadesFrom - unpacksAhead <= time && time <= shots[index].until + 1.5 * fade
        })
    }

    /// Unpacking takes a few hundredths of a second; a second and a half ahead held a third more pictures.
    public static let unpacksAhead = 0.6

    private mutating func gone() -> [Layer] {
        share = 0
        isCovered = false
        since = [:]
        lifts = [:]
        return []
    }

    private func place(_ index: Int, _ view: View, ready: Set<Int>, beyond: Double = beyond) -> FilmGroundPlace? {
        guard ready.contains(index) else { return nil }
        // Where the picture really was taken from: Apple put the point its camera looks at `lift` metres above the ground.
        var taken = FilmAim.apple(shots[index].camera, lift: -(lifts[index] ?? lift(of: index, view)))
        taken.aim = shots[index].camera.aim
        return FilmGroundPlace(shot: taken, taken: shots[index].lens, camera: view.camera, lens: lens, beyond: beyond)
    }

    /// The lift of shot `index` as far as the map tells it now: only over the same place; elsewhere the ground is another.
    private func lift(of index: Int, _ view: View) -> Double {
        let apart = GeoMath.distance(shots[index].camera.center, view.camera.center)
        return apart <= max(Self.samePlace * view.camera.distance * FilmLens.extentPerDistance, Self.sameGround) ? view.lift : 0
    }

    /// A picture that shows keeps its lift, so it never sways with the readings along the way; over its own place it
    /// follows them softly.
    private mutating func hold(_ index: Int, _ view: View) {
        let now = lift(of: index, view)
        guard let held = lifts[index] else { lifts[index] = now; return }
        if now != 0 { lifts[index] = held + (now - held) * (1 - exp(-view.step / Self.lifting)) }
    }
}
