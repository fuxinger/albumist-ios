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
    /// After a frame that came late they go on where they were, as if it had been so long: else the ground and the line on it are over the
    /// whole way at once (14 points after 0.13 s in a film with hitches, `FilmLineStillTests`).
    static let longestStep = 0.05
    /// Apple's map shows again once it has stood drawn this long, ...
    public static let settles = 0.2
    /// ... at the latest this long after the flight.
    public static let longestStay = 0.5
    /// Where the flight's own picture is missing another one may show, up to this much larger than taken.
    public static let largestScale = 8.0
    /// A picture still counts where a corner of the screen lies this many points outside of it: Apple's map shows there.
    static let beyond = 60.0

    public let shots: [FilmGroundShot]
    /// How much all the pictures together show over Apple's map now, 0 ... 1.
    public private(set) var share = 0.0
    /// The screen as Apple's map shows it (`FilmLens.apple`): the pictures lie where that map has their ground, or both show
    /// twice as they go into one another. With the plan's lens they lay 14 points too high and 4 % too large at each of the 13
    /// goings-over of recording 51023099073.
    private let lens: FilmLens
    private let flights: [Range<Int>]
    private var drawnFor = 0.0
    private var isLeaving = false
    private var last: Double?
    /// Per shot shown, since when it shows: it comes softly also where it was taken late.
    private var since: [Int: Double] = [:]
    /// Whether the pictures covered the screen in the last frame, none of them half transparent.
    private var isCovered = false

    public init(shots: [FilmGroundShot], lens: FilmLens) {
        self.shots = shots
        self.lens = lens.apple
        flights = FilmGroundTone.flights(shots)
    }

    /// How far the veil is lifted from all the pictures at the film's `time` (`FilmGroundVeil.lifted`).
    public func lifted(at time: Double) -> Double {
        guard let now = shots.lastIndex(where: { $0.from <= time }), let flight = flights.first(where: { $0.contains(now) }) else { return 0 }
        return FilmGroundVeil.lifted(shots, flight: flight, at: time)
    }

    /// The pictures over the map at the film's `time`, the lowest first, all of them together `share` of it; none where the map
    /// shows alone. `camera`: the film's own. `drawn`: Apple's map has drawn all of its picture. `ready`: the shots that are taken.
    ///
    /// A picture always comes and goes softly (Fuchs 22.12.2026: „teilweise noch ruckeln drin. Liegt das am Übergang von
    /// echter zur geladenen Karte?“: at four landings it was cut off at once, as it no longer covered the screen).
    public mutating func layers(at time: Double, camera: FilmCamera, drawn: Bool, ready: Set<Int>) -> [Layer] {
        let step = last.map { time - $0 } ?? 0
        last = time
        if step < 0 || step > 1 { _ = gone() }
        guard let now = shots.lastIndex(where: { $0.from <= time }) else { return gone() }
        let shot = shots[now], view = View(camera: camera, step: max(step, 0))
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
        let eased = min(view.step, Self.longestStep)
        share = isLeaving ? share - eased / Self.leaves : min(share + (isFlying ? eased / Self.fade : 0), 1)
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
            let shot = shots[index], opacity = comes(index, at: time, isFirst: isFirst, planned: shot.fadesFrom, view)
            // One that the next lies around goes softly, small in the middle; one the next lies over is hidden by then.
            let goes = index + 1 < shots.count && shots[index + 1].under ? min(max((shot.until - time) / Self.fade, 0), 1) : 1
            covered = covered || (opacity >= 1 && goes >= 1 && self.place(index, view, ready: ready) != nil)
            // Never over a much nearer one that meets Apple's map: leaving a place the film only passes, one from 2.7 times as far
            // away lay there, soft and 6 points beside the map (recording 51034912152, San Gimignano). Nor over a much nearer one
            // that goes in the middle of the one after it.
            let nearer = shot.meets ? nil : layers.firstIndex { layer in
                let goesInside = layer.index + 1 < index && shots[layer.index + 1].under
                return (shots[layer.index].meets || goesInside) && shots[layer.index].coarseness * TripFlight.groundNests < shot.coarseness
            }
            layers.insert(Layer(index: index, place: place, opacity: min(opacity, goes)), at: shot.under ? 0 : nearer ?? layers.count)
        }
        if !covered, isFlying {
            // Its picture did not come in time: the sharpest other one that covers the screen lies under them.
            let others = ready.compactMap { index in
                layers.contains { $0.index == index } ? nil : place(index, view, ready: ready).map { Layer(index: index, place: $0, opacity: 1) }
            }
            if var best = others.min(by: { $0.place.scale < $1.place.scale }), best.place.scale <= Self.largestScale {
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
        var step: Double
    }

    /// The shots whose pictures lie unpacked at the film's `time`: those that show now and within `unpacksAhead`. Unpacked, one
    /// is 12 MB and more on an iPhone (recording of 22.12.2026: 760 MB with five seconds of them ahead, 362 MB without any).
    /// Never more than `mostUnpacked`, however long the trip: the nearest in time.
    public static func needed(_ shots: [FilmGroundShot], at time: Double) -> Set<Int> {
        let near = shots.indices.filter { shots[$0].fadesFrom - unpacksAhead <= time && time <= shots[$0].until + 1.5 * fade }
        guard near.count > mostUnpacked else { return Set(near) }
        func away(_ index: Int) -> Double { max(shots[index].fadesFrom - time, time - shots[index].until, 0) }
        return Set(near.sorted { (away($0), -$0) < (away($1), -$1) }.prefix(mostUnpacked))
    }

    /// The most pictures unpacked at once; no film has needed more (`FilmAnywhereTests`).
    public static let mostUnpacked = 7

    /// Unpacking takes a few hundredths of a second; a second and a half ahead held a third more pictures.
    public static let unpacksAhead = 0.6

    private mutating func gone() -> [Layer] {
        share = 0
        isCovered = false
        since = [:]
        return []
    }

    /// Where shot `index` lies. Taken right where it was asked for: Apple's snapshotter aims at the ground it draws, to a few
    /// metres at all six stops of that recording. Its map in the film does not (`FilmAim`, `FilmFollow`: 106 m under the hill of
    /// Montepulciano), and moved by that the pictures lay 45 points off there.
    private func place(_ index: Int, _ view: View, ready: Set<Int>, beyond: Double = beyond) -> FilmGroundPlace? {
        guard ready.contains(index) else { return nil }
        return FilmGroundPlace(shot: shots[index].camera, taken: shots[index].lens, camera: view.camera, lens: lens, beyond: beyond)
    }
}
