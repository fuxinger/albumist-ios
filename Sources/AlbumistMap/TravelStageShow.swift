import Foundation

/// The living seconds of the start page's stage (A204, E30-142), once a day when Albumist opens: two more photos of the trip pass
/// by, then the title photo comes to rest as it was taken. The camera goes only half as far as in the film (`FilmSwing`): enough to
/// feel the depth, too little to see an edge. A touch lets the title photo settle from wherever the show is, nothing stays halfway.
public struct TravelStageShow: Hashable, Sendable {
    /// Each photo before the last one, the change to the next, and the last one's way to rest, in seconds.
    public static let next = 1.9
    public static let fade = 0.9
    public static let last = 3.6
    /// The film's way and strength at most here.
    static let way = 0.5
    static let strength = 0.8
    /// At most this many photos: 7.4 seconds.
    public static let most = 3

    /// One photo as the show has it now.
    public struct Shot: Hashable, Sendable {
        /// 0: the title photo, 1 and 2: the ones before it, in their order.
        public var photo: Int
        /// Where the camera stands, -1 (left) to 1, and how strong the depth is: 0 is the photo as it was taken.
        public var side: Double
        public var strength: Double

        public init(photo: Int, side: Double, strength: Double) {
            (self.photo, self.side, self.strength) = (photo, side, strength)
        }

        /// The title photo at rest.
        public static let rest = Shot(photo: 0, side: 0, strength: 0)
        public var isAtRest: Bool { photo == 0 && strength == 0 }

        /// Without depth (it is not ready, or the photo does not carry it, `FilmSwing.carries`) the photo glides flat: so far aside, in
        /// shares of the stage's width, and so much larger that nothing opens at its sides.
        public var flat: (aside: Double, larger: Double) { (0.045 * side * strength, 1 + 0.09 * strength) }
    }

    /// What the stage shows now: `under`, `over` it with `share` of its strength, and over both the title photo at rest with `title`.
    public struct Moment: Hashable, Sendable {
        public var under: Shot
        public var over: Shot?
        public var share: Double
        public var title: Double

        public init(under: Shot, over: Shot? = nil, share: Double = 0, title: Double = 0) {
            (self.under, self.over, self.share, self.title) = (under, over, share, title)
        }

        public static let rest = Moment(under: .rest)
        /// The photo that is seen most: its shade and its signs hold.
        public var main: Int { title > 0.5 ? 0 : share > 0.5 ? over?.photo ?? under.photo : under.photo }
    }

    /// The photos the show has, the title photo with them.
    public let photos: Int

    public init(photos: Int) { self.photos = min(max(photos, 1), Self.most) }

    public var length: Double { Double(photos - 1) * Self.next + Self.last }

    /// The photo that is seen first.
    public var first: Int { photos > 1 ? 1 : 0 }

    /// `time`: seconds since the show began.
    public func moment(at time: Double) -> Moment {
        guard time.isFinite, time < length else { return .rest }
        let time = max(time, 0), index = min(Int(time / Self.next), photos - 1), since = time - Double(index) * Self.next
        let now = shot(index, since: since)
        guard index > 0, since < Self.fade else { return Moment(under: now) }
        return Moment(under: shot(index - 1, since: since + Self.next), over: now, share: Self.soft(since / Self.fade))
    }

    /// The photo of `index`, in the show's order, `since` its first second.
    private func shot(_ index: Int, since: Double) -> Shot {
        guard index < photos - 1 else {
            return Shot(photo: 0, side: -Self.way, strength: Self.strength * (1 - sin(min(max(since / Self.last, 0), 1) * .pi / 2)))
        }
        // It passes by: still on its way when it is gone.
        let gone = min(max(since / (Self.next + Self.fade * 1.5), 0), 1)
        return Shot(photo: index + 1, side: Self.way * (1.5 * gone - 0.75), strength: Self.strength)
    }

    /// How long the title photo takes to settle after a touch.
    public static let settling = 0.42

    /// Settling from `moment`, `share` of the time (0 to 1) after the touch: the title photo comes to rest from where it is, or comes
    /// in at rest over whatever is seen. Nothing jumps: at 0 it is `moment` itself.
    public static func settled(from moment: Moment, share: Double) -> Moment {
        let share = soft(share)
        guard share < 1 else { return .rest }
        func calmer(_ shot: Shot) -> Shot { Shot(photo: 0, side: shot.side, strength: shot.strength * (1 - share)) }
        if let over = moment.over, over.photo == 0 {
            return Moment(under: moment.under, over: calmer(over), share: moment.share + (1 - moment.share) * share)
        }
        if moment.under.photo == 0 { return Moment(under: calmer(moment.under)) }
        return Moment(under: moment.under, over: moment.over, share: moment.share, title: moment.title + (1 - moment.title) * share)
    }

    private static func soft(_ share: Double) -> Double {
        let share = min(max(share, 0), 1)
        return share * share * (3 - 2 * share)
    }
}

extension FilmSwing {
    /// Where the camera stands before a photo of the start page's stage, and where the whole photo lies in it: `window` is what the
    /// stage shows of it at rest, in shares of the photo.
    public func pose(_ shot: TravelStageShow.Shot) -> Pose { pose(side: shot.side, strength: shot.strength) }

    public func lies(on stage: (width: Double, height: Double), window: PhotoPair.Rect, shot: TravelStageShow.Shot) -> PhotoPair.Rect {
        lies(in: stage, window: window, focus: (window.midX, window.midY), strength: shot.strength * TravelStageShow.way)
    }

    /// The swing of a photo on the stage, whose layers are the whole photo (`FilmSwingLayers.init(whole:depth:point:)`); nil where the
    /// photo glides flat (`carries`: with people, fine things or much of one distance). `quality`: of the film's own layers.
    public init?(stage layers: FilmSwingLayers, depth: [Float]) {
        guard layers.width > 0, layers.height > 0, depth.count == layers.width * layers.height else { return nil }
        self.init(width: layers.width, height: layers.height, depth: depth)
        // At its steepest edges it is steeper than the step: there the photo's soft small copy was seen, without its own light (HDR).
        tears = false
    }
}
