import Foundation
import AlbumistCore

/// Which pictures of the ground (`FilmGroundShot`) lie over Apple's map in each frame, and how much each shows: in a flight
/// always, so nothing flickers between sharp, blurred and grey; after it until Apple's map has stood drawn for a moment.
public struct FilmGroundCover: Sendable {
    public struct Layer: Hashable, Sendable {
        /// The shot's index.
        public var index: Int
        public var place: FilmGroundPlace
        public var opacity: Double
    }

    /// One picture fades in over the other, and the first over the map, this long; over the map again a little longer.
    public static let fade = 0.2
    public static let leaves = 0.35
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
    private let lens: FilmLens
    private var share = 0.0
    private var drawnFor = 0.0
    private var isLeaving = false
    private var last: Double?
    /// Per shot shown, the metres Apple aimed above the ground it drew when it took the picture.
    private var lifts: [Int: Double] = [:]

    public init(shots: [FilmGroundShot], lens: FilmLens) {
        self.shots = shots
        self.lens = lens
    }

    /// The pictures over the map at the film's `time`, the lowest first; none where the map shows alone. `camera`: the film's
    /// own; `lift`: the metres Apple aims above the ground it draws in a picture of that place (`FilmPlayback.lift`). `drawn`: Apple's map has
    /// drawn all of its picture. `ready`: the shots that are taken.
    ///
    /// A picture always comes and goes softly (Fuchs 22.12.2026: „teilweise noch ruckeln drin. Liegt das am Übergang von
    /// echter zur geladenen Karte?“: at four landings it was cut off at once, as it no longer covered the screen).
    public mutating func layers(at time: Double, camera: FilmCamera, lift: Double = 0, drawn: Bool, ready: Set<Int>) -> [Layer] {
        let step = last.map { time - $0 } ?? 0
        last = time
        if step < 0 || step > 1 {
            share = 0
            lifts = [:]
        }
        guard let now = shots.lastIndex(where: { $0.from <= time }) else { return gone() }
        let shot = shots[now], view = View(camera: camera, lift: lift, step: max(step, 0))
        if time < shot.flies {
            drawnFor = 0
            isLeaving = false
            share = min(share + max(step, 0) / Self.fade, 1)
        } else {
            drawnFor = drawn ? drawnFor + max(step, 0) : 0
            // Once it goes it goes: half gone, the ground would show twice.
            if drawnFor >= Self.settles || time - shot.flies > Self.longestStay || place(now, view, ready: ready) == nil { isLeaving = true }
            if isLeaving { share -= max(step, 0) / Self.leaves }
        }
        guard share > 0 else { return gone() }
        // Its own picture shows even where the screen reaches beyond it: Apple's map shows there.
        guard let ground = place(now, view, ready: ready, beyond: .infinity) else {
            // Its picture did not come in time: the sharpest other one that covers the screen.
            let others = ready.compactMap { index in place(index, view, ready: ready).map { Layer(index: index, place: $0, opacity: share) } }
            guard let best = others.min(by: { $0.place.scale < $1.place.scale }), best.place.scale <= Self.largestScale else { return gone() }
            return [best]
        }
        hold(now, view)
        var layers = [Layer(index: now, place: ground, opacity: share)]
        if now + 1 < shots.count, time > shots[now + 1].fadesFrom, let next = place(now + 1, view, ready: ready) {
            hold(now + 1, view)
            let coming = shots[now + 1]
            layers.append(Layer(index: now + 1, place: next, opacity: share * min((time - coming.fadesFrom) / (coming.from - coming.fadesFrom), 1)))
        } else if now > 0, shot.fadesFrom == shot.from, time < shot.from + Self.fade, shot.from - shots[now - 1].until < Self.fade,
                  let before = place(now - 1, view, ready: ready, beyond: .infinity) {
            layers[0].opacity = share * (time - shot.from) / Self.fade
            layers.insert(Layer(index: now - 1, place: before, opacity: share), at: 0)
        }
        return layers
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
