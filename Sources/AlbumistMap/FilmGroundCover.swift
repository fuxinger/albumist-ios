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
    public static let settles = 0.25
    /// ... at the latest this long after the flight.
    public static let longestStay = 2.0
    /// Where the flight's own picture is missing another one may show, up to this much larger than taken.
    public static let largestScale = 8.0

    public let shots: [FilmGroundShot]
    private let lens: FilmLens
    private var share = 0.0
    private var drawnFor = 0.0
    private var last: Double?

    public init(shots: [FilmGroundShot], lens: FilmLens) {
        self.shots = shots
        self.lens = lens
    }

    /// The pictures over the map at the film's `time`, the lowest first; none where the map shows alone. `drawn`: Apple's map
    /// has drawn all of its picture. `ready`: the shots that are taken.
    public mutating func layers(at time: Double, camera: FilmCamera, drawn: Bool, ready: Set<Int>) -> [Layer] {
        let step = last.map { time - $0 } ?? 0
        last = time
        if step < 0 || step > 1 { share = 0 }
        guard let now = shots.lastIndex(where: { $0.from <= time }) else { return gone() }
        let shot = shots[now]
        if time < shot.until {
            drawnFor = 0
            share = drawn ? min(share + max(step, 0) / Self.fade, 1) : 1
        } else {
            drawnFor = drawn ? drawnFor + max(step, 0) : 0
            if drawnFor >= Self.settles || time - shot.until > Self.longestStay { share -= max(step, 0) / Self.leaves }
        }
        guard share > 0 else { return gone() }
        guard let ground = place(now, camera: camera, ready: ready) else {
            // Its picture did not come in time: the sharpest other one that covers the screen.
            let others = ready.compactMap { index in place(index, camera: camera, ready: ready).map { Layer(index: index, place: $0, opacity: share) } }
            guard let best = others.min(by: { $0.place.scale < $1.place.scale }), best.place.scale <= Self.largestScale else { return gone() }
            return [best]
        }
        var layers = [Layer(index: now, place: ground, opacity: share)]
        if now + 1 < shots.count, time >= shots[now + 1].fadesFrom, let next = place(now + 1, camera: camera, ready: ready) {
            layers.append(Layer(index: now + 1, place: next, opacity: share * min((time - shots[now + 1].fadesFrom) / Self.fade, 1)))
        } else if now > 0, shot.fadesFrom == shot.from, time < shot.from + Self.fade, shot.from - shots[now - 1].until < Self.fade,
                  let before = place(now - 1, camera: camera, ready: ready) {
            layers[0].opacity = share * (time - shot.from) / Self.fade
            layers.insert(Layer(index: now - 1, place: before, opacity: share), at: 0)
        }
        return layers
    }

    /// The shots whose pictures lie unpacked at the film's `time`: those that show now and within `unpacksAhead`. Unpacked, one
    /// is 12 MB and more on an iPhone (recording of 22.12.2026: 760 MB with five seconds of them ahead, 362 MB without any).
    public static func needed(_ shots: [FilmGroundShot], at time: Double) -> Set<Int> {
        Set(shots.indices.filter { index in
            // In a flight the next one takes over; after it the last one stays until Apple's map is drawn.
            let follows = index + 1 < shots.count && shots[index + 1].from - shots[index].until < fade
            return shots[index].fadesFrom - unpacksAhead <= time && time <= shots[index].until + (follows ? 2 * fade : longestStay + leaves)
        })
    }

    /// Unpacking takes a few hundredths of a second; a second and a half ahead held a third more pictures.
    public static let unpacksAhead = 1.0

    private mutating func gone() -> [Layer] {
        share = 0
        return []
    }

    private func place(_ index: Int, camera: FilmCamera, ready: Set<Int>) -> FilmGroundPlace? {
        ready.contains(index) ? FilmGroundPlace(shot: shots[index].camera, taken: shots[index].lens, camera: camera, lens: lens) : nil
    }
}
